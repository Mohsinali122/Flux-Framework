local Modules = Flux.Modules

function Modules:Initialize()
    self.entries = {}
    self.initialized = true
end

function Modules:Register(definition)
    if type(definition) ~= 'table' or type(definition.name) ~= 'string' or definition.name == '' then
        return false, 'Module definition requires a non-empty name.'
    end

    if self.entries[definition.name] then
        return false, ('Module "%s" is already registered.'):format(definition.name)
    end

    local module = {
        name = definition.name,
        version = definition.version or '0.0.0',
        status = definition.status or 'loaded',
        loadedAt = os.time()
    }

    self.entries[module.name] = module
    return true, Flux.Functions.CopyTable(module)
end

function Modules:Get(name)
    if not self.entries or not self.entries[name] then
        return nil
    end

    return Flux.Functions.CopyTable(self.entries[name])
end

function Modules:IsLoaded(name)
    local module = self.entries and self.entries[name]
    return module ~= nil and module.status == 'loaded'
end

function Modules:GetAll()
    return Flux.Functions.CopyTable(self.entries or {})
end
