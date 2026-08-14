local resourceName = Flux.Constants.ResourceName
local publicApi = Flux.Functions.CreatePublicApi()

exports('GetCoreObject', function()
    return publicApi
end)

local exportedApiNames = {
    'GetPlayer', 'GetPlayerByCharacterId', 'IsPlayerLoaded',
    'GetMoney', 'GetMoneyBalances', 'AddMoney', 'RemoveMoney', 'SetMoney',
    'GetJob', 'GetJobs', 'HasJob', 'HasJobGrade',
    'HasPermission', 'GetPermissions',
    'GetGroup', 'GetGroups', 'HasGroup', 'HasGroupRank',
    'GetItem', 'GetItems', 'ItemExists', 'GetItemsByCategory', 'GetItemCount',
    'GetInventory', 'GetInventoryItem', 'GetInventoryItemById', 'GetInventoryWeight', 'GetInventorySlotsUsed',
    'CanCarryItem', 'HasItem', 'AddItem', 'RemoveItem', 'RemoveItemBySlot', 'RemoveItemById', 'MoveInventoryItem',
    'CreateContainer', 'DeleteContainer', 'GetContainer', 'ContainerExists', 'GetContainersByOwner',
    'GetContainerInventory', 'GetContainerItem', 'GetContainerItemById', 'GetContainerWeight', 'GetContainerSlotsUsed',
    'CanContainerCarryItem', 'ContainerHasItem', 'AddItemToContainer', 'RemoveItemFromContainer',
    'RemoveContainerItemBySlot', 'RemoveContainerItemById', 'MoveContainerItem',
    'TransferPlayerItemToContainer', 'TransferContainerItemToPlayer', 'TransferContainerItem',
    'OpenContainer', 'CloseContainer', 'IsContainerOpenBy', 'GetContainerViewers',
    'RegisterUsableItem', 'UnregisterUsableItem', 'IsUsableItemRegistered', 'GetRegisteredUsableItems', 'UseItem', 'UseItemById',
    'RegisterServerCallback', 'UnregisterServerCallback',
    'On', 'Once', 'Off'
}
for _, apiName in ipairs(exportedApiNames) do
    local exportedName = apiName
    exports(exportedName, function(...)
        return publicApi[exportedName](...)
    end)
end

local characterDebugCommandsRegistered = false
local playerStateDebugCommandsRegistered = false
local moneyDebugCommandsRegistered = false
local jobDebugCommandsRegistered = false
local permissionDebugCommandsRegistered = false
local groupDebugCommandsRegistered = false
local itemDebugCommandsRegistered = false
local inventoryDebugCommandsRegistered = false
local usableItemDebugCommandsRegistered = false
local containerDebugCommandsRegistered = false

local function characterDebugEnabled()
    return Flux.Config.General and Flux.Config.General.Debug == true
end

