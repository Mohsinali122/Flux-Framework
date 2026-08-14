Flux.GroupService = Flux.GroupService or {}

local GroupService = Flux.GroupService
local HealthStates = Flux.Constants.HealthStates

local DEFAULT_LOCK_TIMEOUT = 5000
local MAX_GROUP_ID_ATTEMPTS = 5
local MAX_NAME_LENGTH = 64
local MAX_LABEL_LENGTH = 128
local MAX_RANK = 32767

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

local function randomSegment()
    if type(GetRandomIntInRange) == 'function' then
        return ('%04X'):format(GetRandomIntInRange(0, 65536))
    end
    return ('%04X'):format(math.random(0, 65535))
end

local function operationTimeout(options)
    local timeout = tonumber(options and options.lockTimeout) or DEFAULT_LOCK_TIMEOUT
    return math.max(0, math.floor(timeout))
end

local function trim(value)
    return value:gsub('^%s+', ''):gsub('%s+$', '')
end

local function describeError(error)
    if type(error) ~= 'table' then
        return tostring(error or 'Unknown error.')
    end
    return ('%s | %s'):format(tostring(error.code or 'FLX-GRP-010'), tostring(error.message or 'Unknown error.'))
end

local function normalizeName(value)
    if type(value) ~= 'string' or value:find('[%c]') then
        return nil
    end
    local normalized = string.lower(trim(value))
    if #normalized < 1 or #normalized > MAX_NAME_LENGTH or not normalized:match('^[a-z][a-z0-9_%-]*$') then
        return nil
    end
    return normalized
end

local function normalizeLabel(value)
    if type(value) ~= 'string' or value:find('[%c]') then
        return nil
    end
    local normalized = trim(value:gsub('%s+', ' '))
    local length = utf8.len(normalized)
    if not length or length < 1 or length > MAX_LABEL_LENGTH then
        return nil
    end
    return normalized
end

local function normalizeGroupId(value)
    if type(value) ~= 'string' then
        return nil
    end
    local normalized = string.upper(trim(value))
    if normalized:match('^GRP%-%x%x%x%x%x%x%x%x%x%x%x%x$') then
        return normalized
    end
    return nil
end

function GroupService:_Failure(error)
    self.metrics = self.metrics or {}
    self.metrics.failedOperations = (self.metrics.failedOperations or 0) + 1
    return { success = false, error = error }
end

function GroupService:_GenerateGroupId()
    return 'GRP-' .. randomSegment() .. randomSegment() .. randomSegment()
end

function GroupService:_BuildAllowedTypes(configuredTypes)
    if type(configuredTypes) ~= 'table' then
        return nil, 'Groups configuration must define AllowedTypes.'
    end

    local allowed = {}
    for key, value in pairs(configuredTypes) do
        local candidate = type(key) == 'number' and value or key
        if type(candidate) ~= 'string' or candidate:find('[%c]') then
            return nil, 'Group AllowedTypes must contain strings.'
        end
        candidate = string.lower(trim(candidate))
        if candidate == '' or #candidate > 32 or not candidate:match('^[a-z][a-z0-9_%-]*$') then
            return nil, ('Group type "%s" is invalid.'):format(tostring(candidate))
        end
        allowed[candidate] = true
    end
    if next(allowed) == nil then
        return nil, 'Group AllowedTypes cannot be empty.'
    end
    return allowed
end

function GroupService:Initialize()
    local configured = Flux.Config.Groups
    if type(configured) ~= 'table' then
        self.initialized = false
        return false, Flux.CreateGroupError('SERVICE_UNAVAILABLE', 'Groups configuration is unavailable.')
    end
    local allowedTypes, typeError = self:_BuildAllowedTypes(configured.AllowedTypes)
    if not allowedTypes then
        self.initialized = false
        return false, Flux.CreateGroupError('INVALID_TYPE', typeError)
    end

    self.name = 'GroupService'
    self.allowedTypes = allowedTypes
    self.characterLocks = {}
    self.groupLocks = {}
    self.nameLocks = {}
    self.metrics = {
        groupsCreated = 0,
        groupsDeleted = 0,
        membershipsLoaded = 0,
        membershipsAdded = 0,
        membershipsRemoved = 0,
        primaryChanges = 0,
        rankChanges = 0,
        failedOperations = 0,
        concurrentOperations = 0
    }
    self.initialized = true
    return true
