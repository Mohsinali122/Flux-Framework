Flux.InventoryService = Flux.InventoryService or {}

local InventoryService = Flux.InventoryService
local HealthStates = Flux.Constants.HealthStates

local MAX_UNSIGNED_INTEGER = 4294967295
local MAX_SAFE_INTEGER = 9007199254740991
local MAX_METADATA_DEPTH = 8
local MAX_METADATA_ENTRIES = 128
local DEFAULT_LOCK_TIMEOUT = 5000
local MAX_ID_ATTEMPTS = 3
local TEMPORARY_SWAP_SLOT = MAX_UNSIGNED_INTEGER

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

local function isFiniteInteger(value)
    return type(value) == 'number'
        and value == value
        and value ~= math.huge
        and value ~= -math.huge
        and value % 1 == 0
end

local function normalizeSource(source)
    return tonumber(source)
end

local function normalizeBoolean(value)
    return value == true or tonumber(value) == 1
end

local function lockTimeout(options)
    local timeout = tonumber(options and options.lockTimeout) or DEFAULT_LOCK_TIMEOUT
    return math.max(0, math.floor(timeout))
end

local function trim(value)
    return value:gsub('^%s+', ''):gsub('%s+$', '')
end

local function normalizeReason(reason)
    if reason == nil then
        return 'unspecified'
    end
    if type(reason) ~= 'string' then
        return 'unspecified'
    end
    reason = trim(reason)
    if reason == '' or #reason > 128 or reason:find('[%c]') then
        return 'unspecified'
    end
    return reason
end

local function copyMetadata(value, depth, seen, counter)
    if type(value) ~= 'table' or getmetatable(value) ~= nil then
        return nil, 'Metadata must be a plain table.'
    end
    if depth > MAX_METADATA_DEPTH then
        return nil, 'Metadata nesting exceeds the supported depth.'
    end
    if seen[value] then
        return nil, 'Metadata cannot contain circular table references.'
    end

    seen[value] = true
    local copy = {}
    for key, nestedValue in pairs(value) do
        counter.count = counter.count + 1
        if counter.count > MAX_METADATA_ENTRIES then
            seen[value] = nil
            return nil, 'Metadata contains too many entries.'
        end

        local keyType = type(key)
        if keyType ~= 'string' and keyType ~= 'number' then
            seen[value] = nil
            return nil, 'Metadata keys must be strings or numbers.'
        end

        local valueType = type(nestedValue)
        if valueType == 'table' then
            local nestedCopy, nestedError = copyMetadata(nestedValue, depth + 1, seen, counter)
            if not nestedCopy then
                seen[value] = nil
                return nil, nestedError
            end
            copy[key] = nestedCopy
        elseif valueType == 'string' or valueType == 'boolean' or nestedValue == nil then
            copy[key] = nestedValue
        elseif valueType == 'number' and nestedValue == nestedValue and nestedValue ~= math.huge and nestedValue ~= -math.huge then
            copy[key] = nestedValue
        else
            seen[value] = nil
            return nil, 'Metadata values must be JSON-compatible primitives or plain tables.'
        end
    end
    seen[value] = nil
    return copy
end

-- Persisted JSON can be returned by oxmysql as an already-decoded table. That
-- table is driver-owned input, not runtime state: clone its JSON-compatible
-- values into a new plain table before the normal metadata validator sees it.
-- Unlike copyMetadata this accepts a metatable on the source only; the clone
-- itself never receives that metatable or any driver-specific behaviour.
local function copyPersistedMetadata(value, depth, seen, counter)
    if type(value) ~= 'table' then
        return nil, 'Persisted metadata must decode to a table.'
    end
    if depth > MAX_METADATA_DEPTH then
        return nil, 'Persisted metadata nesting exceeds the supported depth.'
    end
    if seen[value] then
        return nil, 'Persisted metadata cannot contain circular table references.'
    end

    seen[value] = true
    local copy = {}
    for key, nestedValue in pairs(value) do
        counter.count = counter.count + 1
        if counter.count > MAX_METADATA_ENTRIES then
            seen[value] = nil
            return nil, 'Persisted metadata contains too many entries.'
        end

        local keyType = type(key)
        if keyType ~= 'string' and keyType ~= 'number' then
            seen[value] = nil
            return nil, 'Persisted metadata keys must be strings or numbers.'
        end

        local valueType = type(nestedValue)
        if valueType == 'table' then
            local nestedCopy, nestedError = copyPersistedMetadata(nestedValue, depth + 1, seen, counter)
            if not nestedCopy then
                seen[value] = nil
                return nil, nestedError
            end
            copy[key] = nestedCopy
        elseif valueType == 'string' or valueType == 'boolean' or nestedValue == nil then
            copy[key] = nestedValue
        elseif valueType == 'number' and nestedValue == nestedValue and nestedValue ~= math.huge and nestedValue ~= -math.huge then
            copy[key] = nestedValue
        else
            seen[value] = nil
            return nil, ('Persisted metadata contains unsupported value type "%s".'):format(valueType)
        end
    end
    seen[value] = nil
    return copy
end

local function deepEqual(left, right)
    if type(left) ~= type(right) then
        return false
    end
    if type(left) ~= 'table' then
        return left == right
    end
    for key, value in pairs(left) do
        if not deepEqual(value, right[key]) then
            return false
        end
    end
    for key in pairs(right) do
        if left[key] == nil then
            return false
        end
    end
    return true
end

local function randomSegment()
    if type(GetRandomIntInRange) == 'function' then
        return ('%04X'):format(GetRandomIntInRange(0, 65536) % 65536)
    end
    return ('%04X'):format(math.random(0, 65535))
end

local function describeError(error)
    if type(error) ~= 'table' then
        return tostring(error or 'Unknown error.')
    end
    return ('%s | %s'):format(tostring(error.code or 'FLX-INV-013'), tostring(error.message or 'Unknown error.'))
end

function InventoryService:_Failure(error)
    self.metrics = self.metrics or {}
    self.metrics.failedOperations = (self.metrics.failedOperations or 0) + 1
    return { success = false, error = error }
