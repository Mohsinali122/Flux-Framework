Flux.InventoryRepository = Flux.Repository:Create('inventory')

local Repository = Flux.InventoryRepository
local inventoryColumns = 'inventory_item_id, character_id, slot, item_name, amount, metadata, created_at, updated_at'

function Repository:FindByCharacterId(characterId)
    return self:query(('SELECT %s FROM flux_character_inventory WHERE character_id = ? ORDER BY slot ASC, id ASC'):format(inventoryColumns), {
        characterId
    })
end

function Repository:CreateEntries(entries)
    local queries = {}
    for _, entry in ipairs(entries) do
        queries[#queries + 1] = {
            query = [[INSERT INTO flux_character_inventory
                (inventory_item_id, character_id, slot, item_name, amount, metadata)
                VALUES (?, ?, ?, ?, ?, ?)]],
            values = {
                entry.inventoryItemId,
                entry.characterId,
                entry.slot,
                entry.name,
                entry.amount,
                entry.metadataJson
            }
        }
    end
    return self:transaction(queries)
end

function Repository:ApplyRemovals(operations)
    local queries = {}
    for _, operation in ipairs(operations) do
        if operation.kind == 'delete' then
            queries[#queries + 1] = {
                query = 'DELETE FROM flux_character_inventory WHERE character_id = ? AND inventory_item_id = ?',
                values = { operation.characterId, operation.inventoryItemId }
            }
        else
            queries[#queries + 1] = {
                query = [[UPDATE flux_character_inventory
                    SET amount = ?, updated_at = CURRENT_TIMESTAMP
                    WHERE character_id = ? AND inventory_item_id = ?]],
                values = { operation.amount, operation.characterId, operation.inventoryItemId }
            }
        end
    end
    return self:transaction(queries)
end

function Repository:AddToStack(characterId, inventoryItemId, amount)
    return self.database:Update([[UPDATE flux_character_inventory
        SET amount = ?, updated_at = CURRENT_TIMESTAMP
        WHERE character_id = ? AND inventory_item_id = ?]], {
        amount,
        characterId,
        inventoryItemId
    })
end

function Repository:MoveToEmptySlot(characterId, inventoryItemId, targetSlot)
    return self.database:Update([[UPDATE flux_character_inventory
        SET slot = ?, updated_at = CURRENT_TIMESTAMP
        WHERE character_id = ? AND inventory_item_id = ?]], {
        targetSlot,
        characterId,
        inventoryItemId
    })
end

function Repository:MergeSlots(characterId, sourceInventoryItemId, destinationInventoryItemId, destinationAmount)
    return self:transaction({
        {
            query = [[UPDATE flux_character_inventory
                SET amount = ?, updated_at = CURRENT_TIMESTAMP
                WHERE character_id = ? AND inventory_item_id = ?]],
            values = { destinationAmount, characterId, destinationInventoryItemId }
        },
        {
            query = 'DELETE FROM flux_character_inventory WHERE character_id = ? AND inventory_item_id = ?',
            values = { characterId, sourceInventoryItemId }
        }
    })
end

function Repository:SwapSlots(characterId, sourceInventoryItemId, destinationInventoryItemId, sourceSlot, destinationSlot, temporarySlot)
    return self:transaction({
        {
            query = [[UPDATE flux_character_inventory
                SET slot = ?, updated_at = CURRENT_TIMESTAMP
                WHERE character_id = ? AND inventory_item_id = ?]],
            values = { temporarySlot, characterId, sourceInventoryItemId }
        },
        {
            query = [[UPDATE flux_character_inventory
                SET slot = ?, updated_at = CURRENT_TIMESTAMP
                WHERE character_id = ? AND inventory_item_id = ?]],
            values = { sourceSlot, characterId, destinationInventoryItemId }
        },
        {
            query = [[UPDATE flux_character_inventory
                SET slot = ?, updated_at = CURRENT_TIMESTAMP
                WHERE character_id = ? AND inventory_item_id = ?]],
            values = { destinationSlot, characterId, sourceInventoryItemId }
        }
    })
end
