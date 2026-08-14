Flux.CharacterErrors = {
    INVALID_SOURCE = 'FLX-CHR-001',
    SERVICE_NOT_READY = 'FLX-CHR-002',
    SESSION_REQUIRED = 'FLX-CHR-003',
    ACCOUNT_REQUIRED = 'FLX-CHR-004',
    CHARACTER_NOT_FOUND = 'FLX-CHR-005',
    CHARACTER_NOT_OWNED = 'FLX-CHR-006',
    CHARACTER_LIMIT_REACHED = 'FLX-CHR-007',
    INVALID_NAME = 'FLX-CHR-008',
    INVALID_DATE_OF_BIRTH = 'FLX-CHR-009',
    INVALID_GENDER = 'FLX-CHR-010',
    CHARACTER_ALREADY_SELECTED = 'FLX-CHR-011',
    NO_CHARACTER_SELECTED = 'FLX-CHR-012',
    CHARACTER_DELETE_BLOCKED = 'FLX-CHR-013',
    CREATE_FAILED = 'FLX-CHR-014',
    UPDATE_FAILED = 'FLX-CHR-015',
    CHARACTER_INACTIVE = 'FLX-CHR-016',
    REQUEST_RATE_LIMITED = 'FLX-CHR-017'
}

function Flux.CreateCharacterError(kind, message, details)
    return {
        code = Flux.CharacterErrors[kind] or Flux.CharacterErrors.UPDATE_FAILED,
        type = kind,
        message = message or 'Character operation failed.',
        details = details
    }
end
