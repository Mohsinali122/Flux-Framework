Flux.PlayerService = Flux.PlayerService or {}

local PlayerService = Flux.PlayerService

if Flux.Logger and Flux.Logger.Debug then
    Flux.Logger:Debug('Player', 'Player service module loaded.')
end

local function normalizeSource(source)
    return tonumber(source)
end

local function describeError(error)
    if type(error) ~= 'table' then
        return tostring(error or 'Unknown error.')
    end

    local description = tostring(error.message or error)
    if type(error.details) == 'table' then
        description = ('%s | cause: %s | %s'):format(
            description,
            tostring(error.details.code or error.details.type or 'unknown'),
            tostring(error.details.message or error.details)
        )
    elseif error.details ~= nil then
        description = ('%s | cause: %s'):format(description, tostring(error.details))
    end
    return description
end

function PlayerService:Initialize()
    self.name = 'PlayerService'
    self.bySource = {}
    self.byCharacterId = {}
    self.bySessionId = {}
    self.creatingBySource = {}
    self.creatingByCharacterId = {}
    self.creatingBySessionId = {}
    self.metrics = {
        playersCreated = 0,
        playersDestroyed = 0,
        playersRehydrated = 0,
        failedOperations = 0
    }
    self.initialized = true
end

function PlayerService:_Failure(error)
    self.metrics.failedOperations = self.metrics.failedOperations + 1
    return { success = false, error = error }
end

function PlayerService:_RuntimeCreationFailure(step, context, error)
    error = type(error) == 'table' and error or Flux.CreatePlayerError('RUNTIME_CREATION_FAILED', tostring(error or 'Unknown runtime creation failure.'))
    Flux.Logger:Error('Player', ('Runtime creation failed at %s | source: %s | character: %s | code: %s | error: %s'):format(
        tostring(step),
        tostring(context and context.source or 'unknown'),
        tostring(context and context.character and context.character.characterId or 'unknown'),
        tostring(error.code or 'FLX-PLY-010'),
        describeError(error)
    ))
    return self:_Failure(error)
end

function PlayerService:_Map(player)
    self.bySource[player:GetSource()] = player
    self.byCharacterId[player:GetCharacterId()] = player
    self.bySessionId[player:GetSessionId()] = player
end

function PlayerService:_Unmap(player)
    if self.bySource[player:GetSource()] == player then
        self.bySource[player:GetSource()] = nil
    end
    if self.byCharacterId[player:GetCharacterId()] == player then
        self.byCharacterId[player:GetCharacterId()] = nil
    end
    if self.bySessionId[player:GetSessionId()] == player then
        self.bySessionId[player:GetSessionId()] = nil
    end
end

function PlayerService:EmitLoaded(player, reason)
    if not player or not player:IsActive() or not Flux.EventService or not Flux.EventService.initialized then
        return false
    end
    Flux.EventService:Emit(Flux.Events.PLAYER_LOADED, {
        source = player:GetSource(),
        accountId = player:GetAccountId(),
        sessionId = player:GetSessionId(),
        characterId = player:GetCharacterId(),
        player = player:ToSnapshot(),
        reason = reason or 'runtime_created'
    })
    return true
end

function PlayerService:_ReserveCreation(context)
    if self.creatingBySource[context.source]
        or self.creatingByCharacterId[context.character.characterId]
        or self.creatingBySessionId[context.session.sessionId] then
        return false
    end

    self.creatingBySource[context.source] = true
    self.creatingByCharacterId[context.character.characterId] = true
    self.creatingBySessionId[context.session.sessionId] = true
    return true
end

function PlayerService:_ReleaseCreation(context)
    self.creatingBySource[context.source] = nil
    self.creatingByCharacterId[context.character.characterId] = nil
    self.creatingBySessionId[context.session.sessionId] = nil
end

function PlayerService:_ContextStillCurrent(context)
    local account = Flux.AccountService and Flux.AccountService:GetBySource(context.source) or nil
    local session = Flux.SessionService and Flux.SessionService:GetBySource(context.source) or nil
    local character = Flux.CharacterService and Flux.CharacterService:GetSelectedBySource(context.source) or nil

    return account and session and character
        and account.accountId == context.account.accountId
        and session.active
        and session.sessionId == context.session.sessionId
        and session.accountId == context.account.accountId
        and character.characterId == context.character.characterId
        and character.accountId == context.account.accountId
        and character.sessionId == context.session.sessionId
end

