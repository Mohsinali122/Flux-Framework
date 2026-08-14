Flux.JobService = Flux.JobService or {}

local JobService = Flux.JobService
local HealthStates = Flux.Constants.HealthStates

local DEFAULT_LOCK_TIMEOUT = 5000
local FALLBACK_JOB = Flux.Constants.JobFallback or 'unemployed'

local function copyValue(value)
    if type(value) ~= 'table' then
        return value
    end

    local copy = {}
    for key, nestedValue in pairs(value) do
        copy[key] = copyValue(nestedValue)
    end
    return copy
end

local function isInteger(value)
    return type(value) == 'number'
        and value == value
        and value ~= math.huge
        and value ~= -math.huge
        and value % 1 == 0
end

local function normalizeSource(source)
    return tonumber(source)
end

local function normalizeBoolean(value)
    return value == true or tonumber(value) == 1
end

local function isRegistryName(value)
    return type(value) == 'string'
        and #value >= 1
        and #value <= 64
        and value:match('^[a-z][a-z0-9_]*$') ~= nil
end

local function isLabel(value)
    return type(value) == 'string' and value ~= '' and #value <= 64 and not value:find('[%c]')
end

local function operationTimeout(options)
    local timeout = tonumber(options and options.lockTimeout) or DEFAULT_LOCK_TIMEOUT
    return math.max(0, math.floor(timeout))
end

local function describeError(error)
    if type(error) ~= 'table' then
        return tostring(error or 'Unknown error.')
    end
    return ('%s | %s'):format(tostring(error.code or 'FLX-JOB-010'), tostring(error.message or 'Unknown error.'))
end

function JobService:_Failure(error)
    self.metrics = self.metrics or {}
    self.metrics.failedOperations = (self.metrics.failedOperations or 0) + 1
    return { success = false, error = error }
end

