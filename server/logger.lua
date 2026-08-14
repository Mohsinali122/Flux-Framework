Flux.Logger = Flux.Logger or {}

local Logger = Flux.Logger

function Logger:Initialize()
    self.initialized = true
end

function Logger:Write(level, scope, message)
    if level == Flux.Constants.LogLevels.DEBUG
        and (not Flux.Config.General.Debug or not Flux.Config.Development.EnableDebugLogs) then
        return
    end

    print(('[Flux][%s][%s] %s'):format(level, scope or 'Core', tostring(message)))
end

function Logger:Debug(scope, message)
    self:Write(Flux.Constants.LogLevels.DEBUG, scope, message)
end

function Logger:Info(scope, message)
    self:Write(Flux.Constants.LogLevels.INFO, scope, message)
end

function Logger:Warn(scope, message)
    self:Write(Flux.Constants.LogLevels.WARN, scope, message)
end

function Logger:Error(scope, message)
    self:Write(Flux.Constants.LogLevels.ERROR, scope, message)
end

function Logger:Critical(scope, message)
    self:Write(Flux.Constants.LogLevels.CRITICAL, scope, message)
end
