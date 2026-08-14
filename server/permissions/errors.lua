Flux.PermissionErrors = {
    INVALID_SOURCE = 'FLX-PERM-001',
    PLAYER_NOT_LOADED = 'FLX-PERM-002',
    INVALID_PERMISSION = 'FLX-PERM-003',
    PERMISSION_NOT_REGISTERED = 'FLX-PERM-004',
    INVALID_PERMISSIONS_LIST = 'FLX-PERM-005',
    DATABASE_FAILURE = 'FLX-PERM-006',
    OVERRIDE_NOT_FOUND = 'FLX-PERM-007',
    INVALID_EFFECT = 'FLX-PERM-008',
    SERVICE_UNAVAILABLE = 'FLX-PERM-009',
    RUNTIME_MUTATION_FAILURE = 'FLX-PERM-010',
    CONCURRENT_OPERATION = 'FLX-PERM-011',
    REFRESH_FAILURE = 'FLX-PERM-012',
    CHARACTER_MISSING = 'FLX-PERM-013',
    RUNTIME_INVALID = 'FLX-PERM-014'
}

function Flux.CreatePermissionError(kind, message, details)
    return {
        code = Flux.PermissionErrors[kind] or Flux.PermissionErrors.DATABASE_FAILURE,
        type = kind,
        message = message or 'Permission operation failed.',
        details = details
    }
end
