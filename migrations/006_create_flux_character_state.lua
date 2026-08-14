Flux.Migrations:Register({
    version = 6,
    name = 'create_flux_character_state',
    checksum = 'stage7-006-create-flux-character-state',
    up = function(database)
        return database:Execute([[CREATE TABLE IF NOT EXISTS flux_character_state (
            id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
            character_id VARCHAR(32) NOT NULL,
            metadata JSON NOT NULL,
            position JSON NULL DEFAULT NULL,
            health SMALLINT UNSIGNED NOT NULL DEFAULT 200,
            armor TINYINT UNSIGNED NOT NULL DEFAULT 0,
            created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            PRIMARY KEY (id),
            UNIQUE KEY ux_flux_character_state_character_id (character_id),
            CONSTRAINT fk_flux_character_state_character
                FOREIGN KEY (character_id) REFERENCES flux_characters (character_id)
                ON UPDATE CASCADE ON DELETE RESTRICT
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]], {})
    end
})