end

function GroupService:ValidateGroupName(name)
    local normalized = normalizeName(name)
    if not normalized then
        return false, nil, Flux.CreateGroupError('INVALID_NAME_LABEL', 'Group name must be 1-64 lowercase characters using a-z, 0-9, _, or - and start with a letter.')
    end
    return true, normalized
end

function GroupService:ValidateGroupLabel(label)
    local normalized = normalizeLabel(label)
    if not normalized then
        return false, nil, Flux.CreateGroupError('INVALID_NAME_LABEL', 'Group label must be a printable value between 1 and 128 characters.')
    end
    return true, normalized
end

function GroupService:ValidateGroupType(groupType)
    if type(groupType) ~= 'string' or groupType:find('[%c]') then
        return false, nil, Flux.CreateGroupError('INVALID_TYPE', 'Group type must be a configured string.')
    end
    local normalized = string.lower(trim(groupType))
    if not self.allowedTypes or not self.allowedTypes[normalized] then
        return false, nil, Flux.CreateGroupError('INVALID_TYPE', 'Group type is not allowed by the server group registry.')
    end
    return true, normalized
end

function GroupService:ValidateRank(rank)
    rank = tonumber(rank)
    if not isInteger(rank) or rank < 0 or rank > MAX_RANK then
        return false, nil, Flux.CreateGroupError('INVALID_RANK', ('Group rank must be an integer between 0 and %d.'):format(MAX_RANK))
    end
    return true, rank
end

function GroupService:_Acquire(locks, key, options)
    local timeout = operationTimeout(options)
    local startedAt = GetGameTimer()

    while locks[key] do
        if timeout == 0 or GetGameTimer() - startedAt >= timeout then
            self.metrics.concurrentOperations = self.metrics.concurrentOperations + 1
            return false, Flux.CreateGroupError('CONCURRENCY_CONFLICT', 'A conflicting group operation is already in progress.')
        end
        Wait(0)
    end
    locks[key] = true
    return true
end

function GroupService:_Release(locks, key)
    locks[key] = nil
end

function GroupService:_WithLock(locks, key, options, callback)
    local acquired, lockError = self:_Acquire(locks, key, options)
    if not acquired then
        return self:_Failure(lockError)
    end
    local completed, result = pcall(callback)
    self:_Release(locks, key)
    if not completed then
        return self:_Failure(Flux.CreateGroupError('DATABASE_FAILURE', 'Group operation raised an unexpected error.', tostring(result)))
    end
    return result
end

function GroupService:_WithGroupAndCharacterLock(groupId, characterId, options, callback)
    local groupAcquired, groupError = self:_Acquire(self.groupLocks, groupId, options)
    if not groupAcquired then
        return self:_Failure(groupError)
    end
    local characterAcquired, characterError = self:_Acquire(self.characterLocks, characterId, options)
    if not characterAcquired then
        self:_Release(self.groupLocks, groupId)
        return self:_Failure(characterError)
    end
    local groupExists = Flux.GroupRepository:FindByGroupId(groupId)
    if not groupExists.success then
        self:_Release(self.characterLocks, characterId)
        self:_Release(self.groupLocks, groupId)
        return self:_Failure(Flux.CreateGroupError('DATABASE_FAILURE', 'Group lookup failed during membership operation.', groupExists.error))
    end
    if not groupExists.data then
        self:_Release(self.characterLocks, characterId)
        self:_Release(self.groupLocks, groupId)
        return self:_Failure(Flux.CreateGroupError('GROUP_NOT_FOUND', 'Group was not found.'))
    end
    local completed, result = pcall(callback)
    self:_Release(self.characterLocks, characterId)
    self:_Release(self.groupLocks, groupId)
    if not completed then
        return self:_Failure(Flux.CreateGroupError('DATABASE_FAILURE', 'Group membership operation raised an unexpected error.', tostring(result)))
    end
    return result
