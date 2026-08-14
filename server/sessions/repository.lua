Flux.SessionRepository = Flux.Repository:Create('sessions')

local Repository = Flux.SessionRepository

function Repository:Create(sessionId, accountId)
    local created = self.database:Insert(
        'INSERT INTO flux_sessions (session_id, account_id, started_at, last_seen_at) VALUES (?, ?, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)',
        { sessionId, accountId }
    )
    if not created.success then
        return created
    end
    return self:FindBySessionId(sessionId)
end

function Repository:FindBySessionId(sessionId)
    return self:single('SELECT id, session_id, account_id, character_id, started_at, ended_at, last_seen_at, end_reason, created_at FROM flux_sessions WHERE session_id = ? LIMIT 1', { sessionId })
end

function Repository:FindOpenByAccount(accountId)
    return self:query('SELECT id, session_id, account_id, character_id, started_at, ended_at, last_seen_at, end_reason, created_at FROM flux_sessions WHERE account_id = ? AND ended_at IS NULL ORDER BY started_at ASC', { accountId })
end

function Repository:GetOpenSessions()
    return self:query('SELECT id, session_id, account_id, character_id, started_at, ended_at, last_seen_at, end_reason, created_at FROM flux_sessions WHERE ended_at IS NULL ORDER BY started_at ASC', {})
end

function Repository:Touch(sessionId)
    return self.database:Update('UPDATE flux_sessions SET last_seen_at = CURRENT_TIMESTAMP WHERE session_id = ? AND ended_at IS NULL', { sessionId })
end

function Repository:SetCharacter(sessionId, characterId)
    return self.database:Update('UPDATE flux_sessions SET character_id = ? WHERE session_id = ? AND ended_at IS NULL', { characterId, sessionId })
end

function Repository:End(sessionId, reason)
    return self.database:Update('UPDATE flux_sessions SET ended_at = CURRENT_TIMESTAMP, last_seen_at = CURRENT_TIMESTAMP, end_reason = ? WHERE session_id = ? AND ended_at IS NULL', { reason, sessionId })
end