local function reportCharacterDebugCommand(playerSource, commandName, result)
    if result and result.success then
        if commandName == 'fluxcharlist' then
            local characters = result.characters or {}
            Flux.Logger:Info('Character', ('Debug command fluxcharlist succeeded | source: %s | characters: %d'):format(playerSource, #characters))
            for _, character in ipairs(characters) do
                Flux.Logger:Info('Character', ('[TEST] %s | %s %s | %s'):format(character.characterId, character.firstName, character.lastName, character.status))
            end
            return
        end

        local character = result.character
        Flux.Logger:Info('Character', character
            and ('Debug command %s succeeded | source: %s | character: %s'):format(commandName, playerSource, character.characterId)
            or ('Debug command %s succeeded | source: %s'):format(commandName, playerSource))
        return
    end

    local error = result and result.error or Flux.CreateCharacterError('UPDATE_FAILED', 'Character test command failed.')
    Flux.Logger:Error('Character', ('Debug command %s failed | source: %s | %s | %s'):format(commandName, tostring(playerSource), error.code or 'FLX-CHR-015', error.message or 'Unknown error.'))
end

local function runCharacterDebugCommand(playerSource, commandName, callback)
    Flux.Logger:Debug('Character', ('Debug command %s invoked | source: %s'):format(commandName, tostring(playerSource)))
    if not characterDebugEnabled() then
        reportCharacterDebugCommand(playerSource, commandName, { success = false, error = Flux.CreateCharacterError('SERVICE_NOT_READY', 'Character debug commands are disabled.') })
        return
    end
    if not Flux.CharacterService or not Flux.CharacterService.initialized then
        reportCharacterDebugCommand(playerSource, commandName, { success = false, error = Flux.CreateCharacterError('SERVICE_NOT_READY', 'Character service is not ready.') })
        return
    end

    local ok, result = pcall(callback)
    if not ok then
        Flux.Logger:Error('Character', ('Debug command %s raised an error | source: %s | %s'):format(commandName, tostring(playerSource), tostring(result)))
        reportCharacterDebugCommand(playerSource, commandName, { success = false, error = Flux.CreateCharacterError('UPDATE_FAILED', 'Character test command failed.') })
        return
    end
    reportCharacterDebugCommand(playerSource, commandName, result)
end

local function registerCharacterDebugCommands()
    if characterDebugCommandsRegistered or not characterDebugEnabled() then
        return
    end
    if not Flux.CharacterService or not Flux.CharacterService.initialized then
        Flux.Logger:Error('Character', 'Character debug commands were not registered because CharacterService is not ready.')
        return
    end

    RegisterCommand('fluxcharcreate', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runCharacterDebugCommand(playerSource, 'fluxcharcreate', function()
            return Flux.CharacterService:CreateCharacter(playerSource, {
                firstName = args[1],
                lastName = args[2],
                dateOfBirth = args[3],
                gender = args[4]
            })
        end)
    end, false)

    RegisterCommand('fluxcharlist', function(commandSource)
        local playerSource = tonumber(commandSource)
        runCharacterDebugCommand(playerSource, 'fluxcharlist', function()
            return Flux.CharacterService:GetCharactersForSource(playerSource)
        end)
    end, false)

    RegisterCommand('fluxcharselect', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runCharacterDebugCommand(playerSource, 'fluxcharselect', function()
            return Flux.CharacterService:SelectCharacter(playerSource, args[1])
        end)
    end, false)

    RegisterCommand('fluxchardeselect', function(commandSource)
        local playerSource = tonumber(commandSource)
        runCharacterDebugCommand(playerSource, 'fluxchardeselect', function()
            return Flux.CharacterService:DeselectCharacter(playerSource, 'debug_command')
        end)
    end, false)

    RegisterCommand('fluxchardelete', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runCharacterDebugCommand(playerSource, 'fluxchardelete', function()
            return Flux.CharacterService:DeleteCharacter(playerSource, args[1])
        end)
    end, false)

    characterDebugCommandsRegistered = true
    Flux.Logger:Debug('Character', 'Character debug commands registered.')
end

local function registerPlayerStateDebugCommands()
    if playerStateDebugCommandsRegistered or not characterDebugEnabled() then
        return
    end
    if not Flux.PlayerService or not Flux.PlayerService.initialized or not Flux.PlayerStateService or not Flux.PlayerStateService.initialized then
        Flux.Logger:Error('PlayerState', 'Player state debug commands were not registered because PlayerStateService is not ready.')
        return
    end

    RegisterCommand('fluxplayerstate', function(commandSource)
        local playerSource = tonumber(commandSource)
        Flux.Logger:Debug('PlayerState', ('Debug command fluxplayerstate invoked | source: %s'):format(tostring(playerSource)))

        if not characterDebugEnabled() then
            Flux.Logger:Error('PlayerState', 'Debug command fluxplayerstate failed: FLX-PST-008 | Player state debug commands are disabled.')
            return
        end

        if not playerSource or playerSource <= 0 then
            Flux.Logger:Error('PlayerState', 'Debug command fluxplayerstate failed: FLX-PST-001 | A valid in-game player source is required.')
            return
        end

        local snapshot = Flux.PlayerService:GetPublicBySource(playerSource)
        if not snapshot then
            Flux.Logger:Error('PlayerState', ('Debug command fluxplayerstate failed | source: %s | FLX-PST-001 | Player runtime was not found.'):format(playerSource))
            return
        end

        local ok, encoded = pcall(json.encode, {
            characterId = snapshot.characterId,
            metadata = snapshot.metadata,
            position = snapshot.position,
            health = snapshot.health,
            armor = snapshot.armor,
            dirty = Flux.PlayerService:GetBySource(playerSource):IsPersistentDirty()
        })
        if not ok then
            Flux.Logger:Error('PlayerState', ('Debug command fluxplayerstate failed | source: %s | FLX-PST-006 | Snapshot could not be encoded.'):format(playerSource))
            return
        end

        Flux.Logger:Info('PlayerState', ('[TEST] source: %s | %s'):format(playerSource, encoded))
    end, false)

    RegisterCommand('fluxmetadata', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        Flux.Logger:Debug('PlayerState', ('Debug command fluxmetadata invoked | source: %s'):format(tostring(playerSource)))

        if not characterDebugEnabled() then
            Flux.Logger:Error('PlayerState', 'Debug command fluxmetadata failed: FLX-PST-008 | Player state debug commands are disabled.')
            return
        end

        if not playerSource or playerSource <= 0 then
            Flux.Logger:Error('PlayerState', 'Debug command fluxmetadata failed: FLX-PST-001 | A valid in-game player source is required.')
            return
        end

        local player = Flux.PlayerService:GetBySource(playerSource)
        if not player or not player:IsActive() then
            Flux.Logger:Error('PlayerState', ('Debug command fluxmetadata failed | source: %s | FLX-PST-001 | Player runtime was not found.'):format(playerSource))
            return
        end

        local key = args[1]
        local rawValue = table.concat(args, ' ', 2)
        if type(key) ~= 'string' or key == '' or rawValue == '' then
            Flux.Logger:Error('PlayerState', 'Debug command fluxmetadata failed: FLX-PST-006 | Usage: /fluxmetadata <key> <json-value>.')
            return
        end

        local decodedOk, value = pcall(json.decode, rawValue)
        if not decodedOk then
            value = rawValue
        end
        if value == nil then
            Flux.Logger:Error('PlayerState', 'Debug command fluxmetadata failed: FLX-PST-006 | Metadata values cannot be null.')
            return
        end

        local updated, updateError = player:SetMetadata(key, value)
        if not updated then
            Flux.Logger:Error('PlayerState', ('Debug command fluxmetadata failed | source: %s | %s | %s'):format(playerSource, updateError and updateError.code or 'FLX-PST-006', updateError and updateError.message or 'Unknown metadata error.'))
            return
        end

        Flux.Logger:Info('PlayerState', ('Debug metadata updated: %s | character: %s | source: %s'):format(key, player:GetCharacterId(), playerSource))
    end, false)

    RegisterCommand('fluxposition', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        Flux.Logger:Debug('PlayerState', ('Debug command fluxposition invoked | source: %s'):format(tostring(playerSource)))

        if not characterDebugEnabled() then
            Flux.Logger:Error('PlayerState', 'Debug command fluxposition failed: FLX-PST-008 | Player state debug commands are disabled.')
            return
        end

        if not playerSource or playerSource <= 0 then
            Flux.Logger:Error('PlayerState', 'Debug command fluxposition failed: FLX-PST-001 | A valid in-game player source is required.')
            return
        end

        local player = Flux.PlayerService:GetBySource(playerSource)
        if not player or not player:IsActive() then
            Flux.Logger:Error('PlayerState', ('Debug command fluxposition failed | source: %s | FLX-PST-001 | Player runtime was not found.'):format(playerSource))
            return
        end

        local updated, updateError = player:SetPosition({
            x = tonumber(args[1]),
            y = tonumber(args[2]),
            z = tonumber(args[3]),
            heading = tonumber(args[4])
        })
        if not updated then
            Flux.Logger:Error('PlayerState', ('Debug command fluxposition failed | source: %s | %s | %s'):format(playerSource, updateError and updateError.code or 'FLX-PST-007', updateError and updateError.message or 'Unknown position error.'))
            return
        end

        Flux.Logger:Info('PlayerState', ('Debug position updated | character: %s | source: %s'):format(player:GetCharacterId(), playerSource))
    end, false)

    playerStateDebugCommandsRegistered = true
    Flux.Logger:Debug('PlayerState', 'Player state debug commands registered.')
end

local function reportMoneyDebugCommand(playerSource, commandName, result)
    if result and result.success then
        if commandName == 'fluxmoney' then
            local money = result.money or {}
            Flux.Logger:Info('Money', ('[TEST] Money balances | source: %s | cash: %s | bank: %s'):format(
                tostring(playerSource),
                tostring(money.cash),
                tostring(money.bank)
            ))
            return
        end

        local transaction = result.result or {}
        Flux.Logger:Info('Money', ('Debug command %s succeeded | source: %s | transaction: %s | type: %s | operation: %s | before: %s | after: %s'):format(
            commandName,
            tostring(playerSource),
            tostring(transaction.transactionId),
            tostring(transaction.moneyType),
            tostring(transaction.operation),
            tostring(transaction.balanceBefore),
            tostring(transaction.balanceAfter)
        ))
        return
    end

    local error = result and result.error or Flux.CreateMoneyError('TRANSACTION_FAILED', 'Money test command failed.')
    Flux.Logger:Error('Money', ('Debug command %s failed | source: %s | %s | %s'):format(
        commandName,
        tostring(playerSource),
        tostring(error.code or 'FLX-MNY-008'),
        tostring(error.message or 'Unknown money error.')
    ))
end

local function runMoneyDebugCommand(playerSource, commandName, callback)
    Flux.Logger:Debug('Money', ('Debug command %s invoked | source: %s'):format(commandName, tostring(playerSource)))
    if not characterDebugEnabled() then
        reportMoneyDebugCommand(playerSource, commandName, {
            success = false,
            error = Flux.CreateMoneyError('SERVICE_NOT_READY', 'Money debug commands are disabled.')
        })
        return
    end
    if not playerSource or playerSource <= 0 then
        reportMoneyDebugCommand(playerSource, commandName, {
            success = false,
            error = Flux.CreateMoneyError('INVALID_SOURCE', 'A valid in-game player source is required.')
        })
        return
    end
    if not Flux.MoneyService or not Flux.MoneyService.initialized then
        reportMoneyDebugCommand(playerSource, commandName, {
            success = false,
            error = Flux.CreateMoneyError('SERVICE_NOT_READY', 'Money service is not ready.')
        })
        return
    end

    local ok, result = pcall(callback)
    if not ok then
        Flux.Logger:Error('Money', ('Debug command %s raised an error | source: %s | %s'):format(commandName, tostring(playerSource), tostring(result)))
        reportMoneyDebugCommand(playerSource, commandName, {
            success = false,
            error = Flux.CreateMoneyError('TRANSACTION_FAILED', 'Money test command raised an unexpected error.')
        })
        return
    end
    reportMoneyDebugCommand(playerSource, commandName, result)
end

local function registerMoneyDebugCommands()
    if moneyDebugCommandsRegistered or not characterDebugEnabled() then
        return
    end
    if not Flux.MoneyService or not Flux.MoneyService.initialized or not Flux.PlayerService or not Flux.PlayerService.initialized then
        Flux.Logger:Error('Money', 'Money debug commands were not registered because MoneyService is not ready.')
        return
    end

    RegisterCommand('fluxmoney', function(commandSource)
        local playerSource = tonumber(commandSource)
        runMoneyDebugCommand(playerSource, 'fluxmoney', function()
            local money, error = publicApi.GetMoneyBalances(playerSource)
            if not money then
                return { success = false, error = error }
            end
            return { success = true, money = money }
        end)
    end, false)

    RegisterCommand('fluxmoneyadd', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runMoneyDebugCommand(playerSource, 'fluxmoneyadd', function()
            return publicApi.AddMoney(playerSource, args[1], args[2], 'debug_command')
        end)
    end, false)

    RegisterCommand('fluxmoneyremove', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runMoneyDebugCommand(playerSource, 'fluxmoneyremove', function()
            return publicApi.RemoveMoney(playerSource, args[1], args[2], 'debug_command')
        end)
    end, false)

    RegisterCommand('fluxmoneyset', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runMoneyDebugCommand(playerSource, 'fluxmoneyset', function()
            return publicApi.SetMoney(playerSource, args[1], args[2], 'debug_command')
        end)
    end, false)

    moneyDebugCommandsRegistered = true
    Flux.Logger:Debug('Money', 'Money debug commands registered.')
end

local function reportJobDebugCommand(playerSource, commandName, result)
    if result and result.success then
        if commandName == 'fluxjobs' then
            local jobs = result.jobs or {}
            local count = 0
            for _ in pairs(jobs) do
                count = count + 1
            end
            Flux.Logger:Info('Jobs', ('[TEST] Jobs | source: %s | count: %s'):format(tostring(playerSource), count))
            for jobName, job in pairs(jobs) do
                Flux.Logger:Info('Jobs', ('[TEST] %s | grade: %s | primary: %s | duty: %s'):format(
                    jobName,
                    tostring(job.grade),
                    tostring(job.primary),
                    tostring(job.onDuty)
                ))
            end
            return
        end

        local job = result.job or result.primaryJob
        if job then
            Flux.Logger:Info('Jobs', ('Debug command %s succeeded | source: %s | job: %s | grade: %s | primary: %s | duty: %s'):format(
                commandName,
                tostring(playerSource),
                tostring(job.name),
                tostring(job.grade),
                tostring(job.primary),
                tostring(job.onDuty)
            ))
        else
            Flux.Logger:Info('Jobs', ('Debug command %s succeeded | source: %s'):format(commandName, tostring(playerSource)))
        end
        return
    end

    local error = result and result.error or Flux.CreateJobError('DATABASE_FAILURE', 'Job test command failed.')
    Flux.Logger:Error('Jobs', ('Debug command %s failed | source: %s | %s | %s'):format(
        commandName,
        tostring(playerSource),
        tostring(error.code or 'FLX-JOB-010'),
        tostring(error.message or 'Unknown job error.')
    ))
end

local function runJobDebugCommand(playerSource, commandName, callback)
    Flux.Logger:Debug('Jobs', ('Debug command %s invoked | source: %s'):format(commandName, tostring(playerSource)))
    if not characterDebugEnabled() then
        reportJobDebugCommand(playerSource, commandName, {
            success = false,
            error = Flux.CreateJobError('SERVICE_NOT_READY', 'Job debug commands are disabled.')
        })
        return
    end
    if not playerSource or playerSource <= 0 then
        reportJobDebugCommand(playerSource, commandName, {
            success = false,
            error = Flux.CreateJobError('INVALID_SOURCE', 'A valid in-game player source is required.')
        })
        return
    end
    if not Flux.JobService or not Flux.JobService.initialized then
        reportJobDebugCommand(playerSource, commandName, {
            success = false,
            error = Flux.CreateJobError('SERVICE_NOT_READY', 'Job service is not ready.')
        })
        return
    end

    local ok, result = pcall(callback)
    if not ok then
        Flux.Logger:Error('Jobs', ('Debug command %s raised an error | source: %s | %s'):format(commandName, tostring(playerSource), tostring(result)))
        reportJobDebugCommand(playerSource, commandName, {
            success = false,
            error = Flux.CreateJobError('DATABASE_FAILURE', 'Job test command raised an unexpected error.')
        })
        return
    end
    reportJobDebugCommand(playerSource, commandName, result)
end

local function registerJobDebugCommands()
    if jobDebugCommandsRegistered or not characterDebugEnabled() then
        return
    end
    if not Flux.JobService or not Flux.JobService.initialized or not Flux.PlayerService or not Flux.PlayerService.initialized then
        Flux.Logger:Error('Jobs', 'Job debug commands were not registered because JobService is not ready.')
        return
    end

    RegisterCommand('fluxjob', function(commandSource)
        local playerSource = tonumber(commandSource)
        runJobDebugCommand(playerSource, 'fluxjob', function()
            local job, error = publicApi.GetJob(playerSource)
            return job and { success = true, job = job } or { success = false, error = error }
        end)
    end, false)

    RegisterCommand('fluxjobs', function(commandSource)
        local playerSource = tonumber(commandSource)
        runJobDebugCommand(playerSource, 'fluxjobs', function()
            local jobs, error = publicApi.GetJobs(playerSource)
            return jobs and { success = true, jobs = jobs } or { success = false, error = error }
        end)
    end, false)

    RegisterCommand('fluxjobadd', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runJobDebugCommand(playerSource, 'fluxjobadd', function()
            return publicApi.AddJob(playerSource, args[1], args[2])
        end)
    end, false)

    RegisterCommand('fluxjobremove', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runJobDebugCommand(playerSource, 'fluxjobremove', function()
            return publicApi.RemoveJob(playerSource, args[1])
        end)
    end, false)

    RegisterCommand('fluxjobgrade', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runJobDebugCommand(playerSource, 'fluxjobgrade', function()
            return publicApi.SetJobGrade(playerSource, args[1], args[2])
        end)
    end, false)

    RegisterCommand('fluxjobprimary', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runJobDebugCommand(playerSource, 'fluxjobprimary', function()
            return publicApi.SetPrimaryJob(playerSource, args[1])
        end)
    end, false)

    RegisterCommand('fluxduty', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runJobDebugCommand(playerSource, 'fluxduty', function()
            if not args[1] then
                local job, error = publicApi.GetJob(playerSource)
                return job and { success = true, job = job } or { success = false, error = error }
            end
            local value = string.lower(tostring(args[1]))
            if value ~= 'on' and value ~= 'off' then
                return {
                    success = false,
                    error = Flux.CreateJobError('INVALID_DUTY_STATE', 'Usage: /fluxduty [on|off].')
                }
            end
            return publicApi.SetDuty(playerSource, value == 'on')
        end)
    end, false)

    jobDebugCommandsRegistered = true
    Flux.Logger:Debug('Jobs', 'Job debug commands registered.')
end

local function reportPermissionDebugCommand(playerSource, commandName, result)
    if result and result.success then
        if commandName == 'fluxpermissions' then
            local permissions = result.permissions or {}
            local count = 0
            for _ in pairs(permissions) do count = count + 1 end
            Flux.Logger:Info('Permissions', ('[TEST] Effective permissions | source: %s | count: %s'):format(tostring(playerSource), count))
            for permission in pairs(permissions) do
                Flux.Logger:Info('Permissions', ('[TEST] %s = true'):format(permission))
            end
            return
        end
        if commandName == 'fluxpermcheck' then
            Flux.Logger:Info('Permissions', ('[TEST] Permission check | source: %s | %s = %s'):format(
                tostring(playerSource),
                tostring(result.permission),
                tostring(result.value)
            ))
            return
        end
        local permissions = result.permissions or {}
        local count = 0
        for _ in pairs(permissions) do count = count + 1 end
        Flux.Logger:Info('Permissions', ('Debug command %s succeeded | source: %s | effective permissions: %s'):format(commandName, tostring(playerSource), count))
        return
    end

    local error = result and result.error or Flux.CreatePermissionError('DATABASE_FAILURE', 'Permission test command failed.')
    Flux.Logger:Error('Permissions', ('Debug command %s failed | source: %s | %s | %s'):format(
        commandName,
        tostring(playerSource),
        tostring(error.code or 'FLX-PERM-006'),
        tostring(error.message or 'Unknown permission error.')
    ))
end

local function runPermissionDebugCommand(playerSource, commandName, callback)
    Flux.Logger:Debug('Permissions', ('Debug command %s invoked | source: %s'):format(commandName, tostring(playerSource)))
    if not characterDebugEnabled() then
        reportPermissionDebugCommand(playerSource, commandName, {
            success = false,
            error = Flux.CreatePermissionError('SERVICE_UNAVAILABLE', 'Permission debug commands are disabled.')
        })
        return
    end
    if not playerSource or playerSource <= 0 then
        reportPermissionDebugCommand(playerSource, commandName, {
            success = false,
            error = Flux.CreatePermissionError('INVALID_SOURCE', 'A valid in-game player source is required.')
        })
        return
    end
    if not Flux.PermissionService or not Flux.PermissionService.initialized then
        reportPermissionDebugCommand(playerSource, commandName, {
            success = false,
            error = Flux.CreatePermissionError('SERVICE_UNAVAILABLE', 'Permission service is not ready.')
        })
        return
    end

    local ok, result = pcall(callback)
    if not ok then
        Flux.Logger:Error('Permissions', ('Debug command %s raised an error | source: %s | %s'):format(commandName, tostring(playerSource), tostring(result)))
        reportPermissionDebugCommand(playerSource, commandName, {
            success = false,
            error = Flux.CreatePermissionError('DATABASE_FAILURE', 'Permission test command raised an unexpected error.')
        })
        return
    end
    reportPermissionDebugCommand(playerSource, commandName, result)
end

local function registerPermissionDebugCommands()
    if permissionDebugCommandsRegistered or not characterDebugEnabled() then
        return
    end
    if not Flux.PermissionService or not Flux.PermissionService.initialized or not Flux.PlayerService or not Flux.PlayerService.initialized then
        Flux.Logger:Error('Permissions', 'Permission debug commands were not registered because PermissionService is not ready.')
        return
    end

    RegisterCommand('fluxpermissions', function(commandSource)
        local playerSource = tonumber(commandSource)
        runPermissionDebugCommand(playerSource, 'fluxpermissions', function()
            local permissions, error = publicApi.GetPermissions(playerSource)
            return permissions and { success = true, permissions = permissions } or { success = false, error = error }
        end)
    end, false)

    RegisterCommand('fluxpermcheck', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runPermissionDebugCommand(playerSource, 'fluxpermcheck', function()
            local allowed, error = publicApi.HasPermission(playerSource, args[1])
            return error and { success = false, error = error } or {
                success = true,
                permission = args[1],
                value = allowed == true
            }
        end)
    end, false)

    RegisterCommand('fluxpermgrant', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runPermissionDebugCommand(playerSource, 'fluxpermgrant', function()
            return publicApi.GrantCharacterPermission(playerSource, args[1], 'debug_command')
        end)
    end, false)

    RegisterCommand('fluxpermdeny', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runPermissionDebugCommand(playerSource, 'fluxpermdeny', function()
            return publicApi.DenyCharacterPermission(playerSource, args[1], 'debug_command')
        end)
    end, false)

    RegisterCommand('fluxpermremove', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runPermissionDebugCommand(playerSource, 'fluxpermremove', function()
            return publicApi.RemoveCharacterPermissionOverride(playerSource, args[1])
        end)
    end, false)

    RegisterCommand('fluxruntimeperm', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runPermissionDebugCommand(playerSource, 'fluxruntimeperm', function()
            local action = string.lower(tostring(args[2] or ''))
            if action == 'allow' then
                return publicApi.GrantRuntimePermission(playerSource, args[1])
            end
            if action == 'deny' then
                return publicApi.DenyRuntimePermission(playerSource, args[1])
            end
            if action == 'remove' then
                return publicApi.RemoveRuntimePermission(playerSource, args[1])
            end
            return {
                success = false,
                error = Flux.CreatePermissionError('INVALID_EFFECT', 'Usage: /fluxruntimeperm <permission> <allow|deny|remove>.')
            }
        end)
    end, false)

    permissionDebugCommandsRegistered = true
    Flux.Logger:Debug('Permissions', 'Permission debug commands registered.')
end

local function reportGroupDebugCommand(playerSource, commandName, result)
    if result and result.success then
        if commandName == 'fluxgroups' then
            local groups = result.groups or {}
            local count = 0
            for _ in pairs(groups) do count = count + 1 end
            Flux.Logger:Info('Groups', ('[TEST] Group memberships | source: %s | count: %s'):format(tostring(playerSource), count))
            for groupId, group in pairs(groups) do
                Flux.Logger:Info('Groups', ('[TEST] %s | %s | type: %s | rank: %s | primary: %s'):format(
                    groupId,
                    tostring(group.name),
                    tostring(group.type),
                    tostring(group.rank),
                    tostring(group.primary)
                ))
            end
            return
        end
        if commandName == 'fluxgroup' then
            local group = result.group
            if group then
                Flux.Logger:Info('Groups', ('[TEST] Primary group | source: %s | %s | %s | rank: %s'):format(
                    tostring(playerSource), group.groupId, group.name, tostring(group.rank)
                ))
            else
                Flux.Logger:Info('Groups', ('[TEST] Primary group | source: %s | none'):format(tostring(playerSource)))
            end
            return
        end
        local group = result.group or result.primaryGroup
        if group then
            Flux.Logger:Info('Groups', ('Debug command %s succeeded | source: %s | group: %s | name: %s | rank: %s | primary: %s'):format(
                commandName,
                tostring(playerSource),
                tostring(group.groupId),
                tostring(group.name),
                tostring(group.rank or 'n/a'),
                tostring(group.primary or false)
            ))
        else
            Flux.Logger:Info('Groups', ('Debug command %s succeeded | source: %s'):format(commandName, tostring(playerSource)))
        end
        return
    end

    local error = result and result.error or Flux.CreateGroupError('DATABASE_FAILURE', 'Group test command failed.')
    Flux.Logger:Error('Groups', ('Debug command %s failed | source: %s | %s | %s'):format(
        commandName,
        tostring(playerSource),
        tostring(error.code or 'FLX-GRP-010'),
        tostring(error.message or 'Unknown group error.')
    ))
end

local function runGroupDebugCommand(playerSource, commandName, callback)
    Flux.Logger:Debug('Groups', ('Debug command %s invoked | source: %s'):format(commandName, tostring(playerSource)))
    if not characterDebugEnabled() then
        reportGroupDebugCommand(playerSource, commandName, {
            success = false,
            error = Flux.CreateGroupError('SERVICE_UNAVAILABLE', 'Group debug commands are disabled.')
        })
        return
    end
    if not playerSource or playerSource <= 0 then
        reportGroupDebugCommand(playerSource, commandName, {
            success = false,
            error = Flux.CreateGroupError('INVALID_SOURCE', 'Group debug commands require an in-game player source; console source 0 is not permitted.')
        })
        return
    end
    if not Flux.GroupService or not Flux.GroupService.initialized then
        reportGroupDebugCommand(playerSource, commandName, {
            success = false,
            error = Flux.CreateGroupError('SERVICE_UNAVAILABLE', 'Group service is not ready.')
        })
        return
    end

    local ok, result = pcall(callback)
    if not ok then
        Flux.Logger:Error('Groups', ('Debug command %s raised an error | source: %s | %s'):format(commandName, tostring(playerSource), tostring(result)))
        reportGroupDebugCommand(playerSource, commandName, {
            success = false,
            error = Flux.CreateGroupError('DATABASE_FAILURE', 'Group test command raised an unexpected error.')
        })
        return
    end
    reportGroupDebugCommand(playerSource, commandName, result)
end

local function registerGroupDebugCommands()
    if groupDebugCommandsRegistered or not characterDebugEnabled() then
        return
    end
    if not Flux.GroupService or not Flux.GroupService.initialized or not Flux.PlayerService or not Flux.PlayerService.initialized then
        Flux.Logger:Error('Groups', 'Group debug commands were not registered because GroupService is not ready.')
        return
    end

    RegisterCommand('fluxgroups', function(commandSource)
        local playerSource = tonumber(commandSource)
        runGroupDebugCommand(playerSource, 'fluxgroups', function()
            local groups, error = publicApi.GetGroups(playerSource)
            return groups and { success = true, groups = groups } or { success = false, error = error }
        end)
    end, false)

    RegisterCommand('fluxgroup', function(commandSource)
        local playerSource = tonumber(commandSource)
        runGroupDebugCommand(playerSource, 'fluxgroup', function()
            local group, error = publicApi.GetGroup(playerSource)
            return error and { success = false, error = error } or { success = true, group = group }
        end)
    end, false)

    RegisterCommand('fluxgroupcreate', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runGroupDebugCommand(playerSource, 'fluxgroupcreate', function()
            local groupType = args[#args]
            local label = #args >= 3 and table.concat(args, ' ', 2, #args - 1) or nil
            if type(label) == 'string' then
                label = label:gsub('^"(.*)"$', '%1')
            end
            return publicApi.CreateGroup(args[1], label, groupType)
        end)
    end, false)

    RegisterCommand('fluxgroupdelete', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runGroupDebugCommand(playerSource, 'fluxgroupdelete', function()
            return publicApi.DeleteGroup(args[1])
        end)
    end, false)

    RegisterCommand('fluxgroupadd', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runGroupDebugCommand(playerSource, 'fluxgroupadd', function()
            return publicApi.AddPlayerToGroup(playerSource, args[1], args[2])
        end)
    end, false)

    RegisterCommand('fluxgroupremove', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runGroupDebugCommand(playerSource, 'fluxgroupremove', function()
            return publicApi.RemovePlayerFromGroup(playerSource, args[1])
        end)
    end, false)

    RegisterCommand('fluxgrouprank', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runGroupDebugCommand(playerSource, 'fluxgrouprank', function()
            return publicApi.SetGroupRank(playerSource, args[1], args[2])
        end)
    end, false)

    RegisterCommand('fluxgroupprimary', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runGroupDebugCommand(playerSource, 'fluxgroupprimary', function()
            return publicApi.SetPrimaryGroup(playerSource, args[1])
        end)
    end, false)

    groupDebugCommandsRegistered = true
    Flux.Logger:Debug('Groups', 'Group debug commands registered.')
end

local function logItemDefinition(item)
    Flux.Logger:Info('Items', ('[TEST] %s | %s | weight: %s | stack: %s | unique: %s | usable: %s | category: %s'):format(
        item.name,
        item.label,
        tostring(item.weight),
        tostring(item.stack),
        tostring(item.unique),
        tostring(item.usable),
        item.category
    ))
end

local function reportItemDebugCommand(commandName, result)
    if result and result.success then
        if commandName == 'fluxitem' then
            logItemDefinition(result.item)
            return
        end
        local items = result.items or {}
        if commandName == 'fluxitems' then
            Flux.Logger:Info('Items', ('[TEST] Item registry | count: %s'):format(#items))
        else
            Flux.Logger:Info('Items', ('[TEST] Item category %s | count: %s'):format(tostring(result.category), #items))
        end
        for _, item in ipairs(items) do
            logItemDefinition(item)
        end
        return
    end

    local error = result and result.error or Flux.CreateItemError('SERVICE_UNAVAILABLE', 'Item debug command failed.')
    Flux.Logger:Error('Items', ('Debug command %s failed | %s | %s'):format(
        commandName,
        tostring(error.code or 'FLX-ITM-010'),
        tostring(error.message or 'Unknown item error.')
    ))
end

local function runItemDebugCommand(commandSource, commandName, callback)
    Flux.Logger:Debug('Items', ('Debug command %s invoked | source: %s'):format(commandName, tostring(commandSource)))
    if not characterDebugEnabled() then
        reportItemDebugCommand(commandName, {
            success = false,
            error = Flux.CreateItemError('SERVICE_UNAVAILABLE', 'Item debug commands are disabled.')
        })
        return
    end
    if not Flux.ItemService or not Flux.ItemService.initialized then
        reportItemDebugCommand(commandName, {
            success = false,
            error = Flux.CreateItemError('SERVICE_UNAVAILABLE', 'Item service is not ready.')
        })
        return
    end
    local ok, result = pcall(callback)
    if not ok then
        Flux.Logger:Error('Items', ('Debug command %s raised an error | %s'):format(commandName, tostring(result)))
        reportItemDebugCommand(commandName, {
            success = false,
            error = Flux.CreateItemError('SERVICE_UNAVAILABLE', 'Item debug command raised an unexpected error.')
        })
        return
    end
    reportItemDebugCommand(commandName, result)
end

local function registerItemDebugCommands()
    if itemDebugCommandsRegistered or not characterDebugEnabled() then
        return
    end
    if not Flux.ItemService or not Flux.ItemService.initialized then
        Flux.Logger:Error('Items', 'Item debug commands were not registered because ItemService is not ready.')
        return
    end

    RegisterCommand('fluxitem', function(commandSource, args)
        args = args or {}
        runItemDebugCommand(commandSource, 'fluxitem', function()
            local item, error = publicApi.GetItem(args[1])
            return item and { success = true, item = item } or { success = false, error = error }
        end)
    end, false)

    RegisterCommand('fluxitems', function(commandSource)
        runItemDebugCommand(commandSource, 'fluxitems', function()
            local items, error = publicApi.GetItems()
            return items and { success = true, items = items } or { success = false, error = error }
        end)
    end, false)

    RegisterCommand('fluxitemcategory', function(commandSource, args)
        args = args or {}
        runItemDebugCommand(commandSource, 'fluxitemcategory', function()
            local items, error = publicApi.GetItemsByCategory(args[1])
            return items and { success = true, category = args[1], items = items } or { success = false, error = error }
        end)
    end, false)

    itemDebugCommandsRegistered = true
    Flux.Logger:Debug('Items', 'Item debug commands registered.')
end

local function reportInventoryDebugCommand(playerSource, commandName, result)
    if result and result.success then
        if commandName == 'fluxinventory' then
            Flux.Logger:Info('Inventory', ('[TEST] Inventory | source: %s | slots: %s/%s | weight: %s/%s'):format(
                playerSource,
                result.slotsUsed,
                Flux.Config.Inventory.MaxSlots,
                result.weight,
                Flux.Config.Inventory.MaxWeight
            ))
            for _, item in ipairs(result.inventory or {}) do
                Flux.Logger:Info('Inventory', ('[TEST] slot: %s | %s | amount: %s | id: %s'):format(
                    item.slot,
                    item.name,
                    item.amount,
                    item.inventoryItemId
                ))
            end
            return
        end
        if commandName == 'fluxitemcount' then
            Flux.Logger:Info('Inventory', ('[TEST] Item count | source: %s | %s: %s'):format(playerSource, tostring(result.itemName), result.count))
            return
        end
        if commandName == 'fluxhasitem' then
            Flux.Logger:Info('Inventory', ('[TEST] Has item | source: %s | %s x%s: %s'):format(playerSource, tostring(result.itemName), result.amount, tostring(result.hasItem)))
            return
        end
        Flux.Logger:Info('Inventory', ('Debug command %s succeeded | source: %s'):format(commandName, playerSource))
        return
    end

    local error = result and result.error or Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Inventory test command failed.')
    Flux.Logger:Error('Inventory', ('Debug command %s failed | source: %s | %s | %s'):format(
        commandName,
        tostring(playerSource),
        tostring(error.code or 'FLX-INV-017'),
        tostring(error.message or 'Unknown inventory error.')
    ))
end

local function runInventoryDebugCommand(playerSource, commandName, callback)
    Flux.Logger:Debug('Inventory', ('Debug command %s invoked | source: %s'):format(commandName, tostring(playerSource)))
    if not characterDebugEnabled() then
        reportInventoryDebugCommand(playerSource, commandName, {
            success = false,
            error = Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Inventory debug commands are disabled.')
        })
        return
    end
    if not Flux.InventoryService or not Flux.InventoryService.initialized then
        reportInventoryDebugCommand(playerSource, commandName, {
            success = false,
            error = Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Inventory service is not ready.')
        })
        return
    end
    local ok, result = pcall(callback)
    if not ok then
        Flux.Logger:Error('Inventory', ('Debug command %s raised an error | source: %s | %s'):format(commandName, tostring(playerSource), tostring(result)))
        reportInventoryDebugCommand(playerSource, commandName, {
            success = false,
            error = Flux.CreateInventoryError('PERSISTENCE_FAILED', 'Inventory test command raised an unexpected error.')
        })
        return
    end
    reportInventoryDebugCommand(playerSource, commandName, result)
end

local function registerInventoryDebugCommands()
    if inventoryDebugCommandsRegistered or not characterDebugEnabled() then
        return
    end
    if not Flux.InventoryService or not Flux.InventoryService.initialized then
        Flux.Logger:Error('Inventory', 'Inventory debug commands were not registered because InventoryService is not ready.')
        return
    end

    RegisterCommand('fluxinventory', function(commandSource)
        local playerSource = tonumber(commandSource)
        runInventoryDebugCommand(playerSource, 'fluxinventory', function()
            local inventory, inventoryError = publicApi.GetInventory(playerSource)
            if not inventory then return { success = false, error = inventoryError } end
            local weight, weightError = publicApi.GetInventoryWeight(playerSource)
            if weight == nil then return { success = false, error = weightError } end
            local slotsUsed, slotsError = publicApi.GetInventorySlotsUsed(playerSource)
            if slotsUsed == nil then return { success = false, error = slotsError } end
            return { success = true, inventory = inventory, weight = weight, slotsUsed = slotsUsed }
        end)
    end, false)

    RegisterCommand('fluxgiveitem', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runInventoryDebugCommand(playerSource, 'fluxgiveitem', function()
            return publicApi.AddItem(playerSource, args[1], args[2], nil, nil, 'debug_command')
        end)
    end, false)

    RegisterCommand('fluxremoveitem', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runInventoryDebugCommand(playerSource, 'fluxremoveitem', function()
            return publicApi.RemoveItem(playerSource, args[1], args[2], nil, 'debug_command')
        end)
    end, false)

    RegisterCommand('fluxmoveitem', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runInventoryDebugCommand(playerSource, 'fluxmoveitem', function()
            return publicApi.MoveInventoryItem(playerSource, args[1], args[2])
        end)
    end, false)

    RegisterCommand('fluxitemcount', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runInventoryDebugCommand(playerSource, 'fluxitemcount', function()
            local count, countError = publicApi.GetItemCount(playerSource, args[1])
            return count ~= nil and { success = true, itemName = args[1], count = count } or { success = false, error = countError }
        end)
    end, false)

    RegisterCommand('fluxhasitem', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runInventoryDebugCommand(playerSource, 'fluxhasitem', function()
            local hasItem, hasItemError = publicApi.HasItem(playerSource, args[1], args[2])
            return hasItemError == nil and { success = true, itemName = args[1], amount = args[2], hasItem = hasItem }
                or { success = false, error = hasItemError }
        end)
    end, false)

    inventoryDebugCommandsRegistered = true
    Flux.Logger:Debug('Inventory', 'Inventory debug commands registered.')
end

local function reportUsableItemDebugCommand(playerSource, commandName, result)
    if result and result.success then
        if commandName == 'fluxusableitems' then
            local items = result.items or {}
            Flux.Logger:Info('UsableItems', ('[TEST] Registered usable items | count: %s'):format(#items))
            for _, itemName in ipairs(items) do
                Flux.Logger:Info('UsableItems', ('[TEST] %s'):format(itemName))
            end
            return
        end
        Flux.Logger:Info('UsableItems', ('[TEST] %s succeeded | source: %s | item: %s | slot: %s | consumed: %s | amount: %s'):format(
            commandName,
            tostring(playerSource),
            tostring(result.itemName),
            tostring(result.slot),
            tostring(result.consumed),
            tostring(result.consumeAmount)
        ))
        return
    end

    local error = result and result.error or Flux.CreateUsableItemError('SERVICE_UNAVAILABLE', 'Usable item test command failed.')
    Flux.Logger:Error('UsableItems', ('Debug command %s failed | source: %s | %s | %s'):format(
        commandName,
        tostring(playerSource),
        tostring(error.code or 'FLX-USE-015'),
        tostring(error.message or 'Unknown usable item error.')
    ))
end

local function runUsableItemDebugCommand(playerSource, commandName, callback)
    Flux.Logger:Debug('UsableItems', ('Debug command %s invoked | source: %s'):format(commandName, tostring(playerSource)))
    if not characterDebugEnabled() then
        reportUsableItemDebugCommand(playerSource, commandName, {
            success = false,
            error = Flux.CreateUsableItemError('SERVICE_UNAVAILABLE', 'Usable item debug commands are disabled.')
        })
        return
    end
    if not Flux.UsableItemService or not Flux.UsableItemService.initialized then
        reportUsableItemDebugCommand(playerSource, commandName, {
            success = false,
            error = Flux.CreateUsableItemError('SERVICE_UNAVAILABLE', 'Usable item service is not ready.')
        })
        return
    end
    local ok, result = pcall(callback)
    if not ok then
        Flux.Logger:Error('UsableItems', ('Debug command %s raised an error | source: %s | %s'):format(commandName, tostring(playerSource), tostring(result)))
        reportUsableItemDebugCommand(playerSource, commandName, {
            success = false,
            error = Flux.CreateUsableItemError('HANDLER_FAILED', 'Usable item test command raised an unexpected error.')
        })
        return
    end
    reportUsableItemDebugCommand(playerSource, commandName, result)
end

local function registerUsableItemDebugCommands()
    if usableItemDebugCommandsRegistered or not characterDebugEnabled() then
        return
    end
    if not Flux.UsableItemService or not Flux.UsableItemService.initialized then
        Flux.Logger:Error('UsableItems', 'Usable item debug commands were not registered because UsableItemService is not ready.')
        return
    end

    RegisterCommand('fluxusableitems', function(commandSource)
        local playerSource = tonumber(commandSource)
        runUsableItemDebugCommand(playerSource, 'fluxusableitems', function()
            local items, itemsError = publicApi.GetRegisteredUsableItems()
            return items and { success = true, items = items } or { success = false, error = itemsError }
        end)
    end, false)

    RegisterCommand('fluxuseitem', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runUsableItemDebugCommand(playerSource, 'fluxuseitem', function()
            return publicApi.UseItem(playerSource, args[1])
        end)
    end, false)

    RegisterCommand('fluxuseitemid', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runUsableItemDebugCommand(playerSource, 'fluxuseitemid', function()
            return publicApi.UseItemById(playerSource, args[1])
        end)
    end, false)

    usableItemDebugCommandsRegistered = true
    Flux.Logger:Debug('UsableItems', 'Usable item debug commands registered.')
end

local function reportContainerDebugCommand(playerSource, commandName, result)
    if result and result.success then
        if commandName == 'fluxcontainerlist' then
            local containers = result.containers or {}
            Flux.Logger:Info('Containers', ('[TEST] Container list | source: %s | count: %s'):format(playerSource, #containers))
            for _, container in ipairs(containers) do
                Flux.Logger:Info('Containers', ('[TEST] %s | %s | slots: %s/%s | weight: %s/%s'):format(container.containerId, container.label or container.name or container.type, container.slotsUsed, container.slots, container.weight, container.maxWeight))
            end
            return
        end
        local container = result.container
        Flux.Logger:Info('Containers', container
            and ('[TEST] %s succeeded | source: %s | container: %s | slots: %s/%s | weight: %s/%s'):format(commandName, playerSource, container.containerId, container.slotsUsed, container.slots, container.weight, container.maxWeight)
            or ('[TEST] %s succeeded | source: %s'):format(commandName, playerSource))
        return
    end
    local error = result and result.error or Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container debug command failed.')
    Flux.Logger:Error('Containers', ('Debug command %s failed | source: %s | %s | %s'):format(commandName, tostring(playerSource), tostring(error.code or 'FLX-CNT-025'), tostring(error.message or 'Unknown container error.')))
end

local function runContainerDebugCommand(playerSource, commandName, callback)
    Flux.Logger:Debug('Containers', ('Debug command %s invoked | source: %s'):format(commandName, tostring(playerSource)))
    if not characterDebugEnabled() then
        reportContainerDebugCommand(playerSource, commandName, { success = false, error = Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container debug commands are disabled.') })
        return
    end
    if not Flux.ContainerService or not Flux.ContainerService.initialized then
        reportContainerDebugCommand(playerSource, commandName, { success = false, error = Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.') })
        return
    end
    local ok, result = pcall(callback)
    if not ok then
        Flux.Logger:Error('Containers', ('Debug command %s raised an error | source: %s | %s'):format(commandName, tostring(playerSource), tostring(result)))
        reportContainerDebugCommand(playerSource, commandName, { success = false, error = Flux.CreateContainerError('TRANSACTION_FAILED', 'Container debug command raised an unexpected error.') })
        return
    end
    reportContainerDebugCommand(playerSource, commandName, result)
end

local function registerContainerDebugCommands()
    if containerDebugCommandsRegistered or not characterDebugEnabled() then return end
    if not Flux.ContainerService or not Flux.ContainerService.initialized then
        Flux.Logger:Error('Containers', 'Container debug commands were not registered because ContainerService is not ready.')
        return
    end

    RegisterCommand('fluxcontainercreate', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runContainerDebugCommand(playerSource, 'fluxcontainercreate', function()
            return publicApi.CreateContainer({
                type = args[1],
                name = args[2],
                label = args[3],
                slots = args[4],
                maxWeight = args[5],
                ownerType = 'resource',
                ownerId = resourceName,
                metadata = { public = true },
                persistent = true
            })
        end)
    end, false)

    RegisterCommand('fluxcontainerlist', function(commandSource)
        local playerSource = tonumber(commandSource)
        runContainerDebugCommand(playerSource, 'fluxcontainerlist', function()
            local containers, containerError = publicApi.GetContainersByOwner('resource', resourceName)
            return containers and { success = true, containers = containers } or { success = false, error = containerError }
        end)
    end, false)

    RegisterCommand('fluxcontainer', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runContainerDebugCommand(playerSource, 'fluxcontainer', function()
            local container, containerError = publicApi.GetContainer(args[1])
            return container and { success = true, container = container } or { success = false, error = containerError }
        end)
    end, false)

    RegisterCommand('fluxcontaineropen', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runContainerDebugCommand(playerSource, 'fluxcontaineropen', function()
            return publicApi.OpenContainer(playerSource, args[1])
        end)
    end, false)

    RegisterCommand('fluxcontainerclose', function(commandSource)
        local playerSource = tonumber(commandSource)
        runContainerDebugCommand(playerSource, 'fluxcontainerclose', function()
            return publicApi.CloseContainer(playerSource)
        end)
    end, false)

    RegisterCommand('fluxcontainergive', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runContainerDebugCommand(playerSource, 'fluxcontainergive', function()
            return publicApi.AddItemToContainer(args[1], args[2], args[3])
        end)
    end, false)

    RegisterCommand('fluxcontainerremove', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runContainerDebugCommand(playerSource, 'fluxcontainerremove', function()
            return publicApi.RemoveItemFromContainer(args[1], args[2], args[3])
        end)
    end, false)

    RegisterCommand('fluxcontainerinventory', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runContainerDebugCommand(playerSource, 'fluxcontainerinventory', function()
            local container, containerError = publicApi.GetContainer(args[1])
            return container and { success = true, container = container } or { success = false, error = containerError }
        end)
    end, false)

    RegisterCommand('fluxdeposit', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runContainerDebugCommand(playerSource, 'fluxdeposit', function()
            return publicApi.TransferPlayerItemToContainer(playerSource, args[2], args[1], args[3])
        end)
    end, false)

    RegisterCommand('fluxwithdraw', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runContainerDebugCommand(playerSource, 'fluxwithdraw', function()
            return publicApi.TransferContainerItemToPlayer(playerSource, args[1], args[2], args[3])
        end)
    end, false)

    RegisterCommand('fluxcontainermove', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        args = args or {}
        runContainerDebugCommand(playerSource, 'fluxcontainermove', function()
            return publicApi.MoveContainerItem(args[1], args[2], args[3])
        end)
    end, false)

    containerDebugCommandsRegistered = true
    Flux.Logger:Debug('Containers', 'Container debug commands registered.')
end

local function registerEventDebugCommands()
    if not characterDebugEnabled() or not Flux.EventService or not Flux.EventService.initialized then
        return
    end
    RegisterCommand('fluxevents', function(commandSource)
        local playerSource = tonumber(commandSource)
        if not playerSource or playerSource <= 0 then
            Flux.Logger:Error('Events', 'Debug command fluxevents requires an in-game player source; console source 0 is not permitted.')
            return
        end
        Flux.Logger:Debug('Events', ('Debug command fluxevents invoked | source: %s'):format(playerSource))
        for key, eventName in pairs(Flux.Events or {}) do
            Flux.Logger:Info('Events', ('[TEST] %s | %s listener(s)'):format(key, Flux.EventService:GetListenerCount(eventName)))
        end
    end, false)

    RegisterCommand('fluxcallbacktest', function(commandSource, args)
        local playerSource = tonumber(commandSource)
        if not playerSource or playerSource <= 0 then
            Flux.Logger:Error('Callbacks', 'Debug command fluxcallbacktest requires an in-game player source; console source 0 is not permitted.')
            return
        end
        args = args or {}
        local callbackName = args[1] or 'flux:getPlayer'
        local allowedCallbacks = {
            ['flux:getPlayer'] = true,
            ['flux:getItem'] = true,
            ['flux:getItems'] = true,
            ['flux:getItemsByCategory'] = true,
            ['flux:getInventory'] = true,
            ['flux:getInventoryWeight'] = true,
            ['flux:getItemCount'] = true,
            ['flux:hasItem'] = true,
            ['flux:getContainer'] = true,
            ['flux:getContainerInventory'] = true,
            ['flux:getContainerWeight'] = true,
            ['flux:getContainerViewers'] = true
        }
        if not allowedCallbacks[callbackName] then
            Flux.Logger:Error('Callbacks', ('[TEST] %s failed | source: %s | FLX-CBK-003 | Callback is not enabled for this debug command.'):format(tostring(callbackName), playerSource))
            return
        end
        Flux.Logger:Debug('Callbacks', ('Debug command fluxcallbacktest invoked | callback: %s | source: %s'):format(callbackName, playerSource))
        local result = Flux.CallbackService:ExecuteCallback(callbackName, playerSource, table.unpack(args, 2))
        if result.success then
            if callbackName == 'flux:getContainerViewers' then
                local viewers = type(result.data) == 'table' and result.data or {}
                local sourceIsViewer = false
                for _, viewerSource in ipairs(viewers) do
                    if tonumber(viewerSource) == playerSource then
                        sourceIsViewer = true
                        break
                    end
                end
                Flux.Logger:Info('Callbacks', ('[TEST] %s succeeded | source: %s | container: %s | viewers: %s | sourceIsViewer: %s'):format(
                    callbackName,
                    playerSource,
                    tostring(args[2] or 'missing'),
                    #viewers,
                    sourceIsViewer and 'true' or 'false'
                ))
            else
                Flux.Logger:Info('Callbacks', ('[TEST] %s succeeded | source: %s | data: %s'):format(callbackName, playerSource, tostring(result.data ~= nil)))
            end
        else
            local error = result.error or {}
            Flux.Logger:Error('Callbacks', ('[TEST] %s failed | source: %s | %s | %s'):format(callbackName, playerSource, tostring(error.code), tostring(error.message)))
        end
    end, false)
    Flux.Logger:Debug('Events', 'Event and callback debug commands registered.')
end

AddEventHandler('onResourceStart', function(startedResource)
    if startedResource ~= resourceName then
        return
    end

    local started, reason = Flux.Bootstrap:Start()
    if not started and Flux.Logger then
        Flux.Logger:Error('Bootstrap', reason)
    elseif started then
        registerCharacterDebugCommands()
        registerPlayerStateDebugCommands()
        registerMoneyDebugCommands()
        registerJobDebugCommands()
        registerPermissionDebugCommands()
        registerGroupDebugCommands()
        registerItemDebugCommands()
        registerInventoryDebugCommands()
        registerUsableItemDebugCommands()
        registerContainerDebugCommands()
        registerEventDebugCommands()
    end
end)

AddEventHandler('playerJoining', function(oldId)
    -- playerJoining is the first lifecycle event with the player's final
    -- server NetID. oldId is the temporary NetID from playerConnecting.
    local playerSource = tonumber(source)
    local temporarySource = tonumber(oldId)
    if not playerSource or playerSource <= 0 then
        Flux.Logger:Error('Account', 'Final playerJoining source is invalid; authentication binding aborted.')
        return
    end

    local function rejectJoinedPlayer(error)
        local code = error and error.code or 'FLX-ACC-008'
        local reason = error and error.message or 'Final account/session binding failed.'
        Flux.Logger:Error('Account', ('Final connection binding rejected: %s | %s'):format(code, reason))

        if Flux.SessionService and Flux.SessionService.initialized then
            Flux.SessionService:EndForSource(playerSource, 'connection_binding_failed')
        end
        if Flux.AccountService and Flux.AccountService.initialized then
            Flux.AccountService:UnloadSource(playerSource, 'connection_binding_failed')
        end
        DropPlayer(playerSource, ('Flux authentication failed (%s): %s'):format(code, reason))
    end

    Flux.Logger:Debug('Account', ('playerJoining captured final source: %s | temporary source: %s'):format(playerSource, temporarySource or 'unknown'))
    if not Flux.Functions.IsReady() or not Flux.AccountService or not Flux.AccountService.initialized then
        rejectJoinedPlayer({
            code = 'FLX-ACC-001',
            message = 'Account service is not ready for final source binding.'
        })
        return
    end

    local resolved, result = pcall(Flux.AccountService.ResolveOrCreateForSource, Flux.AccountService, playerSource)
    if not resolved then
        rejectJoinedPlayer({
            code = 'FLX-ACC-008',
            message = ('Final account resolution raised an unexpected server error: %s'):format(tostring(result))
        })
        return
    end
    if type(result) ~= 'table' or not result.success or type(result.account) ~= 'table' then
        rejectJoinedPlayer(result and result.error or {
            code = 'FLX-ACC-008',
            message = 'Final account resolution returned an invalid result.'
        })
        return
    end

    if not Flux.SessionService or not Flux.SessionService.initialized then
        rejectJoinedPlayer({
            code = 'FLX-SES-006',
            message = 'Session service is not ready for final source binding.'
        })
        return
    end

    local sessionResolved, sessionResult = pcall(Flux.SessionService.StartForSource, Flux.SessionService, playerSource, result.account)
    if not sessionResolved then
        rejectJoinedPlayer({
            code = 'FLX-SES-004',
            message = ('Final session creation raised an unexpected server error: %s'):format(tostring(sessionResult))
        })
        return
    end
    if type(sessionResult) ~= 'table' or not sessionResult.success or type(sessionResult.session) ~= 'table' then
        rejectJoinedPlayer(sessionResult and sessionResult.error or {
            code = 'FLX-SES-004',
            message = 'Final session creation returned an invalid result.'
        })
        return
    end

    TriggerClientEvent('flux:client:coreReady', playerSource, {
        version = Flux.Version.version,
        apiVersion = Flux.Version.apiVersion,
        state = Flux.Functions.GetState()
    })
end)

AddEventHandler('playerConnecting', function(_, _, deferrals)
    -- This is deliberately captured before defer/Wait. Cfx provides a
    -- temporary NetID here, so it is valid only for pre-connection checks.
    local playerSource = tonumber(source)
    if not playerSource or playerSource <= 0 then
        deferrals.defer()
        Wait(0)
        deferrals.done('Flux authentication failed (FLX-ACC-008): Invalid temporary connection source.')
        return
    end

    deferrals.defer()
    Wait(0)

    local function rejectConnection(error)
        local accountService = Flux.AccountService
        if Flux.SessionService and Flux.SessionService.initialized then
            Flux.SessionService:EndForSource(playerSource, 'connection_rejected')
        end
        if accountService and accountService.ClearSourceMapping then
            accountService:ClearSourceMapping(playerSource)
        end

        local code = error and error.code or 'FLX-ACC-008'
        local reason = error and error.message or 'Unexpected account authentication failure.'
        Flux.Logger:Error('Account', ('Connection rejected: %s | %s'):format(code, reason))
        deferrals.done(('Flux authentication failed (%s): %s'):format(code, reason))
    end

    Flux.Logger:Debug('Account', ('playerConnecting captured temporary source: %s'):format(playerSource))

    if not Flux.AccountService or not Flux.AccountService.initialized or not Flux.AccountService.ResolveOrCreateForSource then
        rejectConnection({
            code = 'FLX-ACC-001',
            message = 'Account service is not initialized.'
        })
        return
    end

    deferrals.update('Validating Flux account...')
    local resolved, result = pcall(Flux.AccountService.ResolveOrCreateForSource, Flux.AccountService, playerSource, {
        deferRuntimeBinding = true
    })
    if not resolved then
        rejectConnection({
            code = 'FLX-ACC-008',
            message = ('Account resolution raised an unexpected server error: %s'):format(tostring(result))
        })
        return
    end
    if type(result) ~= 'table' or not result.success or type(result.account) ~= 'table' then
        rejectConnection(result and result.error or {
            code = 'FLX-ACC-008',
            message = 'Account resolution returned an invalid result.'
        })
        return
    end

    Flux.Logger:Debug('Account', ('Temporary account validation succeeded for source %s, account %s'):format(playerSource, result.account.accountId))
    deferrals.done()
    return
end)

AddEventHandler('playerDropped', function(reason)
    local playerSource = tonumber(source) or source
    local dropReason = reason or 'disconnect'
    Flux.Logger:Debug('Session', ('playerDropped received | source: %s | reason: %s'):format(playerSource, tostring(dropReason)))

    if Flux.PlayerService and Flux.PlayerService.initialized then
        local destroyed, playerResult = pcall(Flux.PlayerService.DestroyForSource, Flux.PlayerService, playerSource, dropReason)
        if not destroyed then
            Flux.Logger:Error('Player', ('playerDropped runtime cleanup raised an error | source: %s | reason: %s'):format(playerSource, tostring(playerResult)))
        elseif type(playerResult) == 'table' and not playerResult.success then
            local error = playerResult.error or {}
            if error.type ~= 'PLAYER_NOT_FOUND' then
                Flux.Logger:Error('Player', ('playerDropped runtime cleanup failed: %s | %s'):format(error.code or 'FLX-PLY-011', error.message or 'Unknown player runtime cleanup failure.'))
            end
        end
    else
        Flux.Logger:Error('Player', ('playerDropped runtime cleanup skipped: service unavailable | source: %s'):format(playerSource))
    end

    -- Preserve the selected character on the ended session as audit history,
    -- while always releasing the runtime selection before session/account cleanup.
    if Flux.CharacterService and Flux.CharacterService.initialized then
        local deselected, characterResult = pcall(Flux.CharacterService.DeselectForSource, Flux.CharacterService, playerSource, dropReason)
        if not deselected then
            Flux.Logger:Error('Character', ('playerDropped character cleanup raised an error | source: %s | reason: %s'):format(playerSource, tostring(characterResult)))
        elseif type(characterResult) == 'table' and not characterResult.success then
            local error = characterResult.error or {}
            Flux.Logger:Error('Character', ('playerDropped character cleanup failed: %s | %s'):format(error.code or 'FLX-CHR-015', error.message or 'Unknown character cleanup failure.'))
        end
    else
        Flux.Logger:Error('Character', ('playerDropped character cleanup skipped: service unavailable | source: %s'):format(playerSource))
    end

    if Flux.SessionService and Flux.SessionService.initialized then
        local ended, sessionResult = pcall(Flux.SessionService.EndForSource, Flux.SessionService, playerSource, dropReason)
        if not ended then
            Flux.Logger:Error('Session', ('playerDropped session cleanup raised an error | source: %s | reason: %s'):format(playerSource, tostring(sessionResult)))
        elseif type(sessionResult) == 'table' and not sessionResult.success then
            local error = sessionResult.error or {}
            Flux.Logger:Error('Session', ('playerDropped session cleanup failed: %s | %s'):format(error.code or 'FLX-SES-004', error.message or 'Unknown session cleanup failure.'))
        end
    else
        Flux.Logger:Error('Session', ('playerDropped session cleanup skipped: service unavailable | source: %s'):format(playerSource))
    end

    -- Account cleanup is intentionally independent from session persistence.
    if Flux.AccountService and Flux.AccountService.initialized then
        local unloaded, accountResult = pcall(Flux.AccountService.UnloadSource, Flux.AccountService, playerSource, dropReason)
        if not unloaded then
            Flux.Logger:Error('Account', ('playerDropped account cleanup raised an error | source: %s | reason: %s'):format(playerSource, tostring(accountResult)))
        end
    else
        Flux.Logger:Error('Account', ('playerDropped account cleanup skipped: service unavailable | source: %s'):format(playerSource))
    end
end)

AddEventHandler('onResourceStop', function(stoppedResource)
    if stoppedResource == resourceName then
        Flux.Bootstrap:Stop()
    end
end)