end

function GroupService:_BuildGroup(row)
    if not row then
        return nil
    end
    return {
        groupId = row.group_id,
        name = row.name,
        label = row.label,
        type = row.type,
        createdAt = row.created_at,
        updatedAt = row.updated_at
    }
end

function GroupService:_BuildMembership(row)
    local rank = tonumber(row.rank)
    local validRank, normalizedRank, rankError = self:ValidateRank(rank)
    if not validRank then
        return nil, rankError
    end
    local validName, normalizedName, nameError = self:ValidateGroupName(row.name)
    if not validName then
        return nil, nameError
    end
    local validLabel, normalizedLabel, labelError = self:ValidateGroupLabel(row.label)
    if not validLabel then
        return nil, labelError
    end
    local validType, normalizedType, typeError = self:ValidateGroupType(row.type)
    if not validType then
        return nil, typeError
    end
    local groupId = normalizeGroupId(row.group_id)
    if not groupId then
        return nil, Flux.CreateGroupError('DATABASE_FAILURE', 'Persisted group has an invalid group identifier.')
    end
    return {
        groupId = groupId,
        name = normalizedName,
        label = normalizedLabel,
        type = normalizedType,
        rank = normalizedRank,
        primary = normalizeBoolean(row.is_primary),
        joinedAt = row.joined_at,
        updatedAt = row.updated_at
    }
end

function GroupService:_NormalizeMembershipRows(rows)
    if type(rows) ~= 'table' then
        return nil, nil, Flux.CreateGroupError('DATABASE_FAILURE', 'Group memberships could not be read from persistence.')
    end

    local groups = {}
    local primaryGroup = nil
    local primaryCount = 0
    for _, row in ipairs(rows) do
        local membership, membershipError = self:_BuildMembership(row)
        if not membership then
            return nil, nil, Flux.CreateGroupError('DATABASE_FAILURE', 'Persisted group membership is invalid.', membershipError)
        end
        if groups[membership.groupId] then
            return nil, nil, Flux.CreateGroupError('DATABASE_FAILURE', 'Persisted group memberships contain a duplicate binding.')
        end
        groups[membership.groupId] = membership
        if membership.primary then
            primaryCount = primaryCount + 1
            primaryGroup = membership
        end
    end
    if primaryCount > 1 then
        return nil, nil, Flux.CreateGroupError('PRIMARY_MEMBERSHIP_ERROR', 'A character can have at most one primary group.')
    end
    return groups, primaryGroup
end

function GroupService:_ResolveGroup(group)
    if type(group) ~= 'string' then
        return nil, Flux.CreateGroupError('INVALID_GROUP', 'Group must be a valid group ID or group name.')
    end

    local groupId = normalizeGroupId(group)
    local found
    if groupId then
        found = Flux.GroupRepository:FindByGroupId(groupId)
    else
        local validName, normalizedName, nameError = self:ValidateGroupName(group)
        if not validName then
            return nil, Flux.CreateGroupError('INVALID_GROUP', nameError.message)
        end
        found = Flux.GroupRepository:FindByName(normalizedName)
    end
    if not found.success then
        return nil, Flux.CreateGroupError('DATABASE_FAILURE', 'Group lookup failed.', found.error)
    end
    if not found.data then
        return nil, Flux.CreateGroupError('GROUP_NOT_FOUND', 'Group was not found.')
    end
    local resolved = self:_BuildGroup(found.data)
    if not resolved then
        return nil, Flux.CreateGroupError('DATABASE_FAILURE', 'Group record could not be normalized.')
    end
    return resolved
end