function PlayerService:_GetContext(source)
    source = normalizeSource(source)
    if not source or source <= 0 then
        return nil, self:_Failure(Flux.CreatePlayerError('INVALID_SOURCE', 'Player source is invalid.'))
    end
    if not self.initialized then
        return nil, self:_Failure(Flux.CreatePlayerError('SERVICE_NOT_READY', 'Player service is not ready.'))
    end

    local account = Flux.AccountService and Flux.AccountService:GetBySource(source) or nil
    if not account then
        return nil, self:_Failure(Flux.CreatePlayerError('ACCOUNT_NOT_LOADED', 'A loaded account is required for a player runtime.'))
    end

    local session = Flux.SessionService and Flux.SessionService:GetBySource(source) or nil
    if not session or not session.active or session.accountId ~= account.accountId then
        return nil, self:_Failure(Flux.CreatePlayerError('SESSION_NOT_ACTIVE', 'An active matching session is required for a player runtime.'))
    end

    local character = Flux.CharacterService and Flux.CharacterService:GetSelectedBySource(source) or nil
    if not character or character.accountId ~= account.accountId or character.sessionId ~= session.sessionId then
        return nil, self:_Failure(Flux.CreatePlayerError('CHARACTER_NOT_SELECTED', 'A selected character is required for a player runtime.'))
    end

    return {
        source = source,
        account = account,
        session = session,
        character = character
    }
end

