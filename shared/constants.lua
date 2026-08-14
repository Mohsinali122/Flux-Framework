Flux = Flux or {}

Flux.Constants = {
    ResourceName = 'flux-core',
    CoreStates = {
        BOOTING = 'BOOTING',
        INITIALIZING = 'INITIALIZING',
        READY = 'READY',
        DEGRADED = 'DEGRADED',
        ERROR = 'ERROR',
        STOPPING = 'STOPPING'
    },
    HealthStates = {
        HEALTHY = 'healthy',
        DEGRADED = 'degraded',
        UNHEALTHY = 'unhealthy'
    },
    DatabaseStates = {
        UNINITIALIZED = 'UNINITIALIZED',
        CONNECTING = 'CONNECTING',
        READY = 'READY',
        DEGRADED = 'DEGRADED',
        FAILED = 'FAILED',
        STOPPED = 'STOPPED'
    },
    AccountStatuses = {
        ACTIVE = 'active',
        DISABLED = 'disabled',
        BANNED = 'banned'
    },
    CharacterStatuses = {
        ACTIVE = 'active',
        DISABLED = 'disabled',
        DELETED = 'deleted'
    },
    PlayerStates = {
        INITIALIZING = 'INITIALIZING',
        ACTIVE = 'ACTIVE',
        DESTROYING = 'DESTROYING',
        DESTROYED = 'DESTROYED'
    },
    MoneyTypes = {
        CASH = 'cash',
        BANK = 'bank'
    },
    JobFallback = 'unemployed',
    LogLevels = {
        DEBUG = 'DEBUG',
        INFO = 'INFO',
        WARN = 'WARN',
        ERROR = 'ERROR',
        CRITICAL = 'CRITICAL'
    }
}
