local function publicCharacter(character)
    return Flux.CharacterService:_ToPublic(character)
end

local function respond(playerSource, operation, result)
    local payload = {
        operation = operation,
        success = result and result.success == true
    }

    if payload.success then
        if result.character then
            payload.character = publicCharacter(result.character)
        end
        if result.characters then
            payload.characters = {}
            for _, character in ipairs(result.characters) do
                payload.characters[#payload.characters + 1] = publicCharacter(character)
            end
        end
    else
        local error = result and result.error or Flux.CreateCharacterError('UPDATE_FAILED', 'Character request failed.')
        payload.error = {
            code = error.code,
            message = error.message
        }
    end

    TriggerClientEvent('flux:characters:result', playerSource, payload)
end

local function handle(playerSource, operation, callback)
    if not playerSource or playerSource <= 0 then
        return
    end
    if not Flux.CharacterService or not Flux.CharacterService.initialized then
        respond(playerSource, operation, { success = false, error = Flux.CreateCharacterError('SERVICE_NOT_READY', 'Character service is not ready.') })
        return
    end
    if not Flux.CharacterService:ConsumeRequest(playerSource) then
        respond(playerSource, operation, { success = false, error = Flux.CreateCharacterError('REQUEST_RATE_LIMITED', 'Too many character requests. Try again shortly.') })
        return
    end

    local ok, result = pcall(callback)
    if not ok then
        Flux.Logger:Error('Character', ('Network %s request failed for source %s: %s'):format(operation, playerSource, tostring(result)))
        result = { success = false, error = Flux.CreateCharacterError('UPDATE_FAILED', 'Character request failed.') }
    end
    respond(playerSource, operation, result)
end

RegisterNetEvent('flux:characters:requestList', function()
    local playerSource = tonumber(source)
    handle(playerSource, 'list', function()
        return Flux.CharacterService:GetCharactersForSource(playerSource)
    end)
end)

RegisterNetEvent('flux:characters:requestCreate', function(payload)
    local playerSource = tonumber(source)
    handle(playerSource, 'create', function()
        return Flux.CharacterService:CreateCharacter(playerSource, payload)
    end)
end)

RegisterNetEvent('flux:characters:requestSelect', function(characterId)
    local playerSource = tonumber(source)
    handle(playerSource, 'select', function()
        return Flux.CharacterService:SelectCharacter(playerSource, characterId)
    end)
end)

RegisterNetEvent('flux:characters:requestDeselect', function()
    local playerSource = tonumber(source)
    handle(playerSource, 'deselect', function()
        return Flux.CharacterService:DeselectCharacter(playerSource, 'client_deselect')
    end)
end)

RegisterNetEvent('flux:characters:requestDelete', function(characterId)
    local playerSource = tonumber(source)
    handle(playerSource, 'delete', function()
        return Flux.CharacterService:DeleteCharacter(playerSource, characterId)
    end)
end)
