Flux.Migrations:Register({
    version = 9,
    name = 'create_flux_permissions',
    checksum = 'stage10-009-create-flux-permissions',
    up = function(database)
        return database:Execute([[CREATE TABLE IF NOT EXISTS flux_character_permissions (
            id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
            character_id VARCHAR(32) NOT NULL,
            permission VARCHAR(128) NOT NULL,
            effect ENUM('allow', 'deny') NOT NULL,
            reason VARCHAR(255) NULL,
            created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            PRIMARY KEY (id),
            UNIQUE KEY ux_flux_character_permissions_character_permission (character_id, permission),
            KEY ix_flux_character_permissions_character (character_id),
            CONSTRAINT fk_flux_character_permissions_character
                FOREIGN KEY (character_id) REFERENCES flux_characters (character_id)
                ON UPDATE CASCADE ON DELETE RESTRICT
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]], {})
    end
})