function JobService:_BuildRegistry(configuredJobs)
    if type(configuredJobs) ~= 'table' then
        return nil, 'Jobs configuration must be a table.'
    end

    local registry = {}
    for jobName, definition in pairs(configuredJobs) do
        if not isRegistryName(jobName) then
            return nil, ('Job registry contains an invalid job name "%s".'):format(tostring(jobName))
        end
        if type(definition) ~= 'table' or not isLabel(definition.label) or type(definition.defaultDuty) ~= 'boolean' or type(definition.grades) ~= 'table' then
            return nil, ('Job "%s" must define label, defaultDuty, and grades.'):format(jobName)
        end

        local grades = {}
        for grade, gradeDefinition in pairs(definition.grades) do
            if not isInteger(grade) or grade < 0 or grade > 32767 then
                return nil, ('Job "%s" contains an invalid grade key.'):format(jobName)
            end
            if type(gradeDefinition) ~= 'table' or not isRegistryName(gradeDefinition.name) or not isLabel(gradeDefinition.label) then
                return nil, ('Job "%s" grade %s must define name and label.'):format(jobName, tostring(grade))
            end
            if gradeDefinition.permissions ~= nil and type(gradeDefinition.permissions) ~= 'table' then
                return nil, ('Job "%s" grade %s permissions must be a table.'):format(jobName, tostring(grade))
            end
            local permissions = {}
            for index, permission in ipairs(gradeDefinition.permissions or {}) do
                if type(permission) ~= 'string' or permission == '' then
                    return nil, ('Job "%s" grade %s contains an invalid permission at index %s.'):format(jobName, tostring(grade), tostring(index))
                end
                permissions[#permissions + 1] = permission
            end
            grades[grade] = {
                name = gradeDefinition.name,
                label = gradeDefinition.label,
                permissions = permissions
            }
        end
        if next(grades) == nil then
            return nil, ('Job "%s" must contain at least one grade.'):format(jobName)
        end

        registry[jobName] = {
            label = definition.label,
            defaultDuty = definition.defaultDuty,
            grades = grades
        }
    end

    local fallback = registry[FALLBACK_JOB]
    if not fallback or not fallback.grades[0] then
        return nil, 'Jobs configuration must define unemployed grade 0 as the fallback job.'
    end
    return registry
end

function JobService:Initialize()
    local registry, errorMessage = self:_BuildRegistry(Flux.Config.Jobs)
    if not registry then
        self.initialized = false
        return false, Flux.CreateJobError('SERVICE_NOT_READY', errorMessage)
    end

    self.name = 'JobService'
    self.registry = registry
    self.locksByCharacterId = {}
    self.metrics = {
        jobsLoaded = 0,
        defaultJobsCreated = 0,
        jobsAdded = 0,
        jobsRemoved = 0,
        primaryChanges = 0,
        gradeChanges = 0,
        dutyChanges = 0,
        failedOperations = 0,
        concurrentOperations = 0
    }
    self.initialized = true
    return true
end

function JobService:_Acquire(characterId, options)
    local timeout = operationTimeout(options)
    local startedAt = GetGameTimer()

    while self.locksByCharacterId[characterId] do
        if timeout == 0 or GetGameTimer() - startedAt >= timeout then
            self.metrics.concurrentOperations = self.metrics.concurrentOperations + 1
            return false, Flux.CreateJobError('CONCURRENT_OPERATION', 'A job operation is already in progress for this character.')
        end
        Wait(0)
    end

    self.locksByCharacterId[characterId] = true
    return true
end

function JobService:_Release(characterId)
    self.locksByCharacterId[characterId] = nil
end

function JobService:_WithCharacterLock(characterId, options, callback)
    local acquired, lockError = self:_Acquire(characterId, options)
    if not acquired then
        return self:_Failure(lockError)
    end

    local completed, result = pcall(callback)
    self:_Release(characterId)
    if not completed then
        return self:_Failure(Flux.CreateJobError('DATABASE_FAILURE', 'Job operation raised an unexpected error.', tostring(result)))
    end
    return result
end

function JobService:ValidateJob(jobName)
    if type(jobName) ~= 'string' or not self.registry or not self.registry[jobName] then
        return false, nil, nil, Flux.CreateJobError('INVALID_JOB', 'Job name is not registered in the server job registry.')
    end
    return true, jobName, self.registry[jobName]
end

function JobService:ValidateGrade(jobName, grade)
    local validJob, normalizedJob, definition, jobError = self:ValidateJob(jobName)
    if not validJob then
        return false, nil, nil, jobError
    end

    grade = tonumber(grade)
    if not isInteger(grade) or grade < 0 or not definition.grades[grade] then
        return false, nil, nil, Flux.CreateJobError('INVALID_GRADE', ('Grade is not defined for job "%s".'):format(normalizedJob))
    end
    return true, normalizedJob, grade
end

function JobService:ValidateDuty(state)
    if type(state) ~= 'boolean' then
        return false, nil, Flux.CreateJobError('INVALID_DUTY_STATE', 'Duty state must be a boolean.')
    end
    return true, state
end

function JobService:_BuildPublicJob(jobName, grade, isPrimary, onDuty)
    local definition = self.registry[jobName]
    local gradeDefinition = definition and definition.grades[grade]
    if not definition or not gradeDefinition then
        return nil, Flux.CreateJobError('INVALID_JOB', 'Persisted job is not available in the server job registry.')
    end

    return {
        name = jobName,
        label = definition.label,
        grade = grade,
        gradeName = gradeDefinition.name,
        gradeLabel = gradeDefinition.label,
        primary = isPrimary == true,
        onDuty = onDuty == true
    }
end

function JobService:_NormalizeRows(rows)
    if type(rows) ~= 'table' then
        return nil, nil, Flux.CreateJobError('DATABASE_FAILURE', 'Job records could not be read from persistence.')
    end

    local jobs = {}
    local primaryJob = nil
    local primaryCount = 0
    for _, row in ipairs(rows) do
        local jobName = row.job_name
        local grade = tonumber(row.grade)
        local validGrade, normalizedJob, normalizedGrade, gradeError = self:ValidateGrade(jobName, grade)
        if not validGrade then
            return nil, nil, Flux.CreateJobError('DATABASE_FAILURE', 'Persisted job has an invalid registry definition.', gradeError)
        end
        if jobs[normalizedJob] then
            return nil, nil, Flux.CreateJobError('DATABASE_FAILURE', 'Persisted job records contain a duplicate job binding.')
        end

        local isPrimary = normalizeBoolean(row.is_primary)
        local job, jobError = self:_BuildPublicJob(normalizedJob, normalizedGrade, isPrimary, normalizeBoolean(row.on_duty))
        if not job then
            return nil, nil, jobError
        end
        jobs[normalizedJob] = job
        if isPrimary then
            primaryCount = primaryCount + 1
            primaryJob = job
        end
    end

    if primaryCount ~= 1 then
        return nil, nil, Flux.CreateJobError('PRIMARY_JOB_CONFLICT', 'A character must have exactly one primary job.')
    end
    return jobs, primaryJob
end

function JobService:EnsureJobsForCharacter(characterId)
    if not self.initialized then
        return self:_Failure(Flux.CreateJobError('SERVICE_NOT_READY', 'Job service is not ready.'))
    end
    if type(characterId) ~= 'string' or characterId == '' then
        return self:_Failure(Flux.CreateJobError('CHARACTER_MISSING', 'A valid character identifier is required for job initialization.'))
    end

    local loaded = Flux.JobRepository:FindByCharacterId(characterId)
    if not loaded.success then
        return self:_Failure(Flux.CreateJobError('DATABASE_FAILURE', 'Job records could not be queried.', loaded.error))
    end
    if type(loaded.data) == 'table' and #loaded.data > 0 then
        return { success = true, rows = loaded.data, createdDefault = false }
    end

    local fallback = self.registry[FALLBACK_JOB]
    local created = Flux.JobRepository:EnsureDefaultJob(characterId, FALLBACK_JOB, 0, fallback.defaultDuty)
    if not created.success then
        return self:_Failure(Flux.CreateJobError('DATABASE_FAILURE', 'Default job could not be created.', created.error))
    end

    local reloaded = Flux.JobRepository:FindByCharacterId(characterId)
    if not reloaded.success or type(reloaded.data) ~= 'table' or #reloaded.data == 0 then
        return self:_Failure(Flux.CreateJobError('DATABASE_FAILURE', 'Default job could not be loaded.', reloaded.error))
    end
    self.metrics.defaultJobsCreated = self.metrics.defaultJobsCreated + 1
    return { success = true, rows = reloaded.data, createdDefault = true }
end

function JobService:LoadForCharacter(characterId, source, options)
    if not self.initialized then
        return self:_Failure(Flux.CreateJobError('SERVICE_NOT_READY', 'Job service is not ready.'))
    end
    if type(characterId) ~= 'string' or characterId == '' then
        return self:_Failure(Flux.CreateJobError('CHARACTER_MISSING', 'A valid character identifier is required to load jobs.'))
    end

    source = normalizeSource(source)
    if not source or source <= 0 then
        return self:_Failure(Flux.CreateJobError('INVALID_SOURCE', 'A valid player source is required to load jobs.'))
    end

    Flux.Logger:Debug('Jobs', ('Jobs load started | character: %s | source: %s'):format(characterId, source))
    return self:_WithCharacterLock(characterId, options, function()
        local ensured = self:EnsureJobsForCharacter(characterId)
        if not ensured.success then
            return ensured
        end

        local jobs, primaryJob, normalizationError = self:_NormalizeRows(ensured.rows)
        if not jobs then
            return self:_Failure(normalizationError)
        end

        self.metrics.jobsLoaded = self.metrics.jobsLoaded + 1
        Flux.Logger:Info('Jobs', ('Jobs loaded: %s | primary: %s | source: %s'):format(characterId, primaryJob.name, source))
        return {
            success = true,
            jobs = copyValue(jobs),
            job = copyValue(primaryJob)
        }
    end)
end

function JobService:_GetActivePlayer(source)
    source = normalizeSource(source)
    if not source or source <= 0 then
        return nil, self:_Failure(Flux.CreateJobError('INVALID_SOURCE', 'A valid in-game player source is required.'))
    end
    if not self.initialized then
        return nil, self:_Failure(Flux.CreateJobError('SERVICE_NOT_READY', 'Job service is not ready.'))
    end
    if not Flux.PlayerService or not Flux.PlayerService.initialized then
        return nil, self:_Failure(Flux.CreateJobError('SERVICE_NOT_READY', 'Player runtime service is not ready.'))
    end

    local player = Flux.PlayerService:GetBySource(source)
    if not player or not player:IsActive() then
        return nil, self:_Failure(Flux.CreateJobError('PLAYER_NOT_LOADED', 'An active player runtime is required for job operations.'))
    end
    if type(player.GetCharacterId) ~= 'function' or type(player.GetJobs) ~= 'function' or type(player._ApplyJobsSnapshot) ~= 'function' then
        return nil, self:_Failure(Flux.CreateJobError('RUNTIME_INVALID', 'Player runtime does not have a valid job binding.'))
    end

    local characterId = player:GetCharacterId()
    if type(characterId) ~= 'string' or characterId == '' then
        return nil, self:_Failure(Flux.CreateJobError('CHARACTER_MISSING', 'Player runtime has an invalid character identifier.'))
    end
    local character = Flux.CharacterService and Flux.CharacterService.GetSelectedBySource
        and Flux.CharacterService:GetSelectedBySource(source) or nil
    if not character or character.characterId ~= characterId then
        return nil, self:_Failure(Flux.CreateJobError('RUNTIME_INVALID', 'Player runtime is not bound to the currently selected character.'))
    end
    return player
end

function JobService:_EnsureCurrentPlayer(player, characterId)
    local current = Flux.PlayerService and Flux.PlayerService:GetBySource(player:GetSource()) or nil
    if current ~= player or not player:IsActive() or player:GetCharacterId() ~= characterId then
        return false, self:_Failure(Flux.CreateJobError('PLAYER_NOT_LOADED', 'Player runtime changed before the job operation could run.'))
    end
    return true
end

function JobService:_Emit(eventName, payload)
    if Flux.EventService and Flux.EventService.initialized then
        Flux.EventService:Emit(eventName, payload)
    end
end

function JobService:_RefreshPermissionsForPlayer(player, reason)
    if not Flux.PermissionService or not Flux.PermissionService.initialized or not Flux.PermissionService.RefreshForSource then
        player:_ApplyPermissionsSnapshot({})
        return false, Flux.CreateJobError('DATABASE_FAILURE', 'Job changed but permission service is unavailable; access is denied until permissions can refresh.')
    end

    local completed, refreshed = pcall(Flux.PermissionService.RefreshForSource, Flux.PermissionService, player:GetSource(), {
        reason = reason or 'job_changed', deferEvent = true
    })
    if not completed or type(refreshed) ~= 'table' or not refreshed.success then
        player:_ApplyPermissionsSnapshot({})
        local cause = completed and refreshed and refreshed.error or tostring(refreshed)
        Flux.Logger:Error('Permissions', ('Permission refresh failed after job mutation | character: %s | source: %s | error: %s'):format(
            player:GetCharacterId(),
            player:GetSource(),
            describeError(cause)
        ))
        return false, Flux.CreateJobError('DATABASE_FAILURE', 'Job changed but effective permissions could not be refreshed; access is denied until refresh succeeds.', cause)
    end
    return true, nil, refreshed
end

function JobService:_EmitPermissionRefresh(player, refreshResult, reason)
    if refreshResult and refreshResult.changed and Flux.PermissionService and Flux.PermissionService._EmitChanged then
        Flux.PermissionService:_EmitChanged(player, refreshResult, reason)
    end
end

function JobService:GetJob(source)
    local player, failure = self:_GetActivePlayer(source)
    if not player then
        return failure
    end
    local job = player:GetJob()
    if not job then
        return self:_Failure(Flux.CreateJobError('PRIMARY_JOB_CONFLICT', 'Player runtime does not have a primary job.'))
    end
    return { success = true, job = job }
end

function JobService:GetJobs(source)
    local player, failure = self:_GetActivePlayer(source)
    if not player then
        return failure
    end
    return { success = true, jobs = player:GetJobs() }
end

function JobService:HasJob(source, jobName)
    local player, failure = self:_GetActivePlayer(source)
    if not player then
        return failure
    end
    local validJob, normalizedJob, _, jobError = self:ValidateJob(jobName)
    if not validJob then
        return self:_Failure(jobError)
    end
    return { success = true, hasJob = player:GetJobByName(normalizedJob) ~= nil }
end

function JobService:HasJobGrade(source, jobName, minimumGrade)
    local player, failure = self:_GetActivePlayer(source)
    if not player then
        return failure
    end
    local validJob, normalizedJob, definition, jobError = self:ValidateJob(jobName)
    if not validJob then
        return self:_Failure(jobError)
    end
    minimumGrade = tonumber(minimumGrade)
    if not isInteger(minimumGrade) or minimumGrade < 0 or not definition.grades[minimumGrade] then
        return self:_Failure(Flux.CreateJobError('INVALID_GRADE', ('Minimum grade is not defined for job "%s".'):format(normalizedJob)))
    end
    local job = player:GetJobByName(normalizedJob)
    return { success = true, hasJobGrade = job ~= nil and job.grade >= minimumGrade }
end

function JobService:AddJob(source, jobName, grade, options)
    local player, failure = self:_GetActivePlayer(source)
    if not player then
        return failure
    end
    local validGrade, normalizedJob, normalizedGrade, gradeError = self:ValidateGrade(jobName, grade)
    if not validGrade then
        return self:_Failure(gradeError)
    end

    local characterId = player:GetCharacterId()
    local result = self:_WithCharacterLock(characterId, options, function()
        local current, currentFailure = self:_EnsureCurrentPlayer(player, characterId)
        if not current then
            return currentFailure
        end
        local jobs = player:GetJobs()
        if jobs[normalizedJob] then
            return self:_Failure(Flux.CreateJobError('JOB_ALREADY_OWNED', 'Character already owns this job.'))
        end

        local definition = self.registry[normalizedJob]
        local inserted = Flux.JobRepository:AddJob(characterId, normalizedJob, normalizedGrade, definition.defaultDuty)
        if not inserted.success then
            return self:_Failure(Flux.CreateJobError('DATABASE_FAILURE', 'Job could not be added.', inserted.error))
        end

        local job = self:_BuildPublicJob(normalizedJob, normalizedGrade, false, definition.defaultDuty)
        jobs[normalizedJob] = job
        player:_ApplyJobsSnapshot(jobs)
        local permissionsRefreshed, permissionError, permissionRefresh = self:_RefreshPermissionsForPlayer(player, 'job_added')
        if not permissionsRefreshed then
            return self:_Failure(permissionError)
        end
        self.metrics.jobsAdded = self.metrics.jobsAdded + 1
        Flux.Logger:Info('Jobs', ('Job added: %s | grade: %s | character: %s | source: %s'):format(normalizedJob, normalizedGrade, characterId, player:GetSource()))
        return { success = true, job = copyValue(job), jobs = player:GetJobs(), permissionRefresh = permissionRefresh }
    end)
    if result.success then
        self:_Emit(Flux.Events.JOB_ADDED, { source = player:GetSource(), characterId = characterId, job = result.job })
        self:_EmitPermissionRefresh(player, result.permissionRefresh, 'job_added')
    end
    return result
end

function JobService:SetPrimaryJob(source, jobName, options)
    local player, failure = self:_GetActivePlayer(source)
    if not player then
        return failure
    end
    local validJob, normalizedJob, _, jobError = self:ValidateJob(jobName)
    if not validJob then
        return self:_Failure(jobError)
    end

    local characterId = player:GetCharacterId()
    local result = self:_WithCharacterLock(characterId, options, function()
        local current, currentFailure = self:_EnsureCurrentPlayer(player, characterId)
        if not current then
            return currentFailure
        end
        local jobs = player:GetJobs()
        if not jobs[normalizedJob] then
            return self:_Failure(Flux.CreateJobError('JOB_NOT_OWNED', 'Character does not own this job.'))
        end

        local updated = Flux.JobRepository:SetPrimaryJob(characterId, normalizedJob)
        if not updated.success then
            return self:_Failure(Flux.CreateJobError('DATABASE_FAILURE', 'Primary job could not be updated.', updated.error))
        end
        local oldPrimary = player:GetJob()
        for _, job in pairs(jobs) do
            job.primary = false
        end
        jobs[normalizedJob].primary = true
        player:_ApplyJobsSnapshot(jobs)
        local permissionsRefreshed, permissionError, permissionRefresh = self:_RefreshPermissionsForPlayer(player, 'job_primary_changed')
        if not permissionsRefreshed then
            return self:_Failure(permissionError)
        end
        self.metrics.primaryChanges = self.metrics.primaryChanges + 1
        Flux.Logger:Info('Jobs', ('Primary job set: %s | character: %s | source: %s'):format(normalizedJob, characterId, player:GetSource()))
        return { success = true, job = player:GetJob(), jobs = player:GetJobs(), oldPrimary = oldPrimary, permissionRefresh = permissionRefresh }
    end)
    if result.success then
        self:_Emit(Flux.Events.JOB_PRIMARY_CHANGED, {
            source = player:GetSource(), characterId = characterId,
            oldJobName = result.oldPrimary and result.oldPrimary.name or nil, newJobName = normalizedJob, job = result.job
        })
        self:_EmitPermissionRefresh(player, result.permissionRefresh, 'job_primary_changed')
    end
    return result
end

function JobService:RemoveJob(source, jobName, options)
    local player, failure = self:_GetActivePlayer(source)
    if not player then
        return failure
    end
    local validJob, normalizedJob, _, jobError = self:ValidateJob(jobName)
    if not validJob then
        return self:_Failure(jobError)
    end

    local characterId = player:GetCharacterId()
    local result = self:_WithCharacterLock(characterId, options, function()
        local current, currentFailure = self:_EnsureCurrentPlayer(player, characterId)
        if not current then
            return currentFailure
        end
        local jobs = player:GetJobs()
        local target = jobs[normalizedJob]
        if not target then
            return self:_Failure(Flux.CreateJobError('JOB_NOT_OWNED', 'Character does not own this job.'))
        end

        local fallbackUsed = false
        local removed
        if target.primary then
            if normalizedJob == FALLBACK_JOB then
                return self:_Failure(Flux.CreateJobError('CANNOT_REMOVE_PRIMARY', 'The unemployed fallback primary job cannot be removed.'))
            end
            local fallback = self.registry[FALLBACK_JOB]
            removed = Flux.JobRepository:ReplacePrimaryAndRemove(characterId, normalizedJob, FALLBACK_JOB, 0, fallback.defaultDuty)
            fallbackUsed = true
        else
            removed = Flux.JobRepository:RemoveJob(characterId, normalizedJob)
        end
        if not removed.success then
            return self:_Failure(Flux.CreateJobError('DATABASE_FAILURE', 'Job could not be removed.', removed.error))
        end

        jobs[normalizedJob] = nil
        if fallbackUsed then
            local fallback = jobs[FALLBACK_JOB] or self:_BuildPublicJob(FALLBACK_JOB, 0, false, self.registry[FALLBACK_JOB].defaultDuty)
            for _, job in pairs(jobs) do
                job.primary = false
            end
            fallback.primary = true
            fallback.onDuty = self.registry[FALLBACK_JOB].defaultDuty
            jobs[FALLBACK_JOB] = fallback
        end
        player:_ApplyJobsSnapshot(jobs)
        local permissionsRefreshed, permissionError, permissionRefresh = self:_RefreshPermissionsForPlayer(player, 'job_removed')
        if not permissionsRefreshed then
            return self:_Failure(permissionError)
        end
        self.metrics.jobsRemoved = self.metrics.jobsRemoved + 1
        Flux.Logger:Info('Jobs', ('Job removed: %s | character: %s | source: %s | fallback: %s'):format(normalizedJob, characterId, player:GetSource(), tostring(fallbackUsed)))
        return { success = true, primaryJob = player:GetJob(), jobs = player:GetJobs(), fallbackUsed = fallbackUsed, removedJob = copyValue(target), permissionRefresh = permissionRefresh }
    end)
    if result.success then
        self:_Emit(Flux.Events.JOB_REMOVED, {
            source = player:GetSource(), characterId = characterId, jobName = normalizedJob,
            removedJob = result.removedJob, fallbackUsed = result.fallbackUsed, primaryJob = result.primaryJob
        })
        self:_EmitPermissionRefresh(player, result.permissionRefresh, 'job_removed')
    end
    return result
end

function JobService:SetJobGrade(source, jobName, grade, options)
    local player, failure = self:_GetActivePlayer(source)
    if not player then
        return failure
    end
    local validGrade, normalizedJob, normalizedGrade, gradeError = self:ValidateGrade(jobName, grade)
    if not validGrade then
        return self:_Failure(gradeError)
    end

    local characterId = player:GetCharacterId()
    local result = self:_WithCharacterLock(characterId, options, function()
        local current, currentFailure = self:_EnsureCurrentPlayer(player, characterId)
        if not current then
            return currentFailure
        end
        local jobs = player:GetJobs()
        local job = jobs[normalizedJob]
        if not job then
            return self:_Failure(Flux.CreateJobError('JOB_NOT_OWNED', 'Character does not own this job.'))
        end

        local updated = Flux.JobRepository:SetJobGrade(characterId, normalizedJob, normalizedGrade)
        if not updated.success then
            return self:_Failure(Flux.CreateJobError('DATABASE_FAILURE', 'Job grade could not be updated.', updated.error))
        end
        local oldGrade = job.grade
        local replacement = self:_BuildPublicJob(normalizedJob, normalizedGrade, job.primary, job.onDuty)
        jobs[normalizedJob] = replacement
        player:_ApplyJobsSnapshot(jobs)
        local permissionsRefreshed, permissionError, permissionRefresh = self:_RefreshPermissionsForPlayer(player, 'job_grade_changed')
        if not permissionsRefreshed then
            return self:_Failure(permissionError)
        end
        self.metrics.gradeChanges = self.metrics.gradeChanges + 1
        Flux.Logger:Info('Jobs', ('Job grade set: %s | grade: %s | character: %s | source: %s'):format(normalizedJob, normalizedGrade, characterId, player:GetSource()))
        return { success = true, job = copyValue(replacement), jobs = player:GetJobs(), oldGrade = oldGrade, permissionRefresh = permissionRefresh }
    end)
    if result.success then
        self:_Emit(Flux.Events.JOB_GRADE_CHANGED, {
            source = player:GetSource(), characterId = characterId, jobName = normalizedJob,
            oldGrade = result.oldGrade, newGrade = normalizedGrade, job = result.job
        })
        self:_EmitPermissionRefresh(player, result.permissionRefresh, 'job_grade_changed')
    end
    return result
end

function JobService:_SetJobDuty(source, jobName, state, options)
    local player, failure = self:_GetActivePlayer(source)
    if not player then
        return failure
    end
    local validJob, normalizedJob, _, jobError = self:ValidateJob(jobName)
    if not validJob then
        return self:_Failure(jobError)
    end
    local validDuty, normalizedDuty, dutyError = self:ValidateDuty(state)
    if not validDuty then
        return self:_Failure(dutyError)
    end

    local characterId = player:GetCharacterId()
    local result = self:_WithCharacterLock(characterId, options, function()
        local current, currentFailure = self:_EnsureCurrentPlayer(player, characterId)
        if not current then
            return currentFailure
        end
        local jobs = player:GetJobs()
        local job = jobs[normalizedJob]
        if not job then
            return self:_Failure(Flux.CreateJobError('JOB_NOT_OWNED', 'Character does not own this job.'))
        end

        local updated = Flux.JobRepository:SetJobDuty(characterId, normalizedJob, normalizedDuty)
        if not updated.success then
            return self:_Failure(Flux.CreateJobError('DATABASE_FAILURE', 'Job duty could not be updated.', updated.error))
        end
        local oldDuty = job.onDuty
        local replacement = self:_BuildPublicJob(normalizedJob, job.grade, job.primary, normalizedDuty)
        jobs[normalizedJob] = replacement
        player:_ApplyJobsSnapshot(jobs)
        local permissionsRefreshed, permissionError, permissionRefresh = self:_RefreshPermissionsForPlayer(player, 'job_duty_changed')
        if not permissionsRefreshed then
            return self:_Failure(permissionError)
        end
        self.metrics.dutyChanges = self.metrics.dutyChanges + 1
        Flux.Logger:Info('Jobs', ('Job duty set: %s | duty: %s | character: %s | source: %s'):format(normalizedJob, tostring(normalizedDuty), characterId, player:GetSource()))
        return { success = true, job = copyValue(replacement), jobs = player:GetJobs(), oldDuty = oldDuty, permissionRefresh = permissionRefresh }
    end)
    if result.success then
        self:_Emit(Flux.Events.JOB_DUTY_CHANGED, {
            source = player:GetSource(), characterId = characterId, jobName = normalizedJob,
            oldDuty = result.oldDuty, newDuty = normalizedDuty, job = result.job
        })
        self:_EmitPermissionRefresh(player, result.permissionRefresh, 'job_duty_changed')
    end
    return result
end

function JobService:SetJobDuty(source, jobName, state, options)
    return self:_SetJobDuty(source, jobName, state, options)
end

function JobService:SetDuty(source, state, options)
    local primary = self:GetJob(source)
    if not primary.success then
        return primary
    end
    return self:_SetJobDuty(source, primary.job.name, state, options)
end

function JobService:IsOnDuty(source, jobName)
    local player, failure = self:_GetActivePlayer(source)
    if not player then
        return failure
    end
    if jobName == nil then
        local primary = player:GetJob()
        return { success = true, onDuty = primary and primary.onDuty == true or false }
    end
    local validJob, normalizedJob, _, jobError = self:ValidateJob(jobName)
    if not validJob then
        return self:_Failure(jobError)
    end
    local job = player:GetJobByName(normalizedJob)
    if not job then
        return self:_Failure(Flux.CreateJobError('JOB_NOT_OWNED', 'Character does not own this job.'))
    end
    return { success = true, onDuty = job.onDuty == true }
end

function JobService:GetMetrics()
    return copyValue(self.metrics or {})
end

function JobService:GetHealth()
    if self.initialized and Flux.Database and Flux.Database:IsReady() and Flux.JobRepository then
        return { status = HealthStates.HEALTHY, message = 'Job service and repository initialized.' }
    end
    return { status = HealthStates.UNHEALTHY, message = 'Job service is unavailable.' }
end

function JobService:Stop()
    self.locksByCharacterId = {}
    self.initialized = false
end
