Flux.JobRepository = Flux.Repository:Create('jobs')

local Repository = Flux.JobRepository

function Repository:FindByCharacterId(characterId)
    return self:query([[SELECT character_id, job_name, grade, is_primary, on_duty, assigned_at, updated_at
        FROM flux_character_jobs
        WHERE character_id = ?
        ORDER BY is_primary DESC, assigned_at ASC, id ASC]], { characterId })
end

function Repository:EnsureDefaultJob(characterId, jobName, grade, onDuty)
    return self.database:Execute([[INSERT INTO flux_character_jobs
        (character_id, job_name, grade, is_primary, on_duty)
        VALUES (?, ?, ?, 1, ?)
        ON DUPLICATE KEY UPDATE job_name = VALUES(job_name)]], {
        characterId,
        jobName,
        grade,
        onDuty and 1 or 0
    })
end

function Repository:AddJob(characterId, jobName, grade, onDuty)
    return self.database:Insert([[INSERT INTO flux_character_jobs
        (character_id, job_name, grade, is_primary, on_duty)
        VALUES (?, ?, ?, 0, ?)]], {
        characterId,
        jobName,
        grade,
        onDuty and 1 or 0
    })
end

function Repository:SetPrimaryJob(characterId, jobName)
    return self:transaction({
        {
            query = 'UPDATE flux_character_jobs SET is_primary = 0 WHERE character_id = ?',
            values = { characterId }
        },
        {
            query = 'UPDATE flux_character_jobs SET is_primary = 1 WHERE character_id = ? AND job_name = ?',
            values = { characterId, jobName }
        }
    })
end

function Repository:SetJobGrade(characterId, jobName, grade)
    return self.database:Update([[UPDATE flux_character_jobs
        SET grade = ?, updated_at = CURRENT_TIMESTAMP
        WHERE character_id = ? AND job_name = ?]], {
        grade,
        characterId,
        jobName
    })
end

function Repository:SetJobDuty(characterId, jobName, onDuty)
    return self.database:Update([[UPDATE flux_character_jobs
        SET on_duty = ?, updated_at = CURRENT_TIMESTAMP
        WHERE character_id = ? AND job_name = ?]], {
        onDuty and 1 or 0,
        characterId,
        jobName
    })
end

function Repository:RemoveJob(characterId, jobName)
    return self.database:Execute('DELETE FROM flux_character_jobs WHERE character_id = ? AND job_name = ?', {
        characterId,
        jobName
    })
end

function Repository:ReplacePrimaryAndRemove(characterId, jobName, fallbackName, fallbackGrade, fallbackDuty)
    return self:transaction({
        {
            query = [[INSERT INTO flux_character_jobs
                (character_id, job_name, grade, is_primary, on_duty)
                VALUES (?, ?, ?, 0, ?)
                ON DUPLICATE KEY UPDATE
                    grade = VALUES(grade),
                    on_duty = VALUES(on_duty)]],
            values = { characterId, fallbackName, fallbackGrade, fallbackDuty and 1 or 0 }
        },
        {
            query = 'UPDATE flux_character_jobs SET is_primary = 0 WHERE character_id = ?',
            values = { characterId }
        },
        {
            query = 'UPDATE flux_character_jobs SET is_primary = 1 WHERE character_id = ? AND job_name = ?',
            values = { characterId, fallbackName }
        },
        {
            query = 'DELETE FROM flux_character_jobs WHERE character_id = ? AND job_name = ?',
            values = { characterId, jobName }
        }
    })
end
