Flux.PlayerStateService = Flux.PlayerStateService or {}

local PlayerStateService = Flux.PlayerStateService
local HealthStates = Flux.Constants.HealthStates

-- Bootstrap:Stop can run after a partial startup, before Initialize has had a
-- chance to create runtime fields. Keep the autosave lifecycle fields valid at
-- module load as well as during initialization.
PlayerStateService.autosaveRunning = PlayerStateService.autosaveRunning == true
PlayerStateService.autosaveGeneration = tonumber(PlayerStateService.autosaveGeneration) or 0
local MAX_DEPTH = 6
local MAX_KEYS = 128
local MAX_STRING_LENGTH = 2048
local MAX_METADATA_BYTES = 16384
local DEFAULT_HEALTH = 200
local DEFAULT_ARMOR = 0

local unsafeKeys = {
    ['__index'] = true,
    ['__newindex'] = true,
    ['__metatable'] = true,
    ['__proto__'] = true,
    ['constructor'] = true,
    ['prototype'] = true
}

local function copyValue(value)
    if type(value) ~= 'table' then
        return value
    end

    local copy = {}
    for key, nestedValue in pairs(value) do
        copy[key] = copyValue(nestedValue)
    end
    return copy
end

local function isFiniteNumber(value)
    return type(value) == 'number' and value == value and value ~= math.huge and value ~= -math.huge
end

local function isSafeKey(key)
    return type(key) == 'string'
        and #key >= 1
        and #key <= 64
        and key:match('^[%a][%w_.%-:]*$') ~= nil
        and key:sub(1, 2) ~= '__'
        and not unsafeKeys[key]
end

local function normalizeValue(value, depth, visited, budget)
    local valueType = type(value)
    if valueType == 'nil' or valueType == 'function' or valueType == 'thread' or valueType == 'userdata' then
        return nil, 'Values must be JSON-compatible scalars or tables.'
    end
    if valueType == 'string' then
        if #value > MAX_STRING_LENGTH then
            return nil, 'String values exceed the allowed length.'
        end
        return value
    end
    if valueType == 'boolean' then
        return value
    end
    if valueType == 'number' then
        if not isFiniteNumber(value) then
            return nil, 'Numeric values must be finite.'
        end
        return value
    end
    if valueType ~= 'table' then
        return nil, 'Values must be JSON-compatible scalars or tables.'
    end
    if getmetatable(value) ~= nil then
        return nil, 'Tables with metatables are not allowed.'
    end
    if depth >= MAX_DEPTH then
        return nil, 'Metadata nesting exceeds the allowed depth.'
    end
    if visited[value] then
        return nil, 'Cyclic tables are not allowed.'
    end

    visited[value] = true
    local normalized = {}
    for key, nestedValue in pairs(value) do
        if type(key) == 'string' then
            if not isSafeKey(key) then
                visited[value] = nil
                return nil, 'Metadata contains an unsafe key.'
            end
        elseif type(key) ~= 'number' or key < 1 or key % 1 ~= 0 then
            visited[value] = nil
            return nil, 'Table keys must be safe strings or positive integer indexes.'
        end

        budget.count = budget.count + 1
        if budget.count > MAX_KEYS then
            visited[value] = nil
            return nil, 'Metadata contains too many values.'
        end

        local nested, errorMessage = normalizeValue(nestedValue, depth + 1, visited, budget)
        if errorMessage then
            visited[value] = nil
            return nil, errorMessage
        end
        normalized[key] = nested
    end
    visited[value] = nil
    return normalized
end

local function encodeJson(value)
    local ok, encoded = pcall(json.encode, value)
    if not ok or type(encoded) ~= 'string' then
        return nil, 'State could not be encoded as JSON.'
    end
    return encoded
end

local function encodeJsonObject(value)
    if type(value) == 'table' and next(value) == nil then
        return '{}'
    end
    return encodeJson(value)
end

local function normalizeJsonObject(value, defaultValue, fieldName, allowNil)
    if value == nil then
        return copyValue(defaultValue)
    end

    local valueType = type(value)
    if valueType == 'table' then
        return copyValue(value)
    end
    if valueType ~= 'string' then
        return nil, ('Persisted %s has invalid type "%s".'):format(fieldName, valueType)
    end

    local ok, decoded = pcall(json.decode, value)
    if not ok then
        return nil, ('Persisted %s JSON could not be decoded.'):format(fieldName)
    end
    if decoded == nil and allowNil then
        return nil
    end
    if type(decoded) ~= 'table' then
        return nil, ('Persisted %s JSON must decode to a table, received "%s".'):format(fieldName, type(decoded))
    end
    return copyValue(decoded)
