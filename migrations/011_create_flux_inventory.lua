Flux.Migrations:Register({
    version = 11,
    name = 'create_flux_inventory',
    checksum = 'stage14-011-create-flux-inventory',
    up = function(database)
        return database:Execute([[CREATE TABLE IF NOT EXISTS flux_character_inventory (
            id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
            inventory_item_id VARCHAR(32) NOT NULL,
            character_id VARCHAR(32) NOT NULL,
            slot INT UNSIGNED NOT NULL,
            item_name VARCHAR(64) NOT NULL,
            amount INT UNSIGNED NOT NULL DEFAULT 1,
            metadata JSON NULL,
            created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            PRIMARY KEY (id),
            UNIQUE KEY ux_flux_character_inventory_item_id (inventory_item_id),
            UNIQUE KEY ux_flux_character_inventory_character_slot (character_id, slot),
            KEY ix_flux_character_inventory_character (character_id),
            KEY ix_flux_character_inventory_item_name (item_name),
            KEY ix_flux_character_inventory_character_item (character_id, item_name),
            CONSTRAINT chk_flux_character_inventory_slot CHECK (slot >= 1),
            CONSTRAINT chk_flux_character_inventory_amount CHECK (amount > 0),
            CONSTRAINT fk_flux_character_inventory_character
                FOREIGN KEY (character_id) REFERENCES flux_characters (character_id)
                ON UPDATE CASCADE ON DELETE RESTRICT
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]], {})
    end
})
