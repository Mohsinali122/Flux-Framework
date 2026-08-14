Flux.PermissionService = Flux.PermissionService or {}

local PermissionService = Flux.PermissionService
local HealthStates = Flux.Constants.HealthStates

local DEFAULT_LOCK_TIMEOUT = 5000
local MAX_PERMISSION_LENGTH = 128
local MAX_REASON_LENGTH = 255

local EFFECT_ALLOW = 'allow'
local EFFECT_DENY = 'deny'

local function copyValue(value)
    if type(value) ~= 'table' then
        return value
    end

    local copy = {}
    for key, nestedValue in pairs(value) do
        copy[key] = copyValue(nestedValue)
    end
    return copy
end

local function permissionsEqual(left, right)
    for permission, value in pairs(left or {}) do
        if value ~= (right or {})[permission] then return false end
    end
    for permission, value in pairs(right or {}) do
        if value ~= (left or {})[permission] then return false end
    end
    return true
end

local function normalizeSource(source)
    return tonumber(source)
end

local function normalizeBoolean(value)
    return value == true or tonumber(value) == 1
end

local function isInteger(value)
    return type(value) == 'number'
        and value == value
        and value ~= math.huge
        and value ~= -math.huge
        and value % 1 == 0
end

local function operationTimeout(options)
    local timeout = tonumber(options and options.lockTimeout) or DEFAULT_LOCK_TIMEOUT
    return math.max(0, math.floor(timeout))
end

local function describeError(error)
    if type(error) ~= 'table' then
        return tostring(error or 'Unknown error.')
    end
    return ('%s | %s'):format(tostring(error.code or 'FLX-PERM-006'), tostring(error.message or 'Unknown error.'))
end

local function normalizePermissionSyntax(value)
    if type(value) ~= 'string' then
        return nil, 'Permission must be a string.'
    end

    local normalized = string.lower(value)
    if normalized == '' or #normalized > MAX_PERMISSION_LENGTH then
        return nil, ('Permission length must be between 1 and %d characters.'):format(MAX_PERMISSION_LENGTH)
    end
    if normalized:find('[%c]') or not normalized:match('^[a-z0-9][a-z0-9._%-]*[a-z0-9]$') then
        return nil, 'Permission contains invalid characters or delimiters.'
    end
    if normalized:find('%.%.') then
        return nil, 'Permission cannot contain an empty hierarchy segment.'
    end
    return normalized
end

local function normalizeReason(reason)
    if reason == nil then
        return nil
    end
    if type(reason) ~= 'string' or #reason > MAX_REASON_LENGTH or reason:find('[%c]') then
        return nil, 'Permission reason must be a printable string of at most 255 characters.'
    end
    return reason
end

function PermissionService:_Failure(error)
    self.metrics = self.metrics or {}
    self.metrics.failedOperations = (self.metrics.failedOperations or 0) + 1
    return { success = false, error = error }
end

function PermissionService:_BuildRegistry(configuredPermissions)
    if type(configuredPermissions) ~= 'table' then
        return nil, 'Permissions configuration must be a table.'
    end

    local definitions = configuredPermissions.Definitions
    if type(definitions) ~= 'table' then
        return nil, 'Permissions configuration must define Definitions.'
    end

    local registry = {}
    for registeredName, definition in pairs(definitions) do
        local normalizedName, syntaxError = normalizePermissionSyntax(registeredName)
        if not normalizedName then
            return nil, ('Permission registry contains an invalid key "%s": %s'):format(tostring(registeredName), syntaxError)
        end
        if normalizedName ~= registeredName then
            return nil, ('Permission registry key "%s" must already be lowercase and normalized.'):format(registeredName)
        end
        if registry[normalizedName] then
            return nil, ('Permission registry contains a duplicate definition for "%s".'):format(normalizedName)
        end
        if type(definition) ~= 'table' then
            return nil, ('Permission "%s" must have a definition table.'):format(normalizedName)
        end
        if definition.name ~= nil and definition.name ~= normalizedName then
            return nil, ('Permission "%s" definition name must match the registry key.'):format(normalizedName)
        end
        if definition.description ~= nil and (type(definition.description) ~= 'string' or definition.description:find('[%c]')) then
            return nil, ('Permission "%s" has an invalid description.'):format(normalizedName)
        end
        if definition.category ~= nil and (type(definition.category) ~= 'string' or definition.category == '' or definition.category:find('[%c]')) then
            return nil, ('Permission "%s" has an invalid category.'):format(normalizedName)
        end
        if definition.internal ~= nil and type(definition.internal) ~= 'boolean' then
            return nil, ('Permission "%s" internal must be boolean.'):format(normalizedName)
        end
        if definition.requiresDuty ~= nil and type(definition.requiresDuty) ~= 'boolean' then
            return nil, ('Permission "%s" requiresDuty must be boolean.'):format(normalizedName)
        end

        registry[normalizedName] = {
            name = normalizedName,
            description = definition.description or '',
            category = definition.category or normalizedName:match('^[^.]+') or 'general',
            internal = definition.internal == true,
            requiresDuty = definition.requiresDuty == true
        }
    end

    if next(registry) == nil then
        return nil, 'Permission registry cannot be empty.'
    end
    return registry, configuredPermissions.StrictMode == true