end

local function operationTimeout(options)
    local configured = Flux.Config.Players and Flux.Config.Players.StateOperationTimeout or 5000
    local timeout = options and options.lockTimeout
    timeout = tonumber(timeout == nil and configured or timeout) or configured
    return math.max(0, math.floor(timeout))
end

local function describeError(error)
    if type(error) ~= 'table' then
        return tostring(error or 'Unknown error.')
    end

    local description = ('%s | %s'):format(tostring(error.code or 'FLX-PST-004'), tostring(error.message or 'Unknown error.'))
    if type(error.details) == 'table' then
        description = ('%s | cause: %s | %s'):format(
            description,
            tostring(error.details.code or error.details.type or 'unknown'),
            tostring(error.details.message or error.details)
        )
    elseif error.details ~= nil then
        description = ('%s | cause: %s'):format(description, tostring(error.details))
    end
    return description
end

function PlayerStateService:Initialize()
    self.name = 'PlayerStateService'
    self.locksByCharacterId = {}
    self.metrics = {
        statesLoaded = 0,
        statesCreated = 0,
        statesSaved = 0,
        autosaves = 0,
        failedOperations = 0,
        concurrentOperations = 0
    }
    -- Invalidate any older loop before this service instance is re-used. This
    -- also keeps the generation numeric when initialization follows a partial
    -- bootstrap or a repeated resource restart.
    self.autosaveGeneration = (tonumber(self.autosaveGeneration) or 0) + 1
    self.autosaveRunning = false
    self.initialized = true
end

function PlayerStateService:_Failure(error)
    self.metrics.failedOperations = self.metrics.failedOperations + 1
    return { success = false, error = error }
end

function PlayerStateService:_Acquire(characterId, options)
    local timeout = operationTimeout(options)
    local startedAt = GetGameTimer()

    while self.locksByCharacterId[characterId] do
        if timeout == 0 or GetGameTimer() - startedAt >= timeout then
            self.metrics.concurrentOperations = self.metrics.concurrentOperations + 1
            return false, Flux.CreatePlayerStateError('CONCURRENT_OPERATION', 'A player state operation is already in progress for this character.')
        end
        Wait(0)
    end

    self.locksByCharacterId[characterId] = true
    return true
end

function PlayerStateService:_Release(characterId)
    self.locksByCharacterId[characterId] = nil
end

function PlayerStateService:ValidateMetadataKey(key)
    if not isSafeKey(key) then
        return false, nil, Flux.CreatePlayerStateError('INVALID_METADATA', 'Metadata keys must be safe identifiers.')
    end
    return true, key
end

function PlayerStateService:ValidateMetadataValue(value)
    local normalized, errorMessage = normalizeValue(value, 0, {}, { count = 0 })
    if errorMessage then
        return false, nil, Flux.CreatePlayerStateError('INVALID_METADATA', errorMessage)
    end
    return true, normalized
end

function PlayerStateService:ValidateMetadata(metadata)
    if type(metadata) ~= 'table' or getmetatable(metadata) ~= nil then
        return false, nil, Flux.CreatePlayerStateError('INVALID_METADATA', 'Metadata must be a plain table.')
    end

    local normalized, errorMessage = normalizeValue(metadata, 0, {}, { count = 0 })
    if errorMessage then
        return false, nil, Flux.CreatePlayerStateError('INVALID_METADATA', errorMessage)
    end

    local encoded, encodingError = encodeJson(normalized)
    if not encoded or #encoded > MAX_METADATA_BYTES then
        return false, nil, Flux.CreatePlayerStateError('INVALID_METADATA', encodingError or 'Metadata exceeds the allowed size.')
    end
    return true, normalized
end

function PlayerStateService:ValidatePosition(position)
    if position == nil then
        return true, nil
    end
    if type(position) ~= 'table' or getmetatable(position) ~= nil then
        return false, nil, Flux.CreatePlayerStateError('INVALID_POSITION', 'Position must be a plain table.')
    end

    local normalized = {}
    for _, key in ipairs({ 'x', 'y', 'z', 'heading' }) do
        local value = position[key]
        if not isFiniteNumber(value) then
            return false, nil, Flux.CreatePlayerStateError('INVALID_POSITION', ('Position %s must be a finite number.'):format(key))
        end
        normalized[key] = value
    end
    if math.abs(normalized.x) > 100000 or math.abs(normalized.y) > 100000 or math.abs(normalized.z) > 100000 then
        return false, nil, Flux.CreatePlayerStateError('INVALID_POSITION', 'Position coordinates are outside the supported range.')
    end
    if normalized.heading < 0 or normalized.heading > 360 then
        return false, nil, Flux.CreatePlayerStateError('INVALID_POSITION', 'Position heading must be between 0 and 360.')
    end
    return true, normalized