function PlayerService:CreateForSource(source, options)
    local context, failure = self:_GetContext(source)
    if not context then
        return self:_RuntimeCreationFailure('context_resolution', { source = normalizeSource(source) }, failure.error)
    end
    Flux.Logger:Debug('Player', ('Runtime creation started | source: %s | character: %s'):format(context.source, context.character.characterId))
    if self.bySource[context.source] then
        return self:_RuntimeCreationFailure('duplicate_source', context, Flux.CreatePlayerError('PLAYER_ALREADY_EXISTS', 'A player runtime already exists for this source.'))
    end
    if self.byCharacterId[context.character.characterId] then
        return self:_RuntimeCreationFailure('duplicate_character', context, Flux.CreatePlayerError('CHARACTER_ALREADY_BOUND', 'The selected character is already bound to a player runtime.'))
    end
    if self.bySessionId[context.session.sessionId] then
        return self:_RuntimeCreationFailure('duplicate_session', context, Flux.CreatePlayerError('SESSION_ALREADY_BOUND', 'The active session is already bound to a player runtime.'))
    end
    if not Flux.PlayerStateService or not Flux.PlayerStateService.initialized then
        return self:_RuntimeCreationFailure('player_state_service', context, Flux.CreatePlayerError('SERVICE_NOT_READY', 'Player state service is not ready.'))
    end
    if not Flux.MoneyService or not Flux.MoneyService.initialized then
        return self:_RuntimeCreationFailure('money_service', context, Flux.CreatePlayerError('SERVICE_NOT_READY', 'Money service is not ready.'))
    end
    if not Flux.JobService or not Flux.JobService.initialized then
        return self:_RuntimeCreationFailure('job_service', context, Flux.CreatePlayerError('SERVICE_NOT_READY', 'Job service is not ready.'))
    end
    if not Flux.PermissionService or not Flux.PermissionService.initialized then
        return self:_RuntimeCreationFailure('permission_service', context, Flux.CreatePlayerError('SERVICE_NOT_READY', 'Permission service is not ready.'))
    end
    if not Flux.GroupService or not Flux.GroupService.initialized then
        return self:_RuntimeCreationFailure('group_service', context, Flux.CreatePlayerError('SERVICE_NOT_READY', 'Group service is not ready.'))
    end
    if not Flux.InventoryService or not Flux.InventoryService.initialized then
        return self:_RuntimeCreationFailure('inventory_service', context, Flux.CreatePlayerError('SERVICE_NOT_READY', 'Inventory service is not ready.'))
    end
    if not Flux.UsableItemService or not Flux.UsableItemService.initialized then
        return self:_RuntimeCreationFailure('usable_item_service', context, Flux.CreatePlayerError('SERVICE_NOT_READY', 'Usable item service is not ready.'))
    end
    if not Flux.ContainerService or not Flux.ContainerService.initialized then
        return self:_RuntimeCreationFailure('container_service', context, Flux.CreatePlayerError('SERVICE_NOT_READY', 'Container service is not ready.'))
    end
    if not self:_ReserveCreation(context) then
        return self:_RuntimeCreationFailure('creation_lock', context, Flux.CreatePlayerStateError('CONCURRENT_OPERATION', 'Player runtime creation is already in progress for this character.'))
    end

    -- Runtime permissions never survive a destroyed runtime, a reconnect, or
    -- a resource restart. Clear any defensive stale entry before loading the
    -- newly selected character's effective permissions.
    Flux.PermissionService:ClearRuntimeForSource(context.source, 'player_runtime_create')

    local loaded, stateResult = pcall(Flux.PlayerStateService.LoadForCharacter, Flux.PlayerStateService, context.character.characterId, context.source, options)
    if not loaded or type(stateResult) ~= 'table' or not stateResult.success then
        self:_ReleaseCreation(context)
        local stateError = loaded and stateResult and stateResult.error or nil
        return self:_RuntimeCreationFailure('initial_state_load', context, stateError or Flux.CreatePlayerStateError('LOAD_FAILED', 'Player state load failed during runtime creation.', tostring(stateResult)))
    end

    local moneyLoaded, moneyResult = pcall(Flux.MoneyService.LoadForCharacter, Flux.MoneyService, context.character.characterId, context.source, options)
    if not moneyLoaded or type(moneyResult) ~= 'table' or not moneyResult.success then
        self:_ReleaseCreation(context)
        local moneyError = moneyLoaded and moneyResult and moneyResult.error or nil
        return self:_RuntimeCreationFailure('initial_money_load', context, moneyError or Flux.CreateMoneyError('PERSISTENCE_FAILED', 'Money load failed during runtime creation.', tostring(moneyResult)))
    end

    local jobsLoaded, jobsResult = pcall(Flux.JobService.LoadForCharacter, Flux.JobService, context.character.characterId, context.source, options)
    if not jobsLoaded or type(jobsResult) ~= 'table' or not jobsResult.success then
        self:_ReleaseCreation(context)
        local jobError = jobsLoaded and jobsResult and jobsResult.error or nil
        return self:_RuntimeCreationFailure('initial_jobs_load', context, jobError or Flux.CreateJobError('DATABASE_FAILURE', 'Jobs load failed during runtime creation.', tostring(jobsResult)))
    end

    local permissionsLoaded, permissionsResult = pcall(Flux.PermissionService.LoadForCharacter, Flux.PermissionService, context.character.characterId, context.source, jobsResult.jobs, options)
    if not permissionsLoaded or type(permissionsResult) ~= 'table' or not permissionsResult.success then
        self:_ReleaseCreation(context)
        local permissionError = permissionsLoaded and permissionsResult and permissionsResult.error or nil
        return self:_RuntimeCreationFailure('initial_permissions_load', context, permissionError or Flux.CreatePermissionError('DATABASE_FAILURE', 'Permissions load failed during runtime creation.', tostring(permissionsResult)))
    end

    local groupsLoaded, groupsResult = pcall(Flux.GroupService.LoadForCharacter, Flux.GroupService, context.character.characterId, context.source, options)
    if not groupsLoaded or type(groupsResult) ~= 'table' or not groupsResult.success then
        self:_ReleaseCreation(context)
        local groupError = groupsLoaded and groupsResult and groupsResult.error or nil
        return self:_RuntimeCreationFailure('initial_groups_load', context, groupError or Flux.CreateGroupError('DATABASE_FAILURE', 'Groups load failed during runtime creation.', tostring(groupsResult)))
    end

    local inventoryLoaded, inventoryResult = pcall(Flux.InventoryService.LoadForCharacter, Flux.InventoryService, context.character.characterId, context.source, options)
    if not inventoryLoaded or type(inventoryResult) ~= 'table' or not inventoryResult.success then
        self:_ReleaseCreation(context)
        local inventoryError = inventoryLoaded and inventoryResult and inventoryResult.error or nil
        return self:_RuntimeCreationFailure('initial_inventory_load', context, inventoryError or Flux.CreateInventoryError('PERSISTENCE_FAILED', 'Inventory load failed during runtime creation.', tostring(inventoryResult)))
    end

    local ok, player = pcall(Flux.PlayerObject.Create, Flux.PlayerObject, {
        source = context.source,
        accountId = context.account.accountId,
        sessionId = context.session.sessionId,
        characterId = context.character.characterId,
        identity = {
            firstName = context.character.firstName,
            lastName = context.character.lastName,
            dateOfBirth = context.character.dateOfBirth,
            gender = context.character.gender
        },
        persistentState = stateResult.state,
        money = moneyResult.money,
        jobs = jobsResult.jobs,
        permissions = permissionsResult.permissions,
        groups = groupsResult.groups,
        inventory = {
            items = inventoryResult.inventory,
            inventoryWeight = inventoryResult.inventoryWeight,
            inventorySlotsUsed = inventoryResult.inventorySlotsUsed
        }
    })
    if not ok or not player then
        self:_ReleaseCreation(context)
        return self:_RuntimeCreationFailure('player_object', context, Flux.CreatePlayerError('RUNTIME_CREATION_FAILED', 'FluxPlayer object could not be created.', ok and nil or tostring(player)))
    end
    Flux.Logger:Debug('Player', ('FluxPlayer object created | character: %s'):format(context.character.characterId))

    if not self:_ContextStillCurrent(context) then
        self:_ReleaseCreation(context)
        player:_SetState(Flux.Constants.PlayerStates.DESTROYED)
        return self:_RuntimeCreationFailure('context_revalidation', context, Flux.CreatePlayerStateError('CONCURRENT_OPERATION', 'Initial state load completed after its character context changed.'))
    end

    self:_Map(player)
    Flux.Logger:Debug('Player', ('Runtime mappings registered | source: %s'):format(context.source))
    player:_SetState(Flux.Constants.PlayerStates.ACTIVE)
    self:_ReleaseCreation(context)
    self.metrics.playersCreated = self.metrics.playersCreated + 1
    if not (options and options.rehydrating) then
        Flux.Logger:Info('Player', ('Player runtime created: %s | session: %s | source: %s'):format(player:GetCharacterId(), player:GetSessionId(), player:GetSource()))
    end
    return { success = true, player = player }
