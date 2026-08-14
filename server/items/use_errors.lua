Flux.UsableItemErrors = {
    INVALID_SOURCE = 'FLX-USE-001',
    PLAYER_NOT_LOADED = 'FLX-USE-002',
    INVALID_ITEM_NAME = 'FLX-USE-003',
    ITEM_NOT_USABLE = 'FLX-USE-004',
    HANDLER_NOT_REGISTERED = 'FLX-USE-005',
    DUPLICATE_REGISTRATION = 'FLX-USE-006',
    INVALID_HANDLER = 'FLX-USE-007',
    INVENTORY_ITEM_NOT_FOUND = 'FLX-USE-008',
    INVALID_SLOT = 'FLX-USE-009',
    USE_IN_PROGRESS = 'FLX-USE-010',
    HANDLER_FAILED = 'FLX-USE-011',
    HANDLER_REJECTED = 'FLX-USE-012',
    INVALID_CONSUME_AMOUNT = 'FLX-USE-013',
    INVENTORY_CONSUME_FAILED = 'FLX-USE-014',
    SERVICE_UNAVAILABLE = 'FLX-USE-015',
    INVALID_INVENTORY_ITEM_ID = 'FLX-USE-016'
}

function Flux.CreateUsableItemError(kind, message, details)
    return {
        code = Flux.UsableItemErrors[kind] or Flux.UsableItemErrors.HANDLER_FAILED,
        type = kind,
        message = message or 'Usable item operation failed.',
        details = details
    }
end
