Flux.MoneyService = Flux.MoneyService or {}

local MoneyService = Flux.MoneyService
local HealthStates = Flux.Constants.HealthStates

local MAX_SAFE_BALANCE = 9007199254740991
local DEFAULT_LOCK_TIMEOUT = 5000
local transactionSequence = 0

local function copyMoney(money)
    return {
        cash = money.cash,
        bank = money.bank
    }
end

local function isFiniteInteger(value)
    return type(value) == 'number'
        and value == value
        and value ~= math.huge
        and value ~= -math.huge
        and value % 1 == 0
end

local function normalizeSource(source)
    return tonumber(source)
end

local function normalizeBalance(value, fieldName)
    if type(value) ~= 'number' and type(value) ~= 'string' then
        return nil, ('Persisted %s balance has invalid type "%s".'):format(fieldName, type(value))
    end

    local number = tonumber(value)
    if not isFiniteInteger(number) or number < 0 or number > MAX_SAFE_BALANCE then
        return nil, ('Persisted %s balance is outside the supported unsigned integer range.'):format(fieldName)
    end
    return number
end

local function normalizeReason(reason)
    if type(reason) ~= 'string' then
        return nil, 'A transaction reason must be a string.'
    end

    reason = reason:gsub('^%s+', ''):gsub('%s+$', '')
    if reason == '' or #reason > 128 or reason:find('[%c]') then
        return nil, 'A transaction reason must contain 1-128 printable characters.'
    end
    return reason
end

local function lockTimeout(options)
    local timeout = tonumber(options and options.lockTimeout) or DEFAULT_LOCK_TIMEOUT
    return math.max(0, math.floor(timeout))
end

local function makeTransactionId()
    transactionSequence = (transactionSequence + 1) % 65536
    local timestamp = os.time() % 4294967296
    local timer = (GetGameTimer() or 0) % 4294967296
    return ('TXN-%08X%08X%04X'):format(timestamp, timer, transactionSequence)
end

local function describeError(error)
    if type(error) ~= 'table' then
        return tostring(error or 'Unknown error.')
    end
    return ('%s | %s'):format(tostring(error.code or 'FLX-MNY-008'), tostring(error.message or 'Unknown error.'))
end

function MoneyService:Initialize()
    local starting = Flux.Config.Money
    local cash, cashError = normalizeBalance(starting and starting.StartingCash, 'starting cash')
    local bank, bankError = normalizeBalance(starting and starting.StartingBank, 'starting bank')
    if not cash or not bank then
        self.initialized = false
        return false, Flux.CreateMoneyError('BALANCE_INVALID', cashError or bankError or 'Money starting balances are invalid.')
    end

    self.name = 'MoneyService'
    self.startingMoney = { cash = cash, bank = bank }
    self.locksByCharacterId = {}
    self.metrics = {
        moneyLoaded = 0,
        moneyRowsCreated = 0,
        transactionsCompleted = 0,
        transactionsRejected = 0,
        failedOperations = 0,
        concurrentOperations = 0
    }
    self.initialized = true
    return true
end

function MoneyService:_Failure(error)
    self.metrics = self.metrics or {}
    self.metrics.failedOperations = (self.metrics.failedOperations or 0) + 1
    return { success = false, error = error }
end

function MoneyService:_Acquire(characterId, options)
    local timeout = lockTimeout(options)
    local startedAt = GetGameTimer()

    while self.locksByCharacterId[characterId] do
        if timeout == 0 or GetGameTimer() - startedAt >= timeout then
            self.metrics.concurrentOperations = self.metrics.concurrentOperations + 1
            return false, Flux.CreateMoneyError('CONCURRENT_OPERATION', 'A money operation is already in progress for this character.')
        end
        Wait(0)
    end

    self.locksByCharacterId[characterId] = true
    return true
end

function MoneyService:_Release(characterId)
    self.locksByCharacterId[characterId] = nil
end

