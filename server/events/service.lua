Flux.Events = Flux.Events or {
    ACCOUNT_LOADED = 'flux:account:loaded',
    ACCOUNT_UNLOADED = 'flux:account:unloaded',
    SESSION_STARTED = 'flux:session:started',
    SESSION_ENDED = 'flux:session:ended',
    CHARACTER_SELECTED = 'flux:character:selected',
    CHARACTER_DESELECTED = 'flux:character:deselected',
    PLAYER_LOADED = 'flux:player:loaded',
    PLAYER_UNLOADED = 'flux:player:unloaded',
    MONEY_CHANGED = 'flux:money:changed',
    JOB_ADDED = 'flux:job:added',
    JOB_REMOVED = 'flux:job:removed',
    JOB_GRADE_CHANGED = 'flux:job:gradeChanged',
    JOB_PRIMARY_CHANGED = 'flux:job:primaryChanged',
    JOB_DUTY_CHANGED = 'flux:job:dutyChanged',
    PERMISSIONS_CHANGED = 'flux:permissions:changed',
    GROUP_ADDED = 'flux:group:added',
    GROUP_REMOVED = 'flux:group:removed',
    GROUP_RANK_CHANGED = 'flux:group:rankChanged',
    GROUP_PRIMARY_CHANGED = 'flux:group:primaryChanged',
    INVENTORY_ITEM_ADDED = 'flux:inventory:itemAdded',
    INVENTORY_ITEM_REMOVED = 'flux:inventory:itemRemoved',
    INVENTORY_ITEM_MOVED = 'flux:inventory:itemMoved',
    ITEM_USE_STARTED = 'flux:item:useStarted',
    ITEM_USED = 'flux:item:used',
    ITEM_USE_FAILED = 'flux:item:useFailed',
    CONTAINER_CREATED = 'flux:container:created',
    CONTAINER_DELETED = 'flux:container:deleted',
    CONTAINER_OPENED = 'flux:container:opened',
    CONTAINER_CLOSED = 'flux:container:closed',
    CONTAINER_ITEM_ADDED = 'flux:container:itemAdded',
    CONTAINER_ITEM_REMOVED = 'flux:container:itemRemoved',
    CONTAINER_ITEM_MOVED = 'flux:container:itemMoved',
    CONTAINER_ITEM_DEPOSITED = 'flux:container:itemDeposited',
    CONTAINER_ITEM_WITHDRAWN = 'flux:container:itemWithdrawn',
    CONTAINER_ITEM_TRANSFERRED = 'flux:container:itemTransferred'
}

Flux.EventService = Flux.EventService or {}
local EventService = Flux.EventService

local function isValidEventName(eventName)
    return type(eventName) == 'string'
        and #eventName > 0
        and #eventName <= 128
        and eventName:match('^flux:[%w:_-]+$') ~= nil
end

local function copyArguments(arguments)
    local copied = { n = arguments.n }
    for index = 1, arguments.n do
        local value = arguments[index]
        copied[index] = type(value) == 'table' and Flux.Functions.CopyTable(value) or value
    end
    return copied
end

function EventService:Initialize()
    self.name = 'EventService'
    self.listeners = {}
    self.listenerSequence = 0
    self.initialized = true
    return true
end

function EventService:_NewListenerId()
    self.listenerSequence = (tonumber(self.listenerSequence) or 0) + 1
    return ('EVT-%08X-%08X'):format(GetGameTimer() or 0, self.listenerSequence)
end

function EventService:On(eventName, handler, owner)
    if not self.initialized then
        return nil, 'Event service is not ready.'
    end
    if not isValidEventName(eventName) then
        return nil, 'Event name is invalid.'
    end
    if type(handler) ~= 'function' then
        return nil, 'Event handler must be a function.'
    end

    local listenerId = self:_NewListenerId()
    local listeners = self.listeners[eventName] or {}
    listeners[listenerId] = {
        id = listenerId,
        handler = handler,
        once = false,
        owner = owner or GetInvokingResource() or GetCurrentResourceName()
    }
    self.listeners[eventName] = listeners
    return listenerId
end

function EventService:Once(eventName, handler, owner)
    local listenerId, errorMessage = self:On(eventName, handler, owner)
    if not listenerId then
        return nil, errorMessage
    end
    self.listeners[eventName][listenerId].once = true
    return listenerId
end

function EventService:Off(eventName, listenerId)
    if not isValidEventName(eventName) or type(listenerId) ~= 'string' then
        return false
    end
    local listeners = self.listeners and self.listeners[eventName] or nil
    if not listeners or not listeners[listenerId] then
        return false
    end
    listeners[listenerId] = nil
    if next(listeners) == nil then
        self.listeners[eventName] = nil
    end
    return true
end

function EventService:Emit(eventName, ...)
    if not self.initialized or not isValidEventName(eventName) then
        return false, 0
    end
    local listeners = self.listeners[eventName]
    if not listeners then
        if Flux.Config.General and Flux.Config.General.Debug then
            Flux.Logger:Debug('Events', ('Emitted %s | listeners: 0'):format(eventName))
        end
        return true, 0
    end

    local snapshot = {}
    for listenerId, listener in pairs(listeners) do
        snapshot[#snapshot + 1] = { id = listenerId, listener = listener }
    end
    local arguments = table.pack(...)
    local completed = 0
    for _, entry in ipairs(snapshot) do
        local current = self.listeners[eventName] and self.listeners[eventName][entry.id] or nil
        if current == entry.listener then
            if current.once then
                self:Off(eventName, entry.id)
            end
            local ok, errorMessage = xpcall(function()
                current.handler(table.unpack(copyArguments(arguments), 1, arguments.n))
            end, debug.traceback)
            if not ok then
                Flux.Logger:Error('Events', ('Listener failed | event: %s | listener: %s | error: %s'):format(eventName, entry.id, tostring(errorMessage)))
            end
            completed = completed + 1
        end
    end
    if Flux.Config.General and Flux.Config.General.Debug then
        Flux.Logger:Debug('Events', ('Emitted %s | listeners: %s'):format(eventName, completed))
    end
    return true, completed
end

function EventService:GetListenerCount(eventName)
    if not isValidEventName(eventName) then
        return 0
    end
    local count = 0
    for _ in pairs(self.listeners and self.listeners[eventName] or {}) do
        count = count + 1
    end
    return count
end

function EventService:RemoveOwner(owner)
    if type(owner) ~= 'string' or owner == '' then
        return 0
    end
    local removed = 0
    for eventName, listeners in pairs(self.listeners or {}) do
        for listenerId, listener in pairs(listeners) do
            if listener.owner == owner then
                listeners[listenerId] = nil
                removed = removed + 1
            end
        end
        if next(listeners) == nil then
            self.listeners[eventName] = nil
        end
    end
    return removed
end

function EventService:GetHealth()
    if self.initialized then
        return { status = Flux.Constants.HealthStates.HEALTHY, message = 'Event service initialized.' }
    end
    return { status = Flux.Constants.HealthStates.UNHEALTHY, message = 'Event service is unavailable.' }
end

function EventService:Stop()
    self.listeners = {}
    self.listenerSequence = 0
    self.initialized = false
end
