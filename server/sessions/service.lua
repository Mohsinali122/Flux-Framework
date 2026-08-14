Flux.SessionService = Flux.SessionService or {}

local SessionService = Flux.SessionService

local function normalizeSource(source)
    return tonumber(source) or source
end

local function randomSegment()
    if type(GetRandomIntInRange) == 'function' then
        return ('%04X'):format(GetRandomIntInRange(0, 65536))
    end
    return ('%04X'):format(math.random(0, 65535))
end

local function normalizeEndReason(reason)
    local normalized = tostring(reason or 'disconnect')
    if normalized == '' then
        normalized = 'disconnect'
    end
    return normalized:sub(1, 64)
end

function SessionService:Initialize()
    self.name = 'SessionService'
    self.bySource = {}
    self.bySessionId = {}
    self.activeByAccountId = {}
    self.metrics = {
        sessionsStarted = 0,
        sessionsEnded = 0,
        sessionsRehydrated = 0,
        staleSessionsRecovered = 0,
        failedOperations = 0
    }
    self.initialized = true
end

function SessionService:_Failure(error)
    self.metrics.failedOperations = self.metrics.failedOperations + 1
    return { success = false, error = error }
end

function SessionService:_GenerateSessionId()
    return 'SES-' .. randomSegment() .. randomSegment() .. randomSegment()
end

function SessionService:_BuildSession(row, source)
    return {
        id = row.id,
        sessionId = row.session_id,
        accountId = row.account_id,
        characterId = row.character_id,
        source = source,
        startedAt = row.started_at,
        endedAt = row.ended_at,
        lastSeenAt = row.last_seen_at,
        endReason = row.end_reason,
        createdAt = row.created_at,
        active = row.ended_at == nil
    }
end

function SessionService:_Map(source, session)
    self.bySource[source] = session
    self.bySessionId[session.sessionId] = session
    self.activeByAccountId[session.accountId] = session.sessionId
end

function SessionService:_Unmap(session, expectedSource)
    if expectedSource and session.source ~= expectedSource then
        return false
    end
    if self.bySource[session.source] == session then
        self.bySource[session.source] = nil
    end
    if self.bySessionId[session.sessionId] == session then
        self.bySessionId[session.sessionId] = nil
    end
    if self.activeByAccountId[session.accountId] == session.sessionId then
        self.activeByAccountId[session.accountId] = nil
    end
    session.active = false
    return true
end

function SessionService:_GetLiveActiveSession(accountId)
    local sessionId = self.activeByAccountId[accountId]
    local session = sessionId and self.bySessionId[sessionId] or nil
    if not session then
        return nil
    end
    if GetPlayerPing(session.source) > 0 then
        return session
    end
    self:EndSession(session.sessionId, 'stale_recovery')
    return nil
end