end

function PlayerStateService:ValidateHealth(health)
    health = tonumber(health)
    if not health or health % 1 ~= 0 or health < 0 or health > 200 then
        return false, nil, Flux.CreatePlayerStateError('INVALID_HEALTH', 'Health must be an integer between 0 and 200.')
    end
    return true, health
end

function PlayerStateService:ValidateArmor(armor)
    armor = tonumber(armor)
    if not armor or armor % 1 ~= 0 or armor < 0 or armor > 100 then
        return false, nil, Flux.CreatePlayerStateError('INVALID_ARMOR', 'Armor must be an integer between 0 and 100.')
    end
    return true, armor
end

function PlayerStateService:_Serialize(state)
    local metadataOk, metadata, metadataError = self:ValidateMetadata(state.metadata or {})
    if not metadataOk then
        return nil, metadataError
    end
    local positionOk, position, positionError = self:ValidatePosition(state.position)
    if not positionOk then
        return nil, positionError
    end
    local healthOk, health, healthError = self:ValidateHealth(state.health)
    if not healthOk then
        return nil, healthError
    end
    local armorOk, armor, armorError = self:ValidateArmor(state.armor)
    if not armorOk then
        return nil, armorError
    end

    local metadataJson, metadataEncodingError = encodeJsonObject(metadata)
    if not metadataJson then
        return nil, Flux.CreatePlayerStateError('SAVE_FAILED', metadataEncodingError)
    end
    local positionJson = nil
    if position then
        local positionEncodingError
        positionJson, positionEncodingError = encodeJson(position)
        if not positionJson then
            return nil, Flux.CreatePlayerStateError('SAVE_FAILED', positionEncodingError)
        end
    end

    return {
        metadata = metadataJson,
        position = positionJson,
        health = health,
        armor = armor,
        runtime = {
            metadata = metadata,
            position = position,
            health = health,
            armor = armor
        }
    }
end

function PlayerStateService:_Deserialize(row, characterId)
    Flux.Logger:Debug('PlayerState', ('Raw state types | character: %s | metadata: %s | position: %s'):format(
        tostring(characterId),
        type(row.metadata),
        type(row.position)
    ))

    local metadata, metadataError = normalizeJsonObject(row.metadata, {}, 'metadata', false)
    if not metadata then
        return nil, Flux.CreatePlayerStateError('LOAD_FAILED', metadataError)
    end

    local position, positionError = normalizeJsonObject(row.position, nil, 'position', true)
    if positionError then
        return nil, Flux.CreatePlayerStateError('LOAD_FAILED', positionError)
    end

    Flux.Logger:Debug('PlayerState', ('State JSON normalized | character: %s | metadata: %s | position: %s'):format(
        tostring(characterId),
        type(metadata),
        type(position)
    ))

    local metadataOk, normalizedMetadata, metadataValidationError = self:ValidateMetadata(metadata)
    if not metadataOk then
        return nil, Flux.CreatePlayerStateError('LOAD_FAILED', metadataValidationError.message, metadataValidationError.details)
    end

    local positionOk, normalizedPosition, positionValidationError = self:ValidatePosition(position)
    if not positionOk then
        return nil, Flux.CreatePlayerStateError('LOAD_FAILED', positionValidationError.message, positionValidationError.details)
    end

    local healthOk, health, healthError = self:ValidateHealth(row.health)
    if not healthOk then
        return nil, Flux.CreatePlayerStateError('LOAD_FAILED', healthError.message, healthError.details)
    end
    local armorOk, armor, armorError = self:ValidateArmor(row.armor)
    if not armorOk then
        return nil, Flux.CreatePlayerStateError('LOAD_FAILED', armorError.message, armorError.details)
    end

    return {
        metadata = normalizedMetadata,
        position = normalizedPosition,
        health = health,
        armor = armor
    }
end

function PlayerStateService:_DefaultState()
    return {
        metadata = {},
        position = nil,
        health = DEFAULT_HEALTH,
        armor = DEFAULT_ARMOR
    }
end

