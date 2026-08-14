Flux = Flux or {}

Flux.Config = {
    General = {
        FrameworkName = 'Flux Framework',
        Locale = 'en',
        Debug = true
    },
    Development = {
        EnableDebugLogs = true,
        ShowStartupInformation = true
    },
    Security = {
        StrictMode = false
    },
    Performance = {
        EnableProfiling = false
    },
    Dependencies = {
        Required = {},
        Optional = {}
    },
    Database = {
        enabled = true,
        driver = 'oxmysql',
        required = true,
        connectionTimeout = 10000,
        queryTimeout = 15000,
        debugQueries = false,
        slowQueryThreshold = 500,
        migrationsEnabled = true,
        autoMigrate = true,
        strictMode = true
    },
    Accounts = {
        primaryIdentifier = 'license',
        allowDuplicateConnections = false,
        autoCreateAccounts = true,
        requireActiveStatus = true,
        trackSecondaryIdentifiers = true,
        storeIpIdentifier = false,
        debugAccountLoad = false
    },
    Characters = {
        MaxCharacters = 4
    },
    Money = {
        StartingCash = 500,
        StartingBank = 5000
    },
    -- Definitions are server-owned and use exact matching only. StrictMode
    -- prevents misspelled or unregistered permission keys from granting access.
    Permissions = {
        StrictMode = true,
        Definitions = {
            ['police.duty'] = {
                description = 'Use police duty features.',
                category = 'police'
            },
            ['police.armory.basic'] = {
                description = 'Access the basic police armory.',
                category = 'police',
                requiresDuty = true
            },
            ['police.armory.advanced'] = {
                description = 'Access the advanced police armory.',
                category = 'police',
                requiresDuty = true
            },
            ['police.impound'] = {
                description = 'Use police impound features.',
                category = 'police',
                requiresDuty = true
            },
            ['police.manage_employees'] = {
                description = 'Manage police employees.',
                category = 'police'
            },
            ['admin.players.kick'] = {
                description = 'Kick players.',
                category = 'admin'
            },
            ['admin.players.ban'] = {
                description = 'Ban players.',
                category = 'admin'
            },
            ['admin.money.set'] = {
                description = 'Set player money.',
                category = 'admin'
            },
            ['admin.jobs.set'] = {
                description = 'Set player jobs.',
                category = 'admin'
            },
            ['framework.debug'] = {
                description = 'Use trusted framework debug features.',
                category = 'framework',
                internal = true
            },
            ['framework.developer'] = {
                description = 'Use trusted framework developer features.',
                category = 'framework',
                internal = true
            }
        }
    },
    -- Groups are generic core organizations. Their gameplay meaning belongs
    -- to future resources; the core validates only these allowed type names.
    Groups = {
        AllowedTypes = {
            organization = true,
            gang = true,
            company = true,
            department = true,
            crew = true
        }
    },
    -- Client callbacks are read-only integration requests. Mutations remain
    -- server-authoritative public APIs.
    Callbacks = {
        Timeout = 10000,
        RateLimit = {
            MaxRequests = 40,
            WindowMs = 10000
        }
    },
    -- Item definitions are immutable, server-owned registry data. They do
    -- not represent character ownership, inventory slots, containers, or use
    -- gameplay effects; those remain outside the registry itself.
    Items = {
        water = {
            label = 'Water',
            description = 'A bottle of water',
            weight = 500,
            stack = true,
            unique = false,
            usable = true,
            consume = true,
            consumeAmount = 1,
            category = 'consumable',
            metadata = {}
        },
        sandwich = {
            label = 'Sandwich',
            description = 'A simple sandwich',
            weight = 350,
            stack = true,
            unique = false,
            usable = true,
            consume = true,
            consumeAmount = 1,
            category = 'consumable',
            metadata = {}
        },
        bandage = {
            label = 'Bandage',
            description = 'A sterile bandage',
            weight = 100,
            stack = true,
            unique = false,
            usable = true,
            consume = true,
            consumeAmount = 1,
            category = 'medical',
            metadata = {}
        },
        radio = {
            label = 'Radio',
            description = 'A portable radio',
            weight = 750,
            stack = false,
            unique = false,
            usable = false,
            category = 'device',
            metadata = {}
        },
        phone = {
            label = 'Phone',
            description = 'A mobile phone',
            weight = 250,
            stack = false,
            unique = true,
            usable = false,
            category = 'device',
            metadata = {}
        }
    },
    Inventory = {
        MaxSlots = 40,
        MaxWeight = 30000
    },
    -- Container definitions are generic storage primitives. Gameplay resources
    -- supply ownership and access metadata; the core validates only exact,
    -- server-owned type names and capacities.
    Containers = {
        AllowedTypes = {
            stash = true,
            locker = true,
            trunk = true,
            glovebox = true,
            house = true,
            business = true,
            job = true,
            group = true,
            temporary = true,
            drop = true
        },
        AllowedOwnerTypes = {
            character = true,
            account = true,
            job = true,
            group = true,
            resource = true,
            system = true,
            none = true
        },
        MaxSlots = 200,
        MaxWeight = 1000000,
        ExclusiveViews = false
    },
    -- The registry defines job metadata only. Character ownership, primary job,
    -- grade, and duty are persisted by JobService.
    Jobs = {
        unemployed = {
            label = 'Unemployed',
            defaultDuty = false,
            grades = {
                [0] = {
                    name = 'unemployed',
                    label = 'Unemployed',
                    permissions = {}
                }
            }
        },
        -- A registry definition only: permissions are resolved server-side by
        -- Stage 10; this still adds no police gameplay, salaries, or boss UI.
        police = {
            label = 'Police',
            defaultDuty = false,
            grades = {
                [0] = {
                    name = 'recruit',
                    label = 'Recruit',
                    permissions = {
                        'police.duty',
                        'police.armory.basic'
                    }
                },
                [1] = {
                    name = 'officer',
                    label = 'Officer',
                    permissions = {
                        'police.impound'
                    }
                },
                [2] = {
                    name = 'sergeant',
                    label = 'Sergeant',
                    permissions = {
                        'police.armory.advanced',
                        'police.manage_employees'
                    }
                }
            }
        }
    },
    Players = {
        AutoSaveInterval = 120,
        StateOperationTimeout = 5000,
        ShutdownSaveTimeout = 5000
    }
}
