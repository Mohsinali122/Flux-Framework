Flux.Migrations:Register({
    version = 1,
    name = 'create_flux_migrations',
    checksum = 'stage2-001-create-flux-migrations',
    up = function(database)
        return database:Execute([[CREATE TABLE IF NOT EXISTS flux_migrations (
            id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
            name VARCHAR(191) NOT NULL,
            version INT UNSIGNED NOT NULL,
            checksum VARCHAR(128) NULL,
            executed_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            execution_time INT UNSIGNED NOT NULL DEFAULT 0,
            success TINYINT(1) NOT NULL DEFAULT 1,
            PRIMARY KEY (id),
            UNIQUE KEY ux_flux_migrations_version (version)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]], {})
    end
})
