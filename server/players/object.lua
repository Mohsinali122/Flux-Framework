Flux.PlayerObject = Flux.PlayerObject or {}

local PlayerObject = Flux.PlayerObject

if Flux.Logger and Flux.Logger.Debug then
    Flux.Logger:Debug('Player', 'Player object module loaded.')
end

local FluxPlayer = {}
FluxPlayer.__index = FluxPlayer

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

local function copyIdentity(identity)
    return {
        firstName = identity.firstName,
        lastName = identity.lastName,
        dateOfBirth = identity.dateOfBirth,
        gender = identity.gender
    }
end

local function isValidMoneyBalance(value)
    return type(value) == 'number'
        and value == value
        and value ~= math.huge
        and value ~= -math.huge
        and value % 1 == 0
        and value >= 0
end

function PlayerObject:Create(data)
    if type(data) ~= 'table' or type(data.source) ~= 'number' then
        return nil
    end

    local player = setmetatable({
        source = data.source,
        accountId = data.accountId,
        sessionId = data.sessionId,
        characterId = data.characterId,
        identity = copyIdentity(data.identity or {}),
        state = Flux.Constants.PlayerStates.INITIALIZING,
        createdAt = os.time(),
        metadata = {},
        position = nil,
        health = 200,
        armor = 0,
        money = {
            cash = 0,
            bank = 0
        },
        jobs = {},
        primaryJobName = nil,
        permissions = {},
        groups = {},
        primaryGroupId = nil,
        inventory = {},
        inventoryBySlot = {},
        inventoryById = {},
        inventoryWeight = 0,
        inventorySlotsUsed = 0,
        openContainerId = nil,
        runtimeState = {},
        persistentStateLoaded = false,
        persistentDirty = false,
        persistentRevision = 0
    }, FluxPlayer)
    if data.persistentState then
        player:_ApplyPersistentState(data.persistentState)
    end
    if data.money and not player:_ApplyMoneySnapshot(data.money) then
        return nil
    end
    if not data.jobs or not player:_ApplyJobsSnapshot(data.jobs) then
        return nil
    end
    if type(data.permissions) ~= 'table' or not player:_ApplyPermissionsSnapshot(data.permissions) then
        return nil
    end
    if type(data.groups) ~= 'table' or not player:_ApplyGroupsSnapshot(data.groups) then
        return nil
    end
    if type(data.inventory) ~= 'table' or not player:_ApplyInventorySnapshot(data.inventory) then
        return nil
    end
    return player
end

function FluxPlayer:GetSource()
    return self.source
end

function FluxPlayer:GetAccountId()
    return self.accountId
end

function FluxPlayer:GetSessionId()
    return self.sessionId
end

function FluxPlayer:GetCharacterId()
    return self.characterId
end

function FluxPlayer:GetIdentity()
    return copyIdentity(self.identity)
end

function FluxPlayer:GetState(key)
    if key ~= nil then
        return copyValue(self.runtimeState[key])
    end
    return self.state
end

function FluxPlayer:IsActive()
    return self.state == Flux.Constants.PlayerStates.ACTIVE
end

function FluxPlayer:_CanMutatePersistentState()
    return self:IsActive() and self.persistentStateLoaded
end

function FluxPlayer:_MarkPersistentDirty()
    self.persistentDirty = true
    self.persistentRevision = self.persistentRevision + 1
end

function FluxPlayer:GetMetadata(key)
    if type(key) ~= 'string' then
        return nil
    end
    return copyValue(self.metadata[key])
end

function FluxPlayer:GetAllMetadata()
    return copyValue(self.metadata)
end

function FluxPlayer:GetMoney(moneyType)
    if moneyType ~= Flux.Constants.MoneyTypes.CASH and moneyType ~= Flux.Constants.MoneyTypes.BANK then
        return nil
    end
    return self.money[moneyType]
end

function FluxPlayer:GetAllMoney()
    return copyValue(self.money)
end

function FluxPlayer:GetInventory()
    return copyValue(self.inventory)
end

function FluxPlayer:GetInventoryItem(slot)
    if type(slot) ~= 'number' then
        return nil
    end
    return copyValue(self.inventoryBySlot[slot])
end

function FluxPlayer:GetInventoryItemById(inventoryItemId)
    if type(inventoryItemId) ~= 'string' then
        return nil
    end
    return copyValue(self.inventoryById[inventoryItemId])
end

function FluxPlayer:GetInventoryWeight()
    return self.inventoryWeight
end