function GroupService:_GetActivePlayer(source)
    source = normalizeSource(source)
    if not source or source <= 0 then
        return nil, self:_Failure(Flux.CreateGroupError('INVALID_SOURCE', 'A valid in-game player source is required.'))
    end
    if not self.initialized then
        return nil, self:_Failure(Flux.CreateGroupError('SERVICE_UNAVAILABLE', 'Group service is not ready.'))
    end
    if not Flux.PlayerService or not Flux.PlayerService.initialized then
        return nil, self:_Failure(Flux.CreateGroupError('SERVICE_UNAVAILABLE', 'Player runtime service is not ready.'))
    end

    local player = Flux.PlayerService:GetBySource(source)
    if not player or not player:IsActive() then
        return nil, self:_Failure(Flux.CreateGroupError('PLAYER_NOT_LOADED', 'An active player runtime is required for group operations.'))
    end
    if type(player.GetCharacterId) ~= 'function' or type(player.GetGroups) ~= 'function' or type(player._ApplyGroupsSnapshot) ~= 'function' then
        return nil, self:_Failure(Flux.CreateGroupError('RUNTIME_INVALID', 'Player runtime does not have a valid group binding.'))
    end

    local characterId = player:GetCharacterId()
    local selected = Flux.CharacterService and Flux.CharacterService.GetSelectedBySource and Flux.CharacterService:GetSelectedBySource(source) or nil
    if type(characterId) ~= 'string' or characterId == '' or not selected or selected.characterId ~= characterId then
        return nil, self:_Failure(Flux.CreateGroupError('RUNTIME_INVALID', 'Player runtime is not bound to the currently selected character.'))
    end
    return player
end

function GroupService:_EnsureCurrentPlayer(player, characterId)
    local current = Flux.PlayerService and Flux.PlayerService:GetBySource(player:GetSource()) or nil
    if current ~= player or not player:IsActive() or player:GetCharacterId() ~= characterId then
        return false, self:_Failure(Flux.CreateGroupError('PLAYER_NOT_LOADED', 'Player runtime changed before the group operation could run.'))
    end
    return true
end

function GroupService:_ReloadPlayerGroupsUnlocked(player, characterId)
    local loaded = Flux.GroupRepository:FindMembershipsByCharacterId(characterId)
    if not loaded.success then
        return self:_Failure(Flux.CreateGroupError('DATABASE_FAILURE', 'Group memberships could not be reloaded.', loaded.error))
    end
    local groups, primaryGroup, normalizationError = self:_NormalizeMembershipRows(loaded.data or {})
    if not groups then
        return self:_Failure(normalizationError)
    end
    if not player:_ApplyGroupsSnapshot(groups) then
        return self:_Failure(Flux.CreateGroupError('RUNTIME_INVALID', 'Player runtime rejected the group snapshot.'))
    end
    return { success = true, groups = player:GetGroups(), primaryGroup = player:GetGroup() }
end

function GroupService:LoadForCharacter(characterId, source, options)
    if not self.initialized then
        return self:_Failure(Flux.CreateGroupError('SERVICE_UNAVAILABLE', 'Group service is not ready.'))
    end
    if type(characterId) ~= 'string' or characterId == '' then
        return self:_Failure(Flux.CreateGroupError('INVALID_GROUP', 'A valid character identifier is required to load groups.'))
    end
    source = normalizeSource(source)
    if not source or source <= 0 then
        return self:_Failure(Flux.CreateGroupError('INVALID_SOURCE', 'A valid player source is required to load groups.'))
    end

    Flux.Logger:Debug('Groups', ('Groups load started | character: %s | source: %s'):format(characterId, source))
    return self:_WithLock(self.characterLocks, characterId, options, function()
        local loaded = Flux.GroupRepository:FindMembershipsByCharacterId(characterId)
        if not loaded.success then
            return self:_Failure(Flux.CreateGroupError('DATABASE_FAILURE', 'Group memberships could not be queried.', loaded.error))
        end
        local groups, primaryGroup, normalizationError = self:_NormalizeMembershipRows(loaded.data or {})
        if not groups then
            return self:_Failure(normalizationError)
        end
        local count = 0
        for _ in pairs(groups) do count = count + 1 end
        self.metrics.membershipsLoaded = self.metrics.membershipsLoaded + count
        Flux.Logger:Info('Groups', ('Groups loaded: %s | source: %s | memberships: %s'):format(characterId, source, count))
        return { success = true, groups = copyValue(groups), primaryGroup = copyValue(primaryGroup) }
    end)