end

function InventoryService:Initialize()
    local config = Flux.Config and Flux.Config.Inventory
    local maxSlots = tonumber(config and config.MaxSlots)
    local maxWeight = tonumber(config and config.MaxWeight)
    if not isFiniteInteger(maxSlots) or maxSlots < 1 or maxSlots >= TEMPORARY_SWAP_SLOT then
        self.initialized = false
        return false, Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Inventory MaxSlots must be a positive integer within the supported range.')
    end
    if not isFiniteInteger(maxWeight) or maxWeight < 0 or maxWeight > MAX_SAFE_INTEGER then
        self.initialized = false
        return false, Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Inventory MaxWeight must be a non-negative integer within the supported range.')
    end
    if not Flux.ItemService or not Flux.ItemService.initialized then
        self.initialized = false
        return false, Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Inventory requires an initialized ItemService.')
    end

    self.name = 'InventoryService'
    self.maxSlots = maxSlots
    self.maxWeight = maxWeight
    self.characterLocks = {}
    self.metrics = {
        inventoriesLoaded = 0,
        itemsAdded = 0,
        itemsRemoved = 0,
        itemsMoved = 0,
        failedOperations = 0,
        concurrentOperations = 0
    }
    self.initialized = true
    return true
end

function InventoryService:ValidateAmount(amount)
    amount = tonumber(amount)
    if not isFiniteInteger(amount) or amount < 1 or amount > MAX_UNSIGNED_INTEGER then
        return false, nil, Flux.CreateInventoryError('INVALID_AMOUNT', 'Inventory amount must be a positive unsigned integer.')
    end
    return true, amount
end

function InventoryService:ValidateSlot(slot)
    slot = tonumber(slot)
    if not isFiniteInteger(slot) or slot < 1 or slot > (self.maxSlots or 0) then
        return false, nil, Flux.CreateInventoryError('INVALID_SLOT', 'Inventory slot is outside the configured slot range.')
    end
    return true, slot
end

function InventoryService:ValidateInventoryItemId(inventoryItemId)
    if type(inventoryItemId) ~= 'string' or inventoryItemId ~= inventoryItemId:upper()
        or not inventoryItemId:match('^INV%-%x%x%x%x%x%x%x%x%x%x%x%x$') then
        return false, nil, Flux.CreateInventoryError('INVALID_INVENTORY_ITEM_ID', 'Inventory item ID must use the INV-XXXXXXXXXXXX format.')
    end
    return true, inventoryItemId
end

function InventoryService:ValidateMetadata(metadata, defaultWhenNil)
    if metadata == nil then
        if defaultWhenNil then
            return true, {}
        end
        return true, nil
    end
    local normalized, metadataError = copyMetadata(metadata, 1, {}, { count = 0 })
    if not normalized then
        return false, nil, Flux.CreateInventoryError('INVALID_METADATA', metadataError)
    end
    return true, normalized
end

function InventoryService:_NormalizePersistedMetadata(value)
    if value == nil then
        return {}
    end

    local rawType = type(value)
    local decoded = value
    if rawType == 'string' then
        local decodedOk, decodedValue = pcall(json.decode, value)
        if not decodedOk then
            return nil, 'Persisted item metadata could not be decoded from JSON.'
        end
        if type(decodedValue) ~= 'table' then
            return nil, ('Persisted item metadata JSON must decode to a table, received "%s".'):format(type(decodedValue))
        end
        decoded = decodedValue
    elseif rawType ~= 'table' then
        return nil, ('Persisted item metadata has unsupported type "%s"; expected nil, JSON string, or table.'):format(rawType)
    end

    local copiedOk, copied, copyError = pcall(copyPersistedMetadata, decoded, 1, {}, { count = 0 })
    if not copiedOk then
        return nil, ('Persisted item metadata normalization raised an error: %s'):format(tostring(copied))
    end
    if not copied then
        return nil, copyError
    end

    -- Validate only the detached, plain Lua copy. This deliberately avoids
    -- applying the runtime plain-table rule to an oxmysql driver table.
    local valid, normalized, metadataError = self:ValidateMetadata(copied, true)
    if not valid then
        return nil, metadataError.message
    end
    return normalized
end

function InventoryService:ResolveItem(itemName)
    if not Flux.ItemService or not Flux.ItemService.initialized or not Flux.ItemService.GetItem then
        return false, nil, Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Item registry service is not ready.')
    end
    local result = Flux.ItemService:GetItem(itemName)
    if not result or not result.success or type(result.item) ~= 'table' then
        return false, nil, Flux.CreateInventoryError('INVALID_ITEM', 'Item name is invalid or not present in the item registry.', result and result.error)
    end
    return true, result.item
end

function InventoryService:_GenerateInventoryItemId()
    return 'INV-' .. randomSegment() .. randomSegment() .. randomSegment()
end

function InventoryService:_Acquire(characterId, options)
    local timeout = lockTimeout(options)
    local startedAt = GetGameTimer()
    while self.characterLocks[characterId] do
        if timeout == 0 or GetGameTimer() - startedAt >= timeout then
            self.metrics.concurrentOperations = self.metrics.concurrentOperations + 1
            return false, Flux.CreateInventoryError('CONCURRENCY_CONFLICT', 'A conflicting inventory mutation is already in progress for this character.')
        end
        Wait(0)
    end
    self.characterLocks[characterId] = true
    return true
end

function InventoryService:_Release(characterId)
    self.characterLocks[characterId] = nil
end

function InventoryService:_WithCharacterLock(characterId, options, callback)
    local acquired, lockError = self:_Acquire(characterId, options)
    if not acquired then
        return self:_Failure(lockError)
    end
    local completed, result = pcall(callback)
    self:_Release(characterId)
    if not completed then
        return self:_Failure(Flux.CreateInventoryError('PERSISTENCE_FAILED', 'Inventory operation raised an unexpected error.', tostring(result)))
    end
    return result
end

