Flux.Migrations:Register({
    version = 10,
    name = 'create_flux_groups',
    checksum = 'stage11-010-create-flux-groups',
    up = function(database)
        local groupsCreated = database:Execute([[CREATE TABLE IF NOT EXISTS flux_groups (
            id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
            group_id VARCHAR(32) NOT NULL,
            name VARCHAR(64) NOT NULL,
            label VARCHAR(128) NOT NULL,
            type VARCHAR(32) NOT NULL,
            metadata LONGTEXT NULL,
            created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            PRIMARY KEY (id),
            UNIQUE KEY ux_flux_groups_group_id (group_id),
            UNIQUE KEY ux_flux_groups_name (name),
            KEY ix_flux_groups_type (type)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]], {})
        if not groupsCreated.success then
            return groupsCreated
        end

        return database:Execute([[CREATE TABLE IF NOT EXISTS flux_group_members (
            id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
            group_id VARCHAR(32) NOT NULL,
            character_id VARCHAR(32) NOT NULL,
            rank SMALLINT UNSIGNED NOT NULL DEFAULT 0,
            is_primary TINYINT(1) NOT NULL DEFAULT 0,
            joined_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            PRIMARY KEY (id),
            UNIQUE KEY ux_flux_group_members_group_character (group_id, character_id),
            KEY ix_flux_group_members_character_primary (character_id, is_primary),
            CONSTRAINT fk_flux_group_members_group
                FOREIGN KEY (group_id) REFERENCES flux_groups (group_id)
                ON UPDATE CASCADE ON DELETE RESTRICT,
            CONSTRAINT fk_flux_group_members_character
                FOREIGN KEY (character_id) REFERENCES flux_characters (character_id)
                ON UPDATE CASCADE ON DELETE RESTRICT
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]], {})
    end
})
