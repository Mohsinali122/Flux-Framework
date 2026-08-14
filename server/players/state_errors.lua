Flux.PlayerStateErrors = {
    INVALID_PLAYER = 'FLX-PST-001',
    INVALID_CHARACTER = 'FLX-PST-002',
    STATE_NOT_FOUND = 'FLX-PST-003',
    LOAD_FAILED = 'FLX-PST-004',
    SAVE_FAILED = 'FLX-PST-005',
    INVALID_METADATA = 'FLX-PST-006',
    INVALID_POSITION = 'FLX-PST-007',
    SERVICE_NOT_READY = 'FLX-PST-008',
    CONCURRENT_OPERATION = 'FLX-PST-009',
    INVALID_HEALTH = 'FLX-PST-010',
    INVALID_ARMOR = 'FLX-PST-011'
}

function Flux.CreatePlayerStateError(kind, message, details)
    return {
        code = Flux.PlayerStateErrors[kind] or Flux.PlayerStateErrors.SAVE_FAILED,
        type = kind,
        message = message or 'Player state operation failed.',
        details = details
    }
end
