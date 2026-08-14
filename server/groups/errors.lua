Flux.GroupErrors = {
    INVALID_SOURCE = 'FLX-GRP-001',
    PLAYER_NOT_LOADED = 'FLX-GRP-002',
    INVALID_GROUP = 'FLX-GRP-003',
    GROUP_NOT_FOUND = 'FLX-GRP-004',
    ALREADY_MEMBER = 'FLX-GRP-005',
    NOT_MEMBER = 'FLX-GRP-006',
    INVALID_RANK = 'FLX-GRP-007',
    INVALID_TYPE = 'FLX-GRP-008',
    PRIMARY_MEMBERSHIP_ERROR = 'FLX-GRP-009',
    DATABASE_FAILURE = 'FLX-GRP-010',
    DUPLICATE_GROUP = 'FLX-GRP-011',
    CONCURRENCY_CONFLICT = 'FLX-GRP-012',
    SERVICE_UNAVAILABLE = 'FLX-GRP-013',
    INVALID_NAME_LABEL = 'FLX-GRP-014',
    GROUP_DELETION_BLOCKED = 'FLX-GRP-015',
    RUNTIME_INVALID = 'FLX-GRP-016'
}

function Flux.CreateGroupError(kind, message, details)
    return {
        code = Flux.GroupErrors[kind] or Flux.GroupErrors.DATABASE_FAILURE,
        type = kind,
        message = message or 'Group operation failed.',
        details = details
    }
end
