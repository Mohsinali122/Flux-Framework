Flux.DatabaseErrors = {
    DRIVER_NOT_STARTED = 'FLX-DB-001',
    CONNECTION_FAILED = 'FLX-DB-002',
    QUERY_FAILED = 'FLX-DB-003',
    QUERY_TIMEOUT = 'FLX-DB-004',
    MIGRATION_FAILED = 'FLX-DB-005',
    TRANSACTION_FAILED = 'FLX-DB-006',
    INVALID_QUERY = 'FLX-DB-007',
    SERVICE_NOT_READY = 'FLX-DB-008',
    INVALID_PARAMETERS = 'FLX-DB-009'
}

function Flux.CreateDatabaseError(kind, message, details)
    return {
        code = Flux.DatabaseErrors[kind] or Flux.DatabaseErrors.QUERY_FAILED,
        type = kind,
        message = message or 'Database operation failed.',
        details = details
    }
end
