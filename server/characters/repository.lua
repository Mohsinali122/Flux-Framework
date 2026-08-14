Flux.CharacterRepository = Flux.Repository:Create('characters')

local Repository = Flux.CharacterRepository
local characterColumns = 'id, character_id, account_id, first_name, last_name, date_of_birth, gender, status, created_at, updated_at, last_played_at, deleted_at'

function Repository:FindByCharacterId(characterId)
    return self:single(('SELECT %s FROM flux_characters WHERE character_id = ? LIMIT 1'):format(characterColumns), { characterId })
end

function Repository:FindActiveForAccount(accountId)
    return self:query(('SELECT %s FROM flux_characters WHERE account_id = ? AND status <> ? AND deleted_at IS NULL ORDER BY created_at ASC, id ASC'):format(characterColumns), {
        accountId,
        Flux.Constants.CharacterStatuses.DELETED
    })
end

function Repository:CountActiveForAccount(accountId)
    return self.database:Scalar('SELECT COUNT(*) FROM flux_characters WHERE account_id = ? AND status <> ? AND deleted_at IS NULL', {
        accountId,
        Flux.Constants.CharacterStatuses.DELETED
    })
end

function Repository:Create(characterId, accountId, character)
    local created = self.database:Insert([[INSERT INTO flux_characters
        (character_id, account_id, first_name, last_name, date_of_birth, gender, status)
        VALUES (?, ?, ?, ?, ?, ?, ?)]], {
        characterId,
        accountId,
        character.firstName,
        character.lastName,
        character.dateOfBirth,
        character.gender,
        Flux.Constants.CharacterStatuses.ACTIVE
    })
    if not created.success then
        return created
    end
    return self:FindByCharacterId(characterId)
end

function Repository:TouchLastPlayed(characterId)
    return self.database:Update([[UPDATE flux_characters
        SET last_played_at = CURRENT_TIMESTAMP
        WHERE character_id = ? AND status = ? AND deleted_at IS NULL]], {
        characterId,
        Flux.Constants.CharacterStatuses.ACTIVE
    })
end

function Repository:SoftDelete(characterId, accountId)
    return self.database:Update([[UPDATE flux_characters
        SET status = ?, deleted_at = CURRENT_TIMESTAMP
        WHERE character_id = ? AND account_id = ? AND status <> ? AND deleted_at IS NULL]], {
        Flux.Constants.CharacterStatuses.DELETED,
        characterId,
        accountId,
        Flux.Constants.CharacterStatuses.DELETED
    })
end