function FluxPlayer:GetInventorySlotsUsed()
    return self.inventorySlotsUsed
end

function FluxPlayer:GetOpenContainerId()
    return self.openContainerId
end

-- Container view state is runtime-only and can only be changed by the
-- server-authoritative ContainerService.
function FluxPlayer:_SetOpenContainerId(containerId)
    self.openContainerId = containerId
end

function FluxPlayer:AddMoney(moneyType, amount, reason)
    if not Flux.MoneyService or not Flux.MoneyService.AddMoney then
        return { success = false, error = Flux.CreateMoneyError('SERVICE_NOT_READY', 'Money service is not ready.') }
    end
    return Flux.MoneyService:AddMoney(self:GetSource(), moneyType, amount, reason)
end

function FluxPlayer:RemoveMoney(moneyType, amount, reason)
    if not Flux.MoneyService or not Flux.MoneyService.RemoveMoney then
        return { success = false, error = Flux.CreateMoneyError('SERVICE_NOT_READY', 'Money service is not ready.') }
    end
    return Flux.MoneyService:RemoveMoney(self:GetSource(), moneyType, amount, reason)
end

function FluxPlayer:SetMoney(moneyType, amount, reason)
    if not Flux.MoneyService or not Flux.MoneyService.SetMoney then
        return { success = false, error = Flux.CreateMoneyError('SERVICE_NOT_READY', 'Money service is not ready.') }
    end
    return Flux.MoneyService:SetMoney(self:GetSource(), moneyType, amount, reason)
end

