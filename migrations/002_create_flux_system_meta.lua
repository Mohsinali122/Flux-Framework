Flux.Migrations:Register({
    version = 2,
    name = 'create_flux_system_meta',
    checksum = 'stage2-002-create-flux-system-meta',
    up = function(database)
        return database:Execute([[CREATE TABLE IF NOT EXISTS flux_system_meta (
            meta_key VARCHAR(191) NOT NULL,
            meta_value TEXT NOT NULL,
            created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            PRIMARY KEY (meta_key)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]], {})
    end
})
