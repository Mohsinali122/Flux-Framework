Flux.AccountRepository = Flux.Repository:Create('accounts')

local Repository = Flux.AccountRepository

function Repository:FindByPrimaryIdentifier(identifierType, identifierValue)
    return self:single([[SELECT a.id, a.account_id, a.status, a.created_at, a.updated_at, a.last_seen_at
        FROM flux_accounts a
        INNER JOIN flux_account_identifiers i ON i.account_id = a.account_id
        WHERE i.identifier_type = ? AND i.identifier_value = ? AND i.is_primary = ?
        LIMIT 1]], { identifierType, identifierValue, 1 })
end

function Repository:FindByAccountId(accountId)
    return self:single('SELECT id, account_id, status, created_at, updated_at, last_seen_at FROM flux_accounts WHERE account_id = ? LIMIT 1', { accountId })
end

function Repository:FindIdentifierOwner(identifierType, identifierValue)
    return self:single('SELECT account_id FROM flux_account_identifiers WHERE identifier_type = ? AND identifier_value = ? LIMIT 1', { identifierType, identifierValue })
end

function Repository:GetIdentifiers(accountId)
    return self:query('SELECT identifier_type, identifier_value, is_primary, first_seen_at, last_seen_at FROM flux_account_identifiers WHERE account_id = ? ORDER BY is_primary DESC, identifier_type ASC', { accountId })
end

function Repository:Create(accountId, identifiers)
    local queries = {
        {
            query = 'INSERT INTO flux_accounts (account_id, status, first_seen_at, last_seen_at) VALUES (?, ?, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)',
            values = { accountId, Flux.Constants.AccountStatuses.ACTIVE }
        }
    }

    for _, identifier in ipairs(identifiers) do
        queries[#queries + 1] = {
            query = 'INSERT INTO flux_account_identifiers (account_id, identifier_type, identifier_value, is_primary) VALUES (?, ?, ?, ?)',
            values = { accountId, identifier.type, identifier.value, identifier.isPrimary and 1 or 0 }
        }
    end

    local created = self:transaction(queries)
    if not created.success then
        return created
    end
    return self:FindByAccountId(accountId)
end

function Repository:AttachIdentifier(accountId, identifier)
    local owner = self:FindIdentifierOwner(identifier.type, identifier.value)
    if not owner.success then
        return owner
    end
    if owner.data and owner.data.account_id ~= accountId then
        return { success = false, conflict = true, data = owner.data, error = Flux.CreateAccountError('IDENTIFIER_CONFLICT', 'Identifier is already linked to another account.') }
    end

    if owner.data then
        return self.database:Execute('UPDATE flux_account_identifiers SET last_seen_at = CURRENT_TIMESTAMP, is_primary = ? WHERE account_id = ? AND identifier_type = ? AND identifier_value = ?', { identifier.isPrimary and 1 or 0, accountId, identifier.type, identifier.value })
    end
    return self.database:Insert('INSERT INTO flux_account_identifiers (account_id, identifier_type, identifier_value, is_primary) VALUES (?, ?, ?, ?)', { accountId, identifier.type, identifier.value, identifier.isPrimary and 1 or 0 })
end

function Repository:UpdateLastSeen(accountId)
    return self.database:Update('UPDATE flux_accounts SET last_seen_at = CURRENT_TIMESTAMP WHERE account_id = ?', { accountId })
end

function Repository:UpdateStatus(accountId, status)
    return self.database:Update('UPDATE flux_accounts SET status = ? WHERE account_id = ?', { status, accountId })
end
