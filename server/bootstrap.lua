Flux.Bootstrap = Flux.Bootstrap or {}

local Bootstrap = Flux.Bootstrap
local States = Flux.Constants.CoreStates
local HealthStates = Flux.Constants.HealthStates

local function registerEventService()
    if not Flux.EventService then
        return false, 'Event service is unavailable.'
    end
    Flux.EventService:Initialize()
    return Flux.Services:Register('events', Flux.EventService)
end

local function registerCallbackService()
    if not Flux.CallbackService then
        return false, 'Callback service is unavailable.'
    end
    Flux.CallbackService:Initialize()
    return Flux.Services:Register('callbacks', Flux.CallbackService)
end

local function registerIdentityServices()
    if not Flux.AccountRepository then
        return false, 'Account repository is unavailable.'
    end

    Flux.IdentifierService:Initialize()
    Flux.AccountService:Initialize()

    local identifiersRegistered, identifiersReason = Flux.Services:Register('identifiers', Flux.IdentifierService)
    if not identifiersRegistered then
        return false, identifiersReason
    end

    local accountsRegistered, accountsReason = Flux.Services:Register('accounts', Flux.AccountService)
    if not accountsRegistered then
        return false, accountsReason
    end

    return true
end

local function registerSessionService()
    if not Flux.SessionRepository then
        return false, 'Session repository is unavailable.'
    end

    Flux.SessionService:Initialize()
    local registered, reason = Flux.Services:Register('sessions', Flux.SessionService)
    if not registered then
        return false, reason
    end

    return true
end

local function registerCharacterService()
    if not Flux.Database:IsReady() then
        return false, 'Character service requires a ready database.'
    end
    if not Flux.Migrations or Flux.Migrations:GetLatestVersion() < 5 then
        return false, 'Character migration 005 is not registered.'
    end
    if Flux.Migrations:GetCurrentSchemaVersion() < 5 then
        return false, 'Character schema version 5 has not been applied.'
    end
    if not Flux.CharacterRepository then
        return false, 'Character repository is unavailable.'
    end

    Flux.CharacterService:Initialize()
    local registered, reason = Flux.Services:Register('characters', Flux.CharacterService)
    if not registered then
        return false, reason
    end

    return true
end

