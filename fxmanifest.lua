fx_version 'cerulean'
game 'gta5'
lua54 'yes'

author 'Flux Framework'
description 'Flux Framework core with account, session, character, player runtime, state, money, jobs, permissions, groups, events, callbacks, items, inventory, usable items, and container foundations.'
version '0.16.0-alpha'

dependency 'oxmysql'

shared_scripts {
    'config/config.lua',
    'shared/constants.lua',
    'shared/version.lua',
    'shared/init.lua'
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/logger.lua',
    'server/modules.lua',
    'server/services.lua',
    'server/dependencies.lua',
    'server/health.lua',
    'server/events/errors.lua',
    'server/events/service.lua',
    'server/events/callbacks.lua',
    'server/database/errors.lua',
    'server/database/service.lua',
    'server/database/migrations.lua',
    'server/database/repository.lua',
    'migrations/001_create_flux_migrations.lua',
    'migrations/002_create_flux_system_meta.lua',
    'migrations/003_create_flux_accounts.lua',
    'migrations/004_create_flux_sessions.lua',
    'migrations/005_create_flux_characters.lua',
    'migrations/006_create_flux_character_state.lua',
    'migrations/007_create_flux_money.lua',
    'migrations/008_create_flux_jobs.lua',
    'migrations/009_create_flux_permissions.lua',
    'migrations/010_create_flux_groups.lua',
    'migrations/011_create_flux_inventory.lua',
    'migrations/012_create_flux_containers.lua',
    'server/money/errors.lua',
    'server/money/repository.lua',
    'server/money/service.lua',
    'server/jobs/errors.lua',
    'server/jobs/repository.lua',
    'server/jobs/service.lua',
    'server/permissions/errors.lua',
    'server/permissions/repository.lua',
    'server/permissions/service.lua',
    'server/groups/errors.lua',
    'server/groups/repository.lua',
    'server/groups/service.lua',
    'server/items/errors.lua',
    'server/items/service.lua',
    'server/inventory/errors.lua',
    'server/inventory/repository.lua',
    'server/inventory/service.lua',
    'server/items/use_errors.lua',
    'server/items/use_service.lua',
    'server/containers/errors.lua',
    'server/containers/repository.lua',
    'server/containers/service.lua',
    'server/identifiers/errors.lua',
    'server/identifiers/service.lua',
    'server/accounts/errors.lua',
    'server/accounts/repository.lua',
    'server/accounts/service.lua',
    'server/sessions/errors.lua',
    'server/sessions/repository.lua',
    'server/sessions/service.lua',
    'server/characters/errors.lua',
    'server/characters/repository.lua',
    'server/characters/service.lua',
    'server/players/errors.lua',
    'server/players/object.lua',
    'server/players/repository.lua',
    'server/players/state_errors.lua',
    'server/players/state_repository.lua',
    'server/players/state_service.lua',
    'server/players/service.lua',
    'server/characters/network.lua',
    'server/bootstrap.lua',
    'server/main.lua'
}

client_scripts {
    'client/bootstrap.lua',
    'client/callbacks.lua',
    'client/main.lua'
}