function MoneyService:_WithCharacterLock(characterId, options, callback)
    local acquired, lockError = self:_Acquire(characterId, options)
    if not acquired then
        return self:_Failure(lockError)
    end

    local completed, result = pcall(callback)
    self:_Release(characterId)
    if not completed then
        return self:_Failure(Flux.CreateMoneyError('PERSISTENCE_FAILED', 'Money operation raised an unexpected error.', tostring(result)))
    end
    return result
end

function MoneyService:ValidateMoneyType(moneyType)
    if moneyType == Flux.Constants.MoneyTypes.CASH or moneyType == Flux.Constants.MoneyTypes.BANK then
        return true, moneyType
    end
    return false, nil, Flux.CreateMoneyError('INVALID_MONEY_TYPE', 'Money type must be "cash" or "bank".')
end

function MoneyService:ValidateAmount(amount, allowZero)
    amount = tonumber(amount)
    if not isFiniteInteger(amount) or amount < 0 or amount > MAX_SAFE_BALANCE or (not allowZero and amount == 0) then
        return false, nil, Flux.CreateMoneyError('INVALID_AMOUNT', allowZero
            and 'Amount must be a non-negative integer within the supported range.'
            or 'Amount must be a positive integer within the supported range.')
    end
    return true, amount
end

function MoneyService:ValidateReason(reason)
    local normalized, errorMessage = normalizeReason(reason)
    if not normalized then
        return false, nil, Flux.CreateMoneyError('INVALID_REASON', errorMessage)
    end
    return true, normalized
end

function MoneyService:_NormalizeLoadedMoney(row)
    if type(row) ~= 'table' then
        return nil, Flux.CreateMoneyError('PERSISTENCE_FAILED', 'Money record is missing.')
    end

    local cash, cashError = normalizeBalance(row.cash, 'cash')
    if cash == nil then
        return nil, Flux.CreateMoneyError('BALANCE_INVALID', cashError)
    end
    local bank, bankError = normalizeBalance(row.bank, 'bank')
    if bank == nil then
        return nil, Flux.CreateMoneyError('BALANCE_INVALID', bankError)
    end
    return { cash = cash, bank = bank }
end

function MoneyService:EnsureAccountForCharacter(characterId)
    if not self.initialized then
        return self:_Failure(Flux.CreateMoneyError('SERVICE_NOT_READY', 'Money service is not ready.'))
    end
    if type(characterId) ~= 'string' or characterId == '' then
        return self:_Failure(Flux.CreateMoneyError('INVALID_CHARACTER_RUNTIME', 'A valid character identifier is required for money initialization.'))
    end

    local ensured = Flux.MoneyRepository:EnsureAccountForCharacter(characterId, self.startingMoney.cash, self.startingMoney.bank)
    if not ensured.success then
        return self:_Failure(Flux.CreateMoneyError('PERSISTENCE_FAILED', 'Money record could not be initialized.', ensured.error))
    end
    if tonumber(ensured.data) == 1 then
        self.metrics.moneyRowsCreated = self.metrics.moneyRowsCreated + 1
    end
    return { success = true }
end

function MoneyService:LoadForCharacter(characterId, source, options)
    if not self.initialized then
        return self:_Failure(Flux.CreateMoneyError('SERVICE_NOT_READY', 'Money service is not ready.'))
    end
    if type(characterId) ~= 'string' or characterId == '' then
        return self:_Failure(Flux.CreateMoneyError('INVALID_CHARACTER_RUNTIME', 'A valid character identifier is required to load money.'))
    end

    source = normalizeSource(source)
    if not source or source <= 0 then
        return self:_Failure(Flux.CreateMoneyError('INVALID_SOURCE', 'A valid player source is required to load money.'))
    end

    Flux.Logger:Debug('Money', ('Money load started | character: %s | source: %s'):format(characterId, source))
    local result = self:_WithCharacterLock(characterId, options, function()
        local ensured = self:EnsureAccountForCharacter(characterId)
        if not ensured.success then
            return ensured
        end

        local loaded = Flux.MoneyRepository:FindByCharacterId(characterId)
        if not loaded.success or not loaded.data then
            return self:_Failure(Flux.CreateMoneyError('PERSISTENCE_FAILED', 'Money record could not be loaded.', loaded.error))
        end

        local money, normalizationError = self:_NormalizeLoadedMoney(loaded.data)
        if not money then
            return self:_Failure(normalizationError)
        end

        self.metrics.moneyLoaded = self.metrics.moneyLoaded + 1
        Flux.Logger:Info('Money', ('Money loaded: %s | cash: %s | bank: %s | source: %s'):format(characterId, money.cash, money.bank, source))
        return { success = true, money = copyMoney(money) }
    end)
    return result
