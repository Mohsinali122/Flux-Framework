Flux.Database = Flux.Database or {}

local Database = Flux.Database
local States = Flux.Constants.DatabaseStates
local HealthStates = Flux.Constants.HealthStates

Database.name = 'DatabaseService'

local function nowMilliseconds()
    return GetGameTimer()
end

local function compactQuery(query)
    return query:gsub('%s+', ' '):sub(1, 160)
end

function Database:Initialize()
    self.state = States.UNINITIALIZED
    self.lastError = nil
    self.metrics = {
        totalQueries = 0,
        successfulQueries = 0,
        failedQueries = 0,
        slowQueries = 0,
        transactions = 0,
        failedTransactions = 0,
        lastQueryAt = nil
    }
    self.driver = Flux.Config.Database.driver
    self.initialized = true

    if not Flux.Config.Database.enabled then
        self:SetState(States.STOPPED)
        Flux.Logger:Info('Database', 'Database layer is disabled by configuration.')
        return true
    end

    if self.driver ~= 'oxmysql' then
        local error = Flux.CreateDatabaseError('CONNECTION_FAILED', ('Unsupported database driver "%s".'):format(tostring(self.driver)))
        self:SetFailure(States.FAILED, error)
        return false, error
    end

    if GetResourceState('oxmysql') ~= 'started' or type(MySQL) ~= 'table' then
        local error = Flux.CreateDatabaseError('DRIVER_NOT_STARTED', 'oxmysql is missing or is not started.')
        self:SetFailure(States.FAILED, error)
        return false, error
    end

    self:SetState(States.CONNECTING)
    Flux.Logger:Info('Database', 'Driver: oxmysql')
    local result = self:Scalar('SELECT 1', {}, { allowConnecting = true, operation = 'connection test' })
    if not result.success or tonumber(result.data) ~= 1 then
        local error = result.error or Flux.CreateDatabaseError('CONNECTION_FAILED', 'Database connection test did not return the expected result.')
        error.code = Flux.DatabaseErrors.CONNECTION_FAILED
        error.type = 'CONNECTION_FAILED'
        self:SetFailure(States.FAILED, error)
        return false, error
    end

    self:SetState(States.READY)
    if Flux.Config.Database.connectionTimeout and result.duration > Flux.Config.Database.connectionTimeout then
        Flux.Logger:Warn('Database', ('Connection test exceeded the configured timeout (%dms) but completed.'):format(Flux.Config.Database.connectionTimeout))
    end
    Flux.Logger:Info('Database', 'Connection established.')
    return true
end

function Database:SetState(state)
    self.state = state
    self.stateChangedAt = os.time()
end

function Database:SetFailure(state, error)
    self.lastError = error
    self:SetState(state)
    Flux.Logger:Error('Database', ('%s: %s'):format(error.code or 'FLX-DB', error.message or 'Unknown database error.'))
end

function Database:IsReady()
    return self.state == States.READY
end

function Database:GetState()
    return self.state or States.UNINITIALIZED
end

function Database:_Validate(query, params, options)
    if type(query) ~= 'string' or query:match('^%s*$') then
        return nil, Flux.CreateDatabaseError('INVALID_QUERY', 'Query must be a non-empty SQL string.')
    end

    if params ~= nil and type(params) ~= 'table' then
        return nil, Flux.CreateDatabaseError('INVALID_PARAMETERS', 'Query parameters must be a table or nil.')
    end

    if params == nil and Flux.Config.Database.strictMode then
        return nil, Flux.CreateDatabaseError('INVALID_PARAMETERS', 'Strict mode requires a parameters table, even when it is empty.')
    end

    if not (options and options.allowConnecting) and not self:IsReady() then
        return nil, Flux.CreateDatabaseError('SERVICE_NOT_READY', ('Database service is %s.'):format(self:GetState()))
    end

    return params or {}
end

function Database:_Run(query, params, method, options)
    local validationError
    params, validationError = self:_Validate(query, params, options)
    if not params then
        return { success = false, data = nil, error = validationError, duration = 0 }
    end

    local startedAt = nowMilliseconds()
    self.metrics.totalQueries = self.metrics.totalQueries + 1
    self.metrics.lastQueryAt = os.time()
    local operation = MySQL[method]
    local await = operation and operation.await

    if type(await) ~= 'function' then
        local error = Flux.CreateDatabaseError('DRIVER_NOT_STARTED', ('oxmysql method "%s" is unavailable.'):format(method))
        self.metrics.failedQueries = self.metrics.failedQueries + 1
        self.lastError = error
        return { success = false, data = nil, error = error, duration = nowMilliseconds() - startedAt }
    end

    local ok, data = pcall(await, query, params)
    local duration = nowMilliseconds() - startedAt
    local timeout = Flux.Config.Database.queryTimeout
    if duration >= Flux.Config.Database.slowQueryThreshold then
        self.metrics.slowQueries = self.metrics.slowQueries + 1
        Flux.Logger:Warn('Database', ('Slow query detected (%dms): %s'):format(duration, compactQuery(query)))
    elseif Flux.Config.Database.debugQueries then
        Flux.Logger:Debug('Database', ('Query completed (%dms): %s'):format(duration, compactQuery(query)))
    end

    if not ok then
        local error = Flux.CreateDatabaseError('QUERY_FAILED', 'oxmysql rejected the query.', tostring(data))
        self.metrics.failedQueries = self.metrics.failedQueries + 1
        self.lastError = error
        Flux.Logger:Error('Database', ('%s: %s'):format(error.code, error.message))
        return { success = false, data = nil, error = error, duration = duration }
    end

    self.metrics.successfulQueries = self.metrics.successfulQueries + 1
    -- oxmysql await calls cannot safely be cancelled after the driver has run
    -- them. Report a soft timeout without claiming a completed write failed.
    local timeoutExceeded = timeout and duration > timeout or false
    if timeoutExceeded then
        Flux.Logger:Warn('Database', ('Query exceeded the configured timeout (%dms) but completed: %s'):format(timeout, compactQuery(query)))
    end
    return { success = true, data = data, error = nil, duration = duration, timeoutExceeded = timeoutExceeded }
