Flux.Migrations:Register({
    version = 4,
    name = 'create_flux_sessions',
    checksum = 'stage4-004-create-flux-sessions',
    up = function(database)
        return database:Execute([[CREATE TABLE IF NOT EXISTS flux_sessions (
            id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
            session_id VARCHAR(32) NOT NULL,
            account_id VARCHAR(40) NOT NULL,
            started_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            ended_at TIMESTAMP NULL DEFAULT NULL,
            last_seen_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            end_reason VARCHAR(64) NULL DEFAULT NULL,
            created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            PRIMARY KEY (id),
            UNIQUE KEY ux_flux_sessions_session_id (session_id),
            KEY idx_flux_sessions_account_active (account_id, ended_at),
            KEY idx_flux_sessions_open (ended_at),
            CONSTRAINT fk_flux_sessions_account
                FOREIGN KEY (account_id) REFERENCES flux_accounts (account_id)
                ON UPDATE CASCADE ON DELETE RESTRICT
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]], {})
    end
})