end

function GroupService:GetGroupById(groupId)
    if not self.initialized then
        return self:_Failure(Flux.CreateGroupError('SERVICE_UNAVAILABLE', 'Group service is not ready.'))
    end
    local normalized = normalizeGroupId(groupId)
    if not normalized then
        return self:_Failure(Flux.CreateGroupError('INVALID_GROUP', 'Group ID is invalid.'))
    end
    local group, resolveError = self:_ResolveGroup(normalized)
    if not group then
        return self:_Failure(resolveError)
    end
    return { success = true, group = copyValue(group) }
end

function GroupService:GetGroupByName(name)
    if not self.initialized then
        return self:_Failure(Flux.CreateGroupError('SERVICE_UNAVAILABLE', 'Group service is not ready.'))
    end
    local group, resolveError = self:_ResolveGroup(name)
    if not group then
        return self:_Failure(resolveError)
    end
    return { success = true, group = copyValue(group) }
end

function GroupService:CreateGroup(name, label, groupType, options)
    if not self.initialized then
        return self:_Failure(Flux.CreateGroupError('SERVICE_UNAVAILABLE', 'Group service is not ready.'))
    end
    local validName, normalizedName, nameError = self:ValidateGroupName(name)
    if not validName then
        return self:_Failure(nameError)
    end
    local validLabel, normalizedLabel, labelError = self:ValidateGroupLabel(label)
    if not validLabel then
        return self:_Failure(labelError)
    end
    local validType, normalizedType, typeError = self:ValidateGroupType(groupType)
    if not validType then
        return self:_Failure(typeError)
    end

    return self:_WithLock(self.nameLocks, normalizedName, options, function()
        local existing = Flux.GroupRepository:FindByName(normalizedName)
        if not existing.success then
            return self:_Failure(Flux.CreateGroupError('DATABASE_FAILURE', 'Existing group lookup failed.', existing.error))
        end
        if existing.data then
            return self:_Failure(Flux.CreateGroupError('DUPLICATE_GROUP', 'A group with this name already exists.'))
        end

        for _ = 1, MAX_GROUP_ID_ATTEMPTS do
            local candidate = {
                groupId = self:_GenerateGroupId(),
                name = normalizedName,
                label = normalizedLabel,
                type = normalizedType,
                metadata = nil
            }
            local created = Flux.GroupRepository:Create(candidate)
            if created.success then
                local found = Flux.GroupRepository:FindByGroupId(candidate.groupId)
                if not found.success or not found.data then
                    return self:_Failure(Flux.CreateGroupError('DATABASE_FAILURE', 'Created group could not be loaded.', found.error))
                end
                local group = self:_BuildGroup(found.data)
                self.metrics.groupsCreated = self.metrics.groupsCreated + 1
                Flux.Logger:Info('Groups', ('Group created: %s | name: %s | type: %s'):format(group.groupId, group.name, group.type))
                return { success = true, group = copyValue(group) }
            end

            local collision = Flux.GroupRepository:FindByGroupId(candidate.groupId)
            if not collision.success then
                return self:_Failure(Flux.CreateGroupError('DATABASE_FAILURE', 'Group creation failed.', created.error))
            end
            if not collision.data then
                local duplicate = Flux.GroupRepository:FindByName(normalizedName)
                if duplicate.success and duplicate.data then
                    return self:_Failure(Flux.CreateGroupError('DUPLICATE_GROUP', 'A group with this name already exists.'))
                end
                return self:_Failure(Flux.CreateGroupError('DATABASE_FAILURE', 'Group creation failed.', created.error))
            end
        end
        return self:_Failure(Flux.CreateGroupError('CONCURRENCY_CONFLICT', 'A unique group identifier could not be generated after several attempts.'))
    end)
