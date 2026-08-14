Flux.GroupRepository = Flux.Repository:Create('groups')

local Repository = Flux.GroupRepository
local groupColumns = 'group_id, name, label, type, metadata, created_at, updated_at'

function Repository:FindByGroupId(groupId)
    return self:single(('SELECT %s FROM flux_groups WHERE group_id = ? LIMIT 1'):format(groupColumns), { groupId })
end

function Repository:FindByName(name)
    return self:single(('SELECT %s FROM flux_groups WHERE name = ? LIMIT 1'):format(groupColumns), { name })
end

function Repository:Create(group)
    return self.database:Insert([[INSERT INTO flux_groups
        (group_id, name, label, type, metadata)
        VALUES (?, ?, ?, ?, ?)]], {
        group.groupId,
        group.name,
        group.label,
        group.type,
        group.metadata
    })
end

function Repository:Delete(groupId)
    return self.database:Execute('DELETE FROM flux_groups WHERE group_id = ?', { groupId })
end

function Repository:CountMembers(groupId)
    return self.database:Scalar('SELECT COUNT(*) FROM flux_group_members WHERE group_id = ?', { groupId })
end

function Repository:FindMembershipsByCharacterId(characterId)
    return self:query([[SELECT g.group_id, g.name, g.label, g.type, g.metadata,
            m.rank, m.is_primary, m.joined_at, m.updated_at
        FROM flux_group_members m
        INNER JOIN flux_groups g ON g.group_id = m.group_id
        WHERE m.character_id = ?
        ORDER BY m.is_primary DESC, m.joined_at ASC, m.id ASC]], { characterId })
end

function Repository:FindMembership(characterId, groupId)
    return self:single([[SELECT group_id, character_id, rank, is_primary, joined_at, updated_at
        FROM flux_group_members
        WHERE character_id = ? AND group_id = ?
        LIMIT 1]], { characterId, groupId })
end

function Repository:AddMembership(characterId, groupId, rank)
    return self.database:Insert([[INSERT INTO flux_group_members
        (group_id, character_id, rank, is_primary)
        VALUES (?, ?, ?, 0)]], {
        groupId,
        characterId,
        rank
    })
end

function Repository:SetPrimaryMembership(characterId, groupId)
    return self:transaction({
        {
            query = 'UPDATE flux_group_members SET is_primary = 0 WHERE character_id = ?',
            values = { characterId }
        },
        {
            query = 'UPDATE flux_group_members SET is_primary = 1 WHERE character_id = ? AND group_id = ?',
            values = { characterId, groupId }
        }
    })
end

function Repository:SetMembershipRank(characterId, groupId, rank)
    return self.database:Update([[UPDATE flux_group_members
        SET rank = ?, updated_at = CURRENT_TIMESTAMP
        WHERE character_id = ? AND group_id = ?]], {
        rank,
        characterId,
        groupId
    })
end

function Repository:RemoveMembership(characterId, groupId)
    return self.database:Execute([[DELETE FROM flux_group_members
        WHERE character_id = ? AND group_id = ?]], {
        characterId,
        groupId
    })
end