end

function MoneyService:_GetActivePlayer(source)
    source = normalizeSource(source)
    if not source or source <= 0 then
        return nil, self:_Failure(Flux.CreateMoneyError('INVALID_SOURCE', 'A valid in-game player source is required.'))
    end
    if not self.initialized then
        return nil, self:_Failure(Flux.CreateMoneyError('SERVICE_NOT_READY', 'Money service is not ready.'))
    end
    if not Flux.PlayerService or not Flux.PlayerService.initialized then
        return nil, self:_Failure(Flux.CreateMoneyError('SERVICE_NOT_READY', 'Player runtime service is not ready.'))
    end

    local player = Flux.PlayerService:GetBySource(source)
    if not player or not player:IsActive() then
        return nil, self:_Failure(Flux.CreateMoneyError('PLAYER_NOT_LOADED', 'An active player runtime is required for money operations.'))
    end
    if type(player.GetCharacterId) ~= 'function' or type(player._ApplyMoneySnapshot) ~= 'function' then
        return nil, self:_Failure(Flux.CreateMoneyError('INVALID_CHARACTER_RUNTIME', 'Player runtime does not have a valid money binding.'))
    end

    local characterId = player:GetCharacterId()
    if type(characterId) ~= 'string' or characterId == '' then
        return nil, self:_Failure(Flux.CreateMoneyError('INVALID_CHARACTER_RUNTIME', 'Player runtime has an invalid character identifier.'))
    end
    local character = Flux.CharacterService and Flux.CharacterService.GetSelectedBySource
        and Flux.CharacterService:GetSelectedBySource(source) or nil
    if not character or character.characterId ~= characterId then
        return nil, self:_Failure(Flux.CreateMoneyError('INVALID_CHARACTER_RUNTIME', 'Player runtime is not bound to the currently selected character.'))
    end
    return player
end

function MoneyService:GetMoney(source, moneyType)
    local player, failure = self:_GetActivePlayer(source)
    if not player then
        return failure
    end
    local validType, normalizedType, typeError = self:ValidateMoneyType(moneyType)
    if not validType then
        return self:_Failure(typeError)
    end
    return { success = true, money = player:GetMoney(normalizedType) }
end

function MoneyService:GetMoneyBalances(source)
    local player, failure = self:_GetActivePlayer(source)
    if not player then
        return failure
    end
    return { success = true, money = player:GetAllMoney() }
end