local function registerPlayerService()
    local missingComponents = {}

    if type(Flux.PlayerErrors) ~= 'table' then
        missingComponents[#missingComponents + 1] = 'PlayerErrors'
    end

    if type(Flux.PlayerObject) ~= 'table' then
        missingComponents[#missingComponents + 1] = 'PlayerObject'
    end

    if type(Flux.PlayerRepository) ~= 'table' then
        missingComponents[#missingComponents + 1] = 'PlayerRepository'
    end

    if type(Flux.PlayerService) ~= 'table' then
        missingComponents[#missingComponents + 1] = 'PlayerService'
    end

    if #missingComponents > 0 then
        return false, ('Player runtime components are unavailable: %s.'):format(table.concat(missingComponents, ', '))
    end

    Flux.PlayerService:Initialize()
    local registered, reason = Flux.Services:Register('players', Flux.PlayerService)
    if not registered then
        return false, reason
    end

    return true
end

local function registerPlayerStateService()
    if not Flux.Database:IsReady() then
        return false, 'Player state service requires a ready database.'
    end
    if not Flux.Migrations or Flux.Migrations:GetLatestVersion() < 6 then
        return false, 'Player state migration 006 is not registered.'
    end
    if Flux.Migrations:GetCurrentSchemaVersion() < 6 then
        return false, 'Player state schema version 6 has not been applied.'
    end
    if type(Flux.PlayerStateErrors) ~= 'table' or not Flux.PlayerStateRepository or not Flux.PlayerStateService then
        return false, 'Player state components are unavailable.'
    end

    Flux.PlayerStateService:Initialize()
    local registered, reason = Flux.Services:Register('playerstate', Flux.PlayerStateService)
    if not registered then
        return false, reason
    end

    return true
end

local function registerMoneyService()
    if not Flux.Database:IsReady() then
        return false, 'Money service requires a ready database.'
    end
    if not Flux.Migrations or Flux.Migrations:GetLatestVersion() < 7 then
        return false, 'Money migration 007 is not registered.'
    end
    if Flux.Migrations:GetCurrentSchemaVersion() < 7 then
        return false, 'Money schema version 7 has not been applied.'
    end
    if type(Flux.MoneyErrors) ~= 'table' or not Flux.MoneyRepository or not Flux.MoneyService then
        return false, 'Money components are unavailable.'
    end

    local initialized, initializationError = Flux.MoneyService:Initialize()
    if not initialized then
        return false, initializationError and initializationError.message or 'Money service initialization failed.'
    end

    local registered, reason = Flux.Services:Register('money', Flux.MoneyService)
    if not registered then
        return false, reason
    end

    return true
end

local function registerJobService()
    if not Flux.Database:IsReady() then
        return false, 'Job service requires a ready database.'
    end
    if not Flux.Migrations or Flux.Migrations:GetLatestVersion() < 8 then
        return false, 'Job migration 008 is not registered.'
    end
    if Flux.Migrations:GetCurrentSchemaVersion() < 8 then
        return false, 'Job schema version 8 has not been applied.'
    end
    if type(Flux.JobErrors) ~= 'table' or not Flux.JobRepository or not Flux.JobService then
        return false, 'Job components are unavailable.'
    end

    local initialized, initializationError = Flux.JobService:Initialize()
    if not initialized then
        return false, initializationError and initializationError.message or 'Job service initialization failed.'
    end

    local registered, reason = Flux.Services:Register('jobs', Flux.JobService)
    if not registered then
        return false, reason
    end

    return true
end

local function registerPermissionService()
    if not Flux.Database:IsReady() then
        return false, 'Permission service requires a ready database.'
    end
    if not Flux.Migrations or Flux.Migrations:GetLatestVersion() < 9 then
        return false, 'Permission migration 009 is not registered.'
    end
    if Flux.Migrations:GetCurrentSchemaVersion() < 9 then
        return false, 'Permission schema version 9 has not been applied.'
    end
    if type(Flux.PermissionErrors) ~= 'table' or not Flux.PermissionRepository or not Flux.PermissionService then
        return false, 'Permission components are unavailable.'
    end

    local initialized, initializationError = Flux.PermissionService:Initialize()
    if not initialized then
        return false, initializationError and initializationError.message or 'Permission service initialization failed.'
    end

    local registered, reason = Flux.Services:Register('permissions', Flux.PermissionService)
    if not registered then
        return false, reason
    end

    return true
end

local function registerGroupService()
    if not Flux.Database:IsReady() then
        return false, 'Group service requires a ready database.'
    end
    if not Flux.Migrations or Flux.Migrations:GetLatestVersion() < 10 then
        return false, 'Group migration 010 is not registered.'
    end
    if Flux.Migrations:GetCurrentSchemaVersion() < 10 then
        return false, 'Group schema version 10 has not been applied.'
    end
    if type(Flux.GroupErrors) ~= 'table' or not Flux.GroupRepository or not Flux.GroupService then
        return false, 'Group components are unavailable.'
    end

    local initialized, initializationError = Flux.GroupService:Initialize()
    if not initialized then
        return false, initializationError and initializationError.message or 'Group service initialization failed.'
    end

    local registered, reason = Flux.Services:Register('groups', Flux.GroupService)
    if not registered then
        return false, reason
    end

    return true
end

local function registerItemService()
    if type(Flux.ItemErrors) ~= 'table' or type(Flux.ItemService) ~= 'table' then
        return false, 'Item components are unavailable.'
    end

    local initialized, initializationError = Flux.ItemService:Initialize()
    if not initialized then
        return false, initializationError and initializationError.message or 'Item registry initialization failed.'
    end

    local registered, reason = Flux.Services:Register('items', Flux.ItemService)
    if not registered then
        return false, reason
    end
    return true
end

local function registerInventoryService()
    if not Flux.Database:IsReady() then
        return false, 'Inventory service requires a ready database.'
    end
    if not Flux.Migrations or Flux.Migrations:GetLatestVersion() < 11 then
        return false, 'Inventory migration 011 is not registered.'
    end
    if Flux.Migrations:GetCurrentSchemaVersion() < 11 then
        return false, 'Inventory schema version 11 has not been applied.'
    end
    if type(Flux.InventoryErrors) ~= 'table' or not Flux.InventoryRepository or not Flux.InventoryService then
        return false, 'Inventory components are unavailable.'
    end

    local initialized, initializationError = Flux.InventoryService:Initialize()
    if not initialized then
        return false, initializationError and initializationError.message or 'Inventory service initialization failed.'
    end

    local registered, reason = Flux.Services:Register('inventory', Flux.InventoryService)
    if not registered then
        return false, reason
    end
    return true
end

local function registerDebugUsableItemHandlers()
    if not (Flux.Config.General and Flux.Config.General.Debug == true) then
        return true
    end

    for _, itemName in ipairs({ 'water', 'sandwich', 'bandage' }) do
        local registeredItemName = itemName
        local registered = Flux.UsableItemService:Register(registeredItemName, function(context)
            Flux.Logger:Info('UsableItems', ('[TEST] %s handler executed | source: %s | character: %s'):format(
                registeredItemName,
                context.source,
                context.characterId
            ))
            return true
        end)
        if not registered.success then
            return false, registered.error and registered.error.message or ('Could not register debug handler for %s.'):format(itemName)
        end
    end
    return true
end

local function registerUsableItemService()
    if type(Flux.UsableItemErrors) ~= 'table' or not Flux.UsableItemService then
        return false, 'Usable item components are unavailable.'
    end
    local initialized, initializationError = Flux.UsableItemService:Initialize()
    if not initialized then
        return false, initializationError and initializationError.message or 'Usable item service initialization failed.'
    end

    local debugHandlersReady, debugHandlersError = registerDebugUsableItemHandlers()
    if not debugHandlersReady then
        Flux.UsableItemService:Stop()
        return false, debugHandlersError
    end

    local registered, reason = Flux.Services:Register('usableitems', Flux.UsableItemService)
    if not registered then
        return false, reason
    end
    return true
end

local function registerContainerService()
    if not Flux.Database:IsReady() then
        return false, 'Container service requires a ready database.'
    end
    if not Flux.Migrations or Flux.Migrations:GetLatestVersion() < 12 then
        return false, 'Container migration 012 is not registered.'
    end
    if Flux.Migrations:GetCurrentSchemaVersion() < 12 then
        return false, 'Container schema version 12 has not been applied.'
    end
    if type(Flux.ContainerErrors) ~= 'table' or not Flux.ContainerRepository or not Flux.ContainerService then
        return false, 'Container components are unavailable.'
    end
    local initialized, initializationError = Flux.ContainerService:Initialize()
    if not initialized then
        return false, initializationError and initializationError.message or 'Container service initialization failed.'
    end
    local registered, reason = Flux.Services:Register('containers', Flux.ContainerService)
    if not registered then
        return false, reason
    end
    return true
end

local function registerConfiguredDependencies()
    for _, name in ipairs(Flux.Config.Dependencies.Required) do
        Flux.Dependencies:Register(name, { required = true })
    end

    for _, name in ipairs(Flux.Config.Dependencies.Optional) do
        Flux.Dependencies:Register(name, { required = false })
    end

    if Flux.Config.Database.enabled then
        Flux.Dependencies:Register(Flux.Config.Database.driver, { required = Flux.Config.Database.required })
    end
end

function Bootstrap:Start()
    if self.started then
        return false, 'Flux Core bootstrap has already run.'
    end

    self.started = true
    Flux.Functions.SetState(States.INITIALIZING)

    Flux.Logger:Initialize()
    if Flux.Config.Development.ShowStartupInformation then
        Flux.Logger:Info('Core', ('%s starting...'):format(Flux.Version.name))
        Flux.Logger:Info('Core', ('Version: %s | Build: %s'):format(Flux.Version.version, Flux.Version.build))
        Flux.Logger:Info('Core', ('API Version: %s | Stage: %s'):format(Flux.Version.apiVersion, Flux.Version.stage))
        Flux.Logger:Info('Core', ('Locale: %s | Debug: %s'):format(Flux.Config.General.Locale, Flux.Config.General.Debug and 'Enabled' or 'Disabled'))
    end

    Flux.Modules:Initialize()
    Flux.Services:Initialize()
    Flux.Dependencies:Initialize()
    Flux.Health:Initialize()
    Flux.Logger:Debug('Bootstrap', 'Core registries initialized.')

    local registered, moduleOrReason = Flux.Modules:Register({
        name = 'core',
        version = Flux.Version.version
    })

    if not registered then
        Flux.Logger:Critical('Bootstrap', moduleOrReason)
        Flux.Functions.SetState(States.ERROR)
        return false, moduleOrReason
    end

    registerConfiguredDependencies()
    local dependenciesReady = Flux.Dependencies:CheckAll()

    local databaseRegistered, databaseReason = Flux.Services:Register('database', Flux.Database)
    if not databaseRegistered then
        Flux.Logger:Critical('Bootstrap', databaseReason)
        Flux.Functions.SetState(States.ERROR)
        return false, databaseReason
    end

    local databaseStarted, databaseError = Flux.Database:Initialize()
    if databaseStarted and Flux.Config.Database.enabled and Flux.Config.Database.migrationsEnabled then
        Flux.Migrations:Initialize()
        if not Flux.Migrations:HasDefinition(12) then
            databaseStarted = false
            databaseError = Flux.CreateDatabaseError('MIGRATION_FAILED', 'Required container migration 012 is not registered. Verify fxmanifest.lua migration load order.')
            Flux.Logger:Error('Migration', databaseError.message)
            Flux.Database:SetFailure(Flux.Constants.DatabaseStates.DEGRADED, databaseError)
        else
            local migrationsStarted, migrationError = Flux.Migrations:RunPending()
            if not migrationsStarted then
                databaseStarted = false
                databaseError = migrationError
                Flux.Database:SetFailure(Flux.Constants.DatabaseStates.DEGRADED, migrationError)
            end
        end
    elseif Flux.Config.Database.enabled then
        Flux.Migrations:Initialize()
    end

    if databaseStarted and Flux.Config.Database.enabled and Flux.Database:IsReady() then
        Flux.Logger:Info('Database', 'Database Ready.')
    end

    -- Events must exist before lifecycle services begin binding accounts and
    -- sessions. Callbacks are initialized here and receive built-ins only
    -- after the player-facing services are available below.
    local eventsReady, eventsError = registerEventService()
    if eventsReady then
        Flux.Logger:Info('Events', 'Event service ready.')
    else
        Flux.Logger:Error('Bootstrap', eventsError)
    end
    local callbacksReady, callbacksError = registerCallbackService()
    if callbacksReady then
        Flux.Logger:Info('Callbacks', 'Callback service ready.')
    else
        Flux.Logger:Error('Bootstrap', callbacksError)
    end

    local identityReady, identityError = false, nil
    if Flux.Database:IsReady() then
        identityReady, identityError = registerIdentityServices()
        if not identityReady then
            Flux.Logger:Error('Bootstrap', identityError)
        else
            Flux.Logger:Info('Account', 'IdentifierService and AccountService ready.')
        end
    else
        identityError = 'Account authentication requires a ready database.'
    end

    local sessionReady, sessionError = false, nil
    if identityReady then
        sessionReady, sessionError = registerSessionService()
        if not sessionReady then
            Flux.Logger:Error('Bootstrap', sessionError)
        else
            Flux.Logger:Info('Session', 'Session service ready.')
        end
    else
        sessionError = 'Session service requires initialized account services.'
    end

    local characterReady, characterError = false, nil
    if sessionReady then
        characterReady, characterError = registerCharacterService()
        if not characterReady then
            Flux.Logger:Error('Bootstrap', characterError)
        else
            Flux.Logger:Info('Character', 'Character service ready.')
        end
    else
        characterError = 'Character service requires initialized session services.'
    end

    local playerStateReady, playerStateError = false, nil
    if characterReady then
        playerStateReady, playerStateError = registerPlayerStateService()
        if not playerStateReady then
            Flux.Logger:Error('Bootstrap', playerStateError)
        else
            Flux.Logger:Info('PlayerState', 'Player state service ready.')
        end
    else
        playerStateError = 'Player state service requires initialized character services.'
    end

    local moneyReady, moneyError = false, nil
    if playerStateReady then
        moneyReady, moneyError = registerMoneyService()
        if not moneyReady then
            Flux.Logger:Error('Bootstrap', moneyError)
        else
            Flux.Logger:Info('Money', 'Money service ready.')
        end
    else
        moneyError = 'Money service requires initialized player state services.'
    end

    local jobsReady, jobsError = false, nil
    if moneyReady then
        jobsReady, jobsError = registerJobService()
        if not jobsReady then
            Flux.Logger:Error('Bootstrap', jobsError)
        else
            Flux.Logger:Info('Jobs', 'Job service ready.')
        end
    else
        jobsError = 'Job service requires initialized money services.'
    end

    local permissionsReady, permissionsError = false, nil
    if jobsReady then
        permissionsReady, permissionsError = registerPermissionService()
        if not permissionsReady then
            Flux.Logger:Error('Bootstrap', permissionsError)
        else
            Flux.Logger:Info('Permissions', 'Permission service ready.')
        end
    else
        permissionsError = 'Permission service requires initialized job services.'
    end

    local groupsReady, groupsError = false, nil
    if permissionsReady then
        groupsReady, groupsError = registerGroupService()
        if not groupsReady then
            Flux.Logger:Error('Bootstrap', groupsError)
        else
            Flux.Logger:Info('Groups', 'Group service ready.')
        end
    else
        groupsError = 'Group service requires initialized permission services.'
    end

    local itemsReady, itemsError = false, nil
    if groupsReady then
        itemsReady, itemsError = registerItemService()
        if not itemsReady then
            Flux.Logger:Error('Bootstrap', itemsError)
        else
            local itemCount = Flux.ItemService:GetCount()
            Flux.Logger:Info('Items', ('Item service ready. | items: %s'):format(itemCount.count))
        end
    else
        itemsError = 'Item service requires initialized group services.'
    end

    local inventoryReady, inventoryError = false, nil
    if itemsReady then
        inventoryReady, inventoryError = registerInventoryService()
        if not inventoryReady then
            Flux.Logger:Error('Bootstrap', inventoryError)
        else
            Flux.Logger:Info('Inventory', 'Inventory service ready.')
        end
    else
        inventoryError = 'Inventory service requires initialized item services.'
    end

    local usableItemsReady, usableItemsError = false, nil
    if inventoryReady then
        usableItemsReady, usableItemsError = registerUsableItemService()
        if not usableItemsReady then
            Flux.Logger:Error('Bootstrap', usableItemsError)
        else
            local handlers = Flux.UsableItemService:GetRegisteredItems()
            Flux.Logger:Info('UsableItems', ('Usable item service ready. | handlers: %s'):format(#(handlers.items or {})))
        end
    else
        usableItemsError = 'Usable item service requires initialized inventory services.'
    end

    local containersReady, containersError = false, nil
    if usableItemsReady then
        containersReady, containersError = registerContainerService()
        if not containersReady then
            Flux.Logger:Error('Bootstrap', containersError)
        else
            Flux.Logger:Info('Containers', 'Container service ready.')
        end
    else
        containersError = 'Container service requires initialized usable item services.'
    end

    local playerReady, playerError = false, nil
    if groupsReady and itemsReady and inventoryReady and usableItemsReady and containersReady then
        playerReady, playerError = registerPlayerService()
        if not playerReady then
            Flux.Logger:Error('Bootstrap', playerError)
        else
            Flux.Logger:Info('Player', 'Player service ready.')
        end
    else
        playerError = 'Player service requires initialized group, item, inventory, usable item, and container services.'
    end

    if callbacksReady and playerReady and itemsReady and inventoryReady and usableItemsReady and containersReady then
        local builtins = Flux.CallbackService:RegisterBuiltins()
        if not builtins.success then
            callbacksReady = false
            callbacksError = builtins.error and builtins.error.message or 'Built-in callback registration failed.'
            Flux.Logger:Error('Bootstrap', callbacksError)
        end
    elseif callbacksReady then
        callbacksReady = false
        callbacksError = 'Callbacks require the initialized player-facing services.'
    end

    local databaseHealth = Flux.Database:GetHealth()
    local identityStatus = identityReady and HealthStates.HEALTHY or (databaseHealth.status == HealthStates.UNHEALTHY and HealthStates.UNHEALTHY or HealthStates.DEGRADED)
    local sessionStatus = sessionReady and HealthStates.HEALTHY or HealthStates.UNHEALTHY
    local characterStatus = characterReady and HealthStates.HEALTHY or HealthStates.UNHEALTHY
    local playerStatus = playerReady and HealthStates.HEALTHY or HealthStates.UNHEALTHY
    local playerStateStatus = playerStateReady and HealthStates.HEALTHY or HealthStates.UNHEALTHY
    local moneyStatus = moneyReady and HealthStates.HEALTHY or HealthStates.UNHEALTHY
    local jobsStatus = jobsReady and HealthStates.HEALTHY or HealthStates.UNHEALTHY
    local permissionsStatus = permissionsReady and HealthStates.HEALTHY or HealthStates.UNHEALTHY
    local groupsStatus = groupsReady and HealthStates.HEALTHY or HealthStates.UNHEALTHY
    local itemsStatus = itemsReady and HealthStates.HEALTHY or HealthStates.UNHEALTHY
    local inventoryStatus = inventoryReady and HealthStates.HEALTHY or HealthStates.UNHEALTHY
    local usableItemsStatus = usableItemsReady and HealthStates.HEALTHY or HealthStates.UNHEALTHY
    local containersStatus = containersReady and HealthStates.HEALTHY or HealthStates.UNHEALTHY
    local eventsStatus = eventsReady and HealthStates.HEALTHY or HealthStates.UNHEALTHY
    local callbacksStatus = callbacksReady and HealthStates.HEALTHY or HealthStates.UNHEALTHY
    local sessionHealthMessage = sessionReady and 'Session service and repository initialized.' or sessionError
    local characterHealthMessage = characterReady and 'Character service and repository initialized.' or characterError
    local playerHealthMessage = playerReady and 'Player runtime service initialized.' or playerError
    local playerStateHealthMessage = playerStateReady and 'Player state service initialized.' or playerStateError
    local moneyHealthMessage = moneyReady and 'Money service and repository initialized.' or moneyError
    local jobsHealthMessage = jobsReady and 'Job service and repository initialized.' or jobsError
    local permissionsHealthMessage = permissionsReady and 'Permission service and repository initialized.' or permissionsError
    local groupsHealthMessage = groupsReady and 'Group service and repository initialized.' or groupsError
    local itemsHealthMessage = itemsReady and 'Item registry service initialized.' or itemsError
    local inventoryHealthMessage = inventoryReady and 'Inventory service and repository initialized.' or inventoryError
    local usableItemsHealthMessage = usableItemsReady and 'Usable item service initialized.' or usableItemsError
    local containersHealthMessage = containersReady and 'Container service and repository initialized.' or containersError
    local eventsHealthMessage = eventsReady and 'Event service initialized.' or eventsError
    local callbacksHealthMessage = callbacksReady and 'Callback service initialized.' or callbacksError

    -- Runtime recovery must precede the final health evaluation. It only rebuilds
    -- memory mappings for already-live sources; it never creates accounts,
    -- sessions, or characters.
    if identityReady and sessionReady and characterReady and playerStateReady and moneyReady and jobsReady and permissionsReady and groupsReady and itemsReady and inventoryReady and usableItemsReady and containersReady and playerReady and eventsReady and callbacksReady then
        Flux.AccountService:RehydrateOnlinePlayers()
        local rehydrated = Flux.SessionService:Rehydrate()
        if not rehydrated.success then
            sessionStatus = HealthStates.DEGRADED
            sessionHealthMessage = rehydrated.error and rehydrated.error.message or 'Session recovery failed.'
            Flux.Logger:Warn('Session', 'Session recovery failed; Flux Core is degraded.')
        else
            local charactersRehydrated = Flux.CharacterService:Rehydrate()
            if not charactersRehydrated.success then
                characterStatus = HealthStates.DEGRADED
                characterHealthMessage = charactersRehydrated.error and charactersRehydrated.error.message or 'Character recovery failed.'
                Flux.Logger:Warn('Character', 'Character recovery failed; Flux Core is degraded.')
            else
                local playersRehydrated = Flux.PlayerService:Rehydrate()
                if not playersRehydrated.success then
                    playerStatus = HealthStates.DEGRADED
                    playerHealthMessage = playersRehydrated.error and playersRehydrated.error.message or 'Player runtime recovery failed.'
                    if playersRehydrated.error and type(playersRehydrated.error.code) == 'string' and playersRehydrated.error.code:sub(1, 7) == 'FLX-PST' then
                        playerStateStatus = HealthStates.DEGRADED
                        playerStateHealthMessage = playersRehydrated.error.message or 'Player state recovery failed.'
                    end
                    if playersRehydrated.error and type(playersRehydrated.error.code) == 'string' and playersRehydrated.error.code:sub(1, 7) == 'FLX-MNY' then
                        moneyStatus = HealthStates.DEGRADED
                        moneyHealthMessage = playersRehydrated.error.message or 'Money recovery failed.'
                    end
                    if playersRehydrated.error and type(playersRehydrated.error.code) == 'string' and playersRehydrated.error.code:sub(1, 7) == 'FLX-JOB' then
                        jobsStatus = HealthStates.DEGRADED
                        jobsHealthMessage = playersRehydrated.error.message or 'Job recovery failed.'
                    end
                    if playersRehydrated.error and type(playersRehydrated.error.code) == 'string' and playersRehydrated.error.code:sub(1, 8) == 'FLX-PERM' then
                        permissionsStatus = HealthStates.DEGRADED
                        permissionsHealthMessage = playersRehydrated.error.message or 'Permission recovery failed.'
                    end
                    if playersRehydrated.error and type(playersRehydrated.error.code) == 'string' and playersRehydrated.error.code:sub(1, 7) == 'FLX-GRP' then
                        groupsStatus = HealthStates.DEGRADED
                        groupsHealthMessage = playersRehydrated.error.message or 'Group recovery failed.'
                    end
                    if playersRehydrated.error and type(playersRehydrated.error.code) == 'string' and playersRehydrated.error.code:sub(1, 7) == 'FLX-INV' then
                        inventoryStatus = HealthStates.DEGRADED
                        inventoryHealthMessage = playersRehydrated.error.message or 'Inventory recovery failed.'
                    end
                    Flux.Logger:Warn('Player', 'Player runtime recovery failed; Flux Core is degraded.')
                end
            end
        end
    end

    Flux.Health:Report('Core', HealthStates.HEALTHY, 'Core initialized.')
    Flux.Health:Report('Modules', Flux.Modules.initialized and HealthStates.HEALTHY or HealthStates.UNHEALTHY, 'Module registry initialized.')
    Flux.Health:Report('Services', Flux.Services.initialized and HealthStates.HEALTHY or HealthStates.UNHEALTHY, 'Service registry initialized.')
    Flux.Health:Report('Dependencies', dependenciesReady and HealthStates.HEALTHY or HealthStates.DEGRADED, 'Dependency validation complete.')
    Flux.Health:Report('Database', databaseHealth.status, databaseError and databaseError.message or ('Database state: %s'):format(databaseHealth.state))
    Flux.Health:Report('Identifiers', identityStatus, identityReady and 'Identifier service initialized.' or identityError)
    Flux.Health:Report('Accounts', identityStatus, identityReady and 'Account service and repository initialized.' or identityError)
    Flux.Health:Report('Sessions', sessionStatus, sessionHealthMessage)
    Flux.Health:Report('Characters', characterStatus, characterHealthMessage)
    Flux.Health:Report('Players', playerStatus, playerHealthMessage)
    Flux.Health:Report('PlayerState', playerStateStatus, playerStateHealthMessage)
    Flux.Health:Report('Money', moneyStatus, moneyHealthMessage)
    Flux.Health:Report('Jobs', jobsStatus, jobsHealthMessage)
    Flux.Health:Report('Permissions', permissionsStatus, permissionsHealthMessage)
    Flux.Health:Report('Groups', groupsStatus, groupsHealthMessage)
    Flux.Health:Report('Items', itemsStatus, itemsHealthMessage)
    Flux.Health:Report('Inventory', inventoryStatus, inventoryHealthMessage)
    Flux.Health:Report('UsableItems', usableItemsStatus, usableItemsHealthMessage)
    Flux.Health:Report('Containers', containersStatus, containersHealthMessage)
    Flux.Health:Report('Events', eventsStatus, eventsHealthMessage)
    Flux.Health:Report('Callbacks', callbacksStatus, callbacksHealthMessage)

    local healthStatus = Flux.Health:Evaluate()
    Flux.Logger:Debug('Health', ('Overall health: %s'):format(healthStatus))
    if healthStatus == HealthStates.UNHEALTHY then
        Flux.Functions.SetState(States.ERROR)
        Flux.Logger:Critical('Health', 'Flux Core could not reach a healthy state.')
        return false, 'Health checks failed.'
    end

    if healthStatus == HealthStates.DEGRADED then
        Flux.Functions.SetState(States.DEGRADED)
        Flux.Logger:Warn('Health', 'Flux Core started in a degraded state.')
    else
        Flux.Functions.SetState(States.READY)
    end

    if playerStateReady and moneyReady and jobsReady and permissionsReady and groupsReady and itemsReady and inventoryReady and usableItemsReady and containersReady and playerReady and eventsReady and callbacksReady then
        Flux.PlayerStateService:StartAutosave()
    end

    Flux.Logger:Info('Core', ('Modules: OK | Services: OK | Dependencies: %s | Database: %s | Accounts: %s | Sessions: %s | Characters: %s | Players: %s | PlayerState: %s | Money: %s | Jobs: %s | Permissions: %s | Groups: %s | Events: %s | Callbacks: %s | Items: %s | Inventory: %s | UsableItems: %s | Containers: %s'):format(dependenciesReady and 'OK' or 'DEGRADED', databaseHealth.status:upper(), identityStatus:upper(), sessionStatus:upper(), characterStatus:upper(), playerStatus:upper(), playerStateStatus:upper(), moneyStatus:upper(), jobsStatus:upper(), permissionsStatus:upper(), groupsStatus:upper(), eventsStatus:upper(), callbacksStatus:upper(), itemsStatus:upper(), inventoryStatus:upper(), usableItemsStatus:upper(), containersStatus:upper()))
    Flux.Logger:Info('Core', ('Flux Core Ready (%s).'):format(Flux.Functions.GetState()))

    TriggerClientEvent('flux:client:coreReady', -1, {
        version = Flux.Version.version,
        apiVersion = Flux.Version.apiVersion,
        state = Flux.Functions.GetState()
    })

    return true
end

function Bootstrap:Stop()
    Flux.Functions.SetState(States.STOPPING)
    Flux.Logger:Info('Core', 'Flux Core stopping...')
    if Flux.PlayerStateService and Flux.PlayerStateService.StopAutosave then
        Flux.PlayerStateService:StopAutosave()
    end
    if Flux.PlayerService and Flux.PlayerService.Stop then
        Flux.PlayerService:Stop()
    end
    if Flux.ContainerService and Flux.ContainerService.Stop then
        Flux.ContainerService:Stop()
    end
    if Flux.UsableItemService and Flux.UsableItemService.Stop then
        Flux.UsableItemService:Stop()
    end
    if Flux.InventoryService and Flux.InventoryService.Stop then
        Flux.InventoryService:Stop()
    end
    if Flux.ItemService and Flux.ItemService.Stop then
        Flux.ItemService:Stop()
    end
    if Flux.GroupService and Flux.GroupService.Stop then
        Flux.GroupService:Stop()
    end
    if Flux.PermissionService and Flux.PermissionService.Stop then
        Flux.PermissionService:Stop()
    end
    if Flux.JobService and Flux.JobService.Stop then
        Flux.JobService:Stop()
    end
    if Flux.MoneyService and Flux.MoneyService.Stop then
        Flux.MoneyService:Stop()
    end
    if Flux.PlayerStateService and Flux.PlayerStateService.Stop then
        Flux.PlayerStateService:Stop()
    end
    if Flux.CharacterService and Flux.CharacterService.Stop then
        Flux.CharacterService:Stop()
    end
    if Flux.SessionService and Flux.SessionService.Stop then
        Flux.SessionService:Stop()
    end
    if Flux.AccountService and Flux.AccountService.Stop then
        Flux.AccountService:Stop()
    end
    if Flux.CallbackService and Flux.CallbackService.Stop then
        Flux.CallbackService:Stop()
    end
    if Flux.EventService and Flux.EventService.Stop then
        Flux.EventService:Stop()
    end
    if Flux.Migrations and Flux.Migrations.Stop then
        Flux.Migrations:Stop()
    end
    if Flux.Database and Flux.Database.initialized then
        Flux.Database:Stop()
    end
    self.started = false
end