function PlayerStateService:LoadForCharacter(characterId, playerSource, options)
    if not self.initialized then
        return self:_Failure(Flux.CreatePlayerStateError('SERVICE_NOT_READY', 'Player state service is not ready.'))
    end
    if type(characterId) ~= 'string' or characterId == '' then
        return self:_Failure(Flux.CreatePlayerStateError('INVALID_CHARACTER', 'A valid character identifier is required to load state.'))
    end
    playerSource = tonumber(playerSource)
    if not playerSource or playerSource <= 0 then
        return self:_Failure(Flux.CreatePlayerStateError('INVALID_PLAYER', 'A valid player source is required to load state.'))
    end

    Flux.Logger:Debug('PlayerState', ('Initial state load started | character: %s | source: %s'):format(characterId, playerSource))
    local acquired, lockError = self:_Acquire(characterId, options)
    if not acquired then
        return self:_Failure(lockError)
    end

    local ok, result = pcall(function()
        local defaultState = self:_DefaultState()
        local serialized, serializationError = self:_Serialize(defaultState)
        if not serialized then
            Flux.Logger:Error('PlayerState', ('Initial state serialization failed | character: %s | source: %s | %s'):format(characterId, playerSource, describeError(serializationError)))
            return self:_Failure(serializationError)
        end

        local ensured = Flux.PlayerStateRepository:Ensure(characterId, serialized)
        if not ensured.success then
            Flux.Logger:Error('PlayerState', ('State row ensure failed | character: %s | source: %s | %s'):format(characterId, playerSource, describeError(ensured.error)))
            return self:_Failure(Flux.CreatePlayerStateError('LOAD_FAILED', 'Player state record could not be initialized.', ensured.error))
        end
        Flux.Logger:Debug('PlayerState', ('State row ensured | character: %s'):format(characterId))

        local loaded = Flux.PlayerStateRepository:FindByCharacterId(characterId)
        if not loaded.success or not loaded.data then
            Flux.Logger:Error('PlayerState', ('State row load failed | character: %s | source: %s | %s'):format(characterId, playerSource, describeError(loaded.error)))
            return self:_Failure(Flux.CreatePlayerStateError('LOAD_FAILED', 'Player state record could not be loaded.', loaded.error))
        end

        local state, deserializationError = self:_Deserialize(loaded.data, characterId)
        if not state then
            Flux.Logger:Error('PlayerState', ('State row decode failed | character: %s | source: %s | %s'):format(characterId, playerSource, describeError(deserializationError)))
            return self:_Failure(deserializationError)
        end

        self.metrics.statesLoaded = self.metrics.statesLoaded + 1
        if tonumber(ensured.data) == 1 then
            self.metrics.statesCreated = self.metrics.statesCreated + 1
        end
        Flux.Logger:Debug('PlayerState', ('Initial state loaded | character: %s'):format(characterId))
        Flux.Logger:Info('PlayerState', ('Player state loaded: %s | source: %s'):format(characterId, playerSource))
        return { success = true, state = copyValue(state) }
    end)

    self:_Release(characterId)
    if not ok then
        local error = Flux.CreatePlayerStateError('LOAD_FAILED', 'Player state load raised an unexpected error.', tostring(result))
        Flux.Logger:Error('PlayerState', ('Initial state load failed | character: %s | source: %s | code: %s | error: %s'):format(characterId, playerSource, error.code, error.message))
        return self:_Failure(error)
    end
    return result
end

-- Compatibility wrapper for internal callers that already hold a runtime. New
-- creation and rehydration paths must use LoadForCharacter before a runtime is
-- created or registered.
function PlayerStateService:LoadForPlayer(player, options)
    if type(player) ~= 'table' or type(player.GetCharacterId) ~= 'function' or type(player.GetSource) ~= 'function' then
        return self:_Failure(Flux.CreatePlayerStateError('INVALID_PLAYER', 'A valid player runtime is required to apply loaded state.'))
    end

    local loaded = self:LoadForCharacter(player:GetCharacterId(), player:GetSource(), options)
    if not loaded.success then
        return loaded
    end

    player:_ApplyPersistentState(loaded.state)
    return loaded
end