end

function PermissionService:_BuildJobPermissionIndex()
    if not Flux.JobService or not Flux.JobService.registry then
        return nil, 'Job registry is unavailable.'
    end

    local index = {}
    for jobName, jobDefinition in pairs(Flux.JobService.registry) do
        local grades = {}
        for grade, gradeDefinition in pairs(jobDefinition.grades or {}) do
            if not isInteger(grade) then
                return nil, ('Job "%s" has an invalid grade.'):format(tostring(jobName))
            end
            if type(gradeDefinition.permissions) ~= 'table' then
                return nil, ('Job "%s" grade %s permissions must be a table.'):format(jobName, grade)
            end

            local permissions = {}
            for _, permission in ipairs(gradeDefinition.permissions) do
                local valid, normalized, _, permissionError = self:ValidatePermission(permission)
                if not valid then
                    return nil, ('Job "%s" grade %s references an invalid permission: %s'):format(jobName, grade, permissionError.message)
                end
                permissions[normalized] = true
            end
            grades[grade] = permissions
        end
        index[jobName] = grades
    end
    return index
end

function PermissionService:Initialize()
    self.name = 'PermissionService'
    self.registry = nil
    self.strictMode = false

    local registry, strictOrError = self:_BuildRegistry(Flux.Config.Permissions)
    if not registry then
        self.initialized = false
        return false, Flux.CreatePermissionError('SERVICE_UNAVAILABLE', strictOrError)
    end
    self.registry = registry
    self.strictMode = strictOrError == true

    local jobIndex, jobIndexError = self:_BuildJobPermissionIndex()
    if not jobIndex then
        self.initialized = false
        return false, Flux.CreatePermissionError('SERVICE_UNAVAILABLE', jobIndexError)
    end

    self.jobPermissions = jobIndex
    self.locksByCharacterId = {}
    self.runtimeBySource = {}
    self.metrics = {
        permissionsLoaded = 0,
        directGrants = 0,
        directDenials = 0,
        directRemovals = 0,
        runtimeGrants = 0,
        runtimeDenials = 0,
        runtimeRemovals = 0,
        refreshes = 0,
        failedOperations = 0,
        concurrentOperations = 0
    }
    self.initialized = true
    return true
end

function PermissionService:ValidatePermission(permission)
    local normalized, syntaxError = normalizePermissionSyntax(permission)
    if not normalized then
        return false, nil, nil, Flux.CreatePermissionError('INVALID_PERMISSION', syntaxError)
    end

    local definition = self.registry and self.registry[normalized] or nil
    if self.strictMode and not definition then
        return false, nil, nil, Flux.CreatePermissionError('PERMISSION_NOT_REGISTERED', ('Permission "%s" is not registered.'):format(normalized))
    end
    return true, normalized, definition
end

