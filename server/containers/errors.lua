Flux.ContainerErrors = {
    INVALID_SOURCE = 'FLX-CNT-001',
    PLAYER_NOT_LOADED = 'FLX-CNT-002',
    CONTAINER_NOT_FOUND = 'FLX-CNT-003',
    INVALID_CONTAINER_TYPE = 'FLX-CNT-004',
    INVALID_OWNER = 'FLX-CNT-005',
    INVALID_SLOTS = 'FLX-CNT-006',
    INVALID_WEIGHT = 'FLX-CNT-007',
    INVALID_METADATA = 'FLX-CNT-008',
    INVALID_ITEM = 'FLX-CNT-009',
    INVALID_AMOUNT = 'FLX-CNT-010',
    INVALID_SLOT = 'FLX-CNT-011',
    SLOT_OCCUPIED = 'FLX-CNT-012',
    ITEM_NOT_FOUND = 'FLX-CNT-013',
    WEIGHT_EXCEEDED = 'FLX-CNT-014',
    SLOTS_FULL = 'FLX-CNT-015',
    PERSISTENCE_FAILED = 'FLX-CNT-016',
    TRANSACTION_FAILED = 'FLX-CNT-017',
    CONCURRENCY = 'FLX-CNT-018',
    ACCESS_DENIED = 'FLX-CNT-019',
    CONTAINER_IN_USE = 'FLX-CNT-020',
    DUPLICATE_CONTAINER = 'FLX-CNT-021',
    CORRUPT_ROW = 'FLX-CNT-022',
    TRANSFER_FAILED = 'FLX-CNT-023',
    INVALID_ACTION = 'FLX-CNT-024',
    SERVICE_UNAVAILABLE = 'FLX-CNT-025'
}

function Flux.CreateContainerError(kind, message, details)
    return {
        code = Flux.ContainerErrors[kind] or Flux.ContainerErrors.TRANSACTION_FAILED,
        type = kind,
        message = message or 'Container operation failed.',
        details = details
    }
end
