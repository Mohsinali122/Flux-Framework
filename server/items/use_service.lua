Flux.UsableItemService = Flux.UsableItemService or {}

local UsableItemService = Flux.UsableItemService
local HealthStates = Flux.Constants.HealthStates

local MAX_CONSUME_AMOUNT = 4294967295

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

local function normalizeInventoryItemId(inventoryItemId)
    if type(inventoryItemId) ~= 'string' or inventoryItemId ~= inventoryItemId:upper()
        or not inventoryItemId:match('^INV%-%x%x%x%x%x%x%x%x%x%x%x%x$') then
        return nil
    end
    return inventoryItemId
end

local function handlerTrace(error)
    return tostring(error or 'Unknown handler error.')
end

function UsableItemService:_Failure(error)
    self.metrics = self.metrics or {}
    self.metrics.failedUses = (self.metrics.failedUses or 0) + 1
    return { success = false, error = error }
end

function UsableItemService:Initialize()
    if not Flux.ItemService or not Flux.ItemService.initialized then
        self.initialized = false
        return false, Flux.CreateUsableItemError('SERVICE_UNAVAILABLE', 'Usable item service requires the initialized ItemService.')
    end
    if not Flux.InventoryService or not Flux.InventoryService.initialized then
        self.initialized = false
        return false, Flux.CreateUsableItemError('SERVICE_UNAVAILABLE', 'Usable item service requires the initialized InventoryService.')
    end

    self.name = 'UsableItemService'
    self.handlers = {}
    self.useLocks = {}
    self.metrics = {
        handlersRegistered = 0,
        handlersUnregistered = 0,
        usesStarted = 0,
        usesSucceeded = 0,
        failedUses = 0,
        consumedItems = 0,
        concurrentUses = 0
    }
    self.initialized = true
    return true
end

function UsableItemService:_ResolveDefinition(itemName)
    if not self.initialized or not Flux.ItemService or not Flux.ItemService.initialized then
        return nil, Flux.CreateUsableItemError('SERVICE_UNAVAILABLE', 'Usable item service or item registry is not ready.')
    end
    local result = Flux.ItemService:GetItem(itemName)
    if not result or not result.success or type(result.item) ~= 'table' then
        return nil, Flux.CreateUsableItemError('INVALID_ITEM_NAME', 'Item name is invalid or is not defined in the item registry.', result and result.error)
    end
    return result.item
end

function UsableItemService:_ValidateUsableDefinition(itemName)
    local definition, definitionError = self:_ResolveDefinition(itemName)
    if not definition then
        return nil, definitionError
    end
    if definition.usable ~= true then
        return nil, Flux.CreateUsableItemError('ITEM_NOT_USABLE', 'Item is not marked usable in the item registry.')
    end
    return definition
end

function UsableItemService:Register(itemName, handler)
    if not self.initialized then
        return self:_Failure(Flux.CreateUsableItemError('SERVICE_UNAVAILABLE', 'Usable item service is not ready.'))
    end
    local definition, definitionError = self:_ValidateUsableDefinition(itemName)
    if not definition then
        return self:_Failure(definitionError)
    end
    if type(handler) ~= 'function' then
        return self:_Failure(Flux.CreateUsableItemError('INVALID_HANDLER', 'Usable item handler must be a function.'))
    end
    if self.handlers[definition.name] then
        return self:_Failure(Flux.CreateUsableItemError('DUPLICATE_REGISTRATION', 'A usable item handler is already registered for this item.'))
    end

    self.handlers[definition.name] = handler
    self.metrics.handlersRegistered = self.metrics.handlersRegistered + 1
    return { success = true, itemName = definition.name }
end

function UsableItemService:Unregister(itemName)
    if not self.initialized then
        return self:_Failure(Flux.CreateUsableItemError('SERVICE_UNAVAILABLE', 'Usable item service is not ready.'))
    end
    local definition, definitionError = self:_ResolveDefinition(itemName)
    if not definition then
        return self:_Failure(definitionError)
    end
    if not self.handlers[definition.name] then
        return self:_Failure(Flux.CreateUsableItemError('HANDLER_NOT_REGISTERED', 'No usable item handler is registered for this item.'))
    end

    self.handlers[definition.name] = nil
    self.metrics.handlersUnregistered = self.metrics.handlersUnregistered + 1
    return { success = true, itemName = definition.name }
end

function UsableItemService:IsRegistered(itemName)
    if not self.initialized then
        return self:_Failure(Flux.CreateUsableItemError('SERVICE_UNAVAILABLE', 'Usable item service is not ready.'))
    end
    local definition, definitionError = self:_ResolveDefinition(itemName)
    if not definition then
        return self:_Failure(definitionError)
    end
    return { success = true, registered = self.handlers[definition.name] ~= nil }
