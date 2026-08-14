Flux.SessionErrors = {
    INVALID_ACCOUNT = 'FLX-SES-001',
    SESSION_NOT_FOUND = 'FLX-SES-002',
    DUPLICATE_ACTIVE_SESSION = 'FLX-SES-003',
    PERSISTENCE_FAILED = 'FLX-SES-004',
    INVALID_SOURCE = 'FLX-SES-005',
    SERVICE_NOT_READY = 'FLX-SES-006',
    ACCOUNT_SESSION_MISMATCH = 'FLX-SES-007'
}

function Flux.CreateSessionError(kind, message, details)
    return {
        code = Flux.SessionErrors[kind] or Flux.SessionErrors.PERSISTENCE_FAILED,
        type = kind,
        message = message or 'Session operation failed.',
        details = details
    }
end
