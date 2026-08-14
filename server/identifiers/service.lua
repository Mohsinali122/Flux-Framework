Flux.IdentifierService = Flux.IdentifierService or {}

local IdentifierService = Flux.IdentifierService
local supportedTypes = {
    license = true,
    license2 = true,
    fivem = true,
    discord = true,
    steam = true,
    ip = true,
    xbl = true,
    live = true
}

function IdentifierService:Initialize()
    self.name = 'IdentifierService'
    self.primaryIdentifier = 'license'
    if Flux.Config.Accounts.primaryIdentifier ~= self.primaryIdentifier then
        Flux.Logger:Warn('Identifier', 'Only license can be used as the Flux primary identifier; configuration was ignored.')
    end
    self.initialized = true
end

function IdentifierService:Mask(identifier)
    if type(identifier) ~= 'string' or identifier == '' then
        return '<missing>'
    end

    local prefix, value = identifier:match('^([^:]+):(.+)$')
    if not prefix or not value then
        if #identifier <= 8 then
            return '****'
        end
        return ('%s...%s'):format(identifier:sub(1, 4), identifier:sub(-4))
    end
    if #value <= 8 then
        return prefix .. ':****'
    end
    return ('%s:%s...%s'):format(prefix, value:sub(1, 4), value:sub(-4))
end

function IdentifierService:Resolve(source)
    if type(source) ~= 'number' or source <= 0 or GetPlayerName(source) == nil then
        return { success = false, error = Flux.CreateIdentifierError('INVALID_SOURCE', 'Player source is invalid.') }
    end

    local ok, identifiers = pcall(GetPlayerIdentifiers, source)
    if not ok or type(identifiers) ~= 'table' then
        return { success = false, error = Flux.CreateIdentifierError('INVALID_IDENTIFIER', 'Player identifiers could not be read.') }
    end

    local normalized = { source = source }
    for _, identifier in ipairs(identifiers) do
        if type(identifier) ~= 'string' or identifier == '' then
            return { success = false, error = Flux.CreateIdentifierError('INVALID_IDENTIFIER', 'An identifier is empty or invalid.') }
        end

        local identifierType, value = identifier:match('^([%a%d]+):(.+)$')
        identifierType = identifierType and identifierType:lower() or nil
        if identifierType and supportedTypes[identifierType] then
            if value == '' then
                return { success = false, error = Flux.CreateIdentifierError('INVALID_IDENTIFIER', 'An identifier value is empty.') }
            end
            if normalized[identifierType] then
                return { success = false, error = Flux.CreateIdentifierError('DUPLICATE_IDENTIFIER_TYPE', ('Duplicate %s identifier received.'):format(identifierType)) }
            end
            normalized[identifierType] = value
        end
    end

    local primaryType = self.primaryIdentifier
    local primaryValue = normalized[primaryType]
    if type(primaryValue) ~= 'string' or primaryValue == '' then
        return { success = false, error = Flux.CreateIdentifierError('NO_LICENSE', 'Primary license identifier is missing.') }
    end

    normalized.primaryType = primaryType
    normalized.primaryValue = primaryValue
    normalized.primary = primaryType .. ':' .. primaryValue
    return { success = true, data = normalized }
end

function IdentifierService:GetPersistent(normalized)
    local persistent = {}
    if type(normalized) ~= 'table' then
        return persistent
    end

    for identifierType in pairs(supportedTypes) do
        local value = normalized[identifierType]
        local isPrimary = identifierType == normalized.primaryType
        local isIp = identifierType == 'ip'
        if value and (isPrimary or (Flux.Config.Accounts.trackSecondaryIdentifiers and (not isIp or Flux.Config.Accounts.storeIpIdentifier))) then
            persistent[#persistent + 1] = {
                type = identifierType,
                value = value,
                isPrimary = isPrimary
            }
        end
    end

    return persistent
end
