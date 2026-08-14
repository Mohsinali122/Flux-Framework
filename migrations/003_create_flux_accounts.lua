Flux.Migrations:Register({
    version = 3,
    name = 'create_flux_accounts',
    checksum = 'stage3-003-create-flux-accounts',
    up = function(database)
        local accounts = database:Execute([[CREATE TABLE IF NOT EXISTS flux_accounts (
            id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
            account_id VARCHAR(40) NOT NULL,
            status VARCHAR(16) NOT NULL DEFAULT 'active',
            first_seen_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            last_seen_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            PRIMARY KEY (id),
            UNIQUE KEY ux_flux_accounts_account_id (account_id),
            KEY idx_flux_accounts_status (status)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]], {})
        if not accounts.success then
            return accounts
        end

        return database:Execute([[CREATE TABLE IF NOT EXISTS flux_account_identifiers (
            id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
            account_id VARCHAR(40) NOT NULL,
            identifier_type VARCHAR(24) NOT NULL,
            identifier_value VARCHAR(255) NOT NULL,
            is_primary TINYINT(1) NOT NULL DEFAULT 0,
            first_seen_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            last_seen_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            PRIMARY KEY (id),
            UNIQUE KEY ux_flux_account_identifiers_type_value (identifier_type, identifier_value),
            KEY idx_flux_account_identifiers_account_id (account_id),
            CONSTRAINT fk_flux_account_identifiers_account
                FOREIGN KEY (account_id) REFERENCES flux_accounts (account_id)
                ON UPDATE CASCADE ON DELETE RESTRICT
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]], {})
    end
})
