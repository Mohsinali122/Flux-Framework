Flux.AccountService = Flux.AccountService or {}

local AccountService = Flux.AccountService
local AccountStatuses = Flux.Constants.AccountStatuses

local function normalizeSource(source)
    return tonumber(source) or source
end

function AccountService:Initialize()
    self.name = 'AccountService'
    self.bySource = {}
    self.sourcesByAccountId = {}
    self.metrics = {
        accountsLoaded = 0,
        accountsCreated = 0,
        identifierConflicts = 0,
        duplicateConnectionsBlocked = 0,
        authenticationFailures = 0
    }
    self.initialized = true
end

function AccountService:_Failure(error)
    self.metrics.authenticationFailures = self.metrics.authenticationFailures + 1
    return { success = false, error = error }
end

function AccountService:_GenerateAccountId()
    return ('ACC-%X%X-%06d'):format(os.time(), GetGameTimer(), math.random(100000, 999999))
end

function AccountService:_BuildAccount(row, identifiers)
    return {
        id = row.id,
        accountId = row.account_id,
        status = row.status,
        identifiers = identifiers or {},
        createdAt = row.created_at,
        updatedAt = row.updated_at,
        lastSeenAt = row.last_seen_at
    }
end

function AccountService:_LoadIdentifiers(account)
    local result = Flux.AccountRepository:GetIdentifiers(account.accountId)
    if not result.success then
        return false, result.error
    end
    account.identifiers = result.data or {}
    return true
end

function AccountService:_CheckStatus(account)
    if not Flux.Config.Accounts.requireActiveStatus or account.status == AccountStatuses.ACTIVE then
        return nil
    end
    if account.status == AccountStatuses.BANNED then
        return Flux.CreateAccountError('ACCOUNT_BANNED', 'Account status is banned.')
    end
    return Flux.CreateAccountError('ACCOUNT_DISABLED', 'Account status is not active.')
end