function InventoryService:_BuildEntry(row)
    if type(row) ~= 'table' then
        return nil, Flux.CreateInventoryError('CORRUPTED_PERSISTED_ROW', 'Persisted inventory row is not a table.')
    end

    local validId, inventoryItemId = self:ValidateInventoryItemId(row.inventory_item_id or row.inventoryItemId)
    if not validId then
        return nil, Flux.CreateInventoryError('CORRUPTED_PERSISTED_ROW', 'Persisted inventory row has an invalid inventory item ID.')
    end
    local validSlot, slot = self:ValidateSlot(row.slot)
    if not validSlot then
        return nil, Flux.CreateInventoryError('CORRUPTED_PERSISTED_ROW', 'Persisted inventory row has an invalid slot.')
    end
    local validAmount, amount = self:ValidateAmount(row.amount)
    if not validAmount then
        return nil, Flux.CreateInventoryError('CORRUPTED_PERSISTED_ROW', 'Persisted inventory row has an invalid amount.')
    end
    local itemFound, item, itemError = self:ResolveItem(row.item_name or row.name)
    if not itemFound then
        return nil, Flux.CreateInventoryError('CORRUPTED_PERSISTED_ROW', 'Persisted inventory row references an invalid registry item.', itemError)
    end
    if (item.unique or not item.stack) and amount ~= 1 then
        return nil, Flux.CreateInventoryError('CORRUPTED_PERSISTED_ROW', 'Persisted non-stackable or unique item amount must be exactly one.')
    end

    local rawMetadataType = type(row.metadata)
    local metadata, metadataError = self:_NormalizePersistedMetadata(row.metadata)
    if not metadata then
        return nil, Flux.CreateInventoryError('CORRUPTED_PERSISTED_ROW', metadataError)
    end
    Flux.Logger:Debug('Inventory', ('Inventory metadata normalized | id: %s | item: %s | raw: %s | normalized: %s'):format(
        inventoryItemId,
        item.name,
        rawMetadataType,
        type(metadata)
    ))
    if item.weight > 0 and amount > math.floor(MAX_SAFE_INTEGER / item.weight) then
        return nil, Flux.CreateInventoryError('CORRUPTED_PERSISTED_ROW', 'Persisted inventory row weight exceeds the safe range.')
    end

    return {
        inventoryItemId = inventoryItemId,
        slot = slot,
        name = item.name,
        label = item.label,
        description = item.description,
        weight = item.weight,
        totalWeight = item.weight * amount,
        stack = item.stack,
        unique = item.unique,
        usable = item.usable,
        category = item.category,
        amount = amount,
        metadata = metadata
    }
end