end

function PlayerService:DestroyForSource(source, reason, options)
    source = normalizeSource(source)
    if not source or source <= 0 then
        return self:_Failure(Flux.CreatePlayerError('INVALID_SOURCE', 'Player source is invalid.'))
    end

    local player = self.bySource[source]
    if not player then
        if options and options.ignoreMissing then
            return { success = true, alreadyDestroyed = true }
        end
        return self:_Failure(Flux.CreatePlayerError('PLAYER_NOT_FOUND', 'Player runtime was not found.'))
    end

    local characterId = player:GetCharacterId()
    player:_SetState(Flux.Constants.PlayerStates.DESTROYING)
    local stateSave = self:SavePlayer(source, {
        reason = reason or 'player_runtime_destroy',
        lockTimeout = options and options.lockTimeout
    })
    if not stateSave.success then
        local error = stateSave.error or {}
        Flux.Logger:Error('PlayerState', ('Player state save failed before runtime destroy: %s | %s | character: %s | source: %s'):format(error.code or 'FLX-PST-005', error.message or 'Unknown error.', characterId, source))
    end
    if Flux.PermissionService and Flux.PermissionService.ClearRuntimeForSource then
        Flux.PermissionService:ClearRuntimeForSource(source, reason or 'player_runtime_destroy')
    end
    -- Viewer state is not persisted; close it before this runtime leaves the
    -- source mapping so ContainerService can safely clear its player snapshot.
    if Flux.ContainerService and Flux.ContainerService.ClearSource then
        local closed = Flux.ContainerService:ClearSource(source, reason or 'player_runtime_destroy')
        if not closed.success then
            local error = closed.error or {}
            Flux.Logger:Error('Containers', ('Container viewer cleanup failed | source: %s | code: %s | error: %s'):format(source, tostring(error.code), tostring(error.message)))
        end
    end
    self:_Unmap(player)
    player:_SetState(Flux.Constants.PlayerStates.DESTROYED)
    self.metrics.playersDestroyed = self.metrics.playersDestroyed + 1
    Flux.Logger:Info('Player', ('Player runtime destroyed: %s | source: %s | reason: %s'):format(characterId, source, tostring(reason or 'unknown')))
    if Flux.EventService and Flux.EventService.initialized then
        Flux.EventService:Emit(Flux.Events.PLAYER_UNLOADED, {
            source = source,
            accountId = player:GetAccountId(),
            sessionId = player:GetSessionId(),
            characterId = characterId,
            reason = tostring(reason or 'unknown'),
            stateSaved = stateSave.success and not stateSave.skipped
        })
    end
    return { success = true, player = player, stateSaved = stateSave.success and not stateSave.skipped }
end