end

function GroupService:DeleteGroup(group, options)
    if not self.initialized then
        return self:_Failure(Flux.CreateGroupError('SERVICE_UNAVAILABLE', 'Group service is not ready.'))
    end
    local resolved, resolveError = self:_ResolveGroup(group)
    if not resolved then
        return self:_Failure(resolveError)
    end

    return self:_WithLock(self.groupLocks, resolved.groupId, options, function()
        local stillExists = Flux.GroupRepository:FindByGroupId(resolved.groupId)
        if not stillExists.success then
            return self:_Failure(Flux.CreateGroupError('DATABASE_FAILURE', 'Group deletion lookup failed.', stillExists.error))
        end
        if not stillExists.data then
            return self:_Failure(Flux.CreateGroupError('GROUP_NOT_FOUND', 'Group was not found.'))
        end
        local memberCount = Flux.GroupRepository:CountMembers(resolved.groupId)
        if not memberCount.success then
            return self:_Failure(Flux.CreateGroupError('DATABASE_FAILURE', 'Group member count could not be queried.', memberCount.error))
        end
        if (tonumber(memberCount.data) or 0) > 0 then
            return self:_Failure(Flux.CreateGroupError('GROUP_DELETION_BLOCKED', 'Group cannot be deleted while it has members.'))
        end
        local deleted = Flux.GroupRepository:Delete(resolved.groupId)
        if not deleted.success then
            return self:_Failure(Flux.CreateGroupError('DATABASE_FAILURE', 'Group could not be deleted.', deleted.error))
        end
        self.metrics.groupsDeleted = self.metrics.groupsDeleted + 1
        Flux.Logger:Info('Groups', ('Group deleted: %s | name: %s'):format(resolved.groupId, resolved.name))
        return { success = true, group = copyValue(resolved) }
    end)
end

function GroupService:_GetMembershipPlayerAndGroup(source, group)
    local player, playerFailure = self:_GetActivePlayer(source)
    if not player then
        return nil, nil, playerFailure
    end
    local resolved, resolveError = self:_ResolveGroup(group)
    if not resolved then
        return nil, nil, self:_Failure(resolveError)
    end
    return player, resolved
end

function GroupService:GetGroup(source)
    local player, failure = self:_GetActivePlayer(source)
    if not player then
        return failure
    end
    return { success = true, group = player:GetGroup() }
end

function GroupService:GetGroups(source)
    local player, failure = self:_GetActivePlayer(source)
    if not player then
        return failure
    end
    return { success = true, groups = player:GetGroups() }
end

function GroupService:HasGroup(source, group)
    local player, resolved, failure = self:_GetMembershipPlayerAndGroup(source, group)
    if not player then
        return failure
    end
    return { success = true, hasGroup = player:GetGroupById(resolved.groupId) ~= nil }
end

function GroupService:HasGroupRank(source, group, minimumRank)
    local player, resolved, failure = self:_GetMembershipPlayerAndGroup(source, group)
    if not player then
        return failure
    end
    local validRank, normalizedRank, rankError = self:ValidateRank(minimumRank)
    if not validRank then
        return self:_Failure(rankError)
    end
    local membership = player:GetGroupById(resolved.groupId)
    return { success = true, hasGroupRank = membership ~= nil and membership.rank >= normalizedRank }
end

