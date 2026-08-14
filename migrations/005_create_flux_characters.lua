Flux.Migrations:Register({
    version = 5,
    name = 'create_flux_characters',
    checksum = 'stage5-005-create-flux-characters',
    up = function(database)
        local characters = database:Execute([[CREATE TABLE IF NOT EXISTS flux_characters (
            id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
            character_id VARCHAR(32) NOT NULL,
            account_id VARCHAR(40) NOT NULL,
            first_name VARCHAR(64) NOT NULL,
            last_name VARCHAR(64) NOT NULL,
            date_of_birth DATE NOT NULL,
            gender VARCHAR(16) NOT NULL,
            status VARCHAR(16) NOT NULL DEFAULT 'active',
            created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            last_played_at TIMESTAMP NULL DEFAULT NULL,
            deleted_at TIMESTAMP NULL DEFAULT NULL,
            PRIMARY KEY (id),
            UNIQUE KEY ux_flux_characters_character_id (character_id),
            KEY idx_flux_characters_account_status (account_id, status, deleted_at),
            CONSTRAINT fk_flux_characters_account
                FOREIGN KEY (account_id) REFERENCES flux_accounts (account_id)
                ON UPDATE CASCADE ON DELETE RESTRICT
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]], {})
        if not characters.success then
            return characters
        end

        local sessionColumn = database:Execute([[ALTER TABLE flux_sessions
            ADD COLUMN character_id VARCHAR(32) NULL DEFAULT NULL AFTER account_id,
            ADD KEY idx_flux_sessions_character_id (character_id)]], {})
        if not sessionColumn.success then
            return sessionColumn
        end

        return database:Execute([[ALTER TABLE flux_sessions
            ADD CONSTRAINT fk_flux_sessions_character
                FOREIGN KEY (character_id) REFERENCES flux_characters (character_id)
                ON UPDATE CASCADE ON DELETE RESTRICT]], {})
    end
})
