Flux.Client = Flux.Client or {
    ready = false,
    state = Flux.Constants.CoreStates.BOOTING,
    version = nil,
    apiVersion = nil
}

function Flux.Client:SetReady(payload)
    self.ready = payload and payload.state == Flux.Constants.CoreStates.READY
    self.state = payload and payload.state or Flux.Constants.CoreStates.ERROR
    self.version = payload and payload.version or nil
    self.apiVersion = payload and payload.apiVersion or nil
end
