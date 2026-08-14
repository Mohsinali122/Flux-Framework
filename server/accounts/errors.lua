Flux.AccountErrors = {
    DATABASE_NOT_READY = 'FLX-ACC-001',
    ACCOUNT_NOT_FOUND = 'FLX-ACC-002',
    ACCOUNT_CREATE_FAILED = 'FLX-ACC-003',
    IDENTIFIER_CONFLICT = 'FLX-ACC-004',
    DUPLICATE_CONNECTION = 'FLX-ACC-005',
    ACCOUNT_DISABLED = 'FLX-ACC-006',
    ACCOUNT_BANNED = 'FLX-ACC-007',
    AUTHENTICATION_FAILED = 'FLX-ACC-008'
}

function Flux.CreateAccountError(kind, message, details)
    return {
        code = Flux.AccountErrors[kind] or Flux.AccountErrors.AUTHENTICATION_FAILED,
        type = kind,
        message = message or 'Account authentication failed.',
        details = details
    }
end
