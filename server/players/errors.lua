Flux.PlayerErrors = {
    INVALID_SOURCE = 'FLX-PLY-001',
    ACCOUNT_NOT_LOADED = 'FLX-PLY-002',
    SESSION_NOT_ACTIVE = 'FLX-PLY-003',
    CHARACTER_NOT_SELECTED = 'FLX-PLY-004',
    PLAYER_ALREADY_EXISTS = 'FLX-PLY-005',
    PLAYER_NOT_FOUND = 'FLX-PLY-006',
    CHARACTER_ALREADY_BOUND = 'FLX-PLY-007',
    SESSION_ALREADY_BOUND = 'FLX-PLY-008',
    SERVICE_NOT_READY = 'FLX-PLY-009',
    RUNTIME_CREATION_FAILED = 'FLX-PLY-010',
    RUNTIME_DESTRUCTION_FAILED = 'FLX-PLY-011'
}

if Flux.Logger and Flux.Logger.Debug then
    Flux.Logger:Debug('Player', 'Player errors module loaded.')
end

function Flux.CreatePlayerError(kind, message, details)
    return {
        code = Flux.PlayerErrors[kind] or Flux.PlayerErrors.RUNTIME_CREATION_FAILED,
        type = kind,
        message = message or 'Player runtime operation failed.',
        details = details
    }
end