function GroupService:AddPlayerToGroup(source, group, rank, options)
    local player, resolved, failure = self:_GetMembershipPlayerAndGroup(source, group)
    if not player then
        return failure
    end
    local validRank, normalizedRank, rankError = self:ValidateRank(rank)
    if not validRank then
        return self:_Failure(rankError)
    end
    local characterId = player:GetCharacterId()

    local result = self:_WithGroupAndCharacterLock(resolved.groupId, characterId, options, function()
        local current, currentFailure = self:_EnsureCurrentPlayer(player, characterId)
        if not current then
            return currentFailure
        end
        local existing = Flux.GroupRepository:FindMembership(characterId, resolved.groupId)
        if not existing.success then
            return self:_Failure(Flux.CreateGroupError('DATABASE_FAILURE', 'Existing membership lookup failed.', existing.error))
        end
        if existing.data then
            return self:_Failure(Flux.CreateGroupError('ALREADY_MEMBER', 'Character is already a member of this group.'))
        end
        local added = Flux.GroupRepository:AddMembership(characterId, resolved.groupId, normalizedRank)
        if not added.success then
            return self:_Failure(Flux.CreateGroupError('DATABASE_FAILURE', 'Group membership could not be created.', added.error))
        end
        local reloaded = self:_ReloadPlayerGroupsUnlocked(player, characterId)
        if not reloaded.success then
            return reloaded
        end
        self.metrics.membershipsAdded = self.metrics.membershipsAdded + 1
        Flux.Logger:Info('Groups', ('Group membership added: %s | group: %s | rank: %s | source: %s'):format(characterId, resolved.groupId, normalizedRank, player:GetSource()))
        return { success = true, group = player:GetGroupById(resolved.groupId), groups = player:GetGroups() }
    end)
    if result.success and Flux.EventService and Flux.EventService.initialized then
        Flux.EventService:Emit(Flux.Events.GROUP_ADDED, {
            source = player:GetSource(), characterId = characterId, group = result.group
        })
    end
    return result
end

function GroupService:RemovePlayerFromGroup(source, group, options)
    local player, resolved, failure = self:_GetMembershipPlayerAndGroup(source, group)
    if not player then
        return failure
    end
    local characterId = player:GetCharacterId()

    local result = self:_WithGroupAndCharacterLock(resolved.groupId, characterId, options, function()
        local current, currentFailure = self:_EnsureCurrentPlayer(player, characterId)
        if not current then
            return currentFailure
        end
        local existing = Flux.GroupRepository:FindMembership(characterId, resolved.groupId)
        if not existing.success then
            return self:_Failure(Flux.CreateGroupError('DATABASE_FAILURE', 'Existing membership lookup failed.', existing.error))
        end
        if not existing.data then
            return self:_Failure(Flux.CreateGroupError('NOT_MEMBER', 'Character is not a member of this group.'))
        end
        local removed = Flux.GroupRepository:RemoveMembership(characterId, resolved.groupId)
        if not removed.success then
            return self:_Failure(Flux.CreateGroupError('DATABASE_FAILURE', 'Group membership could not be removed.', removed.error))
        end
        local reloaded = self:_ReloadPlayerGroupsUnlocked(player, characterId)
        if not reloaded.success then
            return reloaded
        end
        self.metrics.membershipsRemoved = self.metrics.membershipsRemoved + 1
        Flux.Logger:Info('Groups', ('Group membership removed: %s | group: %s | source: %s'):format(characterId, resolved.groupId, player:GetSource()))
        return { success = true, groups = player:GetGroups(), primaryGroup = player:GetGroup(), removedGroup = resolved }
    end)
    if result.success and Flux.EventService and Flux.EventService.initialized then
        Flux.EventService:Emit(Flux.Events.GROUP_REMOVED, {
            source = player:GetSource(), characterId = characterId,
            groupId = resolved.groupId, groupName = resolved.name, primaryGroup = result.primaryGroup
        })
    end
    return result
end