function PlayerService:SavePlayer(source, options)
    local player = self:GetBySource(source)
    if not player then
        return self:_Failure(Flux.CreatePlayerError('PLAYER_NOT_FOUND', 'Player runtime was not found.'))
    end
    if not Flux.PlayerStateService or not Flux.PlayerStateService.initialized then
        return self:_Failure(Flux.CreatePlayerStateError('SERVICE_NOT_READY', 'Player state service is not ready.'))
    end
    return Flux.PlayerStateService:SavePlayer(player, options)
end

function PlayerService:SavePlayerByCharacterId(characterId, options)
    local player = self:GetByCharacterId(characterId)
    if not player then
        return self:_Failure(Flux.CreatePlayerError('PLAYER_NOT_FOUND', 'Player runtime was not found.'))
    end
    return self:SavePlayer(player:GetSource(), options)
end

function PlayerService:GetBySource(source)
    source = normalizeSource(source)
    return source and self.bySource[source] or nil
end

function PlayerService:GetByCharacterId(characterId)
    return type(characterId) == 'string' and self.byCharacterId[characterId] or nil
end

function PlayerService:GetBySessionId(sessionId)
    return type(sessionId) == 'string' and self.bySessionId[sessionId] or nil
end

function PlayerService:GetPublicBySource(source)
    local player = self:GetBySource(source)
    return player and player:ToSnapshot() or nil
end

function PlayerService:GetPublicByCharacterId(characterId)
    local player = self:GetByCharacterId(characterId)
    return player and player:ToSnapshot() or nil
end

function PlayerService:GetMetadataBySource(source, key)
    local player = self:GetBySource(source)
    if not player or not player:IsActive() then
        return nil
    end
    return player:GetMetadata(key)
end

function PlayerService:Exists(source)
    local player = self:GetBySource(source)
    return player ~= nil and player:IsActive()
end

function PlayerService:GetActivePlayers()
    local players = {}
    for _, player in pairs(self.bySource or {}) do
        if player:IsActive() then
            players[#players + 1] = player
        end
    end
    return players
end

function PlayerService:Rehydrate()
    if not self.initialized or not Flux.CharacterService or not Flux.SessionService then
        return self:_Failure(Flux.CreatePlayerError('SERVICE_NOT_READY', 'Player rehydration requires initialized character and session services.'))
    end

    local count = 0
    for source, session in pairs(Flux.SessionService:GetLoadedSessions()) do
        if session.active and Flux.CharacterService:GetSelectedBySource(source) then
            local created = self:CreateForSource(source, { rehydrating = true })
            if not created.success then
                return created
            end
            count = count + 1
            self.metrics.playersRehydrated = self.metrics.playersRehydrated + 1
            Flux.Logger:Info('Player', ('Rehydrated player %s | session: %s | source: %s'):format(created.player:GetCharacterId(), session.sessionId, source))
            self:EmitLoaded(created.player, 'resource_rehydrate')
        end
    end
    if count > 0 then
        Flux.Logger:Info('Player', ('Rehydrated %d player runtime(s).'):format(count))
    end
    return { success = true, count = count }
end

function PlayerService:GetMetrics()
    return Flux.Functions.CopyTable(self.metrics or {})
end

function PlayerService:Stop()
    if Flux.PlayerStateService and Flux.PlayerStateService.initialized then
        local timeout = Flux.Config.Players and Flux.Config.Players.ShutdownSaveTimeout or 5000
        local saved = Flux.PlayerStateService:SaveDirtyPlayers({
            reason = 'resource_stop',
            lockTimeout = timeout
        })
        if not saved.success then
            Flux.Logger:Error('PlayerState', ('Resource-stop dirty state save completed with %s failure(s).'):format(saved.failed or 'unknown'))
        end
    end
    for source, player in pairs(self.bySource or {}) do
        player:_SetState(Flux.Constants.PlayerStates.DESTROYED)
        if Flux.ContainerService and Flux.ContainerService.ClearSource then
            Flux.ContainerService:ClearSource(source, 'player_service_stop')
        end
        if Flux.PermissionService and Flux.PermissionService.ClearRuntimeForSource then
            Flux.PermissionService:ClearRuntimeForSource(source, 'player_service_stop')
        end
    end
    self.bySource = {}
    self.byCharacterId = {}
    self.bySessionId = {}
    self.creatingBySource = {}
    self.creatingByCharacterId = {}
    self.creatingBySessionId = {}
end