function PlayerStateService:SavePlayer(player, options)
    if not self.initialized then
        return self:_Failure(Flux.CreatePlayerStateError('SERVICE_NOT_READY', 'Player state service is not ready.'))
    end
    if type(player) ~= 'table' or type(player.GetCharacterId) ~= 'function' or type(player._GetPersistentStateForSave) ~= 'function' then
        return self:_Failure(Flux.CreatePlayerStateError('INVALID_PLAYER', 'A valid player runtime is required to save state.'))
    end
    if not player:IsPersistentStateLoaded() then
        return self:_Failure(Flux.CreatePlayerStateError('STATE_NOT_FOUND', 'Player state has not been loaded.'))
    end
    if not player:IsPersistentDirty() then
        return { success = true, skipped = true }
    end

    local characterId = player:GetCharacterId()
    if type(characterId) ~= 'string' or characterId == '' then
        return self:_Failure(Flux.CreatePlayerStateError('INVALID_CHARACTER', 'Player runtime has an invalid character identifier.'))
    end
    local acquired, lockError = self:_Acquire(characterId, options)
    if not acquired then
        return self:_Failure(lockError)
    end

    local ok, result = pcall(function()
        local state, revision = player:_GetPersistentStateForSave()
        local serialized, serializationError = self:_Serialize(state)
        if not serialized then
            return self:_Failure(serializationError)
        end

        local saved = Flux.PlayerStateRepository:Save(characterId, serialized)
        if not saved.success then
            return self:_Failure(Flux.CreatePlayerStateError('SAVE_FAILED', 'Player state could not be saved.', saved.error))
        end

        player:_MarkPersistentSaved(revision)
        self.metrics.statesSaved = self.metrics.statesSaved + 1
        if options and options.autosave then
            self.metrics.autosaves = self.metrics.autosaves + 1
        end
        Flux.Logger:Info('PlayerState', ('Player state saved: %s | source: %s | reason: %s'):format(characterId, player:GetSource(), tostring(options and options.reason or 'manual')))
        return { success = true, characterId = characterId }
    end)

    self:_Release(characterId)
    if not ok then
        return self:_Failure(Flux.CreatePlayerStateError('SAVE_FAILED', 'Player state save raised an unexpected error.', tostring(result)))
    end
    return result
end

function PlayerStateService:SaveDirtyPlayers(options)
    if not self.initialized or not Flux.PlayerService or not Flux.PlayerService.GetActivePlayers then
        return self:_Failure(Flux.CreatePlayerStateError('SERVICE_NOT_READY', 'Player runtime service is not ready for state saving.'))
    end

    local saved, skipped, failed = 0, 0, 0
    for _, player in ipairs(Flux.PlayerService:GetActivePlayers()) do
        if player:IsPersistentDirty() then
            local result = self:SavePlayer(player, options)
            if result.success and not result.skipped then
                saved = saved + 1
            elseif result.success then
                skipped = skipped + 1
            elseif result.error and result.error.type == 'CONCURRENT_OPERATION' and options and options.autosave then
                skipped = skipped + 1
            else
                failed = failed + 1
                Flux.Logger:Error('PlayerState', ('Dirty state save failed: %s | %s'):format(result.error and result.error.code or 'FLX-PST-005', result.error and result.error.message or 'Unknown error.'))
            end
        else
            skipped = skipped + 1
        end
    end
    return { success = failed == 0, saved = saved, skipped = skipped, failed = failed }
end

function PlayerStateService:StartAutosave()
    if not self.initialized or self.autosaveRunning then
        return
    end

    local interval = tonumber(Flux.Config.Players and Flux.Config.Players.AutoSaveInterval) or 120
    interval = math.max(10, math.floor(interval))
    self.autosaveGeneration = tonumber(self.autosaveGeneration) or 0
    self.autosaveRunning = true
    self.autosaveGeneration = self.autosaveGeneration + 1
    local generation = self.autosaveGeneration

    CreateThread(function()
        while self.autosaveRunning and self.autosaveGeneration == generation do
            Wait(interval * 1000)
            if self.autosaveRunning and self.autosaveGeneration == generation then
                self:SaveDirtyPlayers({ autosave = true, reason = 'autosave', lockTimeout = 0 })
            end
        end
    end)
end

function PlayerStateService:StopAutosave()
    local wasRunning = self.autosaveRunning == true
    self.autosaveGeneration = (tonumber(self.autosaveGeneration) or 0) + 1
    self.autosaveRunning = false
    if wasRunning and Flux.Logger and Flux.Logger.Info then
        Flux.Logger:Info('PlayerState', 'Player state autosave stopped.')
    end
end

function PlayerStateService:GetMetrics()
    return Flux.Functions.CopyTable(self.metrics or {})
end

function PlayerStateService:GetHealth()
    if self.initialized and Flux.Database and Flux.Database:IsReady() and Flux.PlayerStateRepository then
        return { status = HealthStates.HEALTHY, message = 'Player state service initialized.' }
    end
    return { status = HealthStates.UNHEALTHY, message = 'Player state service is unavailable.' }
end

function PlayerStateService:Stop()
    self:StopAutosave()
    self.locksByCharacterId = {}
    self.initialized = false
end