end

function Database:Query(query, params, options)
    return self:_Run(query, params, 'query', options)
end

function Database:Single(query, params, options)
    return self:_Run(query, params, 'single', options)
end

function Database:Scalar(query, params, options)
    return self:_Run(query, params, 'scalar', options)
end

function Database:Insert(query, params, options)
    return self:_Run(query, params, 'insert', options)
end

function Database:Update(query, params, options)
    return self:_Run(query, params, 'update', options)
end

function Database:Execute(query, params, options)
    return self:_Run(query, params, 'query', options)
end

function Database:Transaction(queries, options)
    if not self:IsReady() then
        return { success = false, data = nil, error = Flux.CreateDatabaseError('SERVICE_NOT_READY', ('Database service is %s.'):format(self:GetState())), duration = 0 }
    end

    if type(queries) ~= 'table' or #queries == 0 then
        return { success = false, data = nil, error = Flux.CreateDatabaseError('INVALID_QUERY', 'Transaction requires at least one parameterized query.'), duration = 0 }
    end

    for _, entry in ipairs(queries) do
        if type(entry) ~= 'table' or type(entry.query) ~= 'string' or entry.query:match('^%s*$') or (entry.values ~= nil and type(entry.values) ~= 'table') then
            return { success = false, data = nil, error = Flux.CreateDatabaseError('INVALID_QUERY', 'Each transaction entry requires query and optional table values.'), duration = 0 }
        end
    end

    local startedAt = nowMilliseconds()
    self.metrics.transactions = self.metrics.transactions + 1
    local transaction = MySQL.transaction and MySQL.transaction.await
    if type(transaction) ~= 'function' then
        local error = Flux.CreateDatabaseError('DRIVER_NOT_STARTED', 'oxmysql transaction support is unavailable.')
        self.metrics.failedTransactions = self.metrics.failedTransactions + 1
        self.lastError = error
        return { success = false, data = nil, error = error, duration = nowMilliseconds() - startedAt }
    end

    local ok, data = pcall(transaction, queries)
    local duration = nowMilliseconds() - startedAt
    if not ok or data ~= true then
        local error = Flux.CreateDatabaseError('TRANSACTION_FAILED', 'Database transaction failed.', ok and nil or tostring(data))
        self.metrics.failedTransactions = self.metrics.failedTransactions + 1
        self.lastError = error
        Flux.Logger:Error('Database', ('%s: %s'):format(error.code, error.message))
        return { success = false, data = nil, error = error, duration = duration }
    end

    local timeoutExceeded = Flux.Config.Database.queryTimeout and duration > Flux.Config.Database.queryTimeout or false
    if timeoutExceeded then
        Flux.Logger:Warn('Database', ('Transaction exceeded the configured timeout (%dms) but completed.'):format(Flux.Config.Database.queryTimeout))
    end
    return { success = true, data = true, error = nil, duration = duration, timeoutExceeded = timeoutExceeded }
end

function Database:GetHealth()
    local state = self:GetState()
    local status = HealthStates.DEGRADED
    if state == States.READY or (state == States.STOPPED and not Flux.Config.Database.enabled) then
        status = HealthStates.HEALTHY
    elseif state == States.FAILED or (state == States.STOPPED and Flux.Config.Database.required) then
        status = HealthStates.UNHEALTHY
    end

    return {
        status = status,
        state = state,
        driver = self.driver or Flux.Config.Database.driver,
        schemaVersion = Flux.Migrations and Flux.Migrations:GetCurrentSchemaVersion() or 0,
        latestSchemaVersion = Flux.Migrations and Flux.Migrations:GetLatestVersion() or 0,
        pendingMigrations = Flux.Migrations and Flux.Migrations:GetPendingCount() or 0,
        lastError = self.lastError and Flux.Functions.CopyTable(self.lastError) or nil
    }
end

function Database:GetDiagnostics()
    local health = self:GetHealth()
    health.metrics = Flux.Functions.CopyTable(self.metrics or {})
    return health
end

function Database:Stop()
    self:SetState(States.STOPPED)
    self.lastError = nil
    Flux.Logger:Info('Database', 'Database service stopped.')
end
