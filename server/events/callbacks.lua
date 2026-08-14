Flux.CallbackService = Flux.CallbackService or {}
local CallbackService = Flux.CallbackService

local function isValidName(name)
    return type(name) == 'string'
        and #name > 0
        and #name <= 128
        and name:match('^flux:[%w:_-]+$') ~= nil
end

local function copyResult(result)
    return type(result) == 'table' and Flux.Functions.CopyTable(result) or result
end

function CallbackService:Initialize()
    self.name = 'CallbackService'
    self.callbacks = {}
    self.rateLimits = {}
    self.initialized = true
    return true
end

function CallbackService:RegisterCallback(name, handler, owner)
    if not self.initialized then
        return { success = false, error = Flux.CreateCallbackError('EXECUTION_FAILED', 'Callback service is not ready.') }
    end
    if not isValidName(name) then
        return { success = false, error = Flux.CreateCallbackError('INVALID_NAME', 'Callback name is invalid.') }
    end
    if type(handler) ~= 'function' then
        return { success = false, error = Flux.CreateCallbackError('INVALID_HANDLER', 'Callback handler must be a function.') }
    end
    if self.callbacks[name] then
        return { success = false, error = Flux.CreateCallbackError('ALREADY_REGISTERED', 'Callback is already registered.') }
    end
    self.callbacks[name] = { handler = handler, owner = owner or GetInvokingResource() or GetCurrentResourceName() }
    return { success = true }
end

function CallbackService:UnregisterCallback(name)
    if not isValidName(name) then
        return { success = false, error = Flux.CreateCallbackError('INVALID_NAME', 'Callback name is invalid.') }
    end
    if not self.callbacks or not self.callbacks[name] then
        return { success = false, error = Flux.CreateCallbackError('NOT_FOUND', 'Callback was not found.') }
    end
    self.callbacks[name] = nil
    return { success = true }
end

function CallbackService:HasCallback(name)
    return isValidName(name) and self.callbacks ~= nil and self.callbacks[name] ~= nil
end

function CallbackService:ExecuteCallback(name, playerSource, ...)
    if not self.initialized then
        return { success = false, error = Flux.CreateCallbackError('EXECUTION_FAILED', 'Callback service is not ready.') }
    end
    if not isValidName(name) then
        return { success = false, error = Flux.CreateCallbackError('INVALID_NAME', 'Callback name is invalid.') }
    end
    local callback = self.callbacks[name]
    if not callback then
        return { success = false, error = Flux.CreateCallbackError('NOT_FOUND', 'Callback was not found.') }
    end
    if playerSource ~= nil and (type(tonumber(playerSource)) ~= 'number' or tonumber(playerSource) <= 0) then
        return { success = false, error = Flux.CreateCallbackError('INVALID_SOURCE', 'Callback source is invalid.') }
    end
    local numericSource = playerSource == nil and nil or tonumber(playerSource)
    local arguments = table.pack(...)
    local ok, result = xpcall(function()
        return callback.handler(numericSource, table.unpack(arguments, 1, arguments.n))
    end, debug.traceback)
    if not ok then
        Flux.Logger:Error('Callbacks', ('Callback failed: %s | source: %s | error: %s'):format(name, tostring(playerSource), tostring(result)))
        return { success = false, error = Flux.CreateCallbackError('EXECUTION_FAILED', 'Callback handler raised an error.') }
    end
    if type(result) ~= 'table' or type(result.success) ~= 'boolean' then
        Flux.Logger:Error('Callbacks', ('Callback failed: %s | source: %s | invalid structured result'):format(name, tostring(playerSource)))
        return { success = false, error = Flux.CreateCallbackError('EXECUTION_FAILED', 'Callback handler returned an invalid result.') }
    end
    if Flux.Config.General and Flux.Config.General.Debug then
        Flux.Logger:Debug('Callbacks', ('Callback executed: %s | source: %s'):format(name, tostring(playerSource)))
    end
    return copyResult(result)
end

function CallbackService:_ConsumeRateLimit(playerSource)
    local configuration = Flux.Config.Callbacks and Flux.Config.Callbacks.RateLimit or {}
    local maximum = math.max(1, tonumber(configuration.MaxRequests) or 40)
    local window = math.max(1000, tonumber(configuration.WindowMs) or 10000)
    local now = GetGameTimer()
    local bucket = self.rateLimits[playerSource]
    if not bucket or now - bucket.startedAt >= window then
        bucket = { startedAt = now, count = 0 }
        self.rateLimits[playerSource] = bucket
    end
    if bucket.count >= maximum then
        return false
    end
    bucket.count = bucket.count + 1
    return true
end

