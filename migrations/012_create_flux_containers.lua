Flux.Migrations:Register({
    version = 12,
    name = 'create_flux_containers',
    checksum = 'stage16-012-create-flux-containers',
    up = function(database)
        local containers = database:Execute([[CREATE TABLE IF NOT EXISTS flux_containers (
            id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
            container_id VARCHAR(40) NOT NULL,
            container_type VARCHAR(32) NOT NULL,
            name VARCHAR(64) NULL,
            label VARCHAR(128) NULL,
            owner_type VARCHAR(32) NULL,
            owner_id VARCHAR(64) NULL,
            slots INT UNSIGNED NOT NULL,
            max_weight INT UNSIGNED NOT NULL,
            metadata LONGTEXT NULL,
            persistent TINYINT(1) NOT NULL DEFAULT 1,
            created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            PRIMARY KEY (id),
            UNIQUE KEY ux_flux_containers_container_id (container_id),
            KEY ix_flux_containers_type (container_type),
            KEY ix_flux_containers_owner (owner_type, owner_id),
            CONSTRAINT chk_flux_containers_slots CHECK (slots >= 1),
            CONSTRAINT chk_flux_containers_max_weight CHECK (max_weight >= 0)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]], {})
        if not containers.success then
            return containers
        end

        return database:Execute([[CREATE TABLE IF NOT EXISTS flux_container_inventory (
            id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
            inventory_item_id VARCHAR(32) NOT NULL,
            container_id VARCHAR(40) NOT NULL,
            slot INT UNSIGNED NOT NULL,
            item_name VARCHAR(64) NOT NULL,
            amount INT UNSIGNED NOT NULL DEFAULT 1,
            metadata LONGTEXT NULL,
            created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            PRIMARY KEY (id),
            UNIQUE KEY ux_flux_container_inventory_item_id (inventory_item_id),
            UNIQUE KEY ux_flux_container_inventory_slot (container_id, slot),
            KEY ix_flux_container_inventory_container (container_id),
            KEY ix_flux_container_inventory_item_name (item_name),
            CONSTRAINT chk_flux_container_inventory_slot CHECK (slot >= 1),
            CONSTRAINT chk_flux_container_inventory_amount CHECK (amount > 0),
            CONSTRAINT fk_flux_container_inventory_container
                FOREIGN KEY (container_id) REFERENCES flux_containers (container_id)
                ON UPDATE CASCADE ON DELETE CASCADE
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]], {})
    end
})
