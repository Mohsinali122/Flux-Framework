Flux.InventoryErrors = {
    INVALID_SOURCE = 'FLX-INV-001',
    PLAYER_NOT_LOADED = 'FLX-INV-002',
    INVALID_ITEM = 'FLX-INV-003',
    INVALID_AMOUNT = 'FLX-INV-004',
    INVALID_METADATA = 'FLX-INV-005',
    INVENTORY_FULL = 'FLX-INV-006',
    OVERWEIGHT = 'FLX-INV-007',
    INVALID_SLOT = 'FLX-INV-008',
    SLOT_CONFLICT = 'FLX-INV-009',
    ITEM_NOT_FOUND = 'FLX-INV-010',
    INSUFFICIENT_AMOUNT = 'FLX-INV-011',
    PERSISTENCE_FAILED = 'FLX-INV-012',
    TRANSACTION_FAILED = 'FLX-INV-013',
    CONCURRENCY_CONFLICT = 'FLX-INV-014',
    INVALID_INVENTORY_ITEM_ID = 'FLX-INV-015',
    MOVE_FAILED = 'FLX-INV-016',
    SERVICE_UNAVAILABLE = 'FLX-INV-017',
    CORRUPTED_PERSISTED_ROW = 'FLX-INV-018'
}

function Flux.CreateInventoryError(kind, message, details)
    return {
        code = Flux.InventoryErrors[kind] or Flux.InventoryErrors.TRANSACTION_FAILED,
        type = kind,
        message = message or 'Inventory operation failed.',
        details = details
    }
end