function PermissionService:ValidatePermissionList(permissions)
    if type(permissions) ~= 'table' or #permissions == 0 then
        return false, nil, Flux.CreatePermissionError('INVALID_PERMISSIONS_LIST', 'Permissions must be a non-empty array.')
    end

    local normalized = {}
    for _, permission in ipairs(permissions) do
        local valid, name, _, permissionError = self:ValidatePermission(permission)
        if not valid then
            return false, nil, permissionError
        end
        normalized[#normalized + 1] = name
    end
    return true, normalized
end

function PermissionService:_Acquire(characterId, options)
    local timeout = operationTimeout(options)
    local startedAt = GetGameTimer()

    while self.locksByCharacterId[characterId] do
        if timeout == 0 or GetGameTimer() - startedAt >= timeout then
            self.metrics.concurrentOperations = self.metrics.concurrentOperations + 1
            return false, Flux.CreatePermissionError('CONCURRENT_OPERATION', 'A permission operation is already in progress for this character.')
        end
        Wait(0)
    end

    self.locksByCharacterId[characterId] = true
    return true
end

function PermissionService:_Release(characterId)
    self.locksByCharacterId[characterId] = nil
end

function PermissionService:_WithCharacterLock(characterId, options, callback)
    local acquired, lockError = self:_Acquire(characterId, options)
    if not acquired then
        return self:_Failure(lockError)
    end

    local completed, result = pcall(callback)
    self:_Release(characterId)
    if not completed then
        return self:_Failure(Flux.CreatePermissionError('DATABASE_FAILURE', 'Permission operation raised an unexpected error.', tostring(result)))
    end
    return result
end

function PermissionService:_GetActivePlayer(source)
    source = normalizeSource(source)
    if not source or source <= 0 then
        return nil, self:_Failure(Flux.CreatePermissionError('INVALID_SOURCE', 'A valid in-game player source is required.'))
    end
    if not self.initialized then
        return nil, self:_Failure(Flux.CreatePermissionError('SERVICE_UNAVAILABLE', 'Permission service is not ready.'))
    end
    if not Flux.PlayerService or not Flux.PlayerService.initialized then
        return nil, self:_Failure(Flux.CreatePermissionError('SERVICE_UNAVAILABLE', 'Player runtime service is not ready.'))
    end

    local player = Flux.PlayerService:GetBySource(source)
    if not player or not player:IsActive() then
        return nil, self:_Failure(Flux.CreatePermissionError('PLAYER_NOT_LOADED', 'An active player runtime is required for permission operations.'))
    end
    if type(player.GetCharacterId) ~= 'function' or type(player.GetJobs) ~= 'function' or type(player.GetPermissions) ~= 'function' or type(player._ApplyPermissionsSnapshot) ~= 'function' then
        return nil, self:_Failure(Flux.CreatePermissionError('RUNTIME_INVALID', 'Player runtime does not have a valid permission binding.'))
    end

    local characterId = player:GetCharacterId()
    local selected = Flux.CharacterService and Flux.CharacterService.GetSelectedBySource and Flux.CharacterService:GetSelectedBySource(source) or nil
    if type(characterId) ~= 'string' or characterId == '' or not selected or selected.characterId ~= characterId then
        return nil, self:_Failure(Flux.CreatePermissionError('CHARACTER_MISSING', 'Player runtime is not bound to the currently selected character.'))
    end
    return player
end

function PermissionService:_EnsureCurrentPlayer(player, characterId)
    local current = Flux.PlayerService and Flux.PlayerService:GetBySource(player:GetSource()) or nil
    if current ~= player or not player:IsActive() or player:GetCharacterId() ~= characterId then
        return false, self:_Failure(Flux.CreatePermissionError('PLAYER_NOT_LOADED', 'Player runtime changed before the permission operation could run.'))
    end
    return true
end

function PermissionService:_ReadDirectOverrides(characterId)
    local loaded = Flux.PermissionRepository:FindByCharacterId(characterId)
    if not loaded.success or type(loaded.data) ~= 'table' then
        return nil, Flux.CreatePermissionError('DATABASE_FAILURE', 'Character permission overrides could not be queried.', loaded.error)
    end

    local overrides = {}
    for _, row in ipairs(loaded.data) do
        local valid, permission, _, permissionError = self:ValidatePermission(row.permission)
        if not valid then
            return nil, Flux.CreatePermissionError('DATABASE_FAILURE', 'Persisted character permission is invalid.', permissionError)
        end
        local effect = string.lower(tostring(row.effect or ''))
        if effect ~= EFFECT_ALLOW and effect ~= EFFECT_DENY then
            return nil, Flux.CreatePermissionError('DATABASE_FAILURE', 'Persisted character permission has an invalid effect.')
        end
        if overrides[permission] then
            return nil, Flux.CreatePermissionError('DATABASE_FAILURE', 'Persisted character permissions contain a duplicate override.')
        end
        overrides[permission] = effect
    end
    return overrides
end

function PermissionService:_ResolveJobPermissions(jobs)
    if type(jobs) ~= 'table' then
        return nil, Flux.CreatePermissionError('RUNTIME_INVALID', 'A normalized job snapshot is required for permission resolution.')
    end

    local effective = {}
    for jobName, job in pairs(jobs) do
        local grade = tonumber(job and job.grade)
        local grades = self.jobPermissions[jobName]
        if not grades or not isInteger(grade) or not grades[grade] then
            return nil, Flux.CreatePermissionError('RUNTIME_INVALID', ('Job "%s" is not valid for permission resolution.'):format(tostring(jobName)))
        end

        -- Grade inheritance is explicit: a grade receives all registered
        -- permissions from its own and every lower configured grade.
        for configuredGrade, permissions in pairs(grades) do
            if configuredGrade <= grade then
                for permission in pairs(permissions) do
                    local definition = self.registry[permission]
                    if not definition.requiresDuty or job.onDuty == true then
                        effective[permission] = true
                    end
                end
            end
        end
    end
    return effective
end

function PermissionService:_ResolveEffectivePermissions(source, jobs, directOverrides)
    local effective, jobError = self:_ResolveJobPermissions(jobs)
    if not effective then
        return nil, jobError
    end

    -- Exact-key precedence, high to low: direct deny, direct allow, runtime
    -- deny/allow, job-derived permission, default deny. Applying runtime then
    -- direct makes persistent character overrides authoritative.
    local runtimeOverrides = self.runtimeBySource[normalizeSource(source)] or {}
    for permission, effect in pairs(runtimeOverrides) do
        if effect == EFFECT_DENY then
            effective[permission] = nil
        elseif effect == EFFECT_ALLOW then
            effective[permission] = true
        end
    end
    for permission, effect in pairs(directOverrides or {}) do
        if effect == EFFECT_DENY then
            effective[permission] = nil
        elseif effect == EFFECT_ALLOW then
            effective[permission] = true
        end
    end
    return effective
end

function PermissionService:_LoadForCharacterUnlocked(characterId, source, jobs)
    local directOverrides, overrideError = self:_ReadDirectOverrides(characterId)
    if not directOverrides then
        return self:_Failure(overrideError)
    end

    local permissions, resolutionError = self:_ResolveEffectivePermissions(source, jobs, directOverrides)
    if not permissions then
        return self:_Failure(resolutionError)
    end

    self.metrics.permissionsLoaded = self.metrics.permissionsLoaded + 1
    return {
        success = true,
        permissions = copyValue(permissions),
        directOverrides = copyValue(directOverrides)
    }
end

function PermissionService:LoadForCharacter(characterId, source, jobs, options)
    if not self.initialized then
        return self:_Failure(Flux.CreatePermissionError('SERVICE_UNAVAILABLE', 'Permission service is not ready.'))
    end
    if type(characterId) ~= 'string' or characterId == '' then
        return self:_Failure(Flux.CreatePermissionError('CHARACTER_MISSING', 'A valid character identifier is required to load permissions.'))
    end
    source = normalizeSource(source)
    if not source or source <= 0 then
        return self:_Failure(Flux.CreatePermissionError('INVALID_SOURCE', 'A valid player source is required to load permissions.'))
    end

    Flux.Logger:Debug('Permissions', ('Permission load started | character: %s | source: %s'):format(characterId, source))
    return self:_WithCharacterLock(characterId, options, function()
        local result = self:_LoadForCharacterUnlocked(characterId, source, jobs)
        if result.success then
            local count = 0
            for _ in pairs(result.permissions) do count = count + 1 end
            Flux.Logger:Info('Permissions', ('Permissions loaded: %s | source: %s | count: %s'):format(characterId, source, count))
        end
        return result
    end)
end

function PermissionService:_RefreshPlayerUnlocked(player, characterId)
    local current, currentFailure = self:_EnsureCurrentPlayer(player, characterId)
    if not current then
        return currentFailure
    end

    local before = player:GetPermissions()
    local loaded = self:_LoadForCharacterUnlocked(characterId, player:GetSource(), player:GetJobs())
    if not loaded.success then
        return loaded
    end
    if not player:_ApplyPermissionsSnapshot(loaded.permissions) then
        return self:_Failure(Flux.CreatePermissionError('RUNTIME_INVALID', 'Player runtime rejected the effective permission snapshot.'))
    end
    self.metrics.refreshes = self.metrics.refreshes + 1
    local permissions = player:GetPermissions()
    return { success = true, permissions = permissions, changed = not permissionsEqual(before, permissions) }
end

function PermissionService:_EmitChanged(player, result, reason)
    if not result or not result.changed or not Flux.EventService or not Flux.EventService.initialized then
        return
    end
    local permissions = result.permissions or player:GetPermissions()
    local count = 0
    for _ in pairs(permissions) do count = count + 1 end
    Flux.EventService:Emit(Flux.Events.PERMISSIONS_CHANGED, {
        source = player:GetSource(), characterId = player:GetCharacterId(),
        permissionCount = count, permissions = permissions, reason = reason or 'permissions_changed'
    })
end

function PermissionService:RefreshForSource(source, options)
    local player, failure = self:_GetActivePlayer(source)
    if not player then
        return failure
    end
    local characterId = player:GetCharacterId()
    local result = self:_WithCharacterLock(characterId, options, function()
        local refreshed = self:_RefreshPlayerUnlocked(player, characterId)
        if not refreshed.success then
            return self:_Failure(Flux.CreatePermissionError('REFRESH_FAILURE', 'Effective permissions could not be refreshed.', refreshed.error))
        end
        Flux.Logger:Debug('Permissions', ('Permissions refreshed | character: %s | source: %s'):format(characterId, player:GetSource()))
        return refreshed
    end)
    if result.success and not (options and options.deferEvent) then
        self:_EmitChanged(player, result, options and options.reason or 'permissions_refreshed')
    end
    return result
end

function PermissionService:HasPermission(source, permission)
    local player, failure = self:_GetActivePlayer(source)
    if not player then
        return failure
    end
    local valid, normalized, _, permissionError = self:ValidatePermission(permission)
    if not valid then
        return self:_Failure(permissionError)
    end
    return { success = true, hasPermission = player:GetPermissions()[normalized] == true }
end

function PermissionService:HasAnyPermission(source, permissions)
    local player, failure = self:_GetActivePlayer(source)
    if not player then
        return failure
    end
    local valid, normalized, listError = self:ValidatePermissionList(permissions)
    if not valid then
        return self:_Failure(listError)
    end
    local effective = player:GetPermissions()
    for _, permission in ipairs(normalized) do
        if effective[permission] == true then
            return { success = true, hasAnyPermission = true }
        end
    end
    return { success = true, hasAnyPermission = false }
end

function PermissionService:HasAllPermissions(source, permissions)
    local player, failure = self:_GetActivePlayer(source)
    if not player then
        return failure
    end
    local valid, normalized, listError = self:ValidatePermissionList(permissions)
    if not valid then
        return self:_Failure(listError)
    end
    local effective = player:GetPermissions()
    for _, permission in ipairs(normalized) do
        if effective[permission] ~= true then
            return { success = true, hasAllPermissions = false }
        end
    end
    return { success = true, hasAllPermissions = true }
end

function PermissionService:GetPermissions(source)
    local player, failure = self:_GetActivePlayer(source)
    if not player then
        return failure
    end
    return { success = true, permissions = player:GetPermissions() }
end

function PermissionService:_SetCharacterOverride(source, permission, effect, reason, options)
    local player, failure = self:_GetActivePlayer(source)
    if not player then
        return failure
    end
    local valid, normalized, _, permissionError = self:ValidatePermission(permission)
    if not valid then
        return self:_Failure(permissionError)
    end
    if effect ~= EFFECT_ALLOW and effect ~= EFFECT_DENY then
        return self:_Failure(Flux.CreatePermissionError('INVALID_EFFECT', 'Permission effect must be allow or deny.'))
    end
    local normalizedReason, reasonError = normalizeReason(reason)
    if reasonError then
        return self:_Failure(Flux.CreatePermissionError('INVALID_EFFECT', reasonError))
    end

    local characterId = player:GetCharacterId()
    local result = self:_WithCharacterLock(characterId, options, function()
        local current, currentFailure = self:_EnsureCurrentPlayer(player, characterId)
        if not current then
            return currentFailure
        end
        local updated = Flux.PermissionRepository:UpsertOverride(characterId, normalized, effect, normalizedReason)
        if not updated.success then
            return self:_Failure(Flux.CreatePermissionError('DATABASE_FAILURE', 'Character permission override could not be saved.', updated.error))
        end
        local refreshed = self:_RefreshPlayerUnlocked(player, characterId)
        if not refreshed.success then
            player:_ApplyPermissionsSnapshot({})
            return self:_Failure(Flux.CreatePermissionError('REFRESH_FAILURE', 'Permission override was saved but the effective cache could not be refreshed.', refreshed.error))
        end

        if effect == EFFECT_ALLOW then
            self.metrics.directGrants = self.metrics.directGrants + 1
            Flux.Logger:Info('Permissions', ('Character permission granted: %s | permission: %s | reason: %s'):format(characterId, normalized, tostring(normalizedReason or 'none')))
        else
            self.metrics.directDenials = self.metrics.directDenials + 1
            Flux.Logger:Info('Permissions', ('Character permission denied: %s | permission: %s | reason: %s'):format(characterId, normalized, tostring(normalizedReason or 'none')))
        end
        return { success = true, permissions = player:GetPermissions(), effect = effect, changed = refreshed.changed }
    end)
    if result.success then self:_EmitChanged(player, result, effect == EFFECT_ALLOW and 'character_permission_granted' or 'character_permission_denied') end
    return result
end

function PermissionService:GrantCharacterPermission(source, permission, reason, options)
    return self:_SetCharacterOverride(source, permission, EFFECT_ALLOW, reason, options)
end

function PermissionService:DenyCharacterPermission(source, permission, reason, options)
    return self:_SetCharacterOverride(source, permission, EFFECT_DENY, reason, options)
end

function PermissionService:RemoveCharacterPermissionOverride(source, permission, options)
    local player, failure = self:_GetActivePlayer(source)
    if not player then
        return failure
    end
    local valid, normalized, _, permissionError = self:ValidatePermission(permission)
    if not valid then
        return self:_Failure(permissionError)
    end

    local characterId = player:GetCharacterId()
    local result = self:_WithCharacterLock(characterId, options, function()
        local current, currentFailure = self:_EnsureCurrentPlayer(player, characterId)
        if not current then
            return currentFailure
        end
        local overrides, overrideError = self:_ReadDirectOverrides(characterId)
        if not overrides then
            return self:_Failure(overrideError)
        end
        if not overrides[normalized] then
            return self:_Failure(Flux.CreatePermissionError('OVERRIDE_NOT_FOUND', 'Character permission override was not found.'))
        end
        local removed = Flux.PermissionRepository:RemoveOverride(characterId, normalized)
        if not removed.success then
            return self:_Failure(Flux.CreatePermissionError('DATABASE_FAILURE', 'Character permission override could not be removed.', removed.error))
        end
        local refreshed = self:_RefreshPlayerUnlocked(player, characterId)
        if not refreshed.success then
            player:_ApplyPermissionsSnapshot({})
            return self:_Failure(Flux.CreatePermissionError('REFRESH_FAILURE', 'Permission override was removed but the effective cache could not be refreshed.', refreshed.error))
        end
        self.metrics.directRemovals = self.metrics.directRemovals + 1
        Flux.Logger:Info('Permissions', ('Character permission override removed: %s | permission: %s'):format(characterId, normalized))
        return { success = true, permissions = player:GetPermissions(), changed = refreshed.changed }
    end)
    if result.success then self:_EmitChanged(player, result, 'character_permission_removed') end
    return result
end

function PermissionService:_SetRuntimePermission(source, permission, effect, options)
    local player, failure = self:_GetActivePlayer(source)
    if not player then
        return failure
    end
    local valid, normalized, _, permissionError = self:ValidatePermission(permission)
    if not valid then
        return self:_Failure(permissionError)
    end
    if effect ~= EFFECT_ALLOW and effect ~= EFFECT_DENY then
        return self:_Failure(Flux.CreatePermissionError('INVALID_EFFECT', 'Runtime permission effect must be allow or deny.'))
    end

    local characterId = player:GetCharacterId()
    local result = self:_WithCharacterLock(characterId, options, function()
        local current, currentFailure = self:_EnsureCurrentPlayer(player, characterId)
        if not current then
            return currentFailure
        end
        self.runtimeBySource[player:GetSource()] = self.runtimeBySource[player:GetSource()] or {}
        local previousEffect = self.runtimeBySource[player:GetSource()][normalized]
        self.runtimeBySource[player:GetSource()][normalized] = effect
        local refreshed = self:_RefreshPlayerUnlocked(player, characterId)
        if not refreshed.success then
            self.runtimeBySource[player:GetSource()][normalized] = previousEffect
            if next(self.runtimeBySource[player:GetSource()]) == nil then
                self.runtimeBySource[player:GetSource()] = nil
            end
            player:_ApplyPermissionsSnapshot({})
            return self:_Failure(Flux.CreatePermissionError('RUNTIME_MUTATION_FAILURE', 'Runtime permission could not be applied to the effective cache.', refreshed.error))
        end
        if effect == EFFECT_ALLOW then
            self.metrics.runtimeGrants = self.metrics.runtimeGrants + 1
            Flux.Logger:Info('Permissions', ('Runtime permission granted: %s | permission: %s | source: %s'):format(characterId, normalized, player:GetSource()))
        else
            self.metrics.runtimeDenials = self.metrics.runtimeDenials + 1
            Flux.Logger:Info('Permissions', ('Runtime permission denied: %s | permission: %s | source: %s'):format(characterId, normalized, player:GetSource()))
        end
        return { success = true, permissions = player:GetPermissions(), effect = effect, changed = refreshed.changed }
    end)
    if result.success then self:_EmitChanged(player, result, effect == EFFECT_ALLOW and 'runtime_permission_granted' or 'runtime_permission_denied') end
    return result
end

function PermissionService:GrantRuntimePermission(source, permission, options)
    return self:_SetRuntimePermission(source, permission, EFFECT_ALLOW, options)
end

function PermissionService:DenyRuntimePermission(source, permission, options)
    return self:_SetRuntimePermission(source, permission, EFFECT_DENY, options)
end

function PermissionService:RemoveRuntimePermission(source, permission, options)
    local player, failure = self:_GetActivePlayer(source)
    if not player then
        return failure
    end
    local valid, normalized, _, permissionError = self:ValidatePermission(permission)
    if not valid then
        return self:_Failure(permissionError)
    end

    local characterId = player:GetCharacterId()
    local result = self:_WithCharacterLock(characterId, options, function()
        local current, currentFailure = self:_EnsureCurrentPlayer(player, characterId)
        if not current then
            return currentFailure
        end
        local runtime = self.runtimeBySource[player:GetSource()]
        if not runtime or not runtime[normalized] then
            return self:_Failure(Flux.CreatePermissionError('OVERRIDE_NOT_FOUND', 'Runtime permission override was not found.'))
        end
        local previousEffect = runtime[normalized]
        runtime[normalized] = nil
        if next(runtime) == nil then
            self.runtimeBySource[player:GetSource()] = nil
        end
        local refreshed = self:_RefreshPlayerUnlocked(player, characterId)
        if not refreshed.success then
            self.runtimeBySource[player:GetSource()] = self.runtimeBySource[player:GetSource()] or {}
            self.runtimeBySource[player:GetSource()][normalized] = previousEffect
            player:_ApplyPermissionsSnapshot({})
            return self:_Failure(Flux.CreatePermissionError('RUNTIME_MUTATION_FAILURE', 'Runtime permission could not be removed from the effective cache.', refreshed.error))
        end
        self.metrics.runtimeRemovals = self.metrics.runtimeRemovals + 1
        Flux.Logger:Info('Permissions', ('Runtime permission revoked: %s | permission: %s | source: %s'):format(characterId, normalized, player:GetSource()))
        return { success = true, permissions = player:GetPermissions(), changed = refreshed.changed }
    end)
    if result.success then self:_EmitChanged(player, result, 'runtime_permission_removed') end
    return result
end

function PermissionService:ClearRuntimeForSource(source, reason)
    source = normalizeSource(source)
    if not source or source <= 0 then
        return { success = true, cleared = false }
    end
    local existing = self.runtimeBySource and self.runtimeBySource[source]
    self.runtimeBySource = self.runtimeBySource or {}
    self.runtimeBySource[source] = nil
    if existing then
        Flux.Logger:Info('Permissions', ('Runtime permissions cleared | source: %s | reason: %s'):format(source, tostring(reason or 'runtime_destroy')))
    end
    return { success = true, cleared = existing ~= nil }
end

function PermissionService:GetMetrics()
    return copyValue(self.metrics or {})
end

function PermissionService:GetHealth()
    if self.initialized and Flux.Database and Flux.Database:IsReady() and Flux.PermissionRepository then
        return { status = HealthStates.HEALTHY, message = 'Permission service and repository initialized.' }
    end
    return { status = HealthStates.UNHEALTHY, message = 'Permission service is unavailable.' }
end

function PermissionService:Stop()
    self.locksByCharacterId = {}
    self.runtimeBySource = {}
    self.initialized = false
end
