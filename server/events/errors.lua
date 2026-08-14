Flux.CallbackErrors = {
    INVALID_NAME = 'FLX-CBK-001',
    ALREADY_REGISTERED = 'FLX-CBK-002',
    NOT_FOUND = 'FLX-CBK-003',
    EXECUTION_FAILED = 'FLX-CBK-004',
    INVALID_SOURCE = 'FLX-CBK-005',
    INVALID_HANDLER = 'FLX-CBK-006',
    TIMEOUT = 'FLX-CBK-007'
}

function Flux.CreateCallbackError(kind, message, details)
    return {
        code = Flux.CallbackErrors[kind] or Flux.CallbackErrors.EXECUTION_FAILED,
        type = kind,
        message = message or 'Callback operation failed.',
        details = details
    }
end
