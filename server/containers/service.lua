Flux.ContainerService = Flux.ContainerService or {}

local ContainerService = Flux.ContainerService
local HealthStates = Flux.Constants.HealthStates

local MAX_UNSIGNED_INTEGER = 4294967295
local MAX_SAFE_INTEGER = 9007199254740991
local MAX_METADATA_DEPTH = 8
local MAX_METADATA_ENTRIES = 128
local DEFAULT_LOCK_TIMEOUT = 5000
local TEMPORARY_SWAP_SLOT = MAX_UNSIGNED_INTEGER

local function copyValue(value)
    if type(value) ~= 'table' then return value end
    local copy = {}
    for key, nestedValue in pairs(value) do copy[key] = copyValue(nestedValue) end
    return copy
end

local function isFiniteInteger(value)
    return type(value) == 'number' and value == value and value ~= math.huge and value ~= -math.huge and value % 1 == 0
end

local function trim(value)
    return value:gsub('^%s+', ''):gsub('%s+$', '')
end

local function normalizeSource(source)
    return tonumber(source)
end

local function normalizeBoolean(value)
    return value == true or tonumber(value) == 1
end

local function lockTimeout(options)
    return math.max(0, math.floor(tonumber(options and options.lockTimeout) or DEFAULT_LOCK_TIMEOUT))
end

local function randomSegment()
    if type(GetRandomIntInRange) == 'function' then
        return ('%04X'):format(GetRandomIntInRange(0, 65536) % 65536)
    end
    return ('%04X'):format(math.random(0, 65535))
end

local function deepEqual(left, right)
    if type(left) ~= type(right) then return false end
    if type(left) ~= 'table' then return left == right end
    for key, value in pairs(left) do
        if not deepEqual(value, right[key]) then return false end
    end
    for key in pairs(right) do
        if left[key] == nil then return false end
    end
    return true
end

local function copyMetadata(value, depth, seen, counter, acceptDriverTable)
    if type(value) ~= 'table' or (not acceptDriverTable and getmetatable(value) ~= nil) then
        return nil, 'Metadata must be a plain table.'
    end
    if depth > MAX_METADATA_DEPTH then return nil, 'Metadata nesting exceeds the supported depth.' end
    if seen[value] then return nil, 'Metadata cannot contain circular table references.' end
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
            local nested, nestedError = copyMetadata(nestedValue, depth + 1, seen, counter, acceptDriverTable)
            if not nested then
                seen[value] = nil
                return nil, nestedError
            end
            copy[key] = nested
        elseif valueType == 'string' or valueType == 'boolean' or nestedValue == nil then
            copy[key] = nestedValue
        elseif valueType == 'number' and nestedValue == nestedValue and nestedValue ~= math.huge and nestedValue ~= -math.huge then
            copy[key] = nestedValue
        else
            seen[value] = nil
            return nil, 'Metadata values must be JSON-compatible primitives or tables.'
        end
    end
    seen[value] = nil
    return copy
end

function ContainerService:_Failure(error)
    self.metrics = self.metrics or {}
    self.metrics.failedOperations = (self.metrics.failedOperations or 0) + 1
    return { success = false, error = error }
end

function ContainerService:_GenerateContainerId()
    return 'CNT-' .. randomSegment() .. randomSegment() .. randomSegment()
end

function ContainerService:_GenerateInventoryItemId()
    return 'INV-' .. randomSegment() .. randomSegment() .. randomSegment()
end

function ContainerService:Initialize()
    local config = Flux.Config and Flux.Config.Containers or {}
    if type(config.AllowedTypes) ~= 'table' or type(config.AllowedOwnerTypes) ~= 'table' then
        self.initialized = false
        return false, Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container type and owner registries are unavailable.')
    end
    local maxSlots = tonumber(config.MaxSlots)
    local maxWeight = tonumber(config.MaxWeight)
    if not isFiniteInteger(maxSlots) or maxSlots < 1 or maxSlots >= TEMPORARY_SWAP_SLOT then
        self.initialized = false
        return false, Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container MaxSlots must be a positive supported integer.')
    end
    if not isFiniteInteger(maxWeight) or maxWeight < 0 or maxWeight > MAX_SAFE_INTEGER then
        self.initialized = false
        return false, Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container MaxWeight must be a supported non-negative integer.')
    end
    if not Flux.ItemService or not Flux.ItemService.initialized or not Flux.InventoryService or not Flux.InventoryService.initialized then
        self.initialized = false
        return false, Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service requires initialized item and player inventory services.')
    end
    self.name = 'ContainerService'
    self.maxSlots = maxSlots
    self.maxWeight = maxWeight
    self.allowedTypes = copyValue(config.AllowedTypes)
    self.allowedOwnerTypes = copyValue(config.AllowedOwnerTypes)
    self.exclusiveViews = config.ExclusiveViews == true
    self.containerLocks = {}
    self.openBySource = {}
    self.viewersByContainer = {}
    self.metrics = { containersCreated = 0, containersDeleted = 0, inventoriesLoaded = 0, itemsAdded = 0, itemsRemoved = 0, itemsMoved = 0, transfers = 0, failedOperations = 0, concurrentOperations = 0 }
    self.initialized = true
    return true
end

function ContainerService:ValidateContainerId(containerId)
    if type(containerId) ~= 'string' or containerId ~= containerId:upper() or not containerId:match('^CNT%-%x%x%x%x%x%x%x%x%x%x%x%x$') then
        return false, nil, Flux.CreateContainerError('CONTAINER_NOT_FOUND', 'Container ID must use the CNT-XXXXXXXXXXXX format.')
    end
    return true, containerId
end

function ContainerService:ValidateAmount(amount)
    amount = tonumber(amount)
    if not isFiniteInteger(amount) or amount < 1 or amount > MAX_UNSIGNED_INTEGER then
        return false, nil, Flux.CreateContainerError('INVALID_AMOUNT', 'Container item amount must be a positive unsigned integer.')
    end
    return true, amount
end

function ContainerService:ValidateSlot(slot, slots)
    slot = tonumber(slot)
    if not isFiniteInteger(slot) or slot < 1 or slot > (slots or self.maxSlots or 0) then
        return false, nil, Flux.CreateContainerError('INVALID_SLOT', 'Container slot is outside the container slot range.')
    end
    return true, slot
end

function ContainerService:ValidateMetadata(metadata, defaultWhenNil)
    if metadata == nil then return true, defaultWhenNil and {} or nil end
    local copied, copyError = copyMetadata(metadata, 1, {}, { count = 0 }, false)
    if not copied then return false, nil, Flux.CreateContainerError('INVALID_METADATA', copyError) end
    return true, copied
end

function ContainerService:_NormalizePersistedMetadata(value)
    if value == nil then return {} end
    local rawType = type(value)
    local decoded = value
    if rawType == 'string' then
        local decodedOk, decodedValue = pcall(json.decode, value)
        if not decodedOk then return nil, 'Persisted metadata could not be decoded from JSON.' end
        if type(decodedValue) ~= 'table' then return nil, ('Persisted metadata JSON must decode to a table, received "%s".'):format(type(decodedValue)) end
        decoded = decodedValue
    elseif rawType ~= 'table' then
        return nil, ('Persisted metadata has unsupported type "%s"; expected nil, JSON string, or table.'):format(rawType)
    end
    local copied, copyError = copyMetadata(decoded, 1, {}, { count = 0 }, true)
    if not copied then return nil, copyError end
    return copied
end

function ContainerService:_EncodeMetadata(metadata)
    if next(metadata or {}) == nil then return true, '{}' end
    local encoded, jsonValue = pcall(json.encode, metadata)
    if not encoded or type(jsonValue) ~= 'string' then
        return false, Flux.CreateContainerError('PERSISTENCE_FAILED', 'Container metadata could not be encoded for persistence.')
    end
    return true, jsonValue
end

function ContainerService:ResolveItem(itemName)
    if not Flux.ItemService or not Flux.ItemService.initialized then
        return false, nil, Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Item registry service is not ready.')
    end
    local result = Flux.ItemService:GetItem(itemName)
    if not result or not result.success or type(result.item) ~= 'table' then
        return false, nil, Flux.CreateContainerError('INVALID_ITEM', 'Item name is invalid or not present in the item registry.', result and result.error)
    end
    return true, result.item
end

