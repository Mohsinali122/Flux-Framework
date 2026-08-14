Flux.MoneyErrors = {
    INVALID_SOURCE = 'FLX-MNY-001',
    PLAYER_NOT_LOADED = 'FLX-MNY-002',
    INVALID_MONEY_TYPE = 'FLX-MNY-003',
    INVALID_AMOUNT = 'FLX-MNY-004',
    INSUFFICIENT_FUNDS = 'FLX-MNY-005',
    INVALID_REASON = 'FLX-MNY-006',
    PERSISTENCE_FAILED = 'FLX-MNY-007',
    TRANSACTION_FAILED = 'FLX-MNY-008',
    CONCURRENT_OPERATION = 'FLX-MNY-009',
    SERVICE_NOT_READY = 'FLX-MNY-010',
    INVALID_CHARACTER_RUNTIME = 'FLX-MNY-011',
    BALANCE_INVALID = 'FLX-MNY-012'
}

function Flux.CreateMoneyError(kind, message, details)
    return {
        code = Flux.MoneyErrors[kind] or Flux.MoneyErrors.TRANSACTION_FAILED,
        type = kind,
        message = message or 'Money operation failed.',
        details = details
    }
end