function SessionService:StartForSource(source, account)
    if not self.initialized or not Flux.Database:IsReady() then
        return self:_Failure(Flux.CreateSessionError('SERVICE_NOT_READY', 'Session service requires a ready database.'))
    end
    if type(source) ~= 'number' or source <= 0 then
        return self:_Failure(Flux.CreateSessionError('INVALID_SOURCE', 'Session source is invalid.'))
    end
    if type(account) ~= 'table' or type(account.accountId) ~= 'string' or account.accountId == '' then
        return self:_Failure(Flux.CreateSessionError('INVALID_ACCOUNT', 'A valid Flux account is required to start a session.'))
    end
    if not Flux.AccountService or Flux.AccountService:GetBySource(source) ~= account then
        return self:_Failure(Flux.CreateSessionError('ACCOUNT_SESSION_MISMATCH', 'Account source binding does not match the requested session.'))
    end

    local sourceSession = self.bySource[source]
    if sourceSession then
        if sourceSession.accountId == account.accountId and sourceSession.active then
            return { success = true, session = sourceSession, cached = true }
        end
        self:EndSession(sourceSession.sessionId, 'source_reused')
    end

    local active = self:_GetLiveActiveSession(account.accountId)
    if active then
        return self:_Failure(Flux.CreateSessionError('DUPLICATE_ACTIVE_SESSION', 'Account already has a live active session.'))
    end

    local open = Flux.SessionRepository:FindOpenByAccount(account.accountId)
    if not open.success then
        return self:_Failure(Flux.CreateSessionError('PERSISTENCE_FAILED', 'Active session lookup failed.', open.error))
    end
    for _, row in ipairs(open.data or {}) do
        local recovered = Flux.SessionRepository:End(row.session_id, 'stale_recovery')
        if not recovered.success then
            return self:_Failure(Flux.CreateSessionError('PERSISTENCE_FAILED', 'Stale session recovery failed.', recovered.error))
        end
        self.metrics.staleSessionsRecovered = self.metrics.staleSessionsRecovered + 1
        Flux.Logger:Info('Session', ('Stale session recovered: %s | account: %s.'):format(row.session_id, row.account_id))
    end

    local created
    for _ = 1, 3 do
        local sessionId = self:_GenerateSessionId()
        created = Flux.SessionRepository:Create(sessionId, account.accountId)
        if created.success and created.data then
            break
        end
    end
    if not created.success or not created.data then
        return self:_Failure(Flux.CreateSessionError('PERSISTENCE_FAILED', 'Session could not be persisted.', created and created.error))
    end

    local session = self:_BuildSession(created.data, source)
    self:_Map(source, session)
    self.metrics.sessionsStarted = self.metrics.sessionsStarted + 1
    Flux.Logger:Info('Session', ('Session started: %s | account: %s | source: %s'):format(session.sessionId, session.accountId, source))
    if Flux.EventService and Flux.EventService.initialized then
        Flux.EventService:Emit(Flux.Events.SESSION_STARTED, {
            source = source,
            session = self:GetPublicBySource(source)
        })
    end
    return { success = true, session = session }
end

function SessionService:EndSession(sessionId, reason, expectedSource)
    local session = self.bySessionId[sessionId]
    if not session or not session.active then
        return { success = true, alreadyEnded = true }
    end
    if expectedSource and session.source ~= expectedSource then
        return self:_Failure(Flux.CreateSessionError('ACCOUNT_SESSION_MISMATCH', 'Session source binding does not match the end request.'))
    end

    local endReason = normalizeEndReason(reason)
    -- Character selection is owned by CharacterService. This internal event
    -- releases its runtime binding before the session mapping is removed.
    TriggerEvent('flux:internal:sessionEnding', session.source, endReason, session.sessionId)
    local ended = Flux.SessionRepository:End(session.sessionId, endReason)
    if not ended.success then
        self:_Unmap(session, expectedSource)
        return self:_Failure(Flux.CreateSessionError('PERSISTENCE_FAILED', 'Session end could not be persisted.', ended.error))
    end

    self:_Unmap(session, expectedSource)
    session.endedAt = os.time()
    session.endReason = endReason
    self.metrics.sessionsEnded = self.metrics.sessionsEnded + 1
    Flux.Logger:Info('Session', ('Session ended: %s | account: %s | source: %s | reason: %s'):format(session.sessionId, session.accountId, session.source, session.endReason))
    if Flux.EventService and Flux.EventService.initialized then
        Flux.EventService:Emit(Flux.Events.SESSION_ENDED, {
            source = session.source,
            sessionId = session.sessionId,
            accountId = session.accountId,
            characterId = session.characterId,
            reason = session.endReason
        })
    end
    return { success = true, session = session }
end

function SessionService:EndForSource(source, reason)
    source = normalizeSource(source)
    local session = self.bySource[source]
    if not session then
        Flux.Logger:Debug('Session', ('No runtime session mapping found during player drop | source: %s'):format(source))
        return { success = true, alreadyEnded = true }
    end
    return self:EndSession(session.sessionId, reason or 'disconnect', source)
end

function SessionService:GetBySource(source)
    return self.bySource and self.bySource[source] or nil
end

function SessionService:GetBySessionId(sessionId)
    return self.bySessionId and self.bySessionId[sessionId] or nil
end

function SessionService:GetActiveByAccount(accountId)
    local sessionId = self.activeByAccountId and self.activeByAccountId[accountId] or nil
    return sessionId and self.bySessionId[sessionId] or nil
