local Services = Flux.Services

function Services:Initialize()
    self.entries = {}
    self.initialized = true
end

function Services:Register(name, service)
    if type(name) ~= 'string' or name == '' then
        return false, 'Service name must be a non-empty string.'
    end

    if service == nil then
        return false, 'Service instance cannot be nil.'
    end

    if self.entries[name] ~= nil then
        return false, ('Service "%s" is already registered.'):format(name)
    end

    self.entries[name] = service
    return true
end

function Services:Get(name)
    if not self.entries then
        return nil
    end

    return self.entries[name]
end

function Services:Exists(name)
    return self.entries ~= nil and self.entries[name] ~= nil
end
