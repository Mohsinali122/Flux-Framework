Flux.Dependencies = Flux.Dependencies or {}

local Dependencies = Flux.Dependencies

function Dependencies:Initialize()
    self.entries = {}
    self.initialized = true
end

function Dependencies:Register(name, options)
    if type(name) ~= 'string' or name == '' then
        return false, 'Dependency name must be a non-empty string.'
    end

    if self.entries[name] then
        return false, ('Dependency "%s" is already registered.'):format(name)
    end

    options = options or {}
    self.entries[name] = {
        name = name,
        required = options.required == true,
        status = 'unchecked',
        resourceState = 'missing'
    }

    return true
end

function Dependencies:Check(name)
    local dependency = self.entries and self.entries[name]
    if not dependency then
        return false, 'Dependency is not registered.'
    end

    local resourceState = GetResourceState(name)
    dependency.resourceState = resourceState

    if resourceState == 'started' then
        dependency.status = 'available'
        return true, dependency
    end

    dependency.status = dependency.required and 'missing' or 'unavailable'
    return not dependency.required, dependency
end

function Dependencies:CheckAll()
    local success = true

    for name in pairs(self.entries or {}) do
        local available = self:Check(name)
        if not available then
            success = false
        end
    end

    return success
end

function Dependencies:GetAll()
    return Flux.Functions.CopyTable(self.entries or {})
end