end

function SessionService:GetLoadedSessions()
    local sessions = {}
    for source, session in pairs(self.bySource or {}) do
        sessions[source] = session
    end
    return sessions
end

function SessionService:IsActive(source)
    local session = self:GetBySource(source)
    return session ~= nil and session.active == true
end

function SessionService:GetSessionIdBySource(source)
    local session = self:GetBySource(source)
    return session and session.sessionId or nil
end

function SessionService:GetPublicBySource(source)
    local session = self:GetBySource(source)
    if not session then
        return nil
    end
    return {
        sessionId = session.sessionId,
        accountId = session.accountId,
        startedAt = session.startedAt,
        active = session.active
    }
end

function SessionService:GetMetrics()
    return Flux.Functions.CopyTable(self.metrics or {})
end

function SessionService:Rehydrate()
    local open = Flux.SessionRepository:GetOpenSessions()
    if not open.success then
        return self:_Failure(Flux.CreateSessionError('PERSISTENCE_FAILED', 'Open session recovery lookup failed.', open.error))
    end

    local loadedSources = Flux.AccountService:GetLoadedSources()
    local sourceByAccount = {}
    for source, account in pairs(loadedSources) do
        if GetPlayerPing(source) > 0 then
            sourceByAccount[account.accountId] = source
        end
    end

    local rowsByAccount = {}
    for _, row in ipairs(open.data or {}) do
        if sourceByAccount[row.account_id] then
            rowsByAccount[row.account_id] = rowsByAccount[row.account_id] or {}
            rowsByAccount[row.account_id][#rowsByAccount[row.account_id] + 1] = row
        else
            local recovered = Flux.SessionRepository:End(row.session_id, 'stale_recovery')
            if recovered.success then
                self.metrics.staleSessionsRecovered = self.metrics.staleSessionsRecovered + 1
                Flux.Logger:Info('Session', ('Stale session recovered: %s | account: %s.'):format(row.session_id, row.account_id))
            else
                return self:_Failure(Flux.CreateSessionError('PERSISTENCE_FAILED', 'Stale session recovery failed.', recovered.error))
            end
        end
    end

    local rehydrated = 0
    for accountId, source in pairs(sourceByAccount) do
        local rows = rowsByAccount[accountId] or {}
        if #rows == 1 then
            local session = self:_BuildSession(rows[1], source)
            local touched = Flux.SessionRepository:Touch(session.sessionId)
            if not touched.success then
                return self:_Failure(Flux.CreateSessionError('PERSISTENCE_FAILED', 'Session rehydration touch failed.', touched.error))
            end
            self:_Map(source, session)
            self.metrics.sessionsRehydrated = self.metrics.sessionsRehydrated + 1
            rehydrated = rehydrated + 1
            Flux.Logger:Info('Session', ('Rehydrated session %s | account: %s | source: %s'):format(session.sessionId, accountId, source))
        else
            for _, row in ipairs(rows) do
                local recovered = Flux.SessionRepository:End(row.session_id, 'resource_restart_recovery')
                if not recovered.success then
                    return self:_Failure(Flux.CreateSessionError('PERSISTENCE_FAILED', 'Ambiguous session recovery failed.', recovered.error))
                end
                self.metrics.staleSessionsRecovered = self.metrics.staleSessionsRecovered + 1
                Flux.Logger:Info('Session', ('Stale session recovered: %s | account: %s.'):format(row.session_id, accountId))
            end

            local account = loadedSources[source]
            local started = self:StartForSource(source, account)
            if not started.success then
                return started
            end
            self.metrics.sessionsRehydrated = self.metrics.sessionsRehydrated + 1
            rehydrated = rehydrated + 1
        end
    end

    if rehydrated > 0 then
        Flux.Logger:Info('Session', ('Rehydrated %d active session(s).'):format(rehydrated))
    end
    return { success = true, count = rehydrated }
end

function SessionService:Stop()
    -- Resource stop does not end database sessions: startup recovery decides
    -- whether an open session belongs to a currently live connection.
    self.bySource = {}
    self.bySessionId = {}
    self.activeByAccountId = {}
end
