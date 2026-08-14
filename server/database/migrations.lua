Flux.Migrations = Flux.Migrations or { definitions = {} }

local Migrations = Flux.Migrations

function Migrations:Register(definition)
    if type(definition) ~= 'table' or type(definition.version) ~= 'number' or type(definition.name) ~= 'string' or type(definition.up) ~= 'function' then
        error('Flux migration requires numeric version, name, and up function.')
    end

    if self.definitions[definition.version] then
        error(('Flux migration version %d is already registered.'):format(definition.version))
    end

    self.definitions[definition.version] = definition
    if Flux.Logger and Flux.Logger.Debug then
        Flux.Logger:Debug('Migration', ('Registered migration: %03d_%s'):format(definition.version, definition.name))
    end
end

function Migrations:Initialize()
    self.locked = false
    self.currentSchemaVersion = 0
    self.pendingCount = 0
    self.initialized = true
end

function Migrations:_Definitions()
    local definitions = {}
    for _, definition in pairs(self.definitions) do
        definitions[#definitions + 1] = definition
    end
    table.sort(definitions, function(a, b) return a.version < b.version end)
    return definitions
end

function Migrations:_TrackingTableExists()
    local result = Flux.Database:Scalar('SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = DATABASE() AND table_name = ?', { 'flux_migrations' })
    if not result.success then
        return nil, result.error
    end
    return tonumber(result.data) > 0
end

function Migrations:_AppliedVersions()
    local exists, error = self:_TrackingTableExists()
    if exists == nil then
        return nil, error
    end
    if not exists then
        return {}
    end

    local result = Flux.Database:Query('SELECT version, checksum FROM flux_migrations WHERE success = ?', { 1 })
    if not result.success then
        return nil, result.error
    end

    local applied = {}
    for _, row in ipairs(result.data or {}) do
        applied[tonumber(row.version)] = row
    end
    return applied
end

function Migrations:Refresh()
    local applied, error = self:_AppliedVersions()
    if not applied then
        return false, error
    end

    local current, pending = 0, 0
    for _, migration in ipairs(self:_Definitions()) do
        if applied[migration.version] then
            current = math.max(current, migration.version)
        else
            pending = pending + 1
        end
    end
    self.currentSchemaVersion = current
    self.pendingCount = pending
    return true, applied
end

function Migrations:GetCurrentSchemaVersion()
    return self.currentSchemaVersion or 0
end

function Migrations:GetPendingCount()
    return self.pendingCount or 0
end

function Migrations:GetLatestVersion()
    local definitions = self:_Definitions()
    return definitions[#definitions] and definitions[#definitions].version or 0
end

function Migrations:HasDefinition(version)
    return type(version) == 'number' and self.definitions[version] ~= nil
end

function Migrations:_Record(migration, duration)
    return Flux.Database:Insert(
        'INSERT INTO flux_migrations (name, version, checksum, execution_time, success) VALUES (?, ?, ?, ?, ?)',
        { migration.name, migration.version, migration.checksum, duration, 1 }
    )
end

function Migrations:_UpdateSchemaVersion(version)
    if version < 2 then
        return { success = true }
    end
    return Flux.Database:Execute(
        'INSERT INTO flux_system_meta (meta_key, meta_value) VALUES (?, ?) ON DUPLICATE KEY UPDATE meta_value = VALUES(meta_value)',
        { 'schema_version', tostring(version) }
    )
end

function Migrations:RunPending()
    if not Flux.Config.Database.migrationsEnabled then
        Flux.Logger:Info('Migration', 'Migration system is disabled by configuration.')
        return true
    end
    if self.locked then
        return false, Flux.CreateDatabaseError('MIGRATION_FAILED', 'Migration execution is already in progress.')
    end

    self.locked = true
    local success, appliedOrError = self:Refresh()
    if not success then
        self.locked = false
        return false, appliedOrError
    end

    local applied = appliedOrError
    Flux.Logger:Info('Migration', ('Current schema: %d | Pending migrations: %d'):format(self:GetCurrentSchemaVersion(), self:GetPendingCount()))
    if self:GetPendingCount() == 0 then
        self.locked = false
        return true
    end
    if not Flux.Config.Database.autoMigrate then
        Flux.Logger:Warn('Migration', ('%d pending migration(s); auto migration is disabled.'):format(self:GetPendingCount()))
        self.locked = false
        return true
    end

    for _, migration in ipairs(self:_Definitions()) do
        if not applied[migration.version] then
            local startedAt = GetGameTimer()
            local ok, result = pcall(migration.up, Flux.Database)
            local duration = GetGameTimer() - startedAt
            if not ok or type(result) ~= 'table' or not result.success then
                local sourceError = ok and result and result.error or result
                local error = Flux.CreateDatabaseError('MIGRATION_FAILED', ('Migration %03d_%s failed.'):format(migration.version, migration.name), tostring(sourceError))
                Flux.Logger:Error('Migration', ('%s (%dms): %s'):format(error.message, duration, tostring(sourceError)))
                self.locked = false
                return false, error
            end

            local recorded = self:_Record(migration, duration)
            if not recorded.success then
                local error = Flux.CreateDatabaseError('MIGRATION_FAILED', ('Migration %03d_%s could not be recorded.'):format(migration.version, migration.name), recorded.error)
                self.locked = false
                return false, error
            end

            local versionUpdated = self:_UpdateSchemaVersion(migration.version)
            if not versionUpdated.success then
                local error = Flux.CreateDatabaseError('MIGRATION_FAILED', ('Schema version could not be updated after migration %03d.'):format(migration.version), versionUpdated.error)
                self.locked = false
                return false, error
            end
            Flux.Logger:Info('Migration', ('Applied %03d_%s (%dms).'):format(migration.version, migration.name, duration))
        end
    end

    self.locked = false
    local refreshed, refreshError = self:Refresh()
    if not refreshed then
        return false, refreshError
    end
    Flux.Logger:Info('Migration', ('Schema version: %d'):format(self:GetCurrentSchemaVersion()))
    return true
end

function Migrations:Stop()
    self.locked = false
end