function FluxPlayer:AddItem(itemName, amount, metadata, slot, reason)
    if not Flux.InventoryService or not Flux.InventoryService.AddItem then
        return { success = false, error = Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Inventory service is not ready.') }
    end
    return Flux.InventoryService:AddItem(self:GetSource(), itemName, amount, metadata, slot, reason)
end

function FluxPlayer:RemoveItem(itemName, amount, metadata, reason)
    if not Flux.InventoryService or not Flux.InventoryService.RemoveItem then
        return { success = false, error = Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Inventory service is not ready.') }
    end
    return Flux.InventoryService:RemoveItem(self:GetSource(), itemName, amount, metadata, reason)
end

function FluxPlayer:MoveInventoryItem(fromSlot, toSlot)
    if not Flux.InventoryService or not Flux.InventoryService.MoveInventoryItem then
        return { success = false, error = Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Inventory service is not ready.') }
    end
    return Flux.InventoryService:MoveInventoryItem(self:GetSource(), fromSlot, toSlot)
end

function FluxPlayer:GetJob()
    return self.primaryJobName and copyValue(self.jobs[self.primaryJobName]) or nil
end

function FluxPlayer:GetJobByName(jobName)
    if type(jobName) ~= 'string' then
        return nil
    end
    return copyValue(self.jobs[jobName])
end

function FluxPlayer:GetJobs()
    return copyValue(self.jobs)
end

function FluxPlayer:GetPermissions()
    return copyValue(self.permissions)
end

function FluxPlayer:HasPermission(permission)
    return type(permission) == 'string' and self.permissions[permission] == true or false
end

function FluxPlayer:GetGroup()
    return self.primaryGroupId and copyValue(self.groups[self.primaryGroupId]) or nil
end

function FluxPlayer:GetGroupById(groupId)
    if type(groupId) ~= 'string' then
        return nil
    end
    return copyValue(self.groups[groupId])
end

function FluxPlayer:GetGroups()
    return copyValue(self.groups)
end

function FluxPlayer:AddJob(jobName, grade)
    if not Flux.JobService or not Flux.JobService.AddJob then
        return { success = false, error = Flux.CreateJobError('SERVICE_NOT_READY', 'Job service is not ready.') }
    end
    return Flux.JobService:AddJob(self:GetSource(), jobName, grade)
end

function FluxPlayer:RemoveJob(jobName)
    if not Flux.JobService or not Flux.JobService.RemoveJob then
        return { success = false, error = Flux.CreateJobError('SERVICE_NOT_READY', 'Job service is not ready.') }
    end
    return Flux.JobService:RemoveJob(self:GetSource(), jobName)
end

function FluxPlayer:SetPrimaryJob(jobName)
    if not Flux.JobService or not Flux.JobService.SetPrimaryJob then
        return { success = false, error = Flux.CreateJobError('SERVICE_NOT_READY', 'Job service is not ready.') }
    end
    return Flux.JobService:SetPrimaryJob(self:GetSource(), jobName)
end

function FluxPlayer:SetJobGrade(jobName, grade)
    if not Flux.JobService or not Flux.JobService.SetJobGrade then
        return { success = false, error = Flux.CreateJobError('SERVICE_NOT_READY', 'Job service is not ready.') }
    end
    return Flux.JobService:SetJobGrade(self:GetSource(), jobName, grade)
end

function FluxPlayer:SetDuty(state)
    if not Flux.JobService or not Flux.JobService.SetDuty then
        return { success = false, error = Flux.CreateJobError('SERVICE_NOT_READY', 'Job service is not ready.') }
    end
    return Flux.JobService:SetDuty(self:GetSource(), state)
end

function FluxPlayer:SetJobDuty(jobName, state)
    if not Flux.JobService or not Flux.JobService.SetJobDuty then
        return { success = false, error = Flux.CreateJobError('SERVICE_NOT_READY', 'Job service is not ready.') }
    end
    return Flux.JobService:SetJobDuty(self:GetSource(), jobName, state)
end

function FluxPlayer:SetMetadata(key, value)
    if not self:_CanMutatePersistentState() then
        return false, Flux.CreatePlayerStateError('SERVICE_NOT_READY', 'Player state is not active.')
    end

    local keyOk, normalizedKey, keyError = Flux.PlayerStateService:ValidateMetadataKey(key)
    if not keyOk then
        return false, keyError
    end
    local valueOk, normalizedValue, valueError = Flux.PlayerStateService:ValidateMetadataValue(value)
    if not valueOk then
        return false, valueError
    end

    local metadata = self:GetAllMetadata()
    metadata[normalizedKey] = normalizedValue
    local metadataOk, normalizedMetadata, metadataError = Flux.PlayerStateService:ValidateMetadata(metadata)
    if not metadataOk then
        return false, metadataError
    end

    self.metadata = normalizedMetadata
    self:_MarkPersistentDirty()
    return true
end

function FluxPlayer:SetMetadataBulk(data)
    if not self:_CanMutatePersistentState() then
        return false, Flux.CreatePlayerStateError('SERVICE_NOT_READY', 'Player state is not active.')
    end
    if type(data) ~= 'table' or getmetatable(data) ~= nil then
        return false, Flux.CreatePlayerStateError('INVALID_METADATA', 'Metadata bulk updates must be a plain table.')
    end

    local metadata = self:GetAllMetadata()
    for key, value in pairs(data) do
        local keyOk, normalizedKey, keyError = Flux.PlayerStateService:ValidateMetadataKey(key)
        if not keyOk then
            return false, keyError
        end
        local valueOk, normalizedValue, valueError = Flux.PlayerStateService:ValidateMetadataValue(value)
        if not valueOk then
            return false, valueError
        end
        metadata[normalizedKey] = normalizedValue
    end

    local metadataOk, normalizedMetadata, metadataError = Flux.PlayerStateService:ValidateMetadata(metadata)
    if not metadataOk then
        return false, metadataError
    end
    self.metadata = normalizedMetadata
    self:_MarkPersistentDirty()
    return true
end

function FluxPlayer:RemoveMetadata(key)
    if not self:_CanMutatePersistentState() then
        return false, Flux.CreatePlayerStateError('SERVICE_NOT_READY', 'Player state is not active.')
    end
    local keyOk, normalizedKey, keyError = Flux.PlayerStateService:ValidateMetadataKey(key)
    if not keyOk then
        return false, keyError
    end
    if self.metadata[normalizedKey] == nil then
        return true, false
    end

    self.metadata[normalizedKey] = nil
    self:_MarkPersistentDirty()
    return true, true
end

function FluxPlayer:GetPosition()
    return copyValue(self.position)
end

function FluxPlayer:SetPosition(position)
    if not self:_CanMutatePersistentState() then
        return false, Flux.CreatePlayerStateError('SERVICE_NOT_READY', 'Player state is not active.')
    end
    local positionOk, normalizedPosition, positionError = Flux.PlayerStateService:ValidatePosition(position)
    if not positionOk then
        return false, positionError
    end
    self.position = normalizedPosition
    self:_MarkPersistentDirty()
    return true
end

function FluxPlayer:GetHealth()
    return self.health
end

function FluxPlayer:SetHealth(health)
    if not self:_CanMutatePersistentState() then
        return false, Flux.CreatePlayerStateError('SERVICE_NOT_READY', 'Player state is not active.')
    end
    local healthOk, normalizedHealth, healthError = Flux.PlayerStateService:ValidateHealth(health)
    if not healthOk then
        return false, healthError
    end
    self.health = normalizedHealth
    self:_MarkPersistentDirty()
    return true
end

function FluxPlayer:GetArmor()
    return self.armor
end

function FluxPlayer:SetArmor(armor)
    if not self:_CanMutatePersistentState() then
        return false, Flux.CreatePlayerStateError('SERVICE_NOT_READY', 'Player state is not active.')
    end
    local armorOk, normalizedArmor, armorError = Flux.PlayerStateService:ValidateArmor(armor)
    if not armorOk then
        return false, armorError
    end
    self.armor = normalizedArmor
    self:_MarkPersistentDirty()
    return true
end

function FluxPlayer:SetState(key, value)
    if not self:IsActive() then
        return false, Flux.CreatePlayerStateError('SERVICE_NOT_READY', 'Player runtime is not active.')
    end
    local keyOk, normalizedKey, keyError = Flux.PlayerStateService:ValidateMetadataKey(key)
    if not keyOk then
        return false, keyError
    end
    local valueOk, normalizedValue, valueError = Flux.PlayerStateService:ValidateMetadataValue(value)
    if not valueOk then
        return false, valueError
    end

    local runtimeState = self:GetAllState()
    runtimeState[normalizedKey] = normalizedValue
    local stateOk, normalizedState, stateError = Flux.PlayerStateService:ValidateMetadata(runtimeState)
    if not stateOk then
        return false, stateError
    end
    self.runtimeState = normalizedState
    return true
end

function FluxPlayer:RemoveState(key)
    if not self:IsActive() then
        return false, Flux.CreatePlayerStateError('SERVICE_NOT_READY', 'Player runtime is not active.')
    end
    local keyOk, normalizedKey, keyError = Flux.PlayerStateService:ValidateMetadataKey(key)
    if not keyOk then
        return false, keyError
    end
    if self.runtimeState[normalizedKey] == nil then
        return true, false
    end
    self.runtimeState[normalizedKey] = nil
    return true, true
end

function FluxPlayer:GetAllState()
    return copyValue(self.runtimeState)
end

function FluxPlayer:IsPersistentStateLoaded()
    return self.persistentStateLoaded == true
end

function FluxPlayer:IsPersistentDirty()
    return self.persistentDirty == true
end

function FluxPlayer:_ApplyPersistentState(data)
    self.metadata = copyValue(data.metadata or {})
    self.position = copyValue(data.position)
    self.health = data.health
    self.armor = data.armor
    self.persistentStateLoaded = true
    self.persistentDirty = false
    self.persistentRevision = 0
end

function FluxPlayer:_ApplyMoneySnapshot(money)
    if type(money) ~= 'table' then
        return false
    end
    if not isValidMoneyBalance(money.cash) or not isValidMoneyBalance(money.bank) then
        return false
    end
    self.money = {
        cash = money.cash,
        bank = money.bank
    }
    return true
end

function FluxPlayer:_ApplyJobsSnapshot(jobs)
    if type(jobs) ~= 'table' then
        return false
    end

    local normalized = {}
    local primaryJobName = nil
    local primaryCount = 0
    for jobName, job in pairs(jobs) do
        if type(jobName) ~= 'string' or type(job) ~= 'table' or job.name ~= jobName
            or type(job.grade) ~= 'number' or job.grade % 1 ~= 0
            or type(job.onDuty) ~= 'boolean' or type(job.primary) ~= 'boolean' then
            return false
        end
        normalized[jobName] = copyValue(job)
        if job.primary then
            primaryCount = primaryCount + 1
            primaryJobName = jobName
        end
    end
    if primaryCount ~= 1 then
        return false
    end

    self.jobs = normalized
    self.primaryJobName = primaryJobName
    return true
end

function FluxPlayer:_ApplyPermissionsSnapshot(permissions)
    if type(permissions) ~= 'table' then
        return false
    end

    local normalized = {}
    for permission, granted in pairs(permissions) do
        if type(permission) ~= 'string' or granted ~= true then
            return false
        end
        normalized[permission] = true
    end
    self.permissions = normalized
    return true
end

function FluxPlayer:_ApplyGroupsSnapshot(groups)
    if type(groups) ~= 'table' then
        return false
    end

    local normalized = {}
    local primaryGroupId = nil
    local primaryCount = 0
    for groupId, group in pairs(groups) do
        if type(groupId) ~= 'string' or type(group) ~= 'table' or group.groupId ~= groupId
            or type(group.name) ~= 'string' or type(group.label) ~= 'string' or type(group.type) ~= 'string'
            or type(group.rank) ~= 'number' or group.rank % 1 ~= 0 or group.rank < 0
            or type(group.primary) ~= 'boolean' then
            return false
        end
        normalized[groupId] = copyValue(group)
        if group.primary then
            primaryCount = primaryCount + 1
            primaryGroupId = groupId
        end
    end
    if primaryCount > 1 then
        return false
    end

    self.groups = normalized
    self.primaryGroupId = primaryGroupId
    return true
end

function FluxPlayer:_ApplyInventorySnapshot(snapshot)
    if type(snapshot) ~= 'table' or type(snapshot.items) ~= 'table'
        or type(snapshot.inventoryWeight) ~= 'number' or type(snapshot.inventorySlotsUsed) ~= 'number'
        or not isValidMoneyBalance(snapshot.inventoryWeight) or not isValidMoneyBalance(snapshot.inventorySlotsUsed) then
        return false
    end

    local inventory = {}
    local bySlot = {}
    local byId = {}
    local totalWeight = 0
    for _, item in ipairs(snapshot.items) do
        if type(item) ~= 'table' or type(item.inventoryItemId) ~= 'string' or type(item.slot) ~= 'number'
            or item.slot % 1 ~= 0 or item.slot < 1 or type(item.name) ~= 'string' or type(item.label) ~= 'string'
            or type(item.weight) ~= 'number' or not isValidMoneyBalance(item.weight)
            or type(item.amount) ~= 'number' or not isValidMoneyBalance(item.amount) or item.amount < 1
            or type(item.totalWeight) ~= 'number' or not isValidMoneyBalance(item.totalWeight)
            or item.totalWeight ~= item.weight * item.amount or type(item.stack) ~= 'boolean'
            or type(item.unique) ~= 'boolean' or type(item.usable) ~= 'boolean'
            or type(item.category) ~= 'string' or type(item.metadata) ~= 'table' or getmetatable(item.metadata) ~= nil
            or bySlot[item.slot] or byId[item.inventoryItemId] then
            return false
        end
        if (item.unique or not item.stack) and item.amount ~= 1 then
            return false
        end
        totalWeight = totalWeight + item.totalWeight
        bySlot[item.slot] = copyValue(item)
        byId[item.inventoryItemId] = bySlot[item.slot]
        inventory[#inventory + 1] = bySlot[item.slot]
    end
    table.sort(inventory, function(left, right)
        return left.slot < right.slot
    end)
    if totalWeight ~= snapshot.inventoryWeight or #inventory ~= snapshot.inventorySlotsUsed then
        return false
    end

    self.inventory = inventory
    self.inventoryBySlot = bySlot
    self.inventoryById = byId
    self.inventoryWeight = snapshot.inventoryWeight
    self.inventorySlotsUsed = snapshot.inventorySlotsUsed
    return true
end

function FluxPlayer:_GetPersistentStateForSave()
    return {
        metadata = self:GetAllMetadata(),
        position = self:GetPosition(),
        health = self.health,
        armor = self.armor
    }, self.persistentRevision
end

function FluxPlayer:_MarkPersistentSaved(revision)
    if self.persistentRevision == revision then
        self.persistentDirty = false
    end
end

function FluxPlayer:ToSnapshot()
    local permissionCount = 0
    for _ in pairs(self.permissions) do
        permissionCount = permissionCount + 1
    end
    return {
        source = self.source,
        accountId = self.accountId,
        sessionId = self.sessionId,
        characterId = self.characterId,
        identity = self:GetIdentity(),
        metadata = self:GetAllMetadata(),
        position = self:GetPosition(),
        health = self:GetHealth(),
        armor = self:GetArmor(),
        money = self:GetAllMoney(),
        job = self:GetJob(),
        jobs = self:GetJobs(),
        permissions = self:GetPermissions(),
        permissionCount = permissionCount,
        groups = self:GetGroups(),
        primaryGroup = self:GetGroup(),
        inventory = self:GetInventory(),
        inventoryWeight = self:GetInventoryWeight(),
        inventorySlotsUsed = self:GetInventorySlotsUsed(),
        openContainerId = self:GetOpenContainerId(),
        state = self.state,
        runtimeState = self:GetAllState(),
        stateLoaded = self:IsPersistentStateLoaded(),
        createdAt = self.createdAt
    }
end

function FluxPlayer:_SetState(state)
    self.state = state
end