function ContainerService:_ValidateOwner(ownerType, ownerId)
    ownerType = ownerType or 'none'
    if type(ownerType) ~= 'string' or self.allowedOwnerTypes[ownerType] ~= true then
        return false, nil, nil, Flux.CreateContainerError('INVALID_OWNER', 'Container owner type is invalid.')
    end
    if ownerType == 'none' then
        if ownerId ~= nil and ownerId ~= '' then
            return false, nil, nil, Flux.CreateContainerError('INVALID_OWNER', 'Owner ID is not allowed when owner type is none.')
        end
        return true, ownerType, nil
    end
    if type(ownerId) ~= 'string' then
        return false, nil, nil, Flux.CreateContainerError('INVALID_OWNER', 'A non-empty owner ID is required for this owner type.')
    end
    ownerId = trim(ownerId)
    if ownerId == '' or #ownerId > 64 or ownerId:find('[%c]') then
        return false, nil, nil, Flux.CreateContainerError('INVALID_OWNER', 'Container owner ID is invalid.')
    end
    return true, ownerType, ownerId
end

function ContainerService:_BuildContainer(row)
    if type(row) ~= 'table' then return nil, Flux.CreateContainerError('CORRUPT_ROW', 'Persisted container row is not a table.') end
    local validId, containerId = self:ValidateContainerId(row.container_id or row.containerId)
    if not validId then return nil, Flux.CreateContainerError('CORRUPT_ROW', 'Persisted container has an invalid container ID.') end
    local containerType = row.container_type or row.type
    if type(containerType) ~= 'string' or self.allowedTypes[containerType] ~= true then
        return nil, Flux.CreateContainerError('CORRUPT_ROW', 'Persisted container has an invalid container type.')
    end
    local ownerOk, ownerType, ownerId = self:_ValidateOwner(row.owner_type or row.ownerType, row.owner_id or row.ownerId)
    if not ownerOk then return nil, Flux.CreateContainerError('CORRUPT_ROW', 'Persisted container has invalid ownership fields.') end
    local slots = tonumber(row.slots)
    if not isFiniteInteger(slots) or slots < 1 or slots > self.maxSlots then
        return nil, Flux.CreateContainerError('CORRUPT_ROW', 'Persisted container has invalid slot capacity.')
    end
    local maxWeight = tonumber(row.max_weight or row.maxWeight)
    if not isFiniteInteger(maxWeight) or maxWeight < 0 or maxWeight > self.maxWeight then
        return nil, Flux.CreateContainerError('CORRUPT_ROW', 'Persisted container has invalid weight capacity.')
    end
    local metadata, metadataError = self:_NormalizePersistedMetadata(row.metadata)
    if not metadata then return nil, Flux.CreateContainerError('CORRUPT_ROW', metadataError) end
    local name = row.name
    local label = row.label
    if name ~= nil and (type(name) ~= 'string' or #name > 64 or name:find('[%c]')) then return nil, Flux.CreateContainerError('CORRUPT_ROW', 'Persisted container name is invalid.') end
    if label ~= nil and (type(label) ~= 'string' or #label > 128 or label:find('[%c]')) then return nil, Flux.CreateContainerError('CORRUPT_ROW', 'Persisted container label is invalid.') end
    return { containerId = containerId, type = containerType, name = name, label = label, ownerType = ownerType, ownerId = ownerId, slots = slots, maxWeight = maxWeight, metadata = metadata, persistent = normalizeBoolean(row.persistent), createdAt = row.created_at or row.createdAt, updatedAt = row.updated_at or row.updatedAt }
end

function ContainerService:_BuildItem(row, slots)
    if type(row) ~= 'table' then return nil, Flux.CreateContainerError('CORRUPT_ROW', 'Persisted container inventory row is not a table.') end
    local inventoryItemId = row.inventory_item_id or row.inventoryItemId
    if type(inventoryItemId) ~= 'string' or inventoryItemId ~= inventoryItemId:upper() or not inventoryItemId:match('^INV%-%x%x%x%x%x%x%x%x%x%x%x%x$') then
        return nil, Flux.CreateContainerError('CORRUPT_ROW', 'Persisted container inventory row has an invalid inventory item ID.')
    end
    local validSlot, slot = self:ValidateSlot(row.slot, slots)
    if not validSlot then return nil, Flux.CreateContainerError('CORRUPT_ROW', 'Persisted container inventory row has an invalid slot.') end
    local validAmount, amount = self:ValidateAmount(row.amount)
    if not validAmount then return nil, Flux.CreateContainerError('CORRUPT_ROW', 'Persisted container inventory row has an invalid amount.') end
    local itemFound, item = self:ResolveItem(row.item_name or row.name)
    if not itemFound then return nil, Flux.CreateContainerError('CORRUPT_ROW', 'Persisted container inventory row references an invalid registry item.') end
    if (item.unique or not item.stack) and amount ~= 1 then return nil, Flux.CreateContainerError('CORRUPT_ROW', 'Persisted unique or non-stackable item amount must be exactly one.') end
    local metadata, metadataError = self:_NormalizePersistedMetadata(row.metadata)
    if not metadata then return nil, Flux.CreateContainerError('CORRUPT_ROW', metadataError) end
    if item.weight > 0 and amount > math.floor(MAX_SAFE_INTEGER / item.weight) then return nil, Flux.CreateContainerError('CORRUPT_ROW', 'Persisted container item weight exceeds the safe range.') end
    return { inventoryItemId = inventoryItemId, slot = slot, name = item.name, label = item.label, description = item.description, weight = item.weight, totalWeight = item.weight * amount, stack = item.stack, unique = item.unique, usable = item.usable, category = item.category, amount = amount, metadata = metadata }
end

function ContainerService:_BuildInventory(rows, slots, maxWeight)
    if type(rows) ~= 'table' then return nil, Flux.CreateContainerError('CORRUPT_ROW', 'Container inventory rows are not a table.') end
    local items, seenSlots, seenIds, weight = {}, {}, {}, 0
    for _, row in ipairs(rows) do
        local item, itemError = self:_BuildItem(row, slots)
        if not item then return nil, itemError end
        if seenSlots[item.slot] or seenIds[item.inventoryItemId] then return nil, Flux.CreateContainerError('CORRUPT_ROW', 'Container inventory contains duplicate slots or item IDs.') end
        if weight > MAX_SAFE_INTEGER - item.totalWeight then return nil, Flux.CreateContainerError('CORRUPT_ROW', 'Container inventory weight exceeds the safe range.') end
        seenSlots[item.slot], seenIds[item.inventoryItemId] = true, true
        weight = weight + item.totalWeight
        items[#items + 1] = item
    end
    table.sort(items, function(left, right) return left.slot < right.slot end)
    if #items > slots then return nil, Flux.CreateContainerError('CORRUPT_ROW', 'Container inventory exceeds slot capacity.') end
    if weight > maxWeight then return nil, Flux.CreateContainerError('CORRUPT_ROW', 'Container inventory exceeds weight capacity.') end
    return { items = items, weight = weight, slotsUsed = #items }
end

function ContainerService:_LoadContainer(containerId)
    local found, normalizedId, idError = self:ValidateContainerId(containerId)
    if not found then return nil, idError end
    local rowResult = Flux.ContainerRepository:FindByContainerId(normalizedId)
    if not rowResult.success then return nil, Flux.CreateContainerError('PERSISTENCE_FAILED', 'Container could not be loaded.', rowResult.error) end
    if not rowResult.data then return nil, Flux.CreateContainerError('CONTAINER_NOT_FOUND', 'Container was not found.') end
    local container, containerError = self:_BuildContainer(rowResult.data)
    if not container then return nil, containerError end
    local rowsResult = Flux.ContainerRepository:FindItemsByContainerId(normalizedId)
    if not rowsResult.success then return nil, Flux.CreateContainerError('PERSISTENCE_FAILED', 'Container inventory could not be loaded.', rowsResult.error) end
    local inventory, inventoryError = self:_BuildInventory(rowsResult.data or {}, container.slots, container.maxWeight)
    if not inventory then return nil, inventoryError end
    container.items, container.weight, container.slotsUsed = inventory.items, inventory.weight, inventory.slotsUsed
    return container
end

function ContainerService:_Snapshot(container)
    return copyValue(container)
end

function ContainerService:_FindBySlot(items, slot)
    for _, item in ipairs(items) do if item.slot == slot then return item end end
    return nil
end

function ContainerService:_FindById(items, inventoryItemId)
    for _, item in ipairs(items) do if item.inventoryItemId == inventoryItemId then return item end end
    return nil
end

function ContainerService:_FindCompatibleStack(items, item, metadata)
    for _, entry in ipairs(items) do
        if entry.name == item.name and entry.stack and not entry.unique and deepEqual(entry.metadata, metadata) then return entry end
    end
    return nil
end

function ContainerService:_FindLowestSlot(items, slots, reserved)
    local occupied = {}
    for _, item in ipairs(items) do occupied[item.slot] = true end
    for slot = 1, slots do if not occupied[slot] and not (reserved and reserved[slot]) then return slot end end
    return nil
end

function ContainerService:_CreateEntry(item, slot, amount, metadata)
    return { inventoryItemId = self:_GenerateInventoryItemId(), slot = slot, name = item.name, label = item.label, description = item.description, weight = item.weight, totalWeight = item.weight * amount, stack = item.stack, unique = item.unique, usable = item.usable, category = item.category, amount = amount, metadata = copyValue(metadata) }
end

function ContainerService:_PlanAdd(snapshot, slots, maxWeight, item, amount, metadata, preferredSlot)
    if item.weight > 0 and amount > math.floor(MAX_SAFE_INTEGER / item.weight) then return nil, Flux.CreateContainerError('WEIGHT_EXCEEDED', 'Item amount would exceed the supported weight range.') end
    local addedWeight = item.weight * amount
    if snapshot.weight > maxWeight - addedWeight then return nil, Flux.CreateContainerError('WEIGHT_EXCEEDED', 'Container weight capacity would be exceeded.') end
    local entries, targetSlot, created = copyValue(snapshot.items), nil, {}
    if preferredSlot ~= nil then
        local validSlot, slot, slotError = self:ValidateSlot(preferredSlot, slots)
        if not validSlot then return nil, slotError end
        targetSlot = slot
    end
    if item.stack and not item.unique then
        local target
        if targetSlot then
            local occupied = self:_FindBySlot(entries, targetSlot)
            if occupied and (occupied.name ~= item.name or not occupied.stack or occupied.unique or not deepEqual(occupied.metadata, metadata)) then
                return nil, Flux.CreateContainerError('SLOT_OCCUPIED', 'Requested slot is occupied by an incompatible item stack.')
            end
            target = occupied
        else
            target = self:_FindCompatibleStack(entries, item, metadata)
        end
        if target then
            if target.amount > MAX_UNSIGNED_INTEGER - amount then return nil, Flux.CreateContainerError('INVALID_AMOUNT', 'Stack amount would exceed the supported range.') end
            target.amount, target.totalWeight = target.amount + amount, item.weight * (target.amount + amount)
            local nextSnapshot, snapshotError = self:_BuildInventory(entries, slots, maxWeight)
            if not nextSnapshot then return nil, snapshotError end
            return { snapshot = nextSnapshot, stack = target, affectedItems = { copyValue(target) }, affectedSlot = target.slot, amountAdded = amount }
        end
        local slot = targetSlot or self:_FindLowestSlot(entries, slots)
        if not slot then return nil, Flux.CreateContainerError('SLOTS_FULL', 'No container slot is available for this item.') end
        local entry = self:_CreateEntry(item, slot, amount, metadata)
        entries[#entries + 1], created[#created + 1] = entry, entry
    else
        local reserved = {}
        for index = 1, amount do
            local slot
            if index == 1 and targetSlot then
                if self:_FindBySlot(entries, targetSlot) then return nil, Flux.CreateContainerError('SLOT_OCCUPIED', 'Requested slot is already occupied.') end
                slot = targetSlot
            else
                slot = self:_FindLowestSlot(entries, slots, reserved)
            end
            if not slot then return nil, Flux.CreateContainerError('SLOTS_FULL', 'Not enough container slots are available for all item instances.') end
            reserved[slot] = true
            local entry = self:_CreateEntry(item, slot, 1, metadata)
            entries[#entries + 1], created[#created + 1] = entry, entry
        end
    end
    local nextSnapshot, snapshotError = self:_BuildInventory(entries, slots, maxWeight)
    if not nextSnapshot then return nil, snapshotError end
    return { snapshot = nextSnapshot, created = created, affectedItems = copyValue(created), affectedSlot = created[1].slot, amountAdded = amount }
end

function ContainerService:_PlanRemoveById(snapshot, slots, maxWeight, inventoryItemId, amount)
    local entries = copyValue(snapshot.items)
    local item = self:_FindById(entries, inventoryItemId)
    if not item then return nil, Flux.CreateContainerError('ITEM_NOT_FOUND', 'Container item was not found.') end
    if amount > item.amount then return nil, Flux.CreateContainerError('ITEM_NOT_FOUND', 'Container does not contain the requested item amount.') end
    local operations = {}
    if amount == item.amount then
        for index, candidate in ipairs(entries) do if candidate.inventoryItemId == inventoryItemId then table.remove(entries, index) break end end
        operations[#operations + 1] = { kind = 'delete', inventoryItemId = inventoryItemId }
    else
        item.amount, item.totalWeight = item.amount - amount, item.weight * (item.amount - amount)
        operations[#operations + 1] = { kind = 'amount', inventoryItemId = inventoryItemId, amount = item.amount }
    end
    local nextSnapshot, snapshotError = self:_BuildInventory(entries, slots, maxWeight)
    if not nextSnapshot then return nil, snapshotError end
    return { snapshot = nextSnapshot, operations = operations, removed = copyValue(item), amountRemoved = amount }
end

function ContainerService:_PlanRemoveMatching(snapshot, slots, maxWeight, itemName, amount, metadata)
    local entries, remaining, operations, removed = copyValue(snapshot.items), amount, {}, {}
    for index = #entries, 1, -1 do
        local item = entries[index]
        if item.name == itemName and (metadata == nil or deepEqual(item.metadata, metadata)) and remaining > 0 then
            local removedAmount = math.min(item.amount, remaining)
            remaining = remaining - removedAmount
            removed[#removed + 1] = copyValue(item)
            if removedAmount == item.amount then
                table.remove(entries, index)
                operations[#operations + 1] = { kind = 'delete', inventoryItemId = item.inventoryItemId }
            else
                item.amount, item.totalWeight = item.amount - removedAmount, item.weight * (item.amount - removedAmount)
                operations[#operations + 1] = { kind = 'amount', inventoryItemId = item.inventoryItemId, amount = item.amount }
            end
        end
    end
    if remaining > 0 then return nil, Flux.CreateContainerError('ITEM_NOT_FOUND', 'Container does not contain the requested item amount.') end
    local nextSnapshot, snapshotError = self:_BuildInventory(entries, slots, maxWeight)
    if not nextSnapshot then return nil, snapshotError end
    return { snapshot = nextSnapshot, operations = operations, removed = removed, amountRemoved = amount }
end

function ContainerService:_PlanMove(snapshot, slots, maxWeight, fromSlot, toSlot)
    if fromSlot == toSlot then return { snapshot = snapshot, operations = {}, unchanged = true } end
    local entries, sourceItem = copyValue(snapshot.items), nil
    sourceItem = self:_FindBySlot(entries, fromSlot)
    if not sourceItem then return nil, Flux.CreateContainerError('ITEM_NOT_FOUND', 'Source container slot is empty.') end
    local destinationItem = self:_FindBySlot(entries, toSlot)
    local operations = {}
    if not destinationItem then
        sourceItem.slot = toSlot
        operations[#operations + 1] = { kind = 'slot', inventoryItemId = sourceItem.inventoryItemId, slot = toSlot }
    elseif sourceItem.name == destinationItem.name and sourceItem.stack and destinationItem.stack and not sourceItem.unique and not destinationItem.unique and deepEqual(sourceItem.metadata, destinationItem.metadata) then
        if destinationItem.amount > MAX_UNSIGNED_INTEGER - sourceItem.amount then
            return nil, Flux.CreateContainerError('INVALID_AMOUNT', 'Merged stack would exceed the supported amount range.')
        end
        destinationItem.amount, destinationItem.totalWeight = destinationItem.amount + sourceItem.amount, sourceItem.weight * (destinationItem.amount + sourceItem.amount)
        for index, item in ipairs(entries) do if item.inventoryItemId == sourceItem.inventoryItemId then table.remove(entries, index) break end end
        operations[#operations + 1] = { kind = 'amount', inventoryItemId = destinationItem.inventoryItemId, amount = destinationItem.amount }
        operations[#operations + 1] = { kind = 'delete', inventoryItemId = sourceItem.inventoryItemId }
    else
        sourceItem.slot, destinationItem.slot = toSlot, fromSlot
        operations[#operations + 1] = { kind = 'slot', inventoryItemId = sourceItem.inventoryItemId, slot = TEMPORARY_SWAP_SLOT }
        operations[#operations + 1] = { kind = 'slot', inventoryItemId = destinationItem.inventoryItemId, slot = fromSlot }
        operations[#operations + 1] = { kind = 'slot', inventoryItemId = sourceItem.inventoryItemId, slot = toSlot }
    end
    local nextSnapshot, snapshotError = self:_BuildInventory(entries, slots, maxWeight)
    if not nextSnapshot then return nil, snapshotError end
    return { snapshot = nextSnapshot, operations = operations, moved = copyValue(sourceItem) }
end

function ContainerService:_OperationsForAdd(target, ownerId, plan)
    local operations = {}
    if plan.stack then
        operations[#operations + 1] = { target = target, ownerId = ownerId, kind = 'amount', inventoryItemId = plan.stack.inventoryItemId, amount = plan.stack.amount }
    else
        for _, item in ipairs(plan.created or {}) do
            local encoded, metadata = self:_EncodeMetadata(item.metadata)
            if not encoded then return nil, metadata end
            operations[#operations + 1] = { target = target, ownerId = ownerId, kind = 'insert', inventoryItemId = item.inventoryItemId, slot = item.slot, name = item.name, amount = item.amount, metadataJson = metadata }
        end
    end
    return operations
end

function ContainerService:_OperationsForRemoval(target, ownerId, plan)
    local operations = {}
    for _, operation in ipairs(plan.operations or {}) do
        local copy = copyValue(operation)
        copy.target, copy.ownerId = target, ownerId
        operations[#operations + 1] = copy
    end
    return operations
end

function ContainerService:_AcquireContainer(containerId, options)
    local timeout, startedAt = lockTimeout(options), GetGameTimer()
    while self.containerLocks[containerId] do
        if timeout == 0 or GetGameTimer() - startedAt >= timeout then
            self.metrics.concurrentOperations = self.metrics.concurrentOperations + 1
            return false, Flux.CreateContainerError('CONCURRENCY', 'A conflicting container operation is already in progress.')
        end
        Wait(0)
    end
    self.containerLocks[containerId] = true
    return true
end

function ContainerService:_ReleaseContainer(containerId)
    self.containerLocks[containerId] = nil
end

function ContainerService:_WithContainerLock(containerId, options, callback)
    local acquired, lockError = self:_AcquireContainer(containerId, options)
    if not acquired then return self:_Failure(lockError) end
    local completed, result = pcall(callback)
    self:_ReleaseContainer(containerId)
    if not completed then return self:_Failure(Flux.CreateContainerError('PERSISTENCE_FAILED', 'Container operation raised an unexpected error.', tostring(result))) end
    return result
end

function ContainerService:_WithCompositeLocks(descriptors, options, callback)
    local unique = {}
    for _, descriptor in ipairs(descriptors or {}) do unique[descriptor.key] = descriptor end
    local ordered = {}
    for _, descriptor in pairs(unique) do ordered[#ordered + 1] = descriptor end
    table.sort(ordered, function(left, right) return left.key < right.key end)
    local acquired = {}
    for _, descriptor in ipairs(ordered) do
        local ok, lockError
        if descriptor.kind == 'player' then
            ok, lockError = Flux.InventoryService:_Acquire(descriptor.id, options)
        else
            ok, lockError = self:_AcquireContainer(descriptor.id, options)
        end
        if not ok then
            for index = #acquired, 1, -1 do
                local held = acquired[index]
                if held.kind == 'player' then Flux.InventoryService:_Release(held.id) else self:_ReleaseContainer(held.id) end
            end
            local error = lockError and Flux.CreateContainerError('CONCURRENCY', lockError.message or 'A conflicting inventory operation is already in progress.') or Flux.CreateContainerError('CONCURRENCY', 'A conflicting inventory operation is already in progress.')
            return self:_Failure(error)
        end
        acquired[#acquired + 1] = descriptor
    end
    local completed, result = pcall(callback)
    for index = #acquired, 1, -1 do
        local held = acquired[index]
        if held.kind == 'player' then Flux.InventoryService:_Release(held.id) else self:_ReleaseContainer(held.id) end
    end
    if not completed then return self:_Failure(Flux.CreateContainerError('TRANSACTION_FAILED', 'Composite inventory operation raised an unexpected error.', tostring(result))) end
    return result
end

function ContainerService:_GetActivePlayer(source)
    source = normalizeSource(source)
    if not source or source <= 0 then return nil, self:_Failure(Flux.CreateContainerError('INVALID_SOURCE', 'A valid in-game player source is required.')) end
    if not self.initialized then return nil, self:_Failure(Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.')) end
    local player = Flux.PlayerService and Flux.PlayerService.GetBySource and Flux.PlayerService:GetBySource(source) or nil
    if not player or not player:IsActive() or type(player.GetInventory) ~= 'function' or type(player._ApplyInventorySnapshot) ~= 'function' then
        return nil, self:_Failure(Flux.CreateContainerError('PLAYER_NOT_LOADED', 'An active player runtime with inventory is required.'))
    end
    return player
end

function ContainerService:_BuildPlayerInventory(player)
    return self:_BuildInventory(player:GetInventory(), Flux.InventoryService.maxSlots, Flux.InventoryService.maxWeight)
end

function ContainerService:_ApplyPlayerInventory(player, snapshot)
    return player:_ApplyInventorySnapshot({ items = snapshot.items, inventoryWeight = snapshot.weight, inventorySlotsUsed = snapshot.slotsUsed })
end

function ContainerService:_EnsureCurrentPlayer(player, characterId)
    return Flux.PlayerService and Flux.PlayerService:GetBySource(player:GetSource()) == player and player:IsActive() and player:GetCharacterId() == characterId
end

function ContainerService:_Emit(eventName, payload)
    if Flux.EventService and Flux.EventService.initialized and Flux.Events[eventName] then Flux.EventService:Emit(Flux.Events[eventName], copyValue(payload)) end
end

function ContainerService:CanAccess(source, container, action)
    if type(action) ~= 'string' or not ({ view = true, deposit = true, withdraw = true, manage = true })[action] then
        return self:_Failure(Flux.CreateContainerError('INVALID_ACTION', 'Container access action is invalid.'))
    end
    local player, failure = self:_GetActivePlayer(source)
    if not player then return failure end
    if type(container) ~= 'table' or type(container.containerId) ~= 'string' then
        return self:_Failure(Flux.CreateContainerError('CONTAINER_NOT_FOUND', 'Container was not found.'))
    end
    local metadata = container.metadata or {}
    local requiredPermission = metadata.requiredPermission
    if requiredPermission ~= nil then
        if type(requiredPermission) ~= 'string' or requiredPermission == '' or not Flux.PermissionService or not Flux.PermissionService.initialized then
            return self:_Failure(Flux.CreateContainerError('ACCESS_DENIED', 'Container requires an unavailable or invalid permission.'))
        end
        local permission = Flux.PermissionService:HasPermission(player:GetSource(), requiredPermission)
        if not permission.success or not permission.hasPermission then
            return self:_Failure(Flux.CreateContainerError('ACCESS_DENIED', 'Required container permission is not granted.'))
        end
    end
    local access = type(metadata.access) == 'table' and metadata.access or {}
    if access[action] == true or metadata.public == true then return { success = true, allowed = true } end
    local allowed = false
    if container.ownerType == 'character' then
        allowed = player:GetCharacterId() == container.ownerId
    elseif container.ownerType == 'account' then
        allowed = player:GetAccountId() == container.ownerId
    elseif container.ownerType == 'job' then
        allowed = player:GetJobByName(container.ownerId) ~= nil
    elseif container.ownerType == 'group' then
        for _, group in pairs(player:GetGroups()) do
            if group.groupId == container.ownerId or group.name == container.ownerId then allowed = true break end
        end
    end
    if not allowed then return self:_Failure(Flux.CreateContainerError('ACCESS_DENIED', 'Player does not have access to this container.')) end
    return { success = true, allowed = true }
end

function ContainerService:CreateContainer(data)
    if not self.initialized then return self:_Failure(Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.')) end
    data = type(data) == 'table' and data or {}
    local containerType = data.type
    if type(containerType) ~= 'string' or self.allowedTypes[containerType] ~= true then return self:_Failure(Flux.CreateContainerError('INVALID_CONTAINER_TYPE', 'Container type is not registered.')) end
    local ownerOk, ownerType, ownerId, ownerError = self:_ValidateOwner(data.ownerType, data.ownerId)
    if not ownerOk then return self:_Failure(ownerError) end
    local slots = tonumber(data.slots)
    if not isFiniteInteger(slots) or slots < 1 or slots > self.maxSlots then return self:_Failure(Flux.CreateContainerError('INVALID_SLOTS', 'Container slots must be within the configured range.')) end
    local maxWeight = tonumber(data.maxWeight)
    if not isFiniteInteger(maxWeight) or maxWeight < 0 or maxWeight > self.maxWeight then return self:_Failure(Flux.CreateContainerError('INVALID_WEIGHT', 'Container max weight must be within the configured range.')) end
    local metadataOk, metadata, metadataError = self:ValidateMetadata(data.metadata, true)
    if not metadataOk then return self:_Failure(metadataError) end
    local name, label = data.name, data.label
    if name ~= nil and (type(name) ~= 'string' or #name < 1 or #name > 64 or name:find('[%c]')) then return self:_Failure(Flux.CreateContainerError('INVALID_CONTAINER_TYPE', 'Container name is invalid.')) end
    if label ~= nil and (type(label) ~= 'string' or #label < 1 or #label > 128 or label:find('[%c]')) then return self:_Failure(Flux.CreateContainerError('INVALID_CONTAINER_TYPE', 'Container label is invalid.')) end
    local persistent = data.persistent ~= false
    local encoded, metadataJson = self:_EncodeMetadata(metadata)
    if not encoded then return self:_Failure(metadataJson) end
    for _ = 1, 3 do
        local containerId = self:_GenerateContainerId()
        local created = Flux.ContainerRepository:Create({ containerId = containerId, type = containerType, name = name, label = label, ownerType = ownerType, ownerId = ownerId, slots = slots, maxWeight = maxWeight, metadataJson = metadataJson, persistent = persistent })
        if created.success then
            local container, loadError = self:_LoadContainer(containerId)
            if not container then
                return self:_Failure(Flux.CreateContainerError('PERSISTENCE_FAILED', 'Container was created but could not be reloaded safely.', loadError))
            end
            self.metrics.containersCreated = self.metrics.containersCreated + 1
            self:_Emit('CONTAINER_CREATED', { container = self:_Snapshot(container) })
            return { success = true, container = self:_Snapshot(container) }
        end
    end
    return self:_Failure(Flux.CreateContainerError('DUPLICATE_CONTAINER', 'Container ID could not be generated uniquely.', 'Database insert failed after retry.'))
end

function ContainerService:DeleteContainer(containerId)
    if not self.initialized then return self:_Failure(Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.')) end
    local validId, normalizedId, idError = self:ValidateContainerId(containerId)
    if not validId then return self:_Failure(idError) end
    if self.containerLocks[normalizedId] or next(self.viewersByContainer[normalizedId] or {}) ~= nil then return self:_Failure(Flux.CreateContainerError('CONTAINER_IN_USE', 'Container is currently locked or open.')) end
    return self:_WithContainerLock(normalizedId, nil, function()
        if next(self.viewersByContainer[normalizedId] or {}) ~= nil then
            return self:_Failure(Flux.CreateContainerError('CONTAINER_IN_USE', 'Container is currently open.'))
        end
        -- A stale source -> container pointer is not enough to keep a deleted
        -- container alive. Clear it before delete; a real viewer above remains
        -- an in-use rejection as required by the container contract.
        local staleSources = {}
        for source, openedContainerId in pairs(self.openBySource or {}) do
            if openedContainerId == normalizedId then staleSources[#staleSources + 1] = source end
        end
        for _, source in ipairs(staleSources) do
            local closed = self:CloseContainer(source, normalizedId)
            if not closed.success then return closed end
        end
        self.viewersByContainer[normalizedId] = nil
        local container, containerError = self:_LoadContainer(normalizedId)
        if not container then return self:_Failure(containerError) end
        local deleted = Flux.ContainerRepository:Delete(normalizedId)
        if not deleted.success then return self:_Failure(Flux.CreateContainerError('PERSISTENCE_FAILED', 'Container could not be deleted.', deleted.error)) end
        self.metrics.containersDeleted = self.metrics.containersDeleted + 1
        self:_Emit('CONTAINER_DELETED', { containerId = normalizedId, container = self:_Snapshot(container) })
        return { success = true, containerId = normalizedId }
    end)
end

function ContainerService:GetContainer(containerId)
    if not self.initialized then return self:_Failure(Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.')) end
    local container, containerError = self:_LoadContainer(containerId)
    if not container then return self:_Failure(containerError) end
    self.metrics.inventoriesLoaded = self.metrics.inventoriesLoaded + 1
    return { success = true, container = self:_Snapshot(container) }
end

function ContainerService:ContainerExists(containerId)
    local result = self:GetContainer(containerId)
    if result.success then return { success = true, exists = true } end
    if result.error and result.error.type == 'CONTAINER_NOT_FOUND' then return { success = true, exists = false } end
    return result
end

function ContainerService:GetContainersByOwner(ownerType, ownerId)
    if not self.initialized then return self:_Failure(Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.')) end
    local validOwner, normalizedType, normalizedId, ownerError = self:_ValidateOwner(ownerType, ownerId)
    if not validOwner or normalizedType == 'none' then return self:_Failure(ownerError or Flux.CreateContainerError('INVALID_OWNER', 'Owner queries require a concrete owner type and ID.')) end
    local listed = Flux.ContainerRepository:FindByOwner(normalizedType, normalizedId)
    if not listed.success then return self:_Failure(Flux.CreateContainerError('PERSISTENCE_FAILED', 'Containers could not be loaded by owner.', listed.error)) end
    local containers = {}
    for _, row in ipairs(listed.data or {}) do
        local container, containerError = self:_BuildContainer(row)
        if not container then return self:_Failure(containerError) end
        local entries = Flux.ContainerRepository:FindItemsByContainerId(container.containerId)
        if not entries.success then return self:_Failure(Flux.CreateContainerError('PERSISTENCE_FAILED', 'Container inventory could not be loaded.', entries.error)) end
        local inventory, inventoryError = self:_BuildInventory(entries.data or {}, container.slots, container.maxWeight)
        if not inventory then return self:_Failure(inventoryError) end
        container.items, container.weight, container.slotsUsed = inventory.items, inventory.weight, inventory.slotsUsed
        containers[#containers + 1] = self:_Snapshot(container)
    end
    return { success = true, containers = containers }
end

function ContainerService:GetContainerInventory(containerId)
    local result = self:GetContainer(containerId)
    if not result.success then return result end
    return { success = true, inventory = copyValue(result.container.items), weight = result.container.weight, slotsUsed = result.container.slotsUsed, slots = result.container.slots, maxWeight = result.container.maxWeight }
end

function ContainerService:GetContainerItem(containerId, slot)
    local result = self:GetContainer(containerId)
    if not result.success then return result end
    local validSlot, normalizedSlot, slotError = self:ValidateSlot(slot, result.container.slots)
    if not validSlot then return self:_Failure(slotError) end
    return { success = true, item = copyValue(self:_FindBySlot(result.container.items, normalizedSlot)) }
end

function ContainerService:GetContainerItemById(containerId, inventoryItemId)
    local result = self:GetContainer(containerId)
    if not result.success then return result end
    if type(inventoryItemId) ~= 'string' then return self:_Failure(Flux.CreateContainerError('ITEM_NOT_FOUND', 'Container inventory item ID is invalid.')) end
    return { success = true, item = copyValue(self:_FindById(result.container.items, inventoryItemId)) }
end

function ContainerService:GetContainerWeight(containerId)
    local result = self:GetContainer(containerId)
    if not result.success then return result end
    return { success = true, weight = result.container.weight, maxWeight = result.container.maxWeight }
end

function ContainerService:GetContainerSlotsUsed(containerId)
    local result = self:GetContainer(containerId)
    if not result.success then return result end
    return { success = true, slotsUsed = result.container.slotsUsed, slots = result.container.slots }
end

function ContainerService:CanContainerCarryItem(containerId, itemName, amount, metadata)
    local result = self:GetContainer(containerId)
    if not result.success then return result end
    local found, item, itemError = self:ResolveItem(itemName)
    if not found then return self:_Failure(itemError) end
    local validAmount, normalizedAmount, amountError = self:ValidateAmount(amount)
    if not validAmount then return self:_Failure(amountError) end
    local metadataOk, normalizedMetadata, metadataError = self:ValidateMetadata(metadata, true)
    if not metadataOk then return self:_Failure(metadataError) end
    local plan, planError = self:_PlanAdd({ items = result.container.items, weight = result.container.weight, slotsUsed = result.container.slotsUsed }, result.container.slots, result.container.maxWeight, item, normalizedAmount, normalizedMetadata)
    if not plan then return { success = true, canCarry = false, reason = planError } end
    return { success = true, canCarry = true }
end

function ContainerService:ContainerHasItem(containerId, itemName, amount, metadata)
    local result = self:GetContainer(containerId)
    if not result.success then return result end
    local found, item, itemError = self:ResolveItem(itemName)
    if not found then return self:_Failure(itemError) end
    local validAmount, normalizedAmount, amountError = self:ValidateAmount(amount)
    if not validAmount then return self:_Failure(amountError) end
    local metadataFilter = nil
    if metadata ~= nil then
        local metadataOk, normalizedMetadata, metadataError = self:ValidateMetadata(metadata, true)
        if not metadataOk then return self:_Failure(metadataError) end
        metadataFilter = normalizedMetadata
    end
    local total = 0
    for _, entry in ipairs(result.container.items) do if entry.name == item.name and (metadataFilter == nil or deepEqual(entry.metadata, metadataFilter)) then total = total + entry.amount end end
    return { success = true, hasItem = total >= normalizedAmount, count = total }
end

function ContainerService:AddItemToContainer(containerId, itemName, amount, metadata, preferredSlot)
    if not self.initialized then return self:_Failure(Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.')) end
    local validId, normalizedId, idError = self:ValidateContainerId(containerId)
    if not validId then return self:_Failure(idError) end
    local found, item, itemError = self:ResolveItem(itemName)
    if not found then return self:_Failure(itemError) end
    local validAmount, normalizedAmount, amountError = self:ValidateAmount(amount)
    if not validAmount then return self:_Failure(amountError) end
    local metadataOk, normalizedMetadata, metadataError = self:ValidateMetadata(metadata, true)
    if not metadataOk then return self:_Failure(metadataError) end
    local result = self:_WithContainerLock(normalizedId, nil, function()
        for _ = 1, 3 do
            local container, containerError = self:_LoadContainer(normalizedId)
            if not container then return self:_Failure(containerError) end
            local plan, planError = self:_PlanAdd({ items = container.items, weight = container.weight, slotsUsed = container.slotsUsed }, container.slots, container.maxWeight, item, normalizedAmount, normalizedMetadata, preferredSlot)
            if not plan then return self:_Failure(planError) end
            local operations, operationError = self:_OperationsForAdd('container', normalizedId, plan)
            if not operations then return self:_Failure(operationError) end
            local persisted = Flux.ContainerRepository:ApplyInventoryOperations(operations)
            if persisted.success then
                container.items, container.weight, container.slotsUsed = plan.snapshot.items, plan.snapshot.weight, plan.snapshot.slotsUsed
                self.metrics.itemsAdded = self.metrics.itemsAdded + normalizedAmount
                return { success = true, container = self:_Snapshot(container), items = copyValue(plan.affectedItems), slot = plan.affectedSlot, amountAdded = normalizedAmount }
            end
            if not plan.created then return self:_Failure(Flux.CreateContainerError('PERSISTENCE_FAILED', 'Container item could not be persisted.', persisted.error)) end
        end
        return self:_Failure(Flux.CreateContainerError('DUPLICATE_CONTAINER', 'Inventory item ID could not be generated uniquely.'))
    end)
    if result.success then self:_Emit('CONTAINER_ITEM_ADDED', { containerId = normalizedId, items = result.items, slot = result.slot, amount = result.amountAdded }) end
    return result
end

function ContainerService:_RemoveFromContainer(containerId, planFactory)
    local result = self:_WithContainerLock(containerId, nil, function()
        local container, containerError = self:_LoadContainer(containerId)
        if not container then return self:_Failure(containerError) end
        local plan, planError = planFactory(container)
        if not plan then return self:_Failure(planError) end
        local operations = self:_OperationsForRemoval('container', containerId, plan)
        local persisted = Flux.ContainerRepository:ApplyInventoryOperations(operations)
        if not persisted.success then return self:_Failure(Flux.CreateContainerError('TRANSACTION_FAILED', 'Container item removal could not be committed.', persisted.error)) end
        container.items, container.weight, container.slotsUsed = plan.snapshot.items, plan.snapshot.weight, plan.snapshot.slotsUsed
        self.metrics.itemsRemoved = self.metrics.itemsRemoved + plan.amountRemoved
        return { success = true, container = self:_Snapshot(container), items = copyValue(plan.removed), amountRemoved = plan.amountRemoved }
    end)
    if result.success then self:_Emit('CONTAINER_ITEM_REMOVED', { containerId = containerId, items = result.items, amount = result.amountRemoved }) end
    return result
end

function ContainerService:RemoveItemFromContainer(containerId, itemName, amount, metadata)
    local validId, normalizedId, idError = self:ValidateContainerId(containerId)
    if not validId then return self:_Failure(idError) end
    local found, item, itemError = self:ResolveItem(itemName)
    if not found then return self:_Failure(itemError) end
    local validAmount, normalizedAmount, amountError = self:ValidateAmount(amount)
    if not validAmount then return self:_Failure(amountError) end
    local metadataFilter = nil
    if metadata ~= nil then
        local metadataOk, normalizedMetadata, metadataError = self:ValidateMetadata(metadata, true)
        if not metadataOk then return self:_Failure(metadataError) end
        metadataFilter = normalizedMetadata
    end
    return self:_RemoveFromContainer(normalizedId, function(container)
        return self:_PlanRemoveMatching({ items = container.items, weight = container.weight, slotsUsed = container.slotsUsed }, container.slots, container.maxWeight, item.name, normalizedAmount, metadataFilter)
    end)
end

function ContainerService:RemoveContainerItemBySlot(containerId, slot, amount)
    local validId, normalizedId, idError = self:ValidateContainerId(containerId)
    if not validId then return self:_Failure(idError) end
    local validAmount, normalizedAmount, amountError = self:ValidateAmount(amount)
    if not validAmount then return self:_Failure(amountError) end
    return self:_RemoveFromContainer(normalizedId, function(container)
        local validSlot, normalizedSlot, slotError = self:ValidateSlot(slot, container.slots)
        if not validSlot then return nil, slotError end
        local item = self:_FindBySlot(container.items, normalizedSlot)
        if not item then return nil, Flux.CreateContainerError('ITEM_NOT_FOUND', 'Container slot is empty.') end
        return self:_PlanRemoveById({ items = container.items, weight = container.weight, slotsUsed = container.slotsUsed }, container.slots, container.maxWeight, item.inventoryItemId, normalizedAmount)
    end)
end

function ContainerService:RemoveContainerItemById(containerId, inventoryItemId, amount)
    local validId, normalizedId, idError = self:ValidateContainerId(containerId)
    if not validId then return self:_Failure(idError) end
    if type(inventoryItemId) ~= 'string' then return self:_Failure(Flux.CreateContainerError('ITEM_NOT_FOUND', 'Container inventory item ID is invalid.')) end
    local validAmount, normalizedAmount, amountError = self:ValidateAmount(amount)
    if not validAmount then return self:_Failure(amountError) end
    return self:_RemoveFromContainer(normalizedId, function(container)
        return self:_PlanRemoveById({ items = container.items, weight = container.weight, slotsUsed = container.slotsUsed }, container.slots, container.maxWeight, inventoryItemId, normalizedAmount)
    end)
end

function ContainerService:MoveContainerItem(containerId, fromSlot, toSlot)
    local validId, normalizedId, idError = self:ValidateContainerId(containerId)
    if not validId then return self:_Failure(idError) end
    local result = self:_WithContainerLock(normalizedId, nil, function()
        local container, containerError = self:_LoadContainer(normalizedId)
        if not container then return self:_Failure(containerError) end
        local validFrom, normalizedFrom, fromError = self:ValidateSlot(fromSlot, container.slots)
        if not validFrom then return self:_Failure(fromError) end
        local validTo, normalizedTo, toError = self:ValidateSlot(toSlot, container.slots)
        if not validTo then return self:_Failure(toError) end
        local plan, planError = self:_PlanMove({ items = container.items, weight = container.weight, slotsUsed = container.slotsUsed }, container.slots, container.maxWeight, normalizedFrom, normalizedTo)
        if not plan then return self:_Failure(planError) end
        if not plan.unchanged then
            local operations = self:_OperationsForRemoval('container', normalizedId, plan)
            local persisted = Flux.ContainerRepository:ApplyInventoryOperations(operations)
            if not persisted.success then return self:_Failure(Flux.CreateContainerError('TRANSACTION_FAILED', 'Container item move could not be committed.', persisted.error)) end
            self.metrics.itemsMoved = self.metrics.itemsMoved + 1
        end
        container.items, container.weight, container.slotsUsed = plan.snapshot.items, plan.snapshot.weight, plan.snapshot.slotsUsed
        return { success = true, container = self:_Snapshot(container), fromSlot = normalizedFrom, toSlot = normalizedTo, unchanged = plan.unchanged == true }
    end)
    if result.success and not result.unchanged then self:_Emit('CONTAINER_ITEM_MOVED', { containerId = normalizedId, fromSlot = result.fromSlot, toSlot = result.toSlot }) end
    return result
end

function ContainerService:_Transfer(source, containerId, slot, amount, direction)
    local player, playerFailure = self:_GetActivePlayer(source)
    if not player then return playerFailure end
    local validId, normalizedId, idError = self:ValidateContainerId(containerId)
    if not validId then return self:_Failure(idError) end
    local validAmount, normalizedAmount, amountError = self:ValidateAmount(amount)
    if not validAmount then return self:_Failure(amountError) end
    local characterId = player:GetCharacterId()
    local accessAction = direction == 'deposit' and 'deposit' or 'withdraw'
    local result = self:_WithCompositeLocks({ { key = 'player:' .. characterId, kind = 'player', id = characterId }, { key = 'container:' .. normalizedId, kind = 'container', id = normalizedId } }, nil, function()
        if not self:_EnsureCurrentPlayer(player, characterId) then return self:_Failure(Flux.CreateContainerError('PLAYER_NOT_LOADED', 'Player runtime changed before the transfer could run.')) end
        local container, containerError = self:_LoadContainer(normalizedId)
        if not container then return self:_Failure(containerError) end
        local access = self:CanAccess(player:GetSource(), container, accessAction)
        if not access.success then return access end
        local playerSnapshot, playerSnapshotError = self:_BuildPlayerInventory(player)
        if not playerSnapshot then return self:_Failure(Flux.CreateContainerError('TRANSFER_FAILED', 'Player inventory is invalid.', playerSnapshotError)) end
        local sourceSnapshot = direction == 'deposit' and playerSnapshot or { items = container.items, weight = container.weight, slotsUsed = container.slotsUsed }
        local sourceSlots = direction == 'deposit' and Flux.InventoryService.maxSlots or container.slots
        local sourceWeight = direction == 'deposit' and Flux.InventoryService.maxWeight or container.maxWeight
        local validSourceSlot, normalizedSourceSlot, sourceSlotError = self:ValidateSlot(slot, sourceSlots)
        if not validSourceSlot then return self:_Failure(sourceSlotError) end
        local sourceItem = self:_FindBySlot(sourceSnapshot.items, normalizedSourceSlot)
        if not sourceItem then return self:_Failure(Flux.CreateContainerError('ITEM_NOT_FOUND', 'Source inventory slot is empty.')) end
        local removePlan, removeError = self:_PlanRemoveById(sourceSnapshot, sourceSlots, sourceWeight, sourceItem.inventoryItemId, normalizedAmount)
        if not removePlan then return self:_Failure(removeError) end
        local found, item, itemError = self:ResolveItem(sourceItem.name)
        if not found then return self:_Failure(itemError) end
        local destinationSnapshot = direction == 'deposit' and { items = container.items, weight = container.weight, slotsUsed = container.slotsUsed } or playerSnapshot
        local destinationSlots = direction == 'deposit' and container.slots or Flux.InventoryService.maxSlots
        local destinationWeight = direction == 'deposit' and container.maxWeight or Flux.InventoryService.maxWeight
        local addPlan, addError = self:_PlanAdd(destinationSnapshot, destinationSlots, destinationWeight, item, normalizedAmount, sourceItem.metadata)
        if not addPlan then return self:_Failure(addError) end
        local playerPlan, containerPlan
        if direction == 'deposit' then
            playerPlan, containerPlan = removePlan, addPlan
        else
            playerPlan, containerPlan = addPlan, removePlan
        end
        local operations = self:_OperationsForRemoval('player', characterId, playerPlan)
        if direction == 'withdraw' then operations = self:_OperationsForAdd('player', characterId, playerPlan) end
        local containerOperations
        if direction == 'deposit' then containerOperations = self:_OperationsForAdd('container', normalizedId, containerPlan) else containerOperations = self:_OperationsForRemoval('container', normalizedId, containerPlan) end
        if not operations then return self:_Failure(Flux.CreateContainerError('PERSISTENCE_FAILED', 'Player inventory transfer operations could not be prepared.')) end
        if not containerOperations then return self:_Failure(Flux.CreateContainerError('PERSISTENCE_FAILED', 'Container inventory transfer operations could not be prepared.')) end
        for _, operation in ipairs(containerOperations) do operations[#operations + 1] = operation end
        local persisted = Flux.ContainerRepository:ApplyInventoryOperations(operations)
        if not persisted.success then return self:_Failure(Flux.CreateContainerError('TRANSACTION_FAILED', 'Inventory transfer could not be committed.', persisted.error)) end
        local nextPlayer = direction == 'deposit' and removePlan.snapshot or addPlan.snapshot
        if not self:_ApplyPlayerInventory(player, nextPlayer) then return self:_Failure(Flux.CreateContainerError('TRANSFER_FAILED', 'Committed player inventory snapshot was rejected.')) end
        local nextContainer = direction == 'deposit' and addPlan.snapshot or removePlan.snapshot
        container.items, container.weight, container.slotsUsed = nextContainer.items, nextContainer.weight, nextContainer.slotsUsed
        self.metrics.transfers = self.metrics.transfers + 1
        return { success = true, container = self:_Snapshot(container), item = copyValue(sourceItem), amount = normalizedAmount, playerInventory = copyValue(nextPlayer.items) }
    end)
    if result.success then
        local event = direction == 'deposit' and 'CONTAINER_ITEM_DEPOSITED' or 'CONTAINER_ITEM_WITHDRAWN'
        self:_Emit(event, { source = player:GetSource(), characterId = characterId, containerId = normalizedId, item = result.item, amount = result.amount })
    end
    return result
end

function ContainerService:TransferPlayerItemToContainer(source, playerSlot, containerId, amount)
    return self:_Transfer(source, containerId, playerSlot, amount, 'deposit')
end

function ContainerService:TransferContainerItemToPlayer(source, containerId, containerSlot, amount)
    return self:_Transfer(source, containerId, containerSlot, amount, 'withdraw')
end

function ContainerService:TransferContainerItem(fromContainerId, fromSlot, toContainerId, amount)
    local validFrom, normalizedFrom, fromError = self:ValidateContainerId(fromContainerId)
    if not validFrom then return self:_Failure(fromError) end
    local validTo, normalizedTo, toError = self:ValidateContainerId(toContainerId)
    if not validTo then return self:_Failure(toError) end
    if normalizedFrom == normalizedTo then return self:_Failure(Flux.CreateContainerError('TRANSFER_FAILED', 'Container-to-container transfer requires different containers.')) end
    local validAmount, normalizedAmount, amountError = self:ValidateAmount(amount)
    if not validAmount then return self:_Failure(amountError) end
    local result = self:_WithCompositeLocks({ { key = 'container:' .. normalizedFrom, kind = 'container', id = normalizedFrom }, { key = 'container:' .. normalizedTo, kind = 'container', id = normalizedTo } }, nil, function()
        local from, fromLoadError = self:_LoadContainer(normalizedFrom)
        if not from then return self:_Failure(fromLoadError) end
        local to, toLoadError = self:_LoadContainer(normalizedTo)
        if not to then return self:_Failure(toLoadError) end
        local validSlot, normalizedSlot, slotError = self:ValidateSlot(fromSlot, from.slots)
        if not validSlot then return self:_Failure(slotError) end
        local sourceItem = self:_FindBySlot(from.items, normalizedSlot)
        if not sourceItem then return self:_Failure(Flux.CreateContainerError('ITEM_NOT_FOUND', 'Source container slot is empty.')) end
        local removePlan, removeError = self:_PlanRemoveById({ items = from.items, weight = from.weight, slotsUsed = from.slotsUsed }, from.slots, from.maxWeight, sourceItem.inventoryItemId, normalizedAmount)
        if not removePlan then return self:_Failure(removeError) end
        local found, item, itemError = self:ResolveItem(sourceItem.name)
        if not found then return self:_Failure(itemError) end
        local addPlan, addError = self:_PlanAdd({ items = to.items, weight = to.weight, slotsUsed = to.slotsUsed }, to.slots, to.maxWeight, item, normalizedAmount, sourceItem.metadata)
        if not addPlan then return self:_Failure(addError) end
        local operations = self:_OperationsForRemoval('container', normalizedFrom, removePlan)
        local additions, additionsError = self:_OperationsForAdd('container', normalizedTo, addPlan)
        if not additions then return self:_Failure(additionsError) end
        for _, operation in ipairs(additions) do operations[#operations + 1] = operation end
        local persisted = Flux.ContainerRepository:ApplyInventoryOperations(operations)
        if not persisted.success then return self:_Failure(Flux.CreateContainerError('TRANSACTION_FAILED', 'Container transfer could not be committed.', persisted.error)) end
        from.items, from.weight, from.slotsUsed = removePlan.snapshot.items, removePlan.snapshot.weight, removePlan.snapshot.slotsUsed
        to.items, to.weight, to.slotsUsed = addPlan.snapshot.items, addPlan.snapshot.weight, addPlan.snapshot.slotsUsed
        self.metrics.transfers = self.metrics.transfers + 1
        return { success = true, fromContainer = self:_Snapshot(from), toContainer = self:_Snapshot(to), item = copyValue(sourceItem), amount = normalizedAmount }
    end)
    if result.success then self:_Emit('CONTAINER_ITEM_TRANSFERRED', { fromContainerId = normalizedFrom, toContainerId = normalizedTo, item = result.item, amount = result.amount }) end
    return result
end

function ContainerService:OpenContainer(source, containerId)
    local player, playerFailure = self:_GetActivePlayer(source)
    if not player then return playerFailure end
    local validId, normalizedId, idError = self:ValidateContainerId(containerId)
    if not validId then return self:_Failure(idError) end
    return self:_WithContainerLock(normalizedId, nil, function()
        if not self:_EnsureCurrentPlayer(player, player:GetCharacterId()) then
            return self:_Failure(Flux.CreateContainerError('PLAYER_NOT_LOADED', 'Player runtime changed before the container could be opened.'))
        end
        local container, containerError = self:_LoadContainer(normalizedId)
        if not container then return self:_Failure(containerError) end
        local access = self:CanAccess(player:GetSource(), container, 'view')
        if not access.success then return access end
        local existing = self.openBySource[player:GetSource()]
        if existing and existing ~= container.containerId then
            local closed = self:CloseContainer(player:GetSource(), existing)
            if not closed.success then return closed end
        end
        local viewers = self.viewersByContainer[container.containerId] or {}
        if self.exclusiveViews and next(viewers) ~= nil and not viewers[player:GetSource()] then return self:_Failure(Flux.CreateContainerError('CONTAINER_IN_USE', 'Container is configured for exclusive viewing.')) end
        viewers[player:GetSource()] = true
        self.viewersByContainer[container.containerId], self.openBySource[player:GetSource()] = viewers, container.containerId
        if type(player._SetOpenContainerId) == 'function' then player:_SetOpenContainerId(container.containerId) end
        self:_Emit('CONTAINER_OPENED', { source = player:GetSource(), characterId = player:GetCharacterId(), containerId = container.containerId })
        return { success = true, container = self:_Snapshot(container) }
    end)
end

-- A source can normally appear in just one viewer map. Iterate every map on
-- cleanup anyway, so a partially interrupted open/close cannot leave a stale
-- viewer or an openContainerId behind.
function ContainerService:_DetachSourceFromAllViewers(playerSource)
    local removedContainerIds = {}
    for containerId, viewers in pairs(self.viewersByContainer or {}) do
        if viewers[playerSource] then
            viewers[playerSource] = nil
            removedContainerIds[#removedContainerIds + 1] = containerId
            if next(viewers) == nil then
                self.viewersByContainer[containerId] = nil
            end
        end
    end
    table.sort(removedContainerIds)

    local previouslyOpen = self.openBySource[playerSource]
    self.openBySource[playerSource] = nil

    local player = Flux.PlayerService and Flux.PlayerService.GetBySource and Flux.PlayerService:GetBySource(playerSource) or nil
    if player and type(player._SetOpenContainerId) == 'function' then
        player:_SetOpenContainerId(nil)
    end

    return previouslyOpen, removedContainerIds, player
end

function ContainerService:CloseContainer(source, containerId)
    local playerSource = normalizeSource(source)
    if not playerSource or playerSource <= 0 then return self:_Failure(Flux.CreateContainerError('INVALID_SOURCE', 'A valid player source is required.')) end
    local opened = self.openBySource[playerSource]
    local requestedContainerId = nil
    if containerId ~= nil then
        local validId, normalizedId, idError = self:ValidateContainerId(containerId)
        if not validId then return self:_Failure(idError) end
        requestedContainerId = normalizedId
        if opened and opened ~= requestedContainerId then
            return self:_Failure(Flux.CreateContainerError('CONTAINER_NOT_FOUND', 'Requested container is not open for this player.'))
        end
    end

    local previouslyOpen, removedContainerIds, player = self:_DetachSourceFromAllViewers(playerSource)
    local closedContainerId = previouslyOpen or requestedContainerId or removedContainerIds[1]
    if not closedContainerId then return { success = true, alreadyClosed = true, removedViewerMappings = 0 } end
    local removedViewerMappings = #removedContainerIds

    -- There is normally one entry. Emit each removed container defensively if
    -- a stale runtime state had associated the source with more than one.
    if #removedContainerIds == 0 then
        removedContainerIds[1] = closedContainerId
    end
    for _, removedContainerId in ipairs(removedContainerIds) do
        local viewers = self.viewersByContainer[removedContainerId] or {}
        local viewerCount = 0
        for _ in pairs(viewers) do viewerCount = viewerCount + 1 end
        if Flux.Config.General and Flux.Config.General.Debug then
            Flux.Logger:Debug('Containers', ('Container view closed | container: %s | viewers: %s | sourceIsViewer: false'):format(
                removedContainerId,
                viewerCount
            ))
        end
        self:_Emit('CONTAINER_CLOSED', {
            source = playerSource,
            characterId = player and player:GetCharacterId() or nil,
            containerId = removedContainerId
        })
    end
    return {
        success = true,
        containerId = closedContainerId,
        removedViewerMappings = removedViewerMappings
    }
end

function ContainerService:IsContainerOpenBy(source, containerId)
    local playerSource = normalizeSource(source)
    local validId, normalizedId = self:ValidateContainerId(containerId)
    if not playerSource or playerSource <= 0 or not validId then return false end
    return self.openBySource[playerSource] == normalizedId
end

function ContainerService:GetContainerViewers(containerId)
    local validId, normalizedId, idError = self:ValidateContainerId(containerId)
    if not validId then return self:_Failure(idError) end
    local container, containerError = self:_LoadContainer(normalizedId)
    if not container then return self:_Failure(containerError) end
    local viewers = {}
    for source in pairs(self.viewersByContainer[normalizedId] or {}) do viewers[#viewers + 1] = source end
    table.sort(viewers)
    return { success = true, viewers = viewers }
end

function ContainerService:ClearSource(source, reason)
    local result = self:CloseContainer(source)
    if result.success and not result.alreadyClosed and Flux.Config.General and Flux.Config.General.Debug then
        Flux.Logger:Debug('Containers', ('Container viewer cleared | source: %s | reason: %s'):format(tostring(source), tostring(reason or 'unknown')))
    end
    return result
end

function ContainerService:GetMetrics()
    return copyValue(self.metrics or {})
end

function ContainerService:GetHealth()
    if self.initialized and Flux.Database and Flux.Database:IsReady() and Flux.ContainerRepository and Flux.ItemService and Flux.ItemService.initialized and Flux.InventoryService and Flux.InventoryService.initialized then
        return { status = HealthStates.HEALTHY, message = 'Container service and repository initialized.' }
    end
    return { status = HealthStates.UNHEALTHY, message = 'Container service is unavailable.' }
end

function ContainerService:Stop()
    -- Bootstrap stops PlayerService first, but this remains correct when the
    -- container service is stopped independently during an incomplete start.
    local sources = {}
    for source in pairs(self.openBySource or {}) do sources[#sources + 1] = source end
    for _, source in ipairs(sources) do self:CloseContainer(source) end
    self.openBySource = {}
    self.viewersByContainer = {}
    self.containerLocks = {}
    if self.initialized and Flux.ContainerRepository and Flux.Database and Flux.Database:IsReady() then
        local deleted = Flux.ContainerRepository:DeleteNonPersistent()
        if not deleted.success then Flux.Logger:Error('Containers', 'Non-persistent container cleanup failed during resource stop.') end
    end
    self.initialized = false
end
