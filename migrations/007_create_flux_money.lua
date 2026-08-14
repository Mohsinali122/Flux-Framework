Flux.Migrations:Register({
    version = 7,
    name = 'create_flux_money',
    checksum = 'stage8-007-create-flux-money',
    up = function(database)
        local moneyTable = database:Execute([[CREATE TABLE IF NOT EXISTS flux_character_money (
            id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
            character_id VARCHAR(32) NOT NULL,
            cash BIGINT UNSIGNED NOT NULL DEFAULT 0,
            bank BIGINT UNSIGNED NOT NULL DEFAULT 0,
            created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            PRIMARY KEY (id),
            UNIQUE KEY ux_flux_character_money_character_id (character_id),
            CONSTRAINT fk_flux_character_money_character
                FOREIGN KEY (character_id) REFERENCES flux_characters (character_id)
                ON UPDATE CASCADE ON DELETE RESTRICT
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]], {})
        if not moneyTable.success then
            return moneyTable
        end

        return database:Execute([[CREATE TABLE IF NOT EXISTS flux_money_transactions (
            id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
            transaction_id VARCHAR(32) NOT NULL,
            character_id VARCHAR(32) NOT NULL,
            money_type VARCHAR(16) NOT NULL,
            operation VARCHAR(16) NOT NULL,
            amount BIGINT UNSIGNED NOT NULL,
            balance_before BIGINT UNSIGNED NOT NULL,
            balance_after BIGINT UNSIGNED NOT NULL,
            reason VARCHAR(128) NOT NULL,
            created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            PRIMARY KEY (id),
            UNIQUE KEY ux_flux_money_transactions_transaction_id (transaction_id),
            KEY ix_flux_money_transactions_character_id (character_id),
            KEY ix_flux_money_transactions_money_type (money_type),
            KEY ix_flux_money_transactions_created_at (created_at),
            CONSTRAINT fk_flux_money_transactions_character
                FOREIGN KEY (character_id) REFERENCES flux_characters (character_id)
                ON UPDATE CASCADE ON DELETE RESTRICT
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]], {})
    end
})

Flux.Logger:Debug('Migration', 'Stage 8 migration definition 007 confirmed.')
