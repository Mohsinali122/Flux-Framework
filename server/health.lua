local Health = Flux.Health

function Health:Initialize()
    self.components = {}
    self.status = Flux.Constants.HealthStates.HEALTHY
    self.initialized = true
end

function Health:Report(component, status, message)
    self.components[component] = {
        status = status,
        message = message or '',
        checkedAt = os.time()
    }
end

function Health:Evaluate()
    local overall = Flux.Constants.HealthStates.HEALTHY

    for _, component in pairs(self.components) do
        if component.status == Flux.Constants.HealthStates.UNHEALTHY then
            overall = Flux.Constants.HealthStates.UNHEALTHY
            break
        end

        if component.status == Flux.Constants.HealthStates.DEGRADED then
            overall = Flux.Constants.HealthStates.DEGRADED
        end
    end

    self.status = overall
    return overall
end

function Health:GetSnapshot()
    return {
        status = self.status,
        components = Flux.Functions.CopyTable(self.components or {})
    }
end
