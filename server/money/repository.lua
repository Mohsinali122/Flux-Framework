Flux.MoneyRepository = Flux.Repository:Create('money')

local Repository = Flux.MoneyRepository

local balanceColumns = {
    cash = 'cash',
    bank = 'bank'
}

function Repository:FindByCharacterId(characterId)
    return self:single([[SELECT character_id, cash, bank, created_at, updated_at
        FROM flux_character_money
        WHERE character_id = ?
        LIMIT 1]], { characterId })
end

function Repository:EnsureAccountForCharacter(characterId, cash, bank)
    return self.database:Execute([[INSERT INTO flux_character_money
        (character_id, cash, bank)
        VALUES (?, ?, ?)
        ON DUPLICATE KEY UPDATE character_id = VALUES(character_id)]], {
        characterId,
        cash,
        bank
    })
end

function Repository:ApplyTransaction(transaction)
    local column = balanceColumns[transaction.moneyType]
    if not column then
        return {
            success = false,
            error = Flux.CreateMoneyError('INVALID_MONEY_TYPE', 'Money transaction has an unsupported money type.')
        }
    end

    return self:transaction({
        {
            query = ('UPDATE flux_character_money SET %s = ?, updated_at = CURRENT_TIMESTAMP WHERE character_id = ?'):format(column),
            values = { transaction.balanceAfter, transaction.characterId }
        },
        {
            query = [[INSERT INTO flux_money_transactions
                (transaction_id, character_id, money_type, operation, amount, balance_before, balance_after, reason)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)]],
            values = {
                transaction.transactionId,
                transaction.characterId,
                transaction.moneyType,
                transaction.operation,
                transaction.amount,
                transaction.balanceBefore,
                transaction.balanceAfter,
                transaction.reason
            }
        }
    })
end
