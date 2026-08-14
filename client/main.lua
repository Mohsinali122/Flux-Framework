local resourceName = Flux.Constants.ResourceName
local clientApi = {
    GetState = function()
        return Flux.Client.state
    end,
    IsReady = function()
        return Flux.Client.ready
    end,
    GetVersion = function()
        return {
            version = Flux.Client.version,
            apiVersion = Flux.Client.apiVersion
        }
    end,
    TriggerCallback = function(name, callback, ...)
        return Flux.TriggerCallback(name, callback, ...)
    end
}

exports('GetCoreObject', function()
    return clientApi
end)

RegisterNetEvent('flux:client:coreReady', function(payload)
    if type(payload) ~= 'table' then
        return
    end

    Flux.Client:SetReady(payload)
end)

AddEventHandler('onClientResourceStart', function(startedResource)
    if startedResource == resourceName then
        Flux.Client.state = Flux.Constants.CoreStates.INITIALIZING
    end
end)

AddEventHandler('onClientResourceStop', function(stoppedResource)
    if stoppedResource == resourceName then
        Flux.Client.ready = false
        Flux.Client.state = Flux.Constants.CoreStates.STOPPING
    end
end)