function CallbackService:RegisterBuiltins()
    local publicApi = Flux.Functions.CreatePublicApi()
    local function readOnly(handler, requiresSource)
        return function(playerSource, ...)
            local data, error
            if requiresSource then
                data, error = handler(playerSource, ...)
            else
                data, error = handler(...)
            end
            if error then
                return { success = false, error = error }
            end
            return { success = true, data = data }
        end
    end
    local function containerReadOnly(handler)
        return function(playerSource, containerId)
            local container, containerError = publicApi.GetContainer(containerId)
            if not container then
                return { success = false, error = containerError }
            end
            if not Flux.ContainerService or not Flux.ContainerService.CanAccess then
                return { success = false, error = Flux.CreateContainerError('SERVICE_UNAVAILABLE', 'Container service is not ready.') }
            end
            local access = Flux.ContainerService:CanAccess(playerSource, container, 'view')
            if not access.success then
                return access
            end
            local data, dataError = handler(containerId)
            if dataError then
                return { success = false, error = dataError }
            end
            return { success = true, data = data }
        end
    end
    local callbacks = {
        ['flux:getPlayer'] = readOnly(publicApi.GetPlayer, true),
        ['flux:getMoney'] = readOnly(publicApi.GetMoneyBalances, true),
        ['flux:getJob'] = readOnly(publicApi.GetJob, true),
        ['flux:getJobs'] = readOnly(publicApi.GetJobs, true),
        ['flux:getGroups'] = readOnly(publicApi.GetGroups, true),
        ['flux:getPermissions'] = readOnly(publicApi.GetPermissions, true),
        ['flux:getItem'] = readOnly(publicApi.GetItem, false),
        ['flux:getItems'] = readOnly(publicApi.GetItems, false),
        ['flux:getItemsByCategory'] = readOnly(publicApi.GetItemsByCategory, false),
        ['flux:getInventory'] = readOnly(publicApi.GetInventory, true),
        ['flux:getInventoryWeight'] = readOnly(publicApi.GetInventoryWeight, true),
        ['flux:getItemCount'] = readOnly(publicApi.GetItemCount, true),
        ['flux:hasItem'] = readOnly(publicApi.HasItem, true),
        ['flux:getContainer'] = containerReadOnly(publicApi.GetContainer),
        ['flux:getContainerInventory'] = containerReadOnly(publicApi.GetContainerInventory),
        ['flux:getContainerWeight'] = containerReadOnly(publicApi.GetContainerWeight),
        ['flux:getContainerViewers'] = containerReadOnly(publicApi.GetContainerViewers)
    }
    for name, handler in pairs(callbacks) do
        local registered = self:RegisterCallback(name, handler, GetCurrentResourceName())
        if not registered.success then
            return registered
        end
    end
    return { success = true }
end

function CallbackService:RemoveOwner(owner)
    local removed = 0
    for name, callback in pairs(self.callbacks or {}) do
        if callback.owner == owner then
            self.callbacks[name] = nil
            removed = removed + 1
        end
    end
    return removed
end

function CallbackService:GetHealth()
    if self.initialized then
        return { status = Flux.Constants.HealthStates.HEALTHY, message = 'Callback service initialized.' }
    end
    return { status = Flux.Constants.HealthStates.UNHEALTHY, message = 'Callback service is unavailable.' }
end

function CallbackService:Stop()
    self.callbacks = {}
    self.rateLimits = {}
    self.initialized = false
end

RegisterNetEvent('flux:callbacks:request', function(requestId, callbackName, arguments)
    local playerSource = tonumber(source)
    if not playerSource or playerSource <= 0 or type(requestId) ~= 'string' or #requestId > 96 then
        return
    end
    if not CallbackService.initialized or not CallbackService:_ConsumeRateLimit(playerSource) then
        if Flux.Config.General and Flux.Config.General.Debug then
            Flux.Logger:Debug('Callbacks', ('Callback rejected: rate limit | source: %s'):format(playerSource))
        end
        TriggerClientEvent('flux:callbacks:response', playerSource, requestId, { success = false, error = Flux.CreateCallbackError('EXECUTION_FAILED', 'Callback request rate limit exceeded.') })
        return
    end
    local result = CallbackService:ExecuteCallback(callbackName, playerSource, table.unpack(type(arguments) == 'table' and arguments or {}))
    if not result.success and Flux.Config.General and Flux.Config.General.Debug then
        local error = result.error or {}
        Flux.Logger:Debug('Callbacks', ('Callback rejected: %s | source: %s | %s'):format(tostring(callbackName), playerSource, tostring(error.code or 'FLX-CBK-004')))
    end
    TriggerClientEvent('flux:callbacks:response', playerSource, requestId, copyResult(result))
end)

AddEventHandler('onResourceStop', function(stoppedResource)
    if stoppedResource ~= GetCurrentResourceName() then
        if Flux.EventService and Flux.EventService.RemoveOwner then Flux.EventService:RemoveOwner(stoppedResource) end
        if CallbackService and CallbackService.RemoveOwner then CallbackService:RemoveOwner(stoppedResource) end
    end
end)
