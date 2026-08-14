Flux.Client = Flux.Client or {}
Flux.Client.pendingCallbacks = Flux.Client.pendingCallbacks or {}
Flux.Client.callbackSequence = Flux.Client.callbackSequence or 0

function Flux.TriggerCallback(name, callback, ...)
    if type(name) ~= 'string' or type(callback) ~= 'function' then
        return false
    end
    Flux.Client.callbackSequence = (Flux.Client.callbackSequence or 0) + 1
    local requestId = ('CBK-%08X-%08X'):format(GetGameTimer() or 0, Flux.Client.callbackSequence)
    Flux.Client.pendingCallbacks[requestId] = { callback = callback, expiresAt = GetGameTimer() + ((Flux.Config.Callbacks and Flux.Config.Callbacks.Timeout) or 10000) }
    TriggerServerEvent('flux:callbacks:request', requestId, name, { ... })
    return true
end

RegisterNetEvent('flux:callbacks:response', function(requestId, result)
    local pending = type(requestId) == 'string' and Flux.Client.pendingCallbacks[requestId] or nil
    if not pending then return end
    Flux.Client.pendingCallbacks[requestId] = nil
    local ok, errorMessage = xpcall(function() pending.callback(result) end, debug.traceback)
    if not ok then print(('[Flux][ERROR][Callbacks] Client callback handler failed: %s'):format(tostring(errorMessage))) end
end)

CreateThread(function()
    while true do
        Wait(1000)
        local now = GetGameTimer()
        for requestId, pending in pairs(Flux.Client.pendingCallbacks) do
            if now >= pending.expiresAt then
                Flux.Client.pendingCallbacks[requestId] = nil
                local ok, errorMessage = xpcall(function()
                    pending.callback({ success = false, error = { code = 'FLX-CBK-007', type = 'TIMEOUT', message = 'Callback response timed out.' } })
                end, debug.traceback)
                if not ok then print(('[Flux][ERROR][Callbacks] Client callback timeout handler failed: %s'):format(tostring(errorMessage))) end
            end
        end
    end
end)

AddEventHandler('onClientResourceStop', function(stoppedResource)
    if stoppedResource == GetCurrentResourceName() then
        Flux.Client.pendingCallbacks = {}
    end
end)
