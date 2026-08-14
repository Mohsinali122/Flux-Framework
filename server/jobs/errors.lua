Flux.JobErrors = {
    INVALID_SOURCE = 'FLX-JOB-001',
    PLAYER_NOT_LOADED = 'FLX-JOB-002',
    CHARACTER_MISSING = 'FLX-JOB-003',
    INVALID_JOB = 'FLX-JOB-004',
    INVALID_GRADE = 'FLX-JOB-005',
    JOB_ALREADY_OWNED = 'FLX-JOB-006',
    JOB_NOT_OWNED = 'FLX-JOB-007',
    PRIMARY_JOB_CONFLICT = 'FLX-JOB-008',
    CANNOT_REMOVE_PRIMARY = 'FLX-JOB-009',
    DATABASE_FAILURE = 'FLX-JOB-010',
    CONCURRENT_OPERATION = 'FLX-JOB-011',
    SERVICE_NOT_READY = 'FLX-JOB-012',
    INVALID_DUTY_STATE = 'FLX-JOB-013',
    RUNTIME_INVALID = 'FLX-JOB-014'
}

function Flux.CreateJobError(kind, message, details)
    return {
        code = Flux.JobErrors[kind] or Flux.JobErrors.DATABASE_FAILURE,
        type = kind,
        message = message or 'Job operation failed.',
        details = details
    }
end