function AccountService:_CheckDuplicate(source, accountId)
    local sources = self.sourcesByAccountId[accountId]
    if not sources then
        return nil
    end

    local staleSources = {}
    for mappedSource in pairs(sources) do
        if mappedSource ~= source then
            -- Only a live runtime binding may block a duplicate connection.
            if GetPlayerPing(mappedSource) <= 0 then
                staleSources[#staleSources + 1] = mappedSource
            else
                if not Flux.Config.Accounts.allowDuplicateConnections then
                    self.metrics.duplicateConnectionsBlocked = self.metrics.duplicateConnectionsBlocked + 1
                    Flux.Logger:Warn('Account', ('Duplicate connection blocked for account %s.'):format(accountId))
                    return Flux.CreateAccountError('DUPLICATE_CONNECTION', 'Account is already connected.')
                end
                Flux.Logger:Warn('Account', ('Duplicate connection allowed for account %s.'):format(accountId))
                break
            end
        end
    end

    for _, staleSource in ipairs(staleSources) do
        self:UnloadSource(staleSource, 'stale connection cleanup')
    end
    return nil
end

function AccountService:_Map(source, account)
    self.bySource[source] = account
    self.sourcesByAccountId[account.accountId] = self.sourcesByAccountId[account.accountId] or {}
    self.sourcesByAccountId[account.accountId][source] = true
end

function AccountService:_AttachIdentifiers(account, normalized)
    for _, identifier in ipairs(Flux.IdentifierService:GetPersistent(normalized)) do
        local attached = Flux.AccountRepository:AttachIdentifier(account.accountId, identifier)
        if not attached.success then
            if attached.conflict then
                self.metrics.identifierConflicts = self.metrics.identifierConflicts + 1
                Flux.Logger:Error('Account', ('Identifier conflict for %s.'):format(Flux.IdentifierService:Mask(identifier.value)))
            end
            return false, attached.error
        end
    end
    return true
end

function AccountService:_PrepareExisting(source, account, normalized)
    local statusError = self:_CheckStatus(account)
    if statusError then
        return false, statusError
    end
    local duplicateError = self:_CheckDuplicate(source, account.accountId)
    if duplicateError then
        return false, duplicateError
    end
    local attached, attachError = self:_AttachIdentifiers(account, normalized)
    if not attached then
        return false, attachError
    end
    local seen = Flux.AccountRepository:UpdateLastSeen(account.accountId)
    if not seen.success then
        return false, Flux.CreateAccountError('AUTHENTICATION_FAILED', 'Account last-seen update failed.', seen.error)
    end
    return true
end

function AccountService:ResolveAccount(source, options)
    options = options or {}
    if not Flux.Database:IsReady() then
        return self:_Failure(Flux.CreateAccountError('DATABASE_NOT_READY', 'Database authentication service is unavailable.'))
    end

    local cached = self.bySource[source]
    if cached then
        return { success = true, account = cached, cached = true }
    end

    local identifierResult = Flux.IdentifierService:Resolve(source)
    if not identifierResult.success then
        Flux.Logger:Error('Identifier', identifierResult.error.code .. ': ' .. identifierResult.error.message)
        return self:_Failure(identifierResult.error)
    end

    local normalized = identifierResult.data
    local found = Flux.AccountRepository:FindByPrimaryIdentifier(normalized.primaryType, normalized.primaryValue)
    if not found.success then
        return self:_Failure(Flux.CreateAccountError('AUTHENTICATION_FAILED', 'Account lookup failed.', found.error))
    end

    local account
    local created = false
    if found.data then
        account = self:_BuildAccount(found.data)
        local prepared, prepareError = self:_PrepareExisting(source, account, normalized)
        if not prepared then
            return self:_Failure(prepareError)
        end
    else
        if not Flux.Config.Accounts.autoCreateAccounts then
            return self:_Failure(Flux.CreateAccountError('ACCOUNT_NOT_FOUND', 'No account exists for this identifier.'))
        end
        local identifiers = Flux.IdentifierService:GetPersistent(normalized)
        local createdResult
        for _ = 1, 3 do
            local accountId = self:_GenerateAccountId()
            createdResult = Flux.AccountRepository:Create(accountId, identifiers)
            if createdResult.success and createdResult.data then
                break
            end
        end
        if not createdResult.success or not createdResult.data then
            -- A simultaneous connection may have inserted the same primary
            -- identifier after the initial lookup. Resolve it instead of ever
            -- creating a second account for that license.
            local raced = Flux.AccountRepository:FindByPrimaryIdentifier(normalized.primaryType, normalized.primaryValue)
            if not raced.success or not raced.data then
                return self:_Failure(Flux.CreateAccountError('ACCOUNT_CREATE_FAILED', 'Account could not be created.', createdResult.error))
            end
            account = self:_BuildAccount(raced.data)
            local prepared, prepareError = self:_PrepareExisting(source, account, normalized)
            if not prepared then
                return self:_Failure(prepareError)
            end
        else
            account = self:_BuildAccount(createdResult.data)
            created = true
            self.metrics.accountsCreated = self.metrics.accountsCreated + 1
            Flux.Logger:Info('Account', ('New account created: %s.'):format(account.accountId))
            TriggerEvent('flux:internal:accountCreated', source, account)
        end
    end

    local loaded, loadError = self:_LoadIdentifiers(account)
    if not loaded then
        return self:_Failure(Flux.CreateAccountError('AUTHENTICATION_FAILED', 'Account identifiers could not be loaded.', loadError))
    end

    -- playerConnecting exposes a temporary NetID. It may validate identifiers
    -- and account eligibility, but must never become a runtime mapping key.
    if options.deferRuntimeBinding then
        Flux.Logger:Debug('Account', ('Account validated for temporary connection source %s: %s.'):format(source, account.accountId))
        return { success = true, account = account, created = created, deferred = true }
    end

    self:_Map(source, account)
    self.metrics.accountsLoaded = self.metrics.accountsLoaded + 1
    if Flux.Config.Accounts.debugAccountLoad then
        Flux.Logger:Debug('Account', ('Account loaded: %s (%s).'):format(account.accountId, Flux.IdentifierService:Mask(normalized.primary)))
    else
        Flux.Logger:Info('Account', ('Account loaded: %s.'):format(account.accountId))
    end
    TriggerEvent('flux:internal:accountLoaded', source, account, created)
    if Flux.EventService and Flux.EventService.initialized then
        Flux.EventService:Emit(Flux.Events.ACCOUNT_LOADED, {
            source = source,
            account = self:GetPublicBySource(source),
            created = created == true
        })
    end
    return { success = true, account = account, created = created }
end

-- Explicit Stage 3 authentication entry point. The resolver owns both the
-- existing-account and first-account creation paths.
function AccountService:ResolveOrCreateForSource(source, options)
    return self:ResolveAccount(source, options)
end

function AccountService:ClearSourceMapping(source, expectedAccountId)
    source = normalizeSource(source)
    local account = self.bySource and self.bySource[source] or nil
    if not account or (expectedAccountId and account.accountId ~= expectedAccountId) then
        return false
    end

    self.bySource[source] = nil
    local sources = self.sourcesByAccountId and self.sourcesByAccountId[account.accountId] or nil
    if sources and sources[source] then
        sources[source] = nil
        if next(sources) == nil then
            self.sourcesByAccountId[account.accountId] = nil
        end
    end

    return true, account
end

function AccountService:UnloadSource(source, reason)
    source = normalizeSource(source)
    local account = self.bySource and self.bySource[source] or nil
    if not account then
        Flux.Logger:Debug('Account', ('No runtime account mapping found during player drop | source: %s'):format(source))
        return false
    end

    -- Never remove a mapping for another source or a replaced account binding.
    local cleared = self:ClearSourceMapping(source, account.accountId)
    if not cleared then
        return false
    end

    local lastSeen = Flux.AccountRepository:UpdateLastSeen(account.accountId)
    if not lastSeen.success then
        Flux.Logger:Warn('Account', ('Could not update last seen while unloading account %s.'):format(account.accountId))
    end

    local remainingSources = self.sourcesByAccountId and self.sourcesByAccountId[account.accountId]
    if not remainingSources or next(remainingSources) == nil then
        -- "status" in the database is account eligibility, not connection
        -- presence. Offline is therefore runtime-only and cannot reject a
        -- valid account on its next connection.
        account.connectionStatus = 'offline'
    end

    Flux.Logger:Info('Account', ('Account unloaded: %s | source: %s | reason: %s'):format(account.accountId, source, tostring(reason or 'unknown')))
    TriggerEvent('flux:internal:accountDisconnected', source, account)
    if Flux.EventService and Flux.EventService.initialized then
        Flux.EventService:Emit(Flux.Events.ACCOUNT_UNLOADED, {
            source = source,
            accountId = account.accountId,
            reason = tostring(reason or 'unknown')
        })
    end
    return true
end

function AccountService:HandleDropped(source, reason)
    return self:UnloadSource(source, reason)
end

function AccountService:RehydrateOnlinePlayers()
    local rehydrated = 0
    for _, playerSource in ipairs(GetPlayers()) do
        local numericSource = tonumber(playerSource)
        if numericSource and GetPlayerPing(numericSource) > 0 then
            local result = self:ResolveAccount(numericSource, { rehydrate = true })
            if result.success then
                rehydrated = rehydrated + 1
            else
                Flux.Logger:Warn('Account', 'Could not rehydrate an online account after resource restart.')
            end
        end
    end
    if rehydrated > 0 then
        Flux.Logger:Info('Account', ('Rehydrated %d online account(s).'):format(rehydrated))
    end
    return rehydrated
end

function AccountService:GetBySource(source)
    return self.bySource and self.bySource[source] or nil
end

function AccountService:GetLoadedSources()
    local loaded = {}
    for source, account in pairs(self.bySource or {}) do
        loaded[source] = account
    end
    return loaded
end

function AccountService:GetPublicBySource(source)
    local account = self:GetBySource(source)
    if not account then
        return nil
    end
    return {
        id = account.id,
        accountId = account.accountId,
        status = account.status,
        createdAt = account.createdAt,
        lastSeenAt = account.lastSeenAt
    }
end

function AccountService:GetAccountIdBySource(source)
    local account = self:GetBySource(source)
    return account and account.accountId or nil
end

function AccountService:IsLoaded(source)
    return self.bySource ~= nil and self.bySource[source] ~= nil
end

function AccountService:GetMetrics()
    return Flux.Functions.CopyTable(self.metrics or {})
end

function AccountService:UpdateAccountStatus(accountId, status)
    if status ~= AccountStatuses.ACTIVE and status ~= AccountStatuses.DISABLED and status ~= AccountStatuses.BANNED then
        return { success = false, error = Flux.CreateAccountError('AUTHENTICATION_FAILED', 'Invalid account status.') }
    end
    return Flux.AccountRepository:UpdateStatus(accountId, status)
end

function AccountService:Stop()
    self.bySource = {}
    self.sourcesByAccountId = {}
end
