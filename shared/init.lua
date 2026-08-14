Flux = Flux or {}

Flux.Functions = Flux.Functions or {}
Flux.Services = Flux.Services or {}
Flux.Modules = Flux.Modules or {}
Flux.Health = Flux.Health or {}
Flux.State = Flux.State or {
    current = Flux.Constants.CoreStates.BOOTING,
    changedAt = nil
}

local function copyTable(source)
    local copy = {}

    for key, value in pairs(source or {}) do
        if type(value) == 'table' then
            copy[key] = copyTable(value)
        else
            copy[key] = value
        end
    end

    return copy
end

function Flux.Functions.CopyTable(source)
    return copyTable(source)
end

function Flux.Functions.GetResourceName()
    return GetCurrentResourceName()
end

function Flux.Functions.IsCoreResource()
    return GetCurrentResourceName() == Flux.Constants.ResourceName
end

function Flux.Functions.SetState(state)
    Flux.State.current = state
    Flux.State.changedAt = os.time()
end

function Flux.Functions.GetState()
    return Flux.State.current
end

function Flux.Functions.IsReady()
    return Flux.State.current == Flux.Constants.CoreStates.READY
end

function Flux.Functions.CreatePublicApi()
    return {
        Events = copyTable(Flux.Events or {}),
        GetVersion = function()
            return copyTable(Flux.Version)
        end,
        GetConfig = function()
            return copyTable(Flux.Config)
        end,
        GetState = function()
            return Flux.Functions.GetState()
        end,
        IsReady = function()
            return Flux.Functions.IsReady()
        end,
        GetHealth = function()
            if not Flux.Health.GetSnapshot then
                return nil
            end

            return Flux.Health:GetSnapshot()
        end,
        GetDatabaseHealth = function()
            if not Flux.Database or not Flux.Database.GetHealth then
                return nil
            end

            return Flux.Database:GetHealth()
        end,
        GetDatabaseDiagnostics = function()
            if not Flux.Database or not Flux.Database.GetDiagnostics then
                return nil
            end

            return Flux.Database:GetDiagnostics()
        end,
        GetAccountBySource = function(source)
            if not Flux.AccountService or not Flux.AccountService.GetPublicBySource then
                return nil
            end

            return Flux.AccountService:GetPublicBySource(source)
        end,
        GetAccountId = function(source)
            if not Flux.AccountService or not Flux.AccountService.GetAccountIdBySource then
                return nil
            end

            return Flux.AccountService:GetAccountIdBySource(source)
        end,
        IsAccountLoaded = function(source)
            return Flux.AccountService ~= nil and Flux.AccountService:IsLoaded(source) or false
        end,
        GetSessionBySource = function(source)
            if not Flux.SessionService or not Flux.SessionService.GetPublicBySource then
                return nil
            end

            return Flux.SessionService:GetPublicBySource(source)
        end,
        GetSessionId = function(source)
            if not Flux.SessionService or not Flux.SessionService.GetSessionIdBySource then
                return nil
            end

            return Flux.SessionService:GetSessionIdBySource(source)
        end,
        GetCharacterBySource = function(source)
            if not Flux.CharacterService or not Flux.CharacterService.GetPublicBySource then
                return nil
            end

            return Flux.CharacterService:GetPublicBySource(source)
        end,
        GetCharacterId = function(source)
            if not Flux.CharacterService or not Flux.CharacterService.GetCharacterIdBySource then
                return nil
            end

            return Flux.CharacterService:GetCharacterIdBySource(source)
        end,
        IsCharacterSelected = function(source)
            return Flux.CharacterService ~= nil and Flux.CharacterService:IsCharacterSelected(source) or false
        end,
        GetCharacters = function(source)
            if not Flux.CharacterService or not Flux.CharacterService.GetCharactersForSource then
                return nil
            end

            local result = Flux.CharacterService:GetCharactersForSource(source)
            if not result.success then
                return nil
            end

            local characters = {}
            for _, character in ipairs(result.characters or {}) do
                characters[#characters + 1] = Flux.CharacterService:_ToPublic(character)
            end
            return characters
        end,
        GetPlayer = function(source)
            if not Flux.PlayerService or not Flux.PlayerService.GetPublicBySource then
                return nil
            end

            return Flux.PlayerService:GetPublicBySource(source)
        end,
        GetPlayerByCharacterId = function(characterId)
            if not Flux.PlayerService or not Flux.PlayerService.GetPublicByCharacterId then
                return nil
            end

            return Flux.PlayerService:GetPublicByCharacterId(characterId)
        end,
        GetPlayerMetadata = function(source, key)
            if not Flux.PlayerService or not Flux.PlayerService.GetMetadataBySource then
                return nil
            end

            return Flux.PlayerService:GetMetadataBySource(source, key)
        end,
        IsPlayerLoaded = function(source)
            return Flux.PlayerService ~= nil and Flux.PlayerService:Exists(source) or false
        end,
        GetMoney = function(source, moneyType)
            if not Flux.MoneyService or not Flux.MoneyService.GetMoney then
                return nil
            end

            local result = Flux.MoneyService:GetMoney(source, moneyType)
            if not result.success then
                return nil, copyTable(result.error)
            end
            return result.money
        end,
        GetMoneyBalances = function(source)
            if not Flux.MoneyService or not Flux.MoneyService.GetMoneyBalances then
                return nil
            end

            local result = Flux.MoneyService:GetMoneyBalances(source)
            if not result.success then
                return nil, copyTable(result.error)
            end
            return copyTable(result.money)
        end,
        AddMoney = function(source, moneyType, amount, reason)
            if not Flux.MoneyService or not Flux.MoneyService.AddMoney then
                return { success = false, error = Flux.CreateMoneyError('SERVICE_NOT_READY', 'Money service is not ready.') }
            end
            return copyTable(Flux.MoneyService:AddMoney(source, moneyType, amount, reason))
        end,
        RemoveMoney = function(source, moneyType, amount, reason)
            if not Flux.MoneyService or not Flux.MoneyService.RemoveMoney then
                return { success = false, error = Flux.CreateMoneyError('SERVICE_NOT_READY', 'Money service is not ready.') }
            end
            return copyTable(Flux.MoneyService:RemoveMoney(source, moneyType, amount, reason))
        end,
        SetMoney = function(source, moneyType, amount, reason)
            if not Flux.MoneyService or not Flux.MoneyService.SetMoney then
                return { success = false, error = Flux.CreateMoneyError('SERVICE_NOT_READY', 'Money service is not ready.') }
            end
            return copyTable(Flux.MoneyService:SetMoney(source, moneyType, amount, reason))
        end,
        GetJob = function(source)
            if not Flux.JobService or not Flux.JobService.GetJob then
                return nil
            end
            local result = Flux.JobService:GetJob(source)
            if not result.success then
                return nil, copyTable(result.error)
            end
            return copyTable(result.job)
        end,
        GetJobs = function(source)
            if not Flux.JobService or not Flux.JobService.GetJobs then
                return nil
            end
            local result = Flux.JobService:GetJobs(source)
            if not result.success then
                return nil, copyTable(result.error)
            end
            return copyTable(result.jobs)
        end,
        HasJob = function(source, jobName)
            if not Flux.JobService or not Flux.JobService.HasJob then
                return false, Flux.CreateJobError('SERVICE_NOT_READY', 'Job service is not ready.')
            end
            local result = Flux.JobService:HasJob(source, jobName)
            if not result.success then
                return false, copyTable(result.error)
            end
            return result.hasJob
        end,
        HasJobGrade = function(source, jobName, minimumGrade)
            if not Flux.JobService or not Flux.JobService.HasJobGrade then
                return false, Flux.CreateJobError('SERVICE_NOT_READY', 'Job service is not ready.')
            end
            local result = Flux.JobService:HasJobGrade(source, jobName, minimumGrade)
            if not result.success then
                return false, copyTable(result.error)
            end
            return result.hasJobGrade
        end,
        SetPrimaryJob = function(source, jobName)
            if not Flux.JobService or not Flux.JobService.SetPrimaryJob then
                return { success = false, error = Flux.CreateJobError('SERVICE_NOT_READY', 'Job service is not ready.') }
            end
            return copyTable(Flux.JobService:SetPrimaryJob(source, jobName))
        end,
        AddJob = function(source, jobName, grade)
            if not Flux.JobService or not Flux.JobService.AddJob then
                return { success = false, error = Flux.CreateJobError('SERVICE_NOT_READY', 'Job service is not ready.') }
            end
            return copyTable(Flux.JobService:AddJob(source, jobName, grade))
        end,
        RemoveJob = function(source, jobName)
            if not Flux.JobService or not Flux.JobService.RemoveJob then
                return { success = false, error = Flux.CreateJobError('SERVICE_NOT_READY', 'Job service is not ready.') }
            end
            return copyTable(Flux.JobService:RemoveJob(source, jobName))
        end,
        SetJobGrade = function(source, jobName, grade)
            if not Flux.JobService or not Flux.JobService.SetJobGrade then
                return { success = false, error = Flux.CreateJobError('SERVICE_NOT_READY', 'Job service is not ready.') }
            end
            return copyTable(Flux.JobService:SetJobGrade(source, jobName, grade))
        end,
        SetDuty = function(source, state)
            if not Flux.JobService or not Flux.JobService.SetDuty then
                return { success = false, error = Flux.CreateJobError('SERVICE_NOT_READY', 'Job service is not ready.') }
            end
            return copyTable(Flux.JobService:SetDuty(source, state))
        end,
        SetJobDuty = function(source, jobName, state)
            if not Flux.JobService or not Flux.JobService.SetJobDuty then
                return { success = false, error = Flux.CreateJobError('SERVICE_NOT_READY', 'Job service is not ready.') }
            end
            return copyTable(Flux.JobService:SetJobDuty(source, jobName, state))
        end,
        IsOnDuty = function(source, jobName)
            if not Flux.JobService or not Flux.JobService.IsOnDuty then
                return false, Flux.CreateJobError('SERVICE_NOT_READY', 'Job service is not ready.')
            end
            local result = Flux.JobService:IsOnDuty(source, jobName)
            if not result.success then
                return false, copyTable(result.error)
            end
            return result.onDuty
        end,
        HasPermission = function(source, permission)
            if not Flux.PermissionService or not Flux.PermissionService.HasPermission then
                return false, Flux.CreatePermissionError('SERVICE_UNAVAILABLE', 'Permission service is not ready.')
            end
            local result = Flux.PermissionService:HasPermission(source, permission)
            if not result.success then
                return false, copyTable(result.error)
            end
            return result.hasPermission
        end,
        HasAnyPermission = function(source, permissions)
            if not Flux.PermissionService or not Flux.PermissionService.HasAnyPermission then
                return false, Flux.CreatePermissionError('SERVICE_UNAVAILABLE', 'Permission service is not ready.')
            end
            local result = Flux.PermissionService:HasAnyPermission(source, permissions)
            if not result.success then
                return false, copyTable(result.error)
            end
            return result.hasAnyPermission
        end,
        HasAllPermissions = function(source, permissions)
            if not Flux.PermissionService or not Flux.PermissionService.HasAllPermissions then
                return false, Flux.CreatePermissionError('SERVICE_UNAVAILABLE', 'Permission service is not ready.')
            end
            local result = Flux.PermissionService:HasAllPermissions(source, permissions)
            if not result.success then
                return false, copyTable(result.error)
            end
            return result.hasAllPermissions
        end,
        GetPermissions = function(source)
            if not Flux.PermissionService or not Flux.PermissionService.GetPermissions then
                return nil, Flux.CreatePermissionError('SERVICE_UNAVAILABLE', 'Permission service is not ready.')
            end
            local result = Flux.PermissionService:GetPermissions(source)
            if not result.success then
                return nil, copyTable(result.error)
            end
            return copyTable(result.permissions)
        end,
        GrantCharacterPermission = function(source, permission, reason)
            if not Flux.PermissionService or not Flux.PermissionService.GrantCharacterPermission then
                return { success = false, error = Flux.CreatePermissionError('SERVICE_UNAVAILABLE', 'Permission service is not ready.') }
            end
            return copyTable(Flux.PermissionService:GrantCharacterPermission(source, permission, reason))
        end,
        DenyCharacterPermission = function(source, permission, reason)
            if not Flux.PermissionService or not Flux.PermissionService.DenyCharacterPermission then
                return { success = false, error = Flux.CreatePermissionError('SERVICE_UNAVAILABLE', 'Permission service is not ready.') }
            end
            return copyTable(Flux.PermissionService:DenyCharacterPermission(source, permission, reason))
        end,
        RemoveCharacterPermissionOverride = function(source, permission)
            if not Flux.PermissionService or not Flux.PermissionService.RemoveCharacterPermissionOverride then
                return { success = false, error = Flux.CreatePermissionError('SERVICE_UNAVAILABLE', 'Permission service is not ready.') }
            end
            return copyTable(Flux.PermissionService:RemoveCharacterPermissionOverride(source, permission))
        end,
        GrantRuntimePermission = function(source, permission)
            if not Flux.PermissionService or not Flux.PermissionService.GrantRuntimePermission then
                return { success = false, error = Flux.CreatePermissionError('SERVICE_UNAVAILABLE', 'Permission service is not ready.') }
            end
            return copyTable(Flux.PermissionService:GrantRuntimePermission(source, permission))
        end,
        DenyRuntimePermission = function(source, permission)
            if not Flux.PermissionService or not Flux.PermissionService.DenyRuntimePermission then
                return { success = false, error = Flux.CreatePermissionError('SERVICE_UNAVAILABLE', 'Permission service is not ready.') }
            end
            return copyTable(Flux.PermissionService:DenyRuntimePermission(source, permission))
        end,
        RemoveRuntimePermission = function(source, permission)
            if not Flux.PermissionService or not Flux.PermissionService.RemoveRuntimePermission then
                return { success = false, error = Flux.CreatePermissionError('SERVICE_UNAVAILABLE', 'Permission service is not ready.') }
            end
            return copyTable(Flux.PermissionService:RemoveRuntimePermission(source, permission))
        end,
        GetGroup = function(source)
            if not Flux.GroupService or not Flux.GroupService.GetGroup then
                return nil, Flux.CreateGroupError('SERVICE_UNAVAILABLE', 'Group service is not ready.')
            end
            local result = Flux.GroupService:GetGroup(source)
            if not result.success then
                return nil, copyTable(result.error)
            end
            if not result.group then
                return nil
            end
            return copyTable(result.group)
        end,
        GetGroups = function(source)
            if not Flux.GroupService or not Flux.GroupService.GetGroups then
                return nil, Flux.CreateGroupError('SERVICE_UNAVAILABLE', 'Group service is not ready.')
            end
            local result = Flux.GroupService:GetGroups(source)
            if not result.success then
                return nil, copyTable(result.error)
            end
            return copyTable(result.groups)
        end,
        HasGroup = function(source, group)
            if not Flux.GroupService or not Flux.GroupService.HasGroup then
                return false, Flux.CreateGroupError('SERVICE_UNAVAILABLE', 'Group service is not ready.')
            end
            local result = Flux.GroupService:HasGroup(source, group)
            if not result.success then
                return false, copyTable(result.error)
            end
            return result.hasGroup
        end,
        HasGroupRank = function(source, group, minimumRank)
            if not Flux.GroupService or not Flux.GroupService.HasGroupRank then
                return false, Flux.CreateGroupError('SERVICE_UNAVAILABLE', 'Group service is not ready.')
            end
            local result = Flux.GroupService:HasGroupRank(source, group, minimumRank)
            if not result.success then
                return false, copyTable(result.error)
            end
            return result.hasGroupRank
        end,
        AddPlayerToGroup = function(source, group, rank)
            if not Flux.GroupService or not Flux.GroupService.AddPlayerToGroup then
                return { success = false, error = Flux.CreateGroupError('SERVICE_UNAVAILABLE', 'Group service is not ready.') }
            end
            return copyTable(Flux.GroupService:AddPlayerToGroup(source, group, rank))
        end,
        RemovePlayerFromGroup = function(source, group)
            if not Flux.GroupService or not Flux.GroupService.RemovePlayerFromGroup then
                return { success = false, error = Flux.CreateGroupError('SERVICE_UNAVAILABLE', 'Group service is not ready.') }
            end
            return copyTable(Flux.GroupService:RemovePlayerFromGroup(source, group))
        end,
        SetGroupRank = function(source, group, rank)
            if not Flux.GroupService or not Flux.GroupService.SetGroupRank then
                return { success = false, error = Flux.CreateGroupError('SERVICE_UNAVAILABLE', 'Group service is not ready.') }
            end
            return copyTable(Flux.GroupService:SetGroupRank(source, group, rank))
        end,
        SetPrimaryGroup = function(source, group)
            if not Flux.GroupService or not Flux.GroupService.SetPrimaryGroup then
                return { success = false, error = Flux.CreateGroupError('SERVICE_UNAVAILABLE', 'Group service is not ready.') }
            end
            return copyTable(Flux.GroupService:SetPrimaryGroup(source, group))
        end,
        CreateGroup = function(name, label, groupType)
            if not Flux.GroupService or not Flux.GroupService.CreateGroup then
                return { success = false, error = Flux.CreateGroupError('SERVICE_UNAVAILABLE', 'Group service is not ready.') }
            end
            return copyTable(Flux.GroupService:CreateGroup(name, label, groupType))
        end,
        DeleteGroup = function(group)
            if not Flux.GroupService or not Flux.GroupService.DeleteGroup then
                return { success = false, error = Flux.CreateGroupError('SERVICE_UNAVAILABLE', 'Group service is not ready.') }
            end
            return copyTable(Flux.GroupService:DeleteGroup(group))
        end,
        GetGroupById = function(groupId)
            if not Flux.GroupService or not Flux.GroupService.GetGroupById then
                return nil, Flux.CreateGroupError('SERVICE_UNAVAILABLE', 'Group service is not ready.')
            end
            local result = Flux.GroupService:GetGroupById(groupId)
            if not result.success then
                return nil, copyTable(result.error)
            end
            return copyTable(result.group)
        end,
        GetGroupByName = function(name)
            if not Flux.GroupService or not Flux.GroupService.GetGroupByName then
                return nil, Flux.CreateGroupError('SERVICE_UNAVAILABLE', 'Group service is not ready.')
            end
            local result = Flux.GroupService:GetGroupByName(name)
            if not result.success then
                return nil, copyTable(result.error)
            end
            return copyTable(result.group)
        end,
        GetItem = function(itemName)
            if not Flux.ItemService or not Flux.ItemService.GetItem then
                return nil, Flux.CreateItemError('SERVICE_UNAVAILABLE', 'Item service is not ready.')
            end
            local result = Flux.ItemService:GetItem(itemName)
            if not result.success then
                return nil, copyTable(result.error)
            end
            return copyTable(result.item)
        end,
        GetItems = function()
            if not Flux.ItemService or not Flux.ItemService.GetItems then
                return nil, Flux.CreateItemError('SERVICE_UNAVAILABLE', 'Item service is not ready.')
            end
            local result = Flux.ItemService:GetItems()
            if not result.success then
                return nil, copyTable(result.error)
            end
            return copyTable(result.items)
        end,
        ItemExists = function(itemName)
            if not Flux.ItemService or not Flux.ItemService.Exists then
                return false, Flux.CreateItemError('SERVICE_UNAVAILABLE', 'Item service is not ready.')
            end
            local result = Flux.ItemService:Exists(itemName)
            if not result.success then
                return false, copyTable(result.error)
            end
            return result.exists
        end,
        GetItemsByCategory = function(category)
            if not Flux.ItemService or not Flux.ItemService.GetByCategory then
                return nil, Flux.CreateItemError('SERVICE_UNAVAILABLE', 'Item service is not ready.')
            end
            local result = Flux.ItemService:GetByCategory(category)
            if not result.success then
                return nil, copyTable(result.error)
            end
            return copyTable(result.items)
        end,
        -- Stage 13 exposed GetItemCount() as the immutable registry count.
        -- Keep that zero-argument form while Stage 14 uses the documented
        -- source-first form to count items owned by an active player runtime.
        GetItemCount = function(source, itemName, metadata)
            if source == nil and itemName == nil then
                if not Flux.ItemService or not Flux.ItemService.GetCount then
                    return nil, Flux.CreateItemError('SERVICE_UNAVAILABLE', 'Item service is not ready.')
                end
                local registryResult = Flux.ItemService:GetCount()
                if not registryResult.success then
                    return nil, copyTable(registryResult.error)
                end
                return registryResult.count
            end
            if not Flux.InventoryService or not Flux.InventoryService.GetItemCount then
                return nil, Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Inventory service is not ready.')
            end
            local result = Flux.InventoryService:GetItemCount(source, itemName, metadata)
            if not result.success then
                return nil, copyTable(result.error)
            end
            return result.count
        end,
        GetInventory = function(source)
            if not Flux.InventoryService or not Flux.InventoryService.GetInventory then
                return nil, Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Inventory service is not ready.')
            end
            local result = Flux.InventoryService:GetInventory(source)
            if not result.success then
                return nil, copyTable(result.error)
            end
            return copyTable(result.inventory)
        end,
        GetInventoryItem = function(source, slot)
            if not Flux.InventoryService or not Flux.InventoryService.GetInventoryItem then
                return nil, Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Inventory service is not ready.')
            end
            local result = Flux.InventoryService:GetInventoryItem(source, slot)
            if not result.success then
                return nil, copyTable(result.error)
            end
            return copyTable(result.item)
        end,
        GetInventoryItemById = function(source, inventoryItemId)
            if not Flux.InventoryService or not Flux.InventoryService.GetInventoryItemById then
                return nil, Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Inventory service is not ready.')
            end
            local result = Flux.InventoryService:GetInventoryItemById(source, inventoryItemId)
            if not result.success then
                return nil, copyTable(result.error)
            end
            return copyTable(result.item)
        end,
        GetInventoryWeight = function(source)
            if not Flux.InventoryService or not Flux.InventoryService.GetInventoryWeight then
                return nil, Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Inventory service is not ready.')
            end
            local result = Flux.InventoryService:GetInventoryWeight(source)
            if not result.success then
                return nil, copyTable(result.error)
            end
            return result.weight
        end,
        GetInventorySlotsUsed = function(source)
            if not Flux.InventoryService or not Flux.InventoryService.GetInventorySlotsUsed then
                return nil, Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Inventory service is not ready.')
            end
            local result = Flux.InventoryService:GetInventorySlotsUsed(source)
            if not result.success then
                return nil, copyTable(result.error)
            end
            return result.slotsUsed
        end,
        CanCarryItem = function(source, itemName, amount, metadata)
            if not Flux.InventoryService or not Flux.InventoryService.CanCarryItem then
                return false, Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Inventory service is not ready.')
            end
            local result = Flux.InventoryService:CanCarryItem(source, itemName, amount, metadata)
            if not result.success then
                return false, copyTable(result.error)
            end
            return result.canCarry, result.reason and copyTable(result.reason) or nil
        end,
        HasItem = function(source, itemName, amount, metadata)
            if not Flux.InventoryService or not Flux.InventoryService.HasItem then
                return false, Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Inventory service is not ready.')
            end
            local result = Flux.InventoryService:HasItem(source, itemName, amount, metadata)
            if not result.success then
                return false, copyTable(result.error)
            end
            return result.hasItem
        end,
        AddItem = function(source, itemName, amount, metadata, slot, reason)
            if not Flux.InventoryService or not Flux.InventoryService.AddItem then
                return { success = false, error = Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Inventory service is not ready.') }
            end
            return copyTable(Flux.InventoryService:AddItem(source, itemName, amount, metadata, slot, reason))
        end,
        RemoveItem = function(source, itemName, amount, metadata, reason)
            if not Flux.InventoryService or not Flux.InventoryService.RemoveItem then
                return { success = false, error = Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Inventory service is not ready.') }
            end
            return copyTable(Flux.InventoryService:RemoveItem(source, itemName, amount, metadata, reason))
        end,
        RemoveItemBySlot = function(source, slot, amount, reason)
            if not Flux.InventoryService or not Flux.InventoryService.RemoveItemBySlot then
                return { success = false, error = Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Inventory service is not ready.') }
            end
            return copyTable(Flux.InventoryService:RemoveItemBySlot(source, slot, amount, reason))
        end,
        RemoveItemById = function(source, inventoryItemId, amount, reason)
            if not Flux.InventoryService or not Flux.InventoryService.RemoveItemById then
                return { success = false, error = Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Inventory service is not ready.') }
            end
            return copyTable(Flux.InventoryService:RemoveItemById(source, inventoryItemId, amount, reason))
        end,
        MoveInventoryItem = function(source, fromSlot, toSlot)
            if not Flux.InventoryService or not Flux.InventoryService.MoveInventoryItem then
                return { success = false, error = Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Inventory service is not ready.') }
            end
            return copyTable(Flux.InventoryService:MoveInventoryItem(source, fromSlot, toSlot))
        end,
        CreateContainer = function(data)
            if not Flux.ContainerService or not Flux.ContainerService.CreateContainer then
                return { success = false, error = Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.') }
            end
            return copyTable(Flux.ContainerService:CreateContainer(data))
        end,
        DeleteContainer = function(containerId)
            if not Flux.ContainerService or not Flux.ContainerService.DeleteContainer then
                return { success = false, error = Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.') }
            end
            return copyTable(Flux.ContainerService:DeleteContainer(containerId))
        end,
        GetContainer = function(containerId)
            if not Flux.ContainerService or not Flux.ContainerService.GetContainer then
                return nil, Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.')
            end
            local result = Flux.ContainerService:GetContainer(containerId)
            if not result.success then return nil, copyTable(result.error) end
            return copyTable(result.container)
        end,
        ContainerExists = function(containerId)
            if not Flux.ContainerService or not Flux.ContainerService.ContainerExists then
                return false, Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.')
            end
            local result = Flux.ContainerService:ContainerExists(containerId)
            if not result.success then return false, copyTable(result.error) end
            return result.exists
        end,
        GetContainersByOwner = function(ownerType, ownerId)
            if not Flux.ContainerService or not Flux.ContainerService.GetContainersByOwner then
                return nil, Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.')
            end
            local result = Flux.ContainerService:GetContainersByOwner(ownerType, ownerId)
            if not result.success then return nil, copyTable(result.error) end
            return copyTable(result.containers)
        end,
        GetContainerInventory = function(containerId)
            if not Flux.ContainerService or not Flux.ContainerService.GetContainerInventory then
                return nil, Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.')
            end
            local result = Flux.ContainerService:GetContainerInventory(containerId)
            if not result.success then return nil, copyTable(result.error) end
            return copyTable(result.inventory)
        end,
        GetContainerItem = function(containerId, slot)
            if not Flux.ContainerService or not Flux.ContainerService.GetContainerItem then
                return nil, Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.')
            end
            local result = Flux.ContainerService:GetContainerItem(containerId, slot)
            if not result.success then return nil, copyTable(result.error) end
            return copyTable(result.item)
        end,
        GetContainerItemById = function(containerId, inventoryItemId)
            if not Flux.ContainerService or not Flux.ContainerService.GetContainerItemById then
                return nil, Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.')
            end
            local result = Flux.ContainerService:GetContainerItemById(containerId, inventoryItemId)
            if not result.success then return nil, copyTable(result.error) end
            return copyTable(result.item)
        end,
        GetContainerWeight = function(containerId)
            if not Flux.ContainerService or not Flux.ContainerService.GetContainerWeight then
                return nil, Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.')
            end
            local result = Flux.ContainerService:GetContainerWeight(containerId)
            if not result.success then return nil, copyTable(result.error) end
            return result.weight
        end,
        GetContainerSlotsUsed = function(containerId)
            if not Flux.ContainerService or not Flux.ContainerService.GetContainerSlotsUsed then
                return nil, Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.')
            end
            local result = Flux.ContainerService:GetContainerSlotsUsed(containerId)
            if not result.success then return nil, copyTable(result.error) end
            return result.slotsUsed
        end,
        CanContainerCarryItem = function(containerId, itemName, amount, metadata)
            if not Flux.ContainerService or not Flux.ContainerService.CanContainerCarryItem then
                return false, Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.')
            end
            local result = Flux.ContainerService:CanContainerCarryItem(containerId, itemName, amount, metadata)
            if not result.success then return false, copyTable(result.error) end
            return result.canCarry, result.reason and copyTable(result.reason) or nil
        end,
        ContainerHasItem = function(containerId, itemName, amount, metadata)
            if not Flux.ContainerService or not Flux.ContainerService.ContainerHasItem then
                return false, Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.')
            end
            local result = Flux.ContainerService:ContainerHasItem(containerId, itemName, amount, metadata)
            if not result.success then return false, copyTable(result.error) end
            return result.hasItem
        end,
        AddItemToContainer = function(containerId, itemName, amount, metadata, preferredSlot)
            if not Flux.ContainerService or not Flux.ContainerService.AddItemToContainer then
                return { success = false, error = Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.') }
            end
            return copyTable(Flux.ContainerService:AddItemToContainer(containerId, itemName, amount, metadata, preferredSlot))
        end,
        RemoveItemFromContainer = function(containerId, itemName, amount, metadata)
            if not Flux.ContainerService or not Flux.ContainerService.RemoveItemFromContainer then
                return { success = false, error = Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.') }
            end
            return copyTable(Flux.ContainerService:RemoveItemFromContainer(containerId, itemName, amount, metadata))
        end,
        RemoveContainerItemBySlot = function(containerId, slot, amount)
            if not Flux.ContainerService or not Flux.ContainerService.RemoveContainerItemBySlot then
                return { success = false, error = Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.') }
            end
            return copyTable(Flux.ContainerService:RemoveContainerItemBySlot(containerId, slot, amount))
        end,
        RemoveContainerItemById = function(containerId, inventoryItemId, amount)
            if not Flux.ContainerService or not Flux.ContainerService.RemoveContainerItemById then
                return { success = false, error = Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.') }
            end
            return copyTable(Flux.ContainerService:RemoveContainerItemById(containerId, inventoryItemId, amount))
        end,
        MoveContainerItem = function(containerId, fromSlot, toSlot)
            if not Flux.ContainerService or not Flux.ContainerService.MoveContainerItem then
                return { success = false, error = Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.') }
            end
            return copyTable(Flux.ContainerService:MoveContainerItem(containerId, fromSlot, toSlot))
        end,
        TransferPlayerItemToContainer = function(source, playerSlot, containerId, amount)
            if not Flux.ContainerService or not Flux.ContainerService.TransferPlayerItemToContainer then
                return { success = false, error = Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.') }
            end
            return copyTable(Flux.ContainerService:TransferPlayerItemToContainer(source, playerSlot, containerId, amount))
        end,
        TransferContainerItemToPlayer = function(source, containerId, containerSlot, amount)
            if not Flux.ContainerService or not Flux.ContainerService.TransferContainerItemToPlayer then
                return { success = false, error = Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.') }
            end
            return copyTable(Flux.ContainerService:TransferContainerItemToPlayer(source, containerId, containerSlot, amount))
        end,
        TransferContainerItem = function(fromContainerId, fromSlot, toContainerId, amount)
            if not Flux.ContainerService or not Flux.ContainerService.TransferContainerItem then
                return { success = false, error = Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.') }
            end
            return copyTable(Flux.ContainerService:TransferContainerItem(fromContainerId, fromSlot, toContainerId, amount))
        end,
        OpenContainer = function(source, containerId)
            if not Flux.ContainerService or not Flux.ContainerService.OpenContainer then
                return { success = false, error = Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.') }
            end
            return copyTable(Flux.ContainerService:OpenContainer(source, containerId))
        end,
        CloseContainer = function(source, containerId)
            if not Flux.ContainerService or not Flux.ContainerService.CloseContainer then
                return { success = false, error = Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.') }
            end
            return copyTable(Flux.ContainerService:CloseContainer(source, containerId))
        end,
        IsContainerOpenBy = function(source, containerId)
            if not Flux.ContainerService or not Flux.ContainerService.IsContainerOpenBy then return false end
            return Flux.ContainerService:IsContainerOpenBy(source, containerId)
        end,
        GetContainerViewers = function(containerId)
            if not Flux.ContainerService or not Flux.ContainerService.GetContainerViewers then
                return nil, Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.')
            end
            local result = Flux.ContainerService:GetContainerViewers(containerId)
            if not result.success then return nil, copyTable(result.error) end
            return copyTable(result.viewers)
        end,
        RegisterUsableItem = function(itemName, handler)
            if not Flux.UsableItemService or not Flux.UsableItemService.Register then
                return { success = false, error = Flux.CreateUsableItemError('SERVICE_UNAVAILABLE', 'Usable item service is not ready.') }
            end
            return copyTable(Flux.UsableItemService:Register(itemName, handler))
        end,
        UnregisterUsableItem = function(itemName)
            if not Flux.UsableItemService or not Flux.UsableItemService.Unregister then
                return { success = false, error = Flux.CreateUsableItemError('SERVICE_UNAVAILABLE', 'Usable item service is not ready.') }
            end
            return copyTable(Flux.UsableItemService:Unregister(itemName))
        end,
        IsUsableItemRegistered = function(itemName)
            if not Flux.UsableItemService or not Flux.UsableItemService.IsRegistered then
                return false, Flux.CreateUsableItemError('SERVICE_UNAVAILABLE', 'Usable item service is not ready.')
            end
            local result = Flux.UsableItemService:IsRegistered(itemName)
            if not result.success then
                return false, copyTable(result.error)
            end
            return result.registered
        end,
        GetRegisteredUsableItems = function()
            if not Flux.UsableItemService or not Flux.UsableItemService.GetRegisteredItems then
                return nil, Flux.CreateUsableItemError('SERVICE_UNAVAILABLE', 'Usable item service is not ready.')
            end
            local result = Flux.UsableItemService:GetRegisteredItems()
            if not result.success then
                return nil, copyTable(result.error)
            end
            return copyTable(result.items)
        end,
        UseItem = function(source, slot)
            if not Flux.UsableItemService or not Flux.UsableItemService.UseItem then
                return { success = false, error = Flux.CreateUsableItemError('SERVICE_UNAVAILABLE', 'Usable item service is not ready.') }
            end
            return copyTable(Flux.UsableItemService:UseItem(source, slot))
        end,
        UseItemById = function(source, inventoryItemId)
            if not Flux.UsableItemService or not Flux.UsableItemService.UseItemById then
                return { success = false, error = Flux.CreateUsableItemError('SERVICE_UNAVAILABLE', 'Usable item service is not ready.') }
            end
            return copyTable(Flux.UsableItemService:UseItemById(source, inventoryItemId))
        end,
        RegisterServerCallback = function(name, handler)
            if not Flux.CallbackService or not Flux.CallbackService.RegisterCallback then
                return { success = false, error = Flux.CreateCallbackError('EXECUTION_FAILED', 'Callback service is not ready.') }
            end
            return copyTable(Flux.CallbackService:RegisterCallback(name, handler))
        end,
        UnregisterServerCallback = function(name)
            if not Flux.CallbackService or not Flux.CallbackService.UnregisterCallback then
                return { success = false, error = Flux.CreateCallbackError('EXECUTION_FAILED', 'Callback service is not ready.') }
            end
            return copyTable(Flux.CallbackService:UnregisterCallback(name))
        end,
        On = function(eventName, handler)
            if not Flux.EventService or not Flux.EventService.On then return nil end
            return Flux.EventService:On(eventName, handler)
        end,
        Once = function(eventName, handler)
            if not Flux.EventService or not Flux.EventService.Once then return nil end
            return Flux.EventService:Once(eventName, handler)
        end,
        Off = function(eventName, listenerId)
            return Flux.EventService ~= nil and Flux.EventService:Off(eventName, listenerId) or false
        end,
        GetService = function(name)
            if not Flux.Services.Get then
                return nil
            end

            -- Database execution remains server-internal. Public consumers can
            -- use GetDatabaseHealth/GetDatabaseDiagnostics but never raw SQL.
            if name == 'database' or name == 'identifiers' or name == 'accounts' or name == 'sessions' or name == 'characters' or name == 'players' or name == 'playerstate' or name == 'money' or name == 'jobs' or name == 'permissions' or name == 'groups' or name == 'items' or name == 'inventory' or name == 'usableitems' or name == 'containers' or name == 'events' or name == 'callbacks' then
                return nil
            end

            return Flux.Services:Get(name)
        end,
        GetModule = function(name)
            if not Flux.Modules.Get then
                return nil
            end

            return Flux.Modules:Get(name)
        end
    }
end

function Flux.On(eventName, handler)
    return Flux.EventService and Flux.EventService:On(eventName, handler) or nil
end

function Flux.Once(eventName, handler)
    return Flux.EventService and Flux.EventService:Once(eventName, handler) or nil
end

function Flux.Off(eventName, listenerId)
    return Flux.EventService and Flux.EventService:Off(eventName, listenerId) or false
end