function GroupService:SetGroupRank(source, group, rank, options)
    local player, resolved, failure = self:_GetMembershipPlayerAndGroup(source, group)
    if not player then
        return failure
    end
    local validRank, normalizedRank, rankError = self:ValidateRank(rank)
    if not validRank then
        return self:_Failure(rankError)
    end
    local characterId = player:GetCharacterId()

    local result = self:_WithGroupAndCharacterLock(resolved.groupId, characterId, options, function()
        local current, currentFailure = self:_EnsureCurrentPlayer(player, characterId)
        if not current then
            return currentFailure
        end
        local existing = Flux.GroupRepository:FindMembership(characterId, resolved.groupId)
        if not existing.success then
            return self:_Failure(Flux.CreateGroupError('DATABASE_FAILURE', 'Existing membership lookup failed.', existing.error))
        end
        if not existing.data then
            return self:_Failure(Flux.CreateGroupError('NOT_MEMBER', 'Character is not a member of this group.'))
        end
        local oldRank = tonumber(existing.data.rank)
        local updated = Flux.GroupRepository:SetMembershipRank(characterId, resolved.groupId, normalizedRank)
        if not updated.success then
            return self:_Failure(Flux.CreateGroupError('DATABASE_FAILURE', 'Group membership rank could not be updated.', updated.error))
        end
        local reloaded = self:_ReloadPlayerGroupsUnlocked(player, characterId)
        if not reloaded.success then
            return reloaded
        end
        self.metrics.rankChanges = self.metrics.rankChanges + 1
        Flux.Logger:Info('Groups', ('Group rank set: %s | group: %s | rank: %s | source: %s'):format(characterId, resolved.groupId, normalizedRank, player:GetSource()))
        return { success = true, group = player:GetGroupById(resolved.groupId), groups = player:GetGroups(), oldRank = oldRank }
    end)
    if result.success and Flux.EventService and Flux.EventService.initialized then
        Flux.EventService:Emit(Flux.Events.GROUP_RANK_CHANGED, {
            source = player:GetSource(), characterId = characterId, group = result.group,
            oldRank = result.oldRank, newRank = normalizedRank
        })
    end
    return result
end

function GroupService:SetPrimaryGroup(source, group, options)
    local player, resolved, failure = self:_GetMembershipPlayerAndGroup(source, group)
    if not player then
        return failure
    end
    local characterId = player:GetCharacterId()

    local result = self:_WithGroupAndCharacterLock(resolved.groupId, characterId, options, function()
        local current, currentFailure = self:_EnsureCurrentPlayer(player, characterId)
        if not current then
            return currentFailure
        end
        local existing = Flux.GroupRepository:FindMembership(characterId, resolved.groupId)
        if not existing.success then
            return self:_Failure(Flux.CreateGroupError('DATABASE_FAILURE', 'Existing membership lookup failed.', existing.error))
        end
        if not existing.data then
            return self:_Failure(Flux.CreateGroupError('NOT_MEMBER', 'Character is not a member of this group.'))
        end
        local oldPrimary = player:GetGroup()
        local updated = Flux.GroupRepository:SetPrimaryMembership(characterId, resolved.groupId)
        if not updated.success then
            return self:_Failure(Flux.CreateGroupError('DATABASE_FAILURE', 'Primary group could not be updated.', updated.error))
        end
        local reloaded = self:_ReloadPlayerGroupsUnlocked(player, characterId)
        if not reloaded.success then
            return reloaded
        end
        self.metrics.primaryChanges = self.metrics.primaryChanges + 1
        Flux.Logger:Info('Groups', ('Primary group set: %s | group: %s | source: %s'):format(characterId, resolved.groupId, player:GetSource()))
        return { success = true, group = player:GetGroup(), groups = player:GetGroups(), oldPrimary = oldPrimary }
    end)
    if result.success and Flux.EventService and Flux.EventService.initialized then
        Flux.EventService:Emit(Flux.Events.GROUP_PRIMARY_CHANGED, {
            source = player:GetSource(), characterId = characterId,
            oldGroup = result.oldPrimary, newGroup = result.group
        })
    end
    return result
end

function GroupService:GetMetrics()
    return copyValue(self.metrics or {})
end

function GroupService:GetHealth()
    if self.initialized and Flux.Database and Flux.Database:IsReady() and Flux.GroupRepository then
        return { status = HealthStates.HEALTHY, message = 'Group service and repository initialized.' }
    end
    return { status = HealthStates.UNHEALTHY, message = 'Group service is unavailable.' }
end

function GroupService:Stop()
    self.characterLocks = {}
    self.groupLocks = {}
    self.nameLocks = {}
    self.initialized = false
end
