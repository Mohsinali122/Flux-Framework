Flux.ItemErrors = {
    INVALID_ITEM_NAME = 'FLX-ITM-001',
    ITEM_NOT_FOUND = 'FLX-ITM-002',
    INVALID_ITEM_DEFINITION = 'FLX-ITM-003',
    DUPLICATE_ITEM_DEFINITION = 'FLX-ITM-004',
    INVALID_ITEM_LABEL = 'FLX-ITM-005',
    INVALID_ITEM_WEIGHT = 'FLX-ITM-006',
    INVALID_ITEM_CATEGORY = 'FLX-ITM-007',
    INVALID_METADATA = 'FLX-ITM-008',
    INVALID_REGISTRY = 'FLX-ITM-009',
    SERVICE_UNAVAILABLE = 'FLX-ITM-010'
}

function Flux.CreateItemError(kind, message, details)
    return {
        code = Flux.ItemErrors[kind] or Flux.ItemErrors.INVALID_ITEM_DEFINITION,
        type = kind,
        message = message or 'Item operation failed.',
        details = details
    }
end
