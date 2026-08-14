Flux.PlayerStateRepository = Flux.Repository:Create('character_state')

local Repository = Flux.PlayerStateRepository

function Repository:FindByCharacterId(characterId)
    return self:single([[SELECT character_id, metadata, position, health, armor, created_at, updated_at
        FROM flux_character_state
        WHERE character_id = ?
        LIMIT 1]], { characterId })
end

function Repository:Ensure(characterId, state)
    return self.database:Execute([[INSERT INTO flux_character_state
        (character_id, metadata, position, health, armor)
        VALUES (?, ?, ?, ?, ?)
        ON DUPLICATE KEY UPDATE character_id = VALUES(character_id)]], {
        characterId,
        state.metadata,
        state.position,
        state.health,
        state.armor
    })
end

function Repository:Save(characterId, state)
    return self.database:Update([[UPDATE flux_character_state
        SET metadata = ?, position = ?, health = ?, armor = ?
        WHERE character_id = ?]], {
        state.metadata,
        state.position,
        state.health,
        state.armor,
        characterId
    })
end
