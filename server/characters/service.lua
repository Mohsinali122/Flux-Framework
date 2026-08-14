Flux.CharacterService = Flux.CharacterService or {}

local CharacterService = Flux.CharacterService
local CharacterStatuses = Flux.Constants.CharacterStatuses

local function normalizeSource(source)
    return tonumber(source)
end

local function randomSegment()
    if type(GetRandomIntInRange) == 'function' then
        return ('%04X'):format(GetRandomIntInRange(0, 65536))
    end
    return ('%04X'):format(math.random(0, 65535))
end

local function normalizeName(value)
    if type(value) ~= 'string' or value:find('%c') then
        return nil
    end

    local normalized = value:gsub('%s+', ' '):gsub('^%s+', ''):gsub('%s+$', '')
    local length = utf8.len(normalized)
    if not length or length < 2 or length > 64 then
        return nil
    end
    return normalized
end

local function isLeapYear(year)
    return year % 400 == 0 or (year % 4 == 0 and year % 100 ~= 0)
end

local function validDateOfBirth(value)
    if type(value) ~= 'string' then
        return false
    end

    local year, month, day = value:match('^(%d%d%d%d)%-(%d%d)%-(%d%d)$')
    year, month, day = tonumber(year), tonumber(month), tonumber(day)
    if not year or not month or not day or year < 1900 or month < 1 or month > 12 then
        return false
    end

    local daysInMonth = { 31, isLeapYear(year) and 29 or 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
    if day < 1 or day > daysInMonth[month] then
        return false
    end

    local today = os.date('*t')
    if year > today.year
        or (year == today.year and month > today.month)
        or (year == today.year and month == today.month and day > today.day) then
        return false
    end
    return true
end

local function normalizeGender(value)
    if type(value) ~= 'string' then
        return nil
    end
    local gender = value:gsub('^%s+', ''):gsub('%s+$', ''):lower()
    if gender == 'male' or gender == 'female' then
        return gender
    end
    return nil
end

function CharacterService:Initialize()
    self.name = 'CharacterService'
    self.bySource = {}
    self.bySessionId = {}
    self.byCharacterId = {}
    self.creationLocks = {}
    self.requestBuckets = {}
    self.metrics = {
        charactersCreated = 0,
        charactersSelected = 0,
        charactersDeselected = 0,
        charactersDeleted = 0,
        charactersRehydrated = 0,
        failedOperations = 0
    }
    self.initialized = true
end

function CharacterService:_Failure(error)
    self.metrics.failedOperations = self.metrics.failedOperations + 1
    return { success = false, error = error }
end

function CharacterService:_BuildCharacter(row)
    return {
        id = row.id,
        characterId = row.character_id,
        accountId = row.account_id,
        firstName = row.first_name,
        lastName = row.last_name,
        dateOfBirth = row.date_of_birth,
        gender = row.gender,
        status = row.status,
        createdAt = row.created_at,
        lastPlayedAt = row.last_played_at
    }
end

function CharacterService:_ToPublic(character)
    if not character then
        return nil
    end
    return {
        characterId = character.characterId,
        firstName = character.firstName,
        lastName = character.lastName,
        dateOfBirth = character.dateOfBirth,
        gender = character.gender,
        status = character.status,
        createdAt = character.createdAt,
        lastPlayedAt = character.lastPlayedAt
    }
end

function CharacterService:_Map(source, session, character)
    character.source = source
    character.sessionId = session.sessionId
    self.bySource[source] = character
    self.bySessionId[session.sessionId] = character
    self.byCharacterId[character.characterId] = character
end

function CharacterService:_Unmap(character, expectedSource, expectedSessionId)
    if not character
        or (expectedSource and character.source ~= expectedSource)
        or (expectedSessionId and character.sessionId ~= expectedSessionId) then
        return false
    end

    if self.bySource[character.source] == character then
        self.bySource[character.source] = nil
    end
    if self.bySessionId[character.sessionId] == character then
        self.bySessionId[character.sessionId] = nil
    end
    if self.byCharacterId[character.characterId] == character then
        self.byCharacterId[character.characterId] = nil
    end
    character.source = nil
    character.sessionId = nil
    return true
end

function CharacterService:_GetContext(source)
    source = normalizeSource(source)
    if not source or source <= 0 then
        return nil, self:_Failure(Flux.CreateCharacterError('INVALID_SOURCE', 'Character source is invalid.'))
    end
    if not self.initialized or not Flux.Database:IsReady() then
        return nil, self:_Failure(Flux.CreateCharacterError('SERVICE_NOT_READY', 'Character service requires a ready database.'))
    end

    local account = Flux.AccountService and Flux.AccountService:GetBySource(source) or nil
    if not account then
        return nil, self:_Failure(Flux.CreateCharacterError('ACCOUNT_REQUIRED', 'A loaded account is required.'))
    end

    local session = Flux.SessionService and Flux.SessionService:GetBySource(source) or nil
    if not session or not session.active or session.accountId ~= account.accountId then
        return nil, self:_Failure(Flux.CreateCharacterError('SESSION_REQUIRED', 'An active account session is required.'))
    end
    return { source = source, account = account, session = session }
end

function CharacterService:_GenerateCharacterId()
    return 'CHR-' .. randomSegment() .. randomSegment() .. randomSegment()
end

function CharacterService:ValidateCreateInput(payload)
    if type(payload) ~= 'table' then
        return nil, Flux.CreateCharacterError('INVALID_NAME', 'Character creation payload is invalid.')
    end

    local firstName = normalizeName(payload.firstName)
    local lastName = normalizeName(payload.lastName)
    if not firstName or not lastName then
        return nil, Flux.CreateCharacterError('INVALID_NAME', 'First and last names must be 2-64 valid characters without control characters.')
    end
    if not validDateOfBirth(payload.dateOfBirth) then
        return nil, Flux.CreateCharacterError('INVALID_DATE_OF_BIRTH', 'Date of birth must be a real non-future YYYY-MM-DD date.')
    end

    local gender = normalizeGender(payload.gender)
    if not gender then
        return nil, Flux.CreateCharacterError('INVALID_GENDER', 'Gender must be male or female.')
    end

    return {
        firstName = firstName,
        lastName = lastName,
        dateOfBirth = payload.dateOfBirth,
        gender = gender
    }
end

function CharacterService:ConsumeRequest(source)
    source = normalizeSource(source)
    if not source or source <= 0 then
        return false
    end

    local now = GetGameTimer()
    local bucket = self.requestBuckets[source]
    if not bucket or now - bucket.startedAt >= 1000 then
        bucket = { startedAt = now, count = 0 }
        self.requestBuckets[source] = bucket
    end
    if bucket.count >= 10 then
        return false
    end
    bucket.count = bucket.count + 1
    return true
end

function CharacterService:GetCharacter(characterId)
    if type(characterId) ~= 'string' or characterId == '' then
        return self:_Failure(Flux.CreateCharacterError('CHARACTER_NOT_FOUND', 'Character was not found.'))
    end
    local found = Flux.CharacterRepository:FindByCharacterId(characterId)
    if not found.success then
        return self:_Failure(Flux.CreateCharacterError('UPDATE_FAILED', 'Character lookup failed.', found.error))
    end
    if not found.data then
        return self:_Failure(Flux.CreateCharacterError('CHARACTER_NOT_FOUND', 'Character was not found.'))
    end
    return { success = true, character = self:_BuildCharacter(found.data) }
end

function CharacterService:GetByCharacterId(characterId)
    return self:GetCharacter(characterId)
end

function CharacterService:GetCharactersForAccount(accountId)
    if type(accountId) ~= 'string' or accountId == '' then
        return self:_Failure(Flux.CreateCharacterError('ACCOUNT_REQUIRED', 'A valid account is required.'))
    end
    local listed = Flux.CharacterRepository:FindActiveForAccount(accountId)
    if not listed.success then
        return self:_Failure(Flux.CreateCharacterError('UPDATE_FAILED', 'Character list lookup failed.', listed.error))
    end

    local characters = {}
    for _, row in ipairs(listed.data or {}) do
        characters[#characters + 1] = self:_BuildCharacter(row)
    end
    return { success = true, characters = characters }
end

function CharacterService:GetCharactersForSource(source)
    local context, failure = self:_GetContext(source)
    if not context then
        return failure
    end
    return self:GetCharactersForAccount(context.account.accountId)
end

function CharacterService:CreateCharacter(source, payload)
    local context, failure = self:_GetContext(source)
    if not context then
        return failure
    end

    local characterInput, inputError = self:ValidateCreateInput(payload)
    if not characterInput then
        return self:_Failure(inputError)
    end
    if self.creationLocks[context.account.accountId] then
        return self:_Failure(Flux.CreateCharacterError('CREATE_FAILED', 'A character creation request is already in progress.'))
    end

    self.creationLocks[context.account.accountId] = true
    local ok, result = pcall(function()
        local count = Flux.CharacterRepository:CountActiveForAccount(context.account.accountId)
        if not count.success then
            return self:_Failure(Flux.CreateCharacterError('CREATE_FAILED', 'Character limit lookup failed.', count.error))
        end

        local maximum = tonumber(Flux.Config.Characters and Flux.Config.Characters.MaxCharacters) or 4
        if tonumber(count.data) >= maximum then
            return self:_Failure(Flux.CreateCharacterError('CHARACTER_LIMIT_REACHED', 'Character limit reached.'))
        end

        local created
        for _ = 1, 3 do
            local characterId = self:_GenerateCharacterId()
            created = Flux.CharacterRepository:Create(characterId, context.account.accountId, characterInput)
            if created.success and created.data then
                local character = self:_BuildCharacter(created.data)
                self.metrics.charactersCreated = self.metrics.charactersCreated + 1
                Flux.Logger:Info('Character', ('Character created: %s | account: %s | source: %s'):format(character.characterId, character.accountId, context.source))
                return { success = true, character = character }
            end
        end
        return self:_Failure(Flux.CreateCharacterError('CREATE_FAILED', 'Character could not be created.', created and created.error))
    end)
    self.creationLocks[context.account.accountId] = nil

    if not ok then
        return self:_Failure(Flux.CreateCharacterError('CREATE_FAILED', ('Character creation raised an unexpected server error: %s'):format(tostring(result))))
    end
    return result
end

function CharacterService:SelectCharacter(source, characterId)
    local context, failure = self:_GetContext(source)
    if not context then
        return failure
    end
    if type(characterId) ~= 'string' or characterId == '' then
        return self:_Failure(Flux.CreateCharacterError('CHARACTER_NOT_FOUND', 'Character was not found.'))
    end
    if self.bySessionId[context.session.sessionId] or context.session.characterId then
        return self:_Failure(Flux.CreateCharacterError('CHARACTER_ALREADY_SELECTED', 'Deselect the current character before selecting another.'))
    end

    local found = Flux.CharacterRepository:FindByCharacterId(characterId)
    if not found.success then
        return self:_Failure(Flux.CreateCharacterError('UPDATE_FAILED', 'Character lookup failed.', found.error))
    end
    if not found.data then
        return self:_Failure(Flux.CreateCharacterError('CHARACTER_NOT_FOUND', 'Character was not found.'))
    end

    local character = self:_BuildCharacter(found.data)
    if character.accountId ~= context.account.accountId then
        return self:_Failure(Flux.CreateCharacterError('CHARACTER_NOT_OWNED', 'Character does not belong to this account.'))
    end
    if character.status ~= CharacterStatuses.ACTIVE then
        return self:_Failure(Flux.CreateCharacterError('CHARACTER_INACTIVE', 'Only active characters can be selected.'))
    end
    if self.byCharacterId[character.characterId] then
        return self:_Failure(Flux.CreateCharacterError('CHARACTER_ALREADY_SELECTED', 'Character is already selected by an active session.'))
    end

    local bound = Flux.SessionRepository:SetCharacter(context.session.sessionId, character.characterId)
    if not bound.success then
        return self:_Failure(Flux.CreateCharacterError('UPDATE_FAILED', 'Session character binding could not be saved.', bound.error))
    end
    local touched = Flux.CharacterRepository:TouchLastPlayed(character.characterId)
    if not touched.success then
        Flux.SessionRepository:SetCharacter(context.session.sessionId, nil)
        return self:_Failure(Flux.CreateCharacterError('UPDATE_FAILED', 'Character last-played update failed.', touched.error))
    end

    context.session.characterId = character.characterId
    character.lastPlayedAt = os.time()
    self:_Map(context.source, context.session, character)

    if not Flux.PlayerService or not Flux.PlayerService.initialized then
        self:DeselectForSource(context.source, 'player_runtime_service_unavailable', { preserveSessionCharacter = false })
        return self:_Failure(Flux.CreateCharacterError('UPDATE_FAILED', 'Player runtime service is not ready; character selection was rolled back.'))
    end

    local runtimeCreated, runtimeResult = pcall(Flux.PlayerService.CreateForSource, Flux.PlayerService, context.source)
    if not runtimeCreated or type(runtimeResult) ~= 'table' or not runtimeResult.success then
        self:DeselectForSource(context.source, 'player_runtime_creation_failed', { preserveSessionCharacter = false })
        local runtimeError = runtimeCreated and runtimeResult and runtimeResult.error or nil
        return self:_Failure(Flux.CreateCharacterError('UPDATE_FAILED', 'Player runtime creation failed; character selection was rolled back.', runtimeError or tostring(runtimeResult)))
    end

    self.metrics.charactersSelected = self.metrics.charactersSelected + 1
    Flux.Logger:Info('Character', ('Character selected: %s | account: %s | session: %s | source: %s'):format(character.characterId, character.accountId, context.session.sessionId, context.source))
    if Flux.EventService and Flux.EventService.initialized then
        Flux.EventService:Emit(Flux.Events.CHARACTER_SELECTED, {
            source = context.source,
            accountId = character.accountId,
            sessionId = context.session.sessionId,
            character = self:_ToPublic(character)
        })
    end
    if Flux.PlayerService and Flux.PlayerService.EmitLoaded then
        Flux.PlayerService:EmitLoaded(runtimeResult.player, 'character_selected')
    end
    return { success = true, character = character }
end

function CharacterService:_DestroyPlayerRuntime(source, reason)
    if not Flux.PlayerService or not Flux.PlayerService.initialized then
        return
    end

    local destroyed, result = pcall(Flux.PlayerService.DestroyForSource, Flux.PlayerService, source, reason, { ignoreMissing = true })
    if not destroyed then
        Flux.Logger:Error('Player', ('Character cleanup could not destroy player runtime | source: %s | reason: %s'):format(source, tostring(result)))
        return
    end
    if type(result) == 'table' and not result.success and result.error and result.error.type ~= 'PLAYER_NOT_FOUND' then
        Flux.Logger:Error('Player', ('Character cleanup player destroy failed | source: %s | %s | %s'):format(source, result.error.code or 'FLX-PLY-011', result.error.message or 'Unknown error.'))
    end
end

function CharacterService:DeselectForSource(source, reason, options)
    source = normalizeSource(source)
    local character = source and self.bySource[source] or nil
    if not character then
        return { success = true, alreadyDeselected = true }
    end

    -- A runtime needs the selected character/session data while it is being
    -- destroyed, so this always runs before character mappings are removed.
    self:_DestroyPlayerRuntime(source, reason)

    local session = Flux.SessionService and Flux.SessionService:GetBySource(source) or nil
    if not session or session.sessionId ~= character.sessionId then
        self:_Unmap(character, source, character.sessionId)
        return { success = true, alreadyDeselected = true }
    end

    local preserveHistory = not options or options.preserveSessionCharacter ~= false
    if not preserveHistory then
        local cleared = Flux.SessionRepository:SetCharacter(session.sessionId, nil)
        if not cleared.success then
            return self:_Failure(Flux.CreateCharacterError('UPDATE_FAILED', 'Session character deselection could not be saved.', cleared.error))
        end
        session.characterId = nil
    end

    local sessionId = session.sessionId
    local characterId = character.characterId
    self:_Unmap(character, source, sessionId)
    self.metrics.charactersDeselected = self.metrics.charactersDeselected + 1
    Flux.Logger:Info('Character', ('Character deselected: %s | session: %s | source: %s | reason: %s'):format(characterId, sessionId, source, tostring(reason or 'unknown')))
    if Flux.EventService and Flux.EventService.initialized then
        Flux.EventService:Emit(Flux.Events.CHARACTER_DESELECTED, {
            source = source,
            accountId = character.accountId,
            sessionId = sessionId,
            characterId = characterId,
            reason = tostring(reason or 'unknown')
        })
    end
    return { success = true, character = character, preservedHistory = preserveHistory }
end

function CharacterService:DeselectCharacter(source, reason)
    return self:DeselectForSource(source, reason or 'explicit_deselect', { preserveSessionCharacter = false })
end

function CharacterService:DeleteCharacter(source, characterId)
    local context, failure = self:_GetContext(source)
    if not context then
        return failure
    end
    if type(characterId) ~= 'string' or characterId == '' then
        return self:_Failure(Flux.CreateCharacterError('CHARACTER_NOT_FOUND', 'Character was not found.'))
    end

    local found = Flux.CharacterRepository:FindByCharacterId(characterId)
    if not found.success then
        return self:_Failure(Flux.CreateCharacterError('UPDATE_FAILED', 'Character lookup failed.', found.error))
    end
    if not found.data or found.data.deleted_at ~= nil or found.data.status == CharacterStatuses.DELETED then
        return self:_Failure(Flux.CreateCharacterError('CHARACTER_NOT_FOUND', 'Character was not found.'))
    end

    local character = self:_BuildCharacter(found.data)
    if character.accountId ~= context.account.accountId then
        return self:_Failure(Flux.CreateCharacterError('CHARACTER_NOT_OWNED', 'Character does not belong to this account.'))
    end
    if self.byCharacterId[character.characterId] or context.session.characterId == character.characterId then
        return self:_Failure(Flux.CreateCharacterError('CHARACTER_DELETE_BLOCKED', 'Deselect the character before deleting it.'))
    end

    local deleted = Flux.CharacterRepository:SoftDelete(character.characterId, context.account.accountId)
    if not deleted.success then
        return self:_Failure(Flux.CreateCharacterError('UPDATE_FAILED', 'Character could not be deleted.', deleted.error))
    end
    self.metrics.charactersDeleted = self.metrics.charactersDeleted + 1
    Flux.Logger:Info('Character', ('Character deleted: %s | account: %s'):format(character.characterId, character.accountId))
    return { success = true, character = character }
end

function CharacterService:GetSelectedBySource(source)
    source = normalizeSource(source)
    return source and self.bySource[source] or nil
end

function CharacterService:GetSelectedBySession(sessionId)
    return self.bySessionId and self.bySessionId[sessionId] or nil
end

function CharacterService:GetPublicBySource(source)
    return self:_ToPublic(self:GetSelectedBySource(source))
end

function CharacterService:GetCharacterIdBySource(source)
    local character = self:GetSelectedBySource(source)
    return character and character.characterId or nil
end

function CharacterService:IsCharacterSelected(source)
    return self:GetSelectedBySource(source) ~= nil
end

function CharacterService:Rehydrate()
    if not self.initialized or not Flux.SessionService then
        return self:_Failure(Flux.CreateCharacterError('SERVICE_NOT_READY', 'Character rehydration requires initialized session services.'))
    end

    local count = 0
    for source, session in pairs(Flux.SessionService:GetLoadedSessions()) do
        if session.active and session.characterId then
            local found = Flux.CharacterRepository:FindByCharacterId(session.characterId)
            if not found.success then
                return self:_Failure(Flux.CreateCharacterError('UPDATE_FAILED', 'Selected character rehydration lookup failed.', found.error))
            end

            if found.data then
                local character = self:_BuildCharacter(found.data)
                if character.accountId == session.accountId and character.status == CharacterStatuses.ACTIVE and found.data.deleted_at == nil then
                    self:_Map(source, session, character)
                    count = count + 1
                    self.metrics.charactersRehydrated = self.metrics.charactersRehydrated + 1
                    Flux.Logger:Info('Character', ('Rehydrated character %s | session: %s | source: %s'):format(character.characterId, session.sessionId, source))
                else
                    Flux.SessionRepository:SetCharacter(session.sessionId, nil)
                    session.characterId = nil
                    Flux.Logger:Warn('Character', ('Skipped invalid selected character for session %s.'):format(session.sessionId))
                end
            else
                Flux.SessionRepository:SetCharacter(session.sessionId, nil)
                session.characterId = nil
                Flux.Logger:Warn('Character', ('Skipped missing selected character for session %s.'):format(session.sessionId))
            end
        end
    end
    return { success = true, count = count }
end

function CharacterService:GetMetrics()
    return Flux.Functions.CopyTable(self.metrics or {})
end

function CharacterService:Stop()
    self.bySource = {}
    self.bySessionId = {}
    self.byCharacterId = {}
    self.creationLocks = {}
    self.requestBuckets = {}
end

AddEventHandler('flux:internal:sessionEnding', function(playerSource, reason, sessionId)
    if not CharacterService.initialized then
        return
    end

    local selected = CharacterService:GetSelectedBySession(sessionId)
    if not selected then
        return
    end

    local ok, result = pcall(CharacterService.DeselectForSource, CharacterService, playerSource, reason)
    if not ok or (type(result) == 'table' and not result.success) then
        local error = type(result) == 'table' and result.error or nil
        Flux.Logger:Error('Character', ('Session-ending character cleanup failed | session: %s | source: %s | reason: %s'):format(sessionId, playerSource, error and error.message or tostring(result)))
    end
end)