end

function UsableItemService:GetRegisteredItems()
    if not self.initialized then
        return self:_Failure(Flux.CreateUsableItemError('SERVICE_UNAVAILABLE', 'Usable item service is not ready.'))
    end
    local items = {}
    for itemName in pairs(self.handlers) do
        items[#items + 1] = itemName
    end
    table.sort(items)
    return { success = true, items = items }
end

function UsableItemService:_GetActivePlayer(source)
    source = normalizeSource(source)
    if not source or source <= 0 then
        return nil, self:_Failure(Flux.CreateUsableItemError('INVALID_SOURCE', 'A valid in-game player source is required.'))
    end
    if not self.initialized then
        return nil, self:_Failure(Flux.CreateUsableItemError('SERVICE_UNAVAILABLE', 'Usable item service is not ready.'))
    end
    if not Flux.PlayerService or not Flux.PlayerService.initialized then
        return nil, self:_Failure(Flux.CreateUsableItemError('SERVICE_UNAVAILABLE', 'Player runtime service is not ready.'))
    end
    if not Flux.InventoryService or not Flux.InventoryService.initialized then
        return nil, self:_Failure(Flux.CreateUsableItemError('SERVICE_UNAVAILABLE', 'Inventory service is not ready.'))
    end

    local player = Flux.PlayerService:GetBySource(source)
    if not player or not player:IsActive() then
        return nil, self:_Failure(Flux.CreateUsableItemError('PLAYER_NOT_LOADED', 'An active player runtime is required to use an item.'))
    end
    if type(player.GetCharacterId) ~= 'function' or type(player.GetInventory) ~= 'function'
        or type(player.GetInventoryItem) ~= 'function' or type(player.GetInventoryItemById) ~= 'function' then
        return nil, self:_Failure(Flux.CreateUsableItemError('PLAYER_NOT_LOADED', 'Player runtime does not have a valid inventory binding.'))
    end

    local characterId = player:GetCharacterId()
    local selected = Flux.CharacterService and Flux.CharacterService.GetSelectedBySource
        and Flux.CharacterService:GetSelectedBySource(source) or nil
    if type(characterId) ~= 'string' or characterId == '' or not selected or selected.characterId ~= characterId then
        return nil, self:_Failure(Flux.CreateUsableItemError('PLAYER_NOT_LOADED', 'Player runtime is not bound to the selected character.'))
    end
    return player
end

function UsableItemService:_AcquireUseLock(characterId, inventoryItemId)
    local key = characterId .. ':' .. inventoryItemId
    if self.useLocks[key] then
        self.metrics.concurrentUses = self.metrics.concurrentUses + 1
        return nil, Flux.CreateUsableItemError('USE_IN_PROGRESS', 'This inventory item is already being used.')
    end
    self.useLocks[key] = true
    return key
end

function UsableItemService:_ReleaseUseLock(lockKey)
    if lockKey then
        self.useLocks[lockKey] = nil
    end
end

function UsableItemService:_BuildContext(player, inventoryItem, definition)
    return {
        source = player:GetSource(),
        characterId = player:GetCharacterId(),
        accountId = player:GetAccountId(),
        sessionId = player:GetSessionId(),
        item = copyValue(inventoryItem),
        definition = copyValue(definition)
    }
end

function UsableItemService:_IsContextStillCurrent(player, context)
    local current = Flux.PlayerService and Flux.PlayerService:GetBySource(context.source) or nil
    return current == player and player:IsActive() and player:GetCharacterId() == context.characterId
end

function UsableItemService:_Emit(eventName, payload)
    if Flux.EventService and Flux.EventService.initialized then
        Flux.EventService:Emit(eventName, copyValue(payload))
    end
end

function UsableItemService:_FailurePayload(context, error)
    return {
        source = context.source,
        characterId = context.characterId,
        itemName = context.item.name,
        inventoryItemId = context.item.inventoryItemId,
        slot = context.item.slot,
        code = error and error.code or Flux.UsableItemErrors.HANDLER_FAILED
    }
end

function UsableItemService:_NormalizeHandlerResult(rawResult, definition)
    if rawResult == true then
        return { success = true, consume = definition.consume == true, consumeAmount = definition.consumeAmount }
    end
    if rawResult == false or rawResult == nil then
        return nil, Flux.CreateUsableItemError('HANDLER_REJECTED', 'Usable item handler rejected the use request.')
    end
    if type(rawResult) ~= 'table' or getmetatable(rawResult) ~= nil or rawResult.success ~= true then
        return nil, Flux.CreateUsableItemError('HANDLER_REJECTED', 'Usable item handler returned an invalid result.')
    end

    local consume = rawResult.consume
    if consume == nil then
        consume = definition.consume == true
    end
    if type(consume) ~= 'boolean' then
        return nil, Flux.CreateUsableItemError('INVALID_CONSUME_AMOUNT', 'Usable item handler consume override must be a boolean.')
    end

    local consumeAmount = rawResult.consumeAmount
    if consumeAmount == nil then
        consumeAmount = definition.consumeAmount
    end
    if consume then
        consumeAmount = tonumber(consumeAmount)
        if not isFiniteInteger(consumeAmount) or consumeAmount < 1 or consumeAmount > MAX_CONSUME_AMOUNT then
            return nil, Flux.CreateUsableItemError('INVALID_CONSUME_AMOUNT', 'Usable item consume amount must be a positive unsigned integer.')
        end
    else
        consumeAmount = 0
    end
    return { success = true, consume = consume, consumeAmount = consumeAmount }
end

function UsableItemService:_ResolveUseCandidate(source, lookup, activePlayer)
    local player = activePlayer
    if not player then
        local failure
        player, failure = self:_GetActivePlayer(source)
        if not player then
            return nil, failure
        end
    end
    local inventoryItem, itemError = lookup(player)
    if not inventoryItem then
        return nil, self:_Failure(itemError)
    end
    if not isFiniteInteger(inventoryItem.amount) or inventoryItem.amount < 1 then
        return nil, self:_Failure(Flux.CreateUsableItemError('INVENTORY_ITEM_NOT_FOUND', 'Inventory item has an invalid amount.'))
    end
    local definition, definitionError = self:_ValidateUsableDefinition(inventoryItem.name)
    if not definition then
        return nil, self:_Failure(definitionError)
    end
    if not self.handlers[definition.name] then
        return nil, self:_Failure(Flux.CreateUsableItemError('HANDLER_NOT_REGISTERED', 'No usable handler is registered for this item.'))
    end
    return {
        player = player,
        inventoryItem = inventoryItem,
        definition = definition,
        handler = self.handlers[definition.name]
    }
end

function UsableItemService:_UseResolved(resolved)
    local player = resolved.player
    local context = self:_BuildContext(player, resolved.inventoryItem, resolved.definition)
    local lockKey, lockError = self:_AcquireUseLock(context.characterId, context.item.inventoryItemId)
    if not lockKey then
        self:_Emit(Flux.Events.ITEM_USE_FAILED, self:_FailurePayload(context, lockError))
        return self:_Failure(lockError)
    end

    -- Lock ordering is deliberately one-way: the short-lived use lock is
    -- acquired before extension code runs. Inventory character locks are
    -- acquired only afterwards by RemoveItemById, and Inventory never calls
    -- back into UsableItemService, so a handler cannot create a lock cycle.
    self.metrics.usesStarted = self.metrics.usesStarted + 1
    self:_Emit(Flux.Events.ITEM_USE_STARTED, {
        source = context.source,
        characterId = context.characterId,
        itemName = context.item.name,
        inventoryItemId = context.item.inventoryItemId,
        slot = context.item.slot
    })

    local invoked, rawResult = xpcall(function()
        return resolved.handler(copyValue(context))
    end, handlerTrace)
    if not invoked then
        local error = Flux.CreateUsableItemError('HANDLER_FAILED', 'Usable item handler raised an error.')
        Flux.Logger:Error('UsableItems', ('Handler failed | item: %s | character: %s | error: %s'):format(
            context.item.name,
            context.characterId,
            tostring(rawResult)
        ))
        self:_ReleaseUseLock(lockKey)
        self:_Emit(Flux.Events.ITEM_USE_FAILED, self:_FailurePayload(context, error))
        return self:_Failure(error)
    end

    local normalized, normalizedError = self:_NormalizeHandlerResult(rawResult, resolved.definition)
    if not normalized then
        self:_ReleaseUseLock(lockKey)
        self:_Emit(Flux.Events.ITEM_USE_FAILED, self:_FailurePayload(context, normalizedError))
        return self:_Failure(normalizedError)
    end

    if not self:_IsContextStillCurrent(player, context) then
        local error = Flux.CreateUsableItemError('PLAYER_NOT_LOADED', 'Player runtime changed while the item handler was executing.')
        self:_ReleaseUseLock(lockKey)
        self:_Emit(Flux.Events.ITEM_USE_FAILED, self:_FailurePayload(context, error))
        return self:_Failure(error)
    end

    if normalized.consume then
        -- Re-resolve and consume by immutable inventory ID after the handler
        -- succeeds. InventoryService takes its own character lock and commits
        -- before updating runtime state, preventing duplicate consumption.
        local consumedOk, consumed = pcall(
            Flux.InventoryService.RemoveItemById,
            Flux.InventoryService,
            context.source,
            context.item.inventoryItemId,
            normalized.consumeAmount,
            'usable_item'
        )
        if not consumedOk or not consumed or not consumed.success then
            local cause = consumedOk and consumed and consumed.error or tostring(consumed)
            local error = Flux.CreateUsableItemError('INVENTORY_CONSUME_FAILED', 'Item use succeeded but its required inventory consumption failed.', cause)
            self:_ReleaseUseLock(lockKey)
            self:_Emit(Flux.Events.ITEM_USE_FAILED, self:_FailurePayload(context, error))
            return self:_Failure(error)
        end
        self.metrics.consumedItems = self.metrics.consumedItems + normalized.consumeAmount
    end

    self.metrics.usesSucceeded = self.metrics.usesSucceeded + 1
    self:_ReleaseUseLock(lockKey)
    self:_Emit(Flux.Events.ITEM_USED, {
        source = context.source,
        characterId = context.characterId,
        itemName = context.item.name,
        inventoryItemId = context.item.inventoryItemId,
        slot = context.item.slot,
        consumed = normalized.consume,
        consumeAmount = normalized.consumeAmount
    })
    return {
        success = true,
        itemName = context.item.name,
        inventoryItemId = context.item.inventoryItemId,
        slot = context.item.slot,
        consumed = normalized.consume,
        consumeAmount = normalized.consumeAmount
    }
end

function UsableItemService:UseItem(source, slot)
    if not self.initialized then
        return self:_Failure(Flux.CreateUsableItemError('SERVICE_UNAVAILABLE', 'Usable item service is not ready.'))
    end
    local player, playerFailure = self:_GetActivePlayer(source)
    if not player then return playerFailure end
    local normalizedSlot = tonumber(slot)
    if not isFiniteInteger(normalizedSlot) or not Flux.InventoryService or not Flux.InventoryService.maxSlots
        or normalizedSlot < 1 or normalizedSlot > Flux.InventoryService.maxSlots then
        return self:_Failure(Flux.CreateUsableItemError('INVALID_SLOT', 'Inventory slot is outside the configured slot range.'))
    end
    local resolved, failure = self:_ResolveUseCandidate(source, function(currentPlayer)
        local item = currentPlayer:GetInventoryItem(normalizedSlot)
        if not item then
            return nil, Flux.CreateUsableItemError('INVENTORY_ITEM_NOT_FOUND', 'Inventory slot does not contain an item.')
        end
        return item
    end, player)
    if not resolved then return failure end
    return self:_UseResolved(resolved)
end

function UsableItemService:UseItemById(source, inventoryItemId)
    if not self.initialized then
        return self:_Failure(Flux.CreateUsableItemError('SERVICE_UNAVAILABLE', 'Usable item service is not ready.'))
    end
    local player, playerFailure = self:_GetActivePlayer(source)
    if not player then return playerFailure end
    local normalizedId = normalizeInventoryItemId(inventoryItemId)
    if not normalizedId then
        return self:_Failure(Flux.CreateUsableItemError('INVALID_INVENTORY_ITEM_ID', 'Inventory item ID must use the INV-XXXXXXXXXXXX format.'))
    end
    local resolved, failure = self:_ResolveUseCandidate(source, function(currentPlayer)
        local item = currentPlayer:GetInventoryItemById(normalizedId)
        if not item then
            return nil, Flux.CreateUsableItemError('INVENTORY_ITEM_NOT_FOUND', 'Inventory item was not found.')
        end
        return item
    end, player)
    if not resolved then return failure end
    return self:_UseResolved(resolved)
end

function UsableItemService:GetMetrics()
    return Flux.Functions.CopyTable(self.metrics or {})
end

function UsableItemService:GetHealth()
    if self.initialized and Flux.ItemService and Flux.ItemService.initialized
        and Flux.InventoryService and Flux.InventoryService.initialized then
        return { status = HealthStates.HEALTHY, message = 'Usable item service initialized.' }
    end
    return { status = HealthStates.UNHEALTHY, message = 'Usable item service is unavailable.' }
end

function UsableItemService:Stop()
    self.handlers = {}
    self.useLocks = {}
    self.initialized = false
end
