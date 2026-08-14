Flux.ContainerRepository = Flux.Repository:Create('containers')

local Repository = Flux.ContainerRepository
local containerColumns = [[container_id, container_type, name, label, owner_type, owner_id,
    slots, max_weight, metadata, persistent, created_at, updated_at]]
local itemColumns = 'inventory_item_id, container_id, slot, item_name, amount, metadata, created_at, updated_at'

function Repository:FindByContainerId(containerId)
    return self:single(('SELECT %s FROM flux_containers WHERE container_id = ? LIMIT 1'):format(containerColumns), { containerId })
end

function Repository:FindItemsByContainerId(containerId)
    return self:query(('SELECT %s FROM flux_container_inventory WHERE container_id = ? ORDER BY slot ASC, id ASC'):format(itemColumns), { containerId })
end

function Repository:FindByOwner(ownerType, ownerId)
    return self:query(('SELECT %s FROM flux_containers WHERE owner_type = ? AND owner_id = ? ORDER BY created_at ASC, id ASC'):format(containerColumns), {
        ownerType,
        ownerId
    })
end

function Repository:Create(container)
    return self.database:Insert([[INSERT INTO flux_containers
        (container_id, container_type, name, label, owner_type, owner_id, slots, max_weight, metadata, persistent)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)]], {
        container.containerId,
        container.type,
        container.name,
        container.label,
        container.ownerType == 'none' and nil or container.ownerType,
        container.ownerType == 'none' and nil or container.ownerId,
        container.slots,
        container.maxWeight,
        container.metadataJson,
        container.persistent and 1 or 0
    })
end

function Repository:Delete(containerId)
    return self.database:Execute('DELETE FROM flux_containers WHERE container_id = ?', { containerId })
end

function Repository:DeleteNonPersistent()
    return self.database:Execute('DELETE FROM flux_containers WHERE persistent = ?', { 0 })
end

-- Operations are built by ContainerService only. Keeping all table names and
-- SQL here preserves the repository boundary while one transaction can update
-- character and container inventories together.
function Repository:ApplyInventoryOperations(operations)
    local queries = {}
    for _, operation in ipairs(operations or {}) do
        local tableName = operation.target == 'player' and 'flux_character_inventory' or 'flux_container_inventory'
        local ownerColumn = operation.target == 'player' and 'character_id' or 'container_id'
        if operation.kind == 'insert' then
            queries[#queries + 1] = {
                query = ('INSERT INTO %s (inventory_item_id, %s, slot, item_name, amount, metadata) VALUES (?, ?, ?, ?, ?, ?)'):format(tableName, ownerColumn),
                values = { operation.inventoryItemId, operation.ownerId, operation.slot, operation.name, operation.amount, operation.metadataJson }
            }
        elseif operation.kind == 'amount' then
            queries[#queries + 1] = {
                query = ('UPDATE %s SET amount = ?, updated_at = CURRENT_TIMESTAMP WHERE %s = ? AND inventory_item_id = ?'):format(tableName, ownerColumn),
                values = { operation.amount, operation.ownerId, operation.inventoryItemId }
            }
        elseif operation.kind == 'delete' then
            queries[#queries + 1] = {
                query = ('DELETE FROM %s WHERE %s = ? AND inventory_item_id = ?'):format(tableName, ownerColumn),
                values = { operation.ownerId, operation.inventoryItemId }
            }
        elseif operation.kind == 'slot' then
            queries[#queries + 1] = {
                query = ('UPDATE %s SET slot = ?, updated_at = CURRENT_TIMESTAMP WHERE %s = ? AND inventory_item_id = ?'):format(tableName, ownerColumn),
                values = { operation.slot, operation.ownerId, operation.inventoryItemId }
            }
        else
            return { success = false, error = 'Unsupported container inventory operation.' }
        end
    end
    if #queries == 0 then
        return { success = true }
    end
    return self:transaction(queries)
end