function InventoryService:_BuildSnapshot(entries)
    if type(entries) ~= 'table' then
        return nil, Flux.CreateInventoryError('CORRUPTED_PERSISTED_ROW', 'Inventory entries are not a table.')
    end

    local normalized = {}
    local slots = {}
    local ids = {}
    local totalWeight = 0
    for _, row in ipairs(entries) do
        local entry, entryError = self:_BuildEntry(row)
        if not entry then
            return nil, entryError
        end
        if slots[entry.slot] then
            return nil, Flux.CreateInventoryError('CORRUPTED_PERSISTED_ROW', 'Inventory contains duplicate slot assignments.')
        end
        if ids[entry.inventoryItemId] then
            return nil, Flux.CreateInventoryError('CORRUPTED_PERSISTED_ROW', 'Inventory contains duplicate inventory item IDs.')
        end
        if totalWeight > MAX_SAFE_INTEGER - entry.totalWeight then
            return nil, Flux.CreateInventoryError('CORRUPTED_PERSISTED_ROW', 'Inventory total weight exceeds the safe range.')
        end
        slots[entry.slot] = true
        ids[entry.inventoryItemId] = true
        totalWeight = totalWeight + entry.totalWeight
        normalized[#normalized + 1] = entry
    end
    table.sort(normalized, function(left, right)
        return left.slot < right.slot
    end)
    if #normalized > self.maxSlots then
        return nil, Flux.CreateInventoryError('CORRUPTED_PERSISTED_ROW', 'Inventory exceeds the configured slot capacity.')
    end
    if totalWeight > self.maxWeight then
        return nil, Flux.CreateInventoryError('CORRUPTED_PERSISTED_ROW', 'Inventory exceeds the configured weight capacity.')
    end
    return {
        items = normalized,
        inventoryWeight = totalWeight,
        inventorySlotsUsed = #normalized
    }
end

function InventoryService:LoadForCharacter(characterId, source, options)
    if not self.initialized then
        return self:_Failure(Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Inventory service is not ready.'))
    end
    if type(characterId) ~= 'string' or characterId == '' then
        return self:_Failure(Flux.CreateInventoryError('CORRUPTED_PERSISTED_ROW', 'A valid character identifier is required to load inventory.'))
    end
    source = normalizeSource(source)
    if not source or source <= 0 then
        return self:_Failure(Flux.CreateInventoryError('INVALID_SOURCE', 'A valid player source is required to load inventory.'))
    end

    Flux.Logger:Debug('Inventory', ('Inventory load started | character: %s | source: %s'):format(characterId, source))
    return self:_WithCharacterLock(characterId, options, function()
        local loaded = Flux.InventoryRepository:FindByCharacterId(characterId)
        if not loaded.success then
            return self:_Failure(Flux.CreateInventoryError('PERSISTENCE_FAILED', 'Inventory rows could not be loaded.', loaded.error))
        end
        local snapshot, snapshotError = self:_BuildSnapshot(loaded.data or {})
        if not snapshot then
            return self:_Failure(snapshotError)
        end
        self.metrics.inventoriesLoaded = self.metrics.inventoriesLoaded + 1
        Flux.Logger:Info('Inventory', ('Inventory loaded: %s | items: %s | weight: %s | source: %s'):format(
            characterId,
            snapshot.inventorySlotsUsed,
            snapshot.inventoryWeight,
            source
        ))
        return {
            success = true,
            inventory = copyValue(snapshot.items),
            inventoryWeight = snapshot.inventoryWeight,
            inventorySlotsUsed = snapshot.inventorySlotsUsed
        }
    end)
end

function InventoryService:_GetActivePlayer(source)
    source = normalizeSource(source)
    if not source or source <= 0 then
        return nil, self:_Failure(Flux.CreateInventoryError('INVALID_SOURCE', 'A valid in-game player source is required.'))
    end
    if not self.initialized then
        return nil, self:_Failure(Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Inventory service is not ready.'))
    end
    if not Flux.PlayerService or not Flux.PlayerService.initialized then
        return nil, self:_Failure(Flux.CreateInventoryError('SERVICE_UNAVAILABLE', 'Player runtime service is not ready.'))
    end

    local player = Flux.PlayerService:GetBySource(source)
    if not player or not player:IsActive() then
        return nil, self:_Failure(Flux.CreateInventoryError('PLAYER_NOT_LOADED', 'An active player runtime is required for inventory operations.'))
    end
    if type(player.GetCharacterId) ~= 'function' or type(player.GetInventory) ~= 'function'
        or type(player._ApplyInventorySnapshot) ~= 'function' then
        return nil, self:_Failure(Flux.CreateInventoryError('PLAYER_NOT_LOADED', 'Player runtime does not have a valid inventory binding.'))
    end
    local characterId = player:GetCharacterId()
    local selected = Flux.CharacterService and Flux.CharacterService.GetSelectedBySource
        and Flux.CharacterService:GetSelectedBySource(source) or nil
    if type(characterId) ~= 'string' or characterId == '' or not selected or selected.characterId ~= characterId then
        return nil, self:_Failure(Flux.CreateInventoryError('PLAYER_NOT_LOADED', 'Player runtime is not bound to the currently selected character.'))
    end
    return player
end

function InventoryService:_EnsureCurrentPlayer(player, characterId)
    local current = Flux.PlayerService and Flux.PlayerService:GetBySource(player:GetSource()) or nil
    if current ~= player or not player:IsActive() or player:GetCharacterId() ~= characterId then
        return false, self:_Failure(Flux.CreateInventoryError('PLAYER_NOT_LOADED', 'Player runtime changed before the inventory operation could run.'))
    end
    return true
end

function InventoryService:_GetRuntimeSnapshot(player)
    return self:_BuildSnapshot(player:GetInventory())
end

function InventoryService:_FindBySlot(entries, slot)
    for _, entry in ipairs(entries) do
        if entry.slot == slot then
            return entry
        end
    end
    return nil
end

function InventoryService:_FindById(entries, inventoryItemId)
    for _, entry in ipairs(entries) do
        if entry.inventoryItemId == inventoryItemId then
            return entry
        end
    end
    return nil
end

function InventoryService:_FindLowestAvailableSlot(entries, excludedSlots)
    local occupied = {}
    for _, entry in ipairs(entries) do
        occupied[entry.slot] = true
    end
    for slot = 1, self.maxSlots do
        if not occupied[slot] and not (excludedSlots and excludedSlots[slot]) then
            return slot
        end
    end
    return nil
end

function InventoryService:_FindCompatibleStack(entries, item, metadata)
    for _, entry in ipairs(entries) do
        if entry.name == item.name and entry.stack and not entry.unique and deepEqual(entry.metadata, metadata) then
            return entry
        end
    end
    return nil
end

function InventoryService:_CreateEntry(item, inventoryItemId, slot, amount, metadata)
    return {
        inventoryItemId = inventoryItemId,
        slot = slot,
        name = item.name,
        label = item.label,
        description = item.description,
        weight = item.weight,
        totalWeight = item.weight * amount,
        stack = item.stack,
        unique = item.unique,
        usable = item.usable,
        category = item.category,
        amount = amount,
        metadata = copyValue(metadata)
    }
end

function InventoryService:_PlanAdd(snapshot, item, amount, metadata, explicitSlot)
    if item.weight > 0 and amount > math.floor(MAX_SAFE_INTEGER / item.weight) then
        return nil, Flux.CreateInventoryError('OVERWEIGHT', 'Item amount would exceed the supported inventory weight range.')
    end
    local addedWeight = item.weight * amount
    if snapshot.inventoryWeight > self.maxWeight - addedWeight then
        return nil, Flux.CreateInventoryError('OVERWEIGHT', 'Inventory weight capacity would be exceeded.')
    end

    local nextEntries = copyValue(snapshot.items)
    local targetSlot = nil
    local newEntries = {}
    if explicitSlot ~= nil then
        local validSlot, normalizedSlot, slotError = self:ValidateSlot(explicitSlot)
        if not validSlot then
            return nil, slotError
        end
        targetSlot = normalizedSlot
    end

    if item.stack and not item.unique then
        local target = nil
        if targetSlot then
            local occupied = self:_FindBySlot(nextEntries, targetSlot)
            if occupied then
                if occupied.name ~= item.name or not occupied.stack or occupied.unique or not deepEqual(occupied.metadata, metadata) then
                    return nil, Flux.CreateInventoryError('SLOT_CONFLICT', 'Explicit inventory slot is occupied by an incompatible item stack.')
                end
                target = occupied
            end
        else
            target = self:_FindCompatibleStack(nextEntries, item, metadata)
        end

        if target then
            if target.amount > MAX_UNSIGNED_INTEGER - amount then
                return nil, Flux.CreateInventoryError('INVALID_AMOUNT', 'Stack amount would exceed the supported unsigned integer range.')
            end
            target.amount = target.amount + amount
            target.totalWeight = item.weight * target.amount
            local nextSnapshot, nextError = self:_BuildSnapshot(nextEntries)
            if not nextSnapshot then return nil, nextError end
            return {
                snapshot = nextSnapshot,
                stackTarget = target,
                affectedSlot = target.slot,
                amountAdded = amount,
                affectedItems = { copyValue(target) }
            }
        end

        local slot = targetSlot or self:_FindLowestAvailableSlot(nextEntries)
        if not slot then
            return nil, Flux.CreateInventoryError('INVENTORY_FULL', 'No inventory slot is available for this item.')
        end
        local entry = self:_CreateEntry(item, self:_GenerateInventoryItemId(), slot, amount, metadata)
        nextEntries[#nextEntries + 1] = entry
        newEntries[#newEntries + 1] = entry
        local nextSnapshot, nextError = self:_BuildSnapshot(nextEntries)
        if not nextSnapshot then return nil, nextError end
        return {
            snapshot = nextSnapshot,
            newEntries = newEntries,
            affectedSlot = slot,
            amountAdded = amount,
            affectedItems = { copyValue(entry) }
        }
    end

    local reserved = {}
    for index = 1, amount do
        local slot
        if index == 1 and targetSlot then
            if self:_FindBySlot(nextEntries, targetSlot) then
                return nil, Flux.CreateInventoryError('SLOT_CONFLICT', 'Explicit inventory slot is already occupied.')
            end
            slot = targetSlot
        else
            slot = self:_FindLowestAvailableSlot(nextEntries, reserved)
        end
        if not slot then
            return nil, Flux.CreateInventoryError('INVENTORY_FULL', 'Not enough inventory slots are available for all item instances.')
        end
        reserved[slot] = true
        local entry = self:_CreateEntry(item, self:_GenerateInventoryItemId(), slot, 1, metadata)
        nextEntries[#nextEntries + 1] = entry
        newEntries[#newEntries + 1] = entry
    end
    local nextSnapshot, nextError = self:_BuildSnapshot(nextEntries)
    if not nextSnapshot then return nil, nextError end
    return {
        snapshot = nextSnapshot,
        newEntries = newEntries,
        affectedSlot = newEntries[1].slot,
        amountAdded = amount,
        affectedItems = copyValue(newEntries)
    }
end

function InventoryService:_PersistNewEntries(characterId, entries)
    local prepared = {}
    for _, entry in ipairs(entries) do
        local encoded, encodedMetadata
        if next(entry.metadata) == nil then
            encoded, encodedMetadata = true, '{}'
        else
            encoded, encodedMetadata = pcall(json.encode, entry.metadata)
        end
        if not encoded or type(encodedMetadata) ~= 'string' then
            return false, Flux.CreateInventoryError('PERSISTENCE_FAILED', 'Inventory metadata could not be encoded for persistence.')
        end
        prepared[#prepared + 1] = {
            inventoryItemId = entry.inventoryItemId,
            characterId = characterId,
            slot = entry.slot,
            name = entry.name,
            amount = entry.amount,
            metadataJson = encodedMetadata
        }
    end
    local persisted = Flux.InventoryRepository:CreateEntries(prepared)
    if not persisted.success then
        return false, Flux.CreateInventoryError('TRANSACTION_FAILED', 'Inventory additions could not be committed.', persisted.error)
    end
    return true
end

function InventoryService:_Emit(eventName, payload)
    if Flux.EventService and Flux.EventService.initialized then
        Flux.EventService:Emit(eventName, copyValue(payload))
    end
end

function InventoryService:GetInventory(source)
    local player, failure = self:_GetActivePlayer(source)
    if not player then return failure end
    return {
        success = true,
        inventory = player:GetInventory(),
        inventoryWeight = player:GetInventoryWeight(),
        inventorySlotsUsed = player:GetInventorySlotsUsed(),
        maxSlots = self.maxSlots,
        maxWeight = self.maxWeight
    }
end

function InventoryService:GetInventoryItem(source, slot)
    local player, failure = self:_GetActivePlayer(source)
    if not player then return failure end
    local validSlot, normalizedSlot, slotError = self:ValidateSlot(slot)
    if not validSlot then return self:_Failure(slotError) end
    local item = player:GetInventoryItem(normalizedSlot)
    if not item then
        return self:_Failure(Flux.CreateInventoryError('ITEM_NOT_FOUND', 'Inventory slot does not contain an item.'))
    end
    return { success = true, item = item }
end

function InventoryService:GetInventoryItemById(source, inventoryItemId)
    local player, failure = self:_GetActivePlayer(source)
    if not player then return failure end
    local validId, normalizedId, idError = self:ValidateInventoryItemId(inventoryItemId)
    if not validId then return self:_Failure(idError) end
    local item = player:GetInventoryItemById(normalizedId)
    if not item then
        return self:_Failure(Flux.CreateInventoryError('ITEM_NOT_FOUND', 'Inventory item was not found.'))
    end
    return { success = true, item = item }
end

function InventoryService:GetInventoryWeight(source)
    local player, failure = self:_GetActivePlayer(source)
    if not player then return failure end
    return { success = true, weight = player:GetInventoryWeight(), maxWeight = self.maxWeight }
end

function InventoryService:GetInventorySlotsUsed(source)
    local player, failure = self:_GetActivePlayer(source)
    if not player then return failure end
    return { success = true, slotsUsed = player:GetInventorySlotsUsed(), maxSlots = self.maxSlots }
end

function InventoryService:_CountMatching(entries, itemName, metadataFilter)
    local count = 0
    for _, entry in ipairs(entries) do
        if entry.name == itemName and (metadataFilter == nil or deepEqual(entry.metadata, metadataFilter)) then
            count = count + entry.amount
        end
    end
    return count
end

function InventoryService:GetItemCount(source, itemName, metadata)
    local player, failure = self:_GetActivePlayer(source)
    if not player then return failure end
    local found, item, itemError = self:ResolveItem(itemName)
    if not found then return self:_Failure(itemError) end
    local validMetadata, metadataFilter, metadataError = self:ValidateMetadata(metadata, false)
    if not validMetadata then return self:_Failure(metadataError) end
    return { success = true, count = self:_CountMatching(player:GetInventory(), item.name, metadataFilter) }
end

function InventoryService:HasItem(source, itemName, amount, metadata)
    local player, failure = self:_GetActivePlayer(source)
    if not player then return failure end
    local found, item, itemError = self:ResolveItem(itemName)
    if not found then return self:_Failure(itemError) end
    local validAmount, normalizedAmount, amountError = self:ValidateAmount(amount)
    if not validAmount then return self:_Failure(amountError) end
    local validMetadata, metadataFilter, metadataError = self:ValidateMetadata(metadata, false)
    if not validMetadata then return self:_Failure(metadataError) end
    return {
        success = true,
        hasItem = self:_CountMatching(player:GetInventory(), item.name, metadataFilter) >= normalizedAmount
    }
end

function InventoryService:CanCarryItem(source, itemName, amount, metadata)
    local player, failure = self:_GetActivePlayer(source)
    if not player then return failure end
    local found, item, itemError = self:ResolveItem(itemName)
    if not found then return self:_Failure(itemError) end
    local validAmount, normalizedAmount, amountError = self:ValidateAmount(amount)
    if not validAmount then return self:_Failure(amountError) end
    local validMetadata, normalizedMetadata, metadataError = self:ValidateMetadata(metadata, true)
    if not validMetadata then return self:_Failure(metadataError) end
    local snapshot, snapshotError = self:_GetRuntimeSnapshot(player)
    if not snapshot then return self:_Failure(snapshotError) end
    local plan, planError = self:_PlanAdd(snapshot, item, normalizedAmount, normalizedMetadata, nil)
    if not plan then
        if planError.type == 'OVERWEIGHT' or planError.type == 'INVENTORY_FULL' then
            return { success = true, canCarry = false, reason = copyValue(planError) }
        end
        return self:_Failure(planError)
    end
    return { success = true, canCarry = true }
end

function InventoryService:AddItem(source, itemName, amount, metadata, slot, reason, options)
    local player, failure = self:_GetActivePlayer(source)
    if not player then return failure end
    local found, item, itemError = self:ResolveItem(itemName)
    if not found then return self:_Failure(itemError) end
    local validAmount, normalizedAmount, amountError = self:ValidateAmount(amount)
    if not validAmount then return self:_Failure(amountError) end
    local validMetadata, normalizedMetadata, metadataError = self:ValidateMetadata(metadata, true)
    if not validMetadata then return self:_Failure(metadataError) end
    if slot ~= nil then
        local validSlot, _, slotError = self:ValidateSlot(slot)
        if not validSlot then return self:_Failure(slotError) end
    end

    local characterId = player:GetCharacterId()
    local normalizedReason = normalizeReason(reason)
    local result = self:_WithCharacterLock(characterId, options, function()
        local current, currentFailure = self:_EnsureCurrentPlayer(player, characterId)
        if not current then return currentFailure end
        local snapshot, snapshotError = self:_GetRuntimeSnapshot(player)
        if not snapshot then return self:_Failure(snapshotError) end
        local plan, planError = self:_PlanAdd(snapshot, item, normalizedAmount, normalizedMetadata, slot)
        if not plan then return self:_Failure(planError) end

        if plan.stackTarget then
            local persisted = Flux.InventoryRepository:AddToStack(characterId, plan.stackTarget.inventoryItemId, plan.stackTarget.amount)
            if not persisted.success then
                return self:_Failure(Flux.CreateInventoryError('PERSISTENCE_FAILED', 'Inventory stack update could not be committed.', persisted.error))
            end
        else
            local persisted = false
            local persistenceError = nil
            for _ = 1, MAX_ID_ATTEMPTS do
                for _, entry in ipairs(plan.newEntries) do
                    entry.inventoryItemId = self:_GenerateInventoryItemId()
                end
                persisted, persistenceError = self:_PersistNewEntries(characterId, plan.newEntries)
                if persisted then break end
            end
            if not persisted then
                return self:_Failure(persistenceError or Flux.CreateInventoryError('TRANSACTION_FAILED', 'Inventory rows could not be created.'))
            end
            local generatedIdsBySlot = {}
            for _, entry in ipairs(plan.newEntries) do
                generatedIdsBySlot[entry.slot] = entry.inventoryItemId
            end
            for _, entry in ipairs(plan.snapshot.items) do
                if generatedIdsBySlot[entry.slot] then
                    entry.inventoryItemId = generatedIdsBySlot[entry.slot]
                end
            end
            local rebuilt, rebuiltError = self:_BuildSnapshot(plan.snapshot.items)
            if not rebuilt then return self:_Failure(rebuiltError) end
            plan.snapshot = rebuilt
            plan.affectedItems = {}
            for _, inventoryItem in ipairs(plan.newEntries) do
                plan.affectedItems[#plan.affectedItems + 1] = copyValue(inventoryItem)
            end
        end

        if not player:_ApplyInventorySnapshot(plan.snapshot) then
            return self:_Failure(Flux.CreateInventoryError('PERSISTENCE_FAILED', 'Inventory runtime cache rejected a committed snapshot.'))
        end
        self.metrics.itemsAdded = self.metrics.itemsAdded + normalizedAmount
        return {
            success = true,
            item = copyValue(plan.affectedItems[1]),
            items = copyValue(plan.affectedItems),
            affectedSlot = plan.affectedSlot,
            amountAdded = normalizedAmount,
            newWeight = plan.snapshot.inventoryWeight,
            reason = normalizedReason
        }
    end)
    if result.success then
        self:_Emit(Flux.Events.INVENTORY_ITEM_ADDED, {
            source = player:GetSource(),
            characterId = characterId,
            item = result.item,
            items = result.items,
            amount = result.amountAdded,
            reason = result.reason
        })
    end
    return result
end

function InventoryService:_CommitRemoval(player, characterId, snapshot, operations, removedItems, amountRemoved, reason)
    local persisted = Flux.InventoryRepository:ApplyRemovals(operations)
    if not persisted.success then
        return self:_Failure(Flux.CreateInventoryError('TRANSACTION_FAILED', 'Inventory removal could not be committed.', persisted.error))
    end
    if not player:_ApplyInventorySnapshot(snapshot) then
        return self:_Failure(Flux.CreateInventoryError('PERSISTENCE_FAILED', 'Inventory runtime cache rejected a committed snapshot.'))
    end
    self.metrics.itemsRemoved = self.metrics.itemsRemoved + amountRemoved
    return {
        success = true,
        items = copyValue(removedItems),
        item = copyValue(removedItems[1]),
        amountRemoved = amountRemoved,
        newWeight = snapshot.inventoryWeight,
        reason = reason
    }
end

function InventoryService:_RemoveMatching(player, itemName, amount, metadataFilter, reason, options)
    local characterId = player:GetCharacterId()
    return self:_WithCharacterLock(characterId, options, function()
        local current, currentFailure = self:_EnsureCurrentPlayer(player, characterId)
        if not current then return currentFailure end
        local snapshot, snapshotError = self:_GetRuntimeSnapshot(player)
        if not snapshot then return self:_Failure(snapshotError) end
        if self:_CountMatching(snapshot.items, itemName, metadataFilter) < amount then
            return self:_Failure(Flux.CreateInventoryError('INSUFFICIENT_AMOUNT', 'Inventory does not contain the requested item amount.'))
        end

        local nextEntries = {}
        local operations = {}
        local removedItems = {}
        local remaining = amount
        for _, entry in ipairs(snapshot.items) do
            local matches = entry.name == itemName and (metadataFilter == nil or deepEqual(entry.metadata, metadataFilter))
            if matches and remaining > 0 then
                local removeAmount = math.min(entry.amount, remaining)
                remaining = remaining - removeAmount
                local removed = copyValue(entry)
                removed.amount = removeAmount
                removed.totalWeight = removed.weight * removeAmount
                removedItems[#removedItems + 1] = removed
                if removeAmount == entry.amount then
                    operations[#operations + 1] = {
                        kind = 'delete',
                        characterId = characterId,
                        inventoryItemId = entry.inventoryItemId
                    }
                else
                    local updated = copyValue(entry)
                    updated.amount = entry.amount - removeAmount
                    updated.totalWeight = updated.weight * updated.amount
                    nextEntries[#nextEntries + 1] = updated
                    operations[#operations + 1] = {
                        kind = 'update',
                        characterId = characterId,
                        inventoryItemId = entry.inventoryItemId,
                        amount = updated.amount
                    }
                end
            else
                nextEntries[#nextEntries + 1] = copyValue(entry)
            end
        end
        local nextSnapshot, nextError = self:_BuildSnapshot(nextEntries)
        if not nextSnapshot then return self:_Failure(nextError) end
        return self:_CommitRemoval(player, characterId, nextSnapshot, operations, removedItems, amount, reason)
    end)
end

function InventoryService:RemoveItem(source, itemName, amount, metadata, reason, options)
    local player, failure = self:_GetActivePlayer(source)
    if not player then return failure end
    local found, item, itemError = self:ResolveItem(itemName)
    if not found then return self:_Failure(itemError) end
    local validAmount, normalizedAmount, amountError = self:ValidateAmount(amount)
    if not validAmount then return self:_Failure(amountError) end
    local validMetadata, metadataFilter, metadataError = self:ValidateMetadata(metadata, false)
    if not validMetadata then return self:_Failure(metadataError) end
    local characterId = player:GetCharacterId()
    local result = self:_RemoveMatching(player, item.name, normalizedAmount, metadataFilter, normalizeReason(reason), options)
    if result.success then
        self:_Emit(Flux.Events.INVENTORY_ITEM_REMOVED, {
            source = player:GetSource(),
            characterId = characterId,
            item = result.item,
            items = result.items,
            amount = result.amountRemoved,
            reason = result.reason
        })
    end
    return result
end

function InventoryService:_RemoveSpecific(source, lookup, amount, reason, options)
    local player, failure = self:_GetActivePlayer(source)
    if not player then return failure end
    local validAmount, normalizedAmount, amountError = self:ValidateAmount(amount)
    if not validAmount then return self:_Failure(amountError) end
    local characterId = player:GetCharacterId()
    local result = self:_WithCharacterLock(characterId, options, function()
        local current, currentFailure = self:_EnsureCurrentPlayer(player, characterId)
        if not current then return currentFailure end
        local snapshot, snapshotError = self:_GetRuntimeSnapshot(player)
        if not snapshot then return self:_Failure(snapshotError) end
        local entry = lookup(snapshot.items)
        if not entry then
            return self:_Failure(Flux.CreateInventoryError('ITEM_NOT_FOUND', 'Inventory item was not found.'))
        end
        if entry.amount < normalizedAmount then
            return self:_Failure(Flux.CreateInventoryError('INSUFFICIENT_AMOUNT', 'Inventory item does not contain the requested amount.'))
        end

        local nextEntries = {}
        local operations = {}
        local removed = copyValue(entry)
        removed.amount = normalizedAmount
        removed.totalWeight = removed.weight * normalizedAmount
        for _, candidate in ipairs(snapshot.items) do
            if candidate.inventoryItemId == entry.inventoryItemId then
                if normalizedAmount < candidate.amount then
                    local updated = copyValue(candidate)
                    updated.amount = candidate.amount - normalizedAmount
                    updated.totalWeight = updated.weight * updated.amount
                    nextEntries[#nextEntries + 1] = updated
                    operations[#operations + 1] = {
                        kind = 'update',
                        characterId = characterId,
                        inventoryItemId = candidate.inventoryItemId,
                        amount = updated.amount
                    }
                else
                    operations[#operations + 1] = {
                        kind = 'delete',
                        characterId = characterId,
                        inventoryItemId = candidate.inventoryItemId
                    }
                end
            else
                nextEntries[#nextEntries + 1] = copyValue(candidate)
            end
        end
        local nextSnapshot, nextError = self:_BuildSnapshot(nextEntries)
        if not nextSnapshot then return self:_Failure(nextError) end
        return self:_CommitRemoval(player, characterId, nextSnapshot, operations, { removed }, normalizedAmount, normalizeReason(reason))
    end)
    if result.success then
        self:_Emit(Flux.Events.INVENTORY_ITEM_REMOVED, {
            source = player:GetSource(),
            characterId = characterId,
            item = result.item,
            items = result.items,
            amount = result.amountRemoved,
            reason = result.reason
        })
    end
    return result
end

function InventoryService:RemoveItemBySlot(source, slot, amount, reason, options)
    local validSlot, normalizedSlot, slotError = self:ValidateSlot(slot)
    if not validSlot then return self:_Failure(slotError) end
    return self:_RemoveSpecific(source, function(entries)
        return self:_FindBySlot(entries, normalizedSlot)
    end, amount, reason, options)
end

function InventoryService:RemoveItemById(source, inventoryItemId, amount, reason, options)
    local validId, normalizedId, idError = self:ValidateInventoryItemId(inventoryItemId)
    if not validId then return self:_Failure(idError) end
    return self:_RemoveSpecific(source, function(entries)
        return self:_FindById(entries, normalizedId)
    end, amount, reason, options)
end

function InventoryService:MoveInventoryItem(source, fromSlot, toSlot, options)
    local player, failure = self:_GetActivePlayer(source)
    if not player then return failure end
    local validFrom, normalizedFrom, fromError = self:ValidateSlot(fromSlot)
    if not validFrom then return self:_Failure(fromError) end
    local validTo, normalizedTo, toError = self:ValidateSlot(toSlot)
    if not validTo then return self:_Failure(toError) end

    local characterId = player:GetCharacterId()
    local result = self:_WithCharacterLock(characterId, options, function()
        local current, currentFailure = self:_EnsureCurrentPlayer(player, characterId)
        if not current then return currentFailure end
        local snapshot, snapshotError = self:_GetRuntimeSnapshot(player)
        if not snapshot then return self:_Failure(snapshotError) end
        local sourceItem = self:_FindBySlot(snapshot.items, normalizedFrom)
        if not sourceItem then
            return self:_Failure(Flux.CreateInventoryError('ITEM_NOT_FOUND', 'Source inventory slot does not contain an item.'))
        end
        if normalizedFrom == normalizedTo then
            return { success = true, unchanged = true, inventory = copyValue(snapshot.items), fromSlot = normalizedFrom, toSlot = normalizedTo }
        end

        local destinationItem = self:_FindBySlot(snapshot.items, normalizedTo)
        local nextEntries = copyValue(snapshot.items)
        local persisted
        if not destinationItem then
            persisted = Flux.InventoryRepository:MoveToEmptySlot(characterId, sourceItem.inventoryItemId, normalizedTo)
            if not persisted.success then
                return self:_Failure(Flux.CreateInventoryError('MOVE_FAILED', 'Inventory item could not be moved to the empty slot.', persisted.error))
            end
            self:_FindBySlot(nextEntries, normalizedFrom).slot = normalizedTo
        elseif sourceItem.name == destinationItem.name and sourceItem.stack and not sourceItem.unique
            and destinationItem.stack and not destinationItem.unique and deepEqual(sourceItem.metadata, destinationItem.metadata) then
            if destinationItem.amount > MAX_UNSIGNED_INTEGER - sourceItem.amount then
                return self:_Failure(Flux.CreateInventoryError('INVALID_AMOUNT', 'Stack merge would exceed the supported unsigned integer range.'))
            end
            persisted = Flux.InventoryRepository:MergeSlots(
                characterId,
                sourceItem.inventoryItemId,
                destinationItem.inventoryItemId,
                destinationItem.amount + sourceItem.amount
            )
            if not persisted.success then
                return self:_Failure(Flux.CreateInventoryError('MOVE_FAILED', 'Inventory stacks could not be merged.', persisted.error))
            end
            local merged = {}
            for _, entry in ipairs(nextEntries) do
                if entry.inventoryItemId == destinationItem.inventoryItemId then
                    entry.amount = entry.amount + sourceItem.amount
                    entry.totalWeight = entry.weight * entry.amount
                    merged[#merged + 1] = entry
                elseif entry.inventoryItemId ~= sourceItem.inventoryItemId then
                    merged[#merged + 1] = entry
                end
            end
            nextEntries = merged
        else
            persisted = Flux.InventoryRepository:SwapSlots(
                characterId,
                sourceItem.inventoryItemId,
                destinationItem.inventoryItemId,
                normalizedFrom,
                normalizedTo,
                TEMPORARY_SWAP_SLOT
            )
            if not persisted.success then
                return self:_Failure(Flux.CreateInventoryError('MOVE_FAILED', 'Inventory items could not be swapped.', persisted.error))
            end
            local nextSourceItem = self:_FindById(nextEntries, sourceItem.inventoryItemId)
            local nextDestinationItem = self:_FindById(nextEntries, destinationItem.inventoryItemId)
            nextSourceItem.slot = normalizedTo
            nextDestinationItem.slot = normalizedFrom
        end

        local nextSnapshot, nextError = self:_BuildSnapshot(nextEntries)
        if not nextSnapshot then return self:_Failure(nextError) end
        if not player:_ApplyInventorySnapshot(nextSnapshot) then
            return self:_Failure(Flux.CreateInventoryError('PERSISTENCE_FAILED', 'Inventory runtime cache rejected a committed snapshot.'))
        end
        self.metrics.itemsMoved = self.metrics.itemsMoved + 1
        return {
            success = true,
            fromSlot = normalizedFrom,
            toSlot = normalizedTo,
            inventory = copyValue(nextSnapshot.items),
            inventoryWeight = nextSnapshot.inventoryWeight,
            inventorySlotsUsed = nextSnapshot.inventorySlotsUsed
        }
    end)
    if result.success and not result.unchanged then
        self:_Emit(Flux.Events.INVENTORY_ITEM_MOVED, {
            source = player:GetSource(),
            characterId = characterId,
            fromSlot = result.fromSlot,
            toSlot = result.toSlot,
            inventory = result.inventory
        })
    end
    return result
end

function InventoryService:GetMetrics()
    return Flux.Functions.CopyTable(self.metrics or {})
end

function InventoryService:GetHealth()
    if self.initialized and Flux.Database and Flux.Database:IsReady() and Flux.InventoryRepository
        and Flux.ItemService and Flux.ItemService.initialized then
        return { status = HealthStates.HEALTHY, message = 'Inventory service and repository initialized.' }
    end
    return { status = HealthStates.UNHEALTHY, message = 'Inventory service is unavailable.' }
end

function InventoryService:Stop()
    self.characterLocks = {}
    self.initialized = false
end
