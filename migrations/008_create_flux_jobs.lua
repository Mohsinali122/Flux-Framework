Flux.Migrations:Register({
    version = 8,
    name = 'create_flux_jobs',
    checksum = 'stage9-008-create-flux-jobs',
    up = function(database)
        return database:Execute([[CREATE TABLE IF NOT EXISTS flux_character_jobs (
            id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
            character_id VARCHAR(32) NOT NULL,
            job_name VARCHAR(64) NOT NULL,
            grade SMALLINT UNSIGNED NOT NULL DEFAULT 0,
            is_primary TINYINT(1) NOT NULL DEFAULT 0,
            on_duty TINYINT(1) NOT NULL DEFAULT 0,
            assigned_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            PRIMARY KEY (id),
            UNIQUE KEY ux_flux_character_jobs_character_job (character_id, job_name),
            KEY ix_flux_character_jobs_character_primary (character_id, is_primary),
            CONSTRAINT fk_flux_character_jobs_character
                FOREIGN KEY (character_id) REFERENCES flux_characters (character_id)
                ON UPDATE CASCADE ON DELETE RESTRICT
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]], {})
    end
})