function MoneyService:_ApplyForSource(source, moneyType, amount, reason, operation, options)
    local player, failure = self:_GetActivePlayer(source)
    if not player then
        return failure
    end

    local validType, normalizedType, typeError = self:ValidateMoneyType(moneyType)
    if not validType then
        return self:_Failure(typeError)
    end
    local validAmount, normalizedAmount, amountError = self:ValidateAmount(amount, operation == 'set')
    if not validAmount then
        return self:_Failure(amountError)
    end
    local validReason, normalizedReason, reasonError = self:ValidateReason(reason)
    if not validReason then
        return self:_Failure(reasonError)
    end

    local characterId = player:GetCharacterId()
    local result = self:_WithCharacterLock(characterId, options, function()
        -- Re-resolve after awaiting the character lock, so a deselected/dropped
        -- source cannot mutate a runtime it no longer owns.
        local current = Flux.PlayerService and Flux.PlayerService:GetBySource(player:GetSource()) or nil
        if current ~= player or not player:IsActive() or player:GetCharacterId() ~= characterId then
            return self:_Failure(Flux.CreateMoneyError('PLAYER_NOT_LOADED', 'Player runtime changed before the money operation could run.'))
        end

        local balances = player:GetAllMoney()
        local before = balances[normalizedType]
        local after
        if operation == 'add' then
            if before > MAX_SAFE_BALANCE - normalizedAmount then
                return self:_Failure(Flux.CreateMoneyError('INVALID_AMOUNT', 'Money operation would exceed the supported balance range.'))
            end
            after = before + normalizedAmount
        elseif operation == 'remove' then
            if before < normalizedAmount then
                self.metrics.transactionsRejected = self.metrics.transactionsRejected + 1
                Flux.Logger:Warn('Money', ('Transaction rejected: %s | character: %s | type: %s | requested: %s | balance: %s'):format(
                    Flux.MoneyErrors.INSUFFICIENT_FUNDS,
                    characterId,
                    normalizedType,
                    normalizedAmount,
                    before
                ))
                return self:_Failure(Flux.CreateMoneyError('INSUFFICIENT_FUNDS', 'Insufficient funds for this money operation.'))
            end
            after = before - normalizedAmount
        else
            after = normalizedAmount
        end

        local persisted
        local transactionId
        for _ = 1, 3 do
            transactionId = makeTransactionId()
            persisted = Flux.MoneyRepository:ApplyTransaction({
                transactionId = transactionId,
                characterId = characterId,
                moneyType = normalizedType,
                operation = operation,
                amount = normalizedAmount,
                balanceBefore = before,
                balanceAfter = after,
                reason = normalizedReason
            })
            if persisted.success then
                break
            end
        end
        if not persisted or not persisted.success then
            return self:_Failure(Flux.CreateMoneyError('TRANSACTION_FAILED', 'Money balance and audit transaction could not be committed.', persisted and persisted.error))
        end

        local updatedMoney = copyMoney(balances)
        updatedMoney[normalizedType] = after
        player:_ApplyMoneySnapshot(updatedMoney)

        self.metrics.transactionsCompleted = self.metrics.transactionsCompleted + 1
        local result = {
            transactionId = transactionId,
            characterId = characterId,
            moneyType = normalizedType,
            operation = operation,
            amount = normalizedAmount,
            balanceBefore = before,
            balanceAfter = after,
            reason = normalizedReason
        }
        Flux.Logger:Info('Money', ('Transaction completed: %s | character: %s | type: %s | operation: %s | amount: %s | before: %s | after: %s | reason: %s'):format(
            result.transactionId,
            result.characterId,
            result.moneyType,
            result.operation,
            result.amount,
            result.balanceBefore,
            result.balanceAfter,
            result.reason
        ))
        return { success = true, result = result }
    end)
    if result.success and result.result and Flux.EventService and Flux.EventService.initialized then
        local transaction = result.result
        Flux.EventService:Emit(Flux.Events.MONEY_CHANGED, {
            source = player:GetSource(),
            characterId = transaction.characterId,
            transactionId = transaction.transactionId,
            moneyType = transaction.moneyType,
            operation = transaction.operation,
            amount = transaction.amount,
            before = transaction.balanceBefore,
            after = transaction.balanceAfter,
            reason = transaction.reason
        })
    end
    return result
end

function MoneyService:AddMoney(source, moneyType, amount, reason, options)
    return self:_ApplyForSource(source, moneyType, amount, reason, 'add', options)
end

function MoneyService:RemoveMoney(source, moneyType, amount, reason, options)
    return self:_ApplyForSource(source, moneyType, amount, reason, 'remove', options)
end

function MoneyService:SetMoney(source, moneyType, amount, reason, options)
    return self:_ApplyForSource(source, moneyType, amount, reason, 'set', options)
end

function MoneyService:GetMetrics()
    return Flux.Functions.CopyTable(self.metrics or {})
end

function MoneyService:GetHealth()
    if self.initialized and Flux.Database and Flux.Database:IsReady() and Flux.MoneyRepository then
        return { status = HealthStates.HEALTHY, message = 'Money service and repository initialized.' }
    end
    return { status = HealthStates.UNHEALTHY, message = 'Money service is unavailable.' }
end

function MoneyService:Stop()
    self.locksByCharacterId = {}
    self.initialized = false
end
