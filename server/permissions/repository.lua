Flux.PermissionRepository = Flux.Repository:Create('permissions')

local Repository = Flux.PermissionRepository

function Repository:FindByCharacterId(characterId)
    return self:query([[SELECT character_id, permission, effect, reason, created_at, updated_at
        FROM flux_character_permissions
        WHERE character_id = ?
        ORDER BY permission ASC]], { characterId })
end

function Repository:UpsertOverride(characterId, permission, effect, reason)
    return self.database:Execute([[INSERT INTO flux_character_permissions
        (character_id, permission, effect, reason)
        VALUES (?, ?, ?, ?)
        ON DUPLICATE KEY UPDATE
            effect = VALUES(effect),
            reason = VALUES(reason),
            updated_at = CURRENT_TIMESTAMP]], {
        characterId,
        permission,
        effect,
        reason
    })
end

function Repository:RemoveOverride(characterId, permission)
    return self.database:Execute([[DELETE FROM flux_character_permissions
        WHERE character_id = ? AND permission = ?]], {
        characterId,
        permission
    })
end
