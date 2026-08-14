# Flux Framework

`flux-core` is the independent foundation resource for Flux Framework. It does not use or extend any external gameplay framework.

## Current release

- Version: `0.16.0-alpha`
- Build: `containers.1`
- Stage: `Alpha`
- API version: `1`
- Schema version: `12` after migration `012_create_flux_containers`

## Foundation architecture

The shared `Flux` object owns version data, central configuration, constants, lifecycle state, registries, and health data. Server-only infrastructure is initialized through an event-driven bootstrap flow:

`Resource Start -> Config -> Logger -> Registries -> Dependency Check -> Database Connection Test -> Migrations -> Services -> Rehydration -> Health -> READY`

Resources access a deliberately limited public API with:

```lua
local Flux = exports['flux-core']:GetCoreObject()

if Flux.IsReady() then
    local version = Flux.GetVersion()
end
```

Current public API: `GetVersion`, `GetConfig`, `GetState`, `IsReady`, `GetHealth`, `GetDatabaseHealth`, `GetDatabaseDiagnostics`, `GetAccountBySource`, `GetAccountId`, `IsAccountLoaded`, `GetSessionBySource`, `GetSessionId`, `GetCharacterBySource`, `GetCharacterId`, `IsCharacterSelected`, `GetCharacters`, `GetPlayer`, `GetPlayerByCharacterId`, `GetPlayerMetadata`, `IsPlayerLoaded`, `GetMoney`, `GetMoneyBalances`, `AddMoney`, `RemoveMoney`, `SetMoney`, `GetJob`, `GetJobs`, `HasJob`, `HasJobGrade`, `SetPrimaryJob`, `AddJob`, `RemoveJob`, `SetJobGrade`, `SetDuty`, `SetJobDuty`, `IsOnDuty`, `HasPermission`, `HasAnyPermission`, `HasAllPermissions`, `GetPermissions`, `GrantCharacterPermission`, `DenyCharacterPermission`, `RemoveCharacterPermissionOverride`, `GrantRuntimePermission`, `DenyRuntimePermission`, `RemoveRuntimePermission`, `GetGroup`, `GetGroups`, `HasGroup`, `HasGroupRank`, `AddPlayerToGroup`, `RemovePlayerFromGroup`, `SetGroupRank`, `SetPrimaryGroup`, `CreateGroup`, `DeleteGroup`, `GetGroupById`, `GetGroupByName`, `GetItem`, `GetItems`, `ItemExists`, `GetItemsByCategory`, `GetItemCount`, `GetInventory`, `GetInventoryItem`, `GetInventoryItemById`, `GetInventoryWeight`, `GetInventorySlotsUsed`, `CanCarryItem`, `HasItem`, `AddItem`, `RemoveItem`, `RemoveItemBySlot`, `RemoveItemById`, `MoveInventoryItem`, `CreateContainer`, `DeleteContainer`, `GetContainer`, `ContainerExists`, `GetContainersByOwner`, `GetContainerInventory`, `GetContainerItem`, `GetContainerItemById`, `GetContainerWeight`, `GetContainerSlotsUsed`, `CanContainerCarryItem`, `ContainerHasItem`, `AddItemToContainer`, `RemoveItemFromContainer`, `RemoveContainerItemBySlot`, `RemoveContainerItemById`, `MoveContainerItem`, `TransferPlayerItemToContainer`, `TransferContainerItemToPlayer`, `TransferContainerItem`, `OpenContainer`, `CloseContainer`, `IsContainerOpenBy`, `GetContainerViewers`, `RegisterUsableItem`, `UnregisterUsableItem`, `IsUsableItemRegistered`, `GetRegisteredUsableItems`, `UseItem`, `UseItemById`, `On`, `Once`, `Off`, `RegisterServerCallback`, `UnregisterServerCallback`, `GetService`, and `GetModule`.

## Implemented in phase 1

- Core foundation and lifecycle bootstrap
- Version and central configuration systems
- Structured logger with debug gating
- Dependency checker infrastructure
- Module and service registries
- Internal health status reporting
- Minimal client readiness bootstrap

## Stage 2 — Database Foundation

Flux uses `oxmysql` only through the server-side `DatabaseService`, available internally as `Flux.Database` or `Flux.Services:Get('database')`. Future repositories must use this service rather than call `MySQL` directly. Raw query methods are deliberately **not** exposed by `GetCoreObject`; external resources may read database health and diagnostics only.

The service has explicit states: `UNINITIALIZED`, `CONNECTING`, `READY`, `DEGRADED`, `FAILED`, and `STOPPED`. Every query returns a consistent result object containing `success`, `data`, `error`, and `duration`. The internal API includes `Query`, `Single`, `Scalar`, `Insert`, `Update`, `Execute`, and `Transaction`; queries must use placeholders and a parameters table. `queryTimeout` is a soft threshold because an already-running oxmysql await call cannot safely be cancelled; completed queries report `timeoutExceeded` rather than a false failure.

Migrations are Lua definitions in `migrations/`, ordered by numeric version and protected by an in-process lock. On startup Flux discovers the applied versions in `flux_migrations`, applies pending migrations only when `Database.autoMigrate` is enabled, records their execution, and updates schema metadata. A migration failure stops the sequence and degrades database/core health. Stage 2 creates only:

- `flux_migrations`
- `flux_system_meta`

No player, character, account, identity, economy, job, permission, inventory, vehicle, or gameplay tables are included.

Database diagnostics include state, driver, schema version, pending migrations, and lightweight query/transaction counters. Slow queries are logged without parameters; no credentials or connection strings are stored or logged by this resource.

## Stage 3 — Identifiers & Accounts

Stage 3 adds account authentication only. An **Account** is the persistent user record; a **Character** is intentionally not implemented; a **Source** is the temporary FiveM connection number and is kept only in a runtime mapping. Flux never stores persistent account identity against a source.

`IdentifierService` reads and normalizes server-provided identifiers once during connection. `license` is mandatory and is always the primary identifier. Discord, FiveM, Steam, XBL, Live, and `license2` may be linked as secondary identifiers; IP is diagnostic-only and is not persisted by default. Identifiers are masked in logs and are never sent to the client.

`AccountService` finds an account by the primary license, creates a new account when allowed, links newly observed secondary identifiers, updates `last_seen_at`, and maps the loaded account to its source. Accounts use both an internal numeric database key and a generated public `ACC-...` `account_id`, so neither identity nor database relationships depend on a FiveM source.

The Stage 3 migration creates only:

- `flux_accounts`
- `flux_account_identifiers`

The identifier table is normalized and has a unique `(identifier_type, identifier_value)` constraint, preventing an identifier from being linked to two accounts. Conflicts are logged and authentication is rejected; Flux never merges accounts automatically. By default, a second connection for the same account is rejected. Set `Accounts.allowDuplicateConnections = true` only when deliberate multi-connection behavior is needed; it is then allowed with a warning.

On `playerConnecting`, Flux uses a minimal deferral to validate database readiness, identifiers, and account authentication. On `playerDropped`, it updates last seen and removes the temporary mapping. After `restart flux-core`, a one-time rehydration pass resolves already-online players without creating duplicate accounts. There are no polling loops or client account-creation events.

External resources receive only safe account reads through `GetAccountBySource`, `GetAccountId`, and `IsAccountLoaded`. `GetService` intentionally withholds the database, identifier, and account services. Internal server code may use `Flux.AccountService`, `Flux.IdentifierService`, and `Flux.AccountRepository`; mutation and raw identifier APIs are never exported publicly.

## Stage 4 — Session Foundation

A Session is the persistent record of one connection between an Account and future character systems. It is separate from both `account_id` and the temporary FiveM source. After account resolution, `SessionService` creates a unique `SES-XXXXXXXXXXXX` session, persists it, and binds it to the source only in runtime memory. On drop it records `ended_at`, `last_seen_at`, and the safe disconnect reason before removing only that session's mappings.

The Stage 4 migration creates `flux_sessions`, linked to `flux_accounts` through `account_id`. An account reconnect uses the same `ACC-...` identifier but always receives a new session identifier; ended sessions are never reused. The live account/session mappings prevent duplicate sessions, while stale mappings are cleared using `GetPlayerPing` rather than database account status.

During `restart flux-core`, Flux first rehydrates live accounts and then reconciles open sessions. Exactly one open session for a live account is re-bound to the live source. Ambiguous or offline open sessions are closed with a recovery reason, and a single replacement session is created where required. This also recovers sessions left open after an unexpected shutdown. Resource stop clears runtime mappings only, so restart recovery remains authoritative.

External resources can use the safe reads `GetSessionBySource(source)` and `GetSessionId(source)`. The session service and repository remain internal; they are not returned through `GetService`. No character, player runtime, inventory, economy, job, or gameplay data is introduced by this stage.

## Stage 5 — Character Foundation

Stage 5 adds durable, account-owned characters. An **Account** identifies the user, a **Session** identifies one connection, and a **Character** identifies the persona used by a later Player Runtime stage. Characters use an internal numeric key plus a public `CHR-XXXXXXXXXXXX` identifier; neither identifier is derived from a source, account ID, or session ID.

Migration `005_create_flux_characters` creates `flux_characters` using `utf8mb4`, with first/last name, date of birth, gender, status, timestamps, and soft deletion. It also adds nullable `character_id` to `flux_sessions`. While a session is active this stores its selected character; once the session ends it remains as audit history. A new session starts with no selected character, so Flux never auto-selects the last character on reconnect.

`CharacterService` is server-authoritative. Creation requires a loaded account and an active session, validates normalized UTF-8 names, a real non-future `YYYY-MM-DD` date of birth, and whitelisted `male`/`female` gender. The server applies `Characters.MaxCharacters` (default `4`) and holds an in-process lock per account while counting and creating, preventing double-submit and limit races. Deleted characters use `status = deleted` and `deleted_at`; they are excluded from ordinary lists and are never hard-deleted.

Selection requires source → active session → loaded account ownership. One session must deselect before choosing another character. Selection persists to `flux_sessions.character_id` and updates `last_played_at`; explicit deselection clears it. On player drop Flux clears only the runtime character binding first, then ends the session and unloads the account; the ended session retains its character history. On resource restart, Account and Session rehydration run first, followed by safe character rehydration only when the persisted character is active and belongs to that session's account.

The minimal network foundation exposes server request events for list, create, select, deselect, and delete, responding through `flux:characters:result`. Every request captures and validates its source, derives the account server-side, checks the active session and ownership, validates payloads, and is rate-limited. Client requests never carry or authorize an `account_id`, and no raw repository or mutation API is exported.

External resources receive safe character reads only: `GetCharacterBySource(source)`, `GetCharacterId(source)`, `IsCharacterSelected(source)`, and `GetCharacters(source)`. Internal server code uses `Flux.CharacterService` and `Flux.CharacterRepository`.

## Stage 6 — Player Runtime Foundation

Stage 6 adds the in-memory `FluxPlayer` runtime layer only. It exists only when one live source has a loaded Account, active Session, and selected Character. The runtime maps `source`, `session_id`, and `character_id` one-to-one to the same player object and contains only account/session/character IDs, a copied identity, lifecycle state, and creation time. No Player Runtime data is persisted and no database table or migration is introduced; schema version remains `5`.

`FluxPlayer` uses `INITIALIZING`, `ACTIVE`, `DESTROYING`, and `DESTROYED` states. It exposes read methods for source, account, session, character, identity, state, and active status; identity and public snapshots are copied so callers cannot mutate the internal runtime object. Runtime creation happens immediately after a successful character selection. Runtime destruction occurs before character deselection, then session/account cleanup. Resource restart rehydrates in order: Account → Session → Character → Player Runtime, without opening a new session or selecting an unselected character.

External resources receive safe snapshots only through `GetPlayer(source)`, `GetPlayerByCharacterId(characterId)`, and `IsPlayerLoaded(source)`. `PlayerService`, its repository, and internal player objects are withheld by `GetService`. Stage 6 adds no client event that can create a runtime and never trusts account, session, or character IDs from a client.

## Stage 7 — Player State & Metadata Foundation

Stage 7 adds persistent state owned one-to-one by `character_id`. Migration `006_create_flux_character_state` creates `flux_character_state` with JSON `metadata`, nullable JSON `position`, and server-authoritative `health` and `armor` columns. No economy, job, inventory, spawn, appearance, or death-system data is introduced.

`PlayerStateService` is internal-only and initializes before `PlayerService`. During character selection or restart rehydration, the service atomically ensures a state row exists, loads and validates it, and only then allows the `FluxPlayer` runtime to become `ACTIVE`. The default state is empty metadata, no saved position, health `200`, and armor `0`.

`FluxPlayer` exposes internal metadata methods (`GetMetadata`, `SetMetadata`, `SetMetadataBulk`, `RemoveMetadata`, `GetAllMetadata`), position methods, health/armor methods, and runtime-only state methods. Metadata and runtime-state values accept only safe, bounded JSON-compatible data; unsafe/prototype-style keys, cyclic tables, metatables, functions, non-finite numbers, and oversized values are rejected. Returned tables are deep copies.

Persistent mutations are dirty-tracked and saved only through `PlayerStateService` and `PlayerStateRepository`. Saves occur before runtime destruction on deselect/drop, during a single configurable autosave loop (`Players.AutoSaveInterval`, default `120` seconds), and for dirty runtimes during resource stop. Per-character locks prevent conflicting load/save writes; a persistence failure is logged but never prevents lifecycle cleanup.

Safe public player snapshots now include metadata, position, health, armor, and runtime-only `runtimeState`. The legacy `state` field remains the Player Runtime lifecycle state for API compatibility. `GetPlayerMetadata(source, key)` returns a copied metadata value. No public setter, raw repository, or PlayerState service is exposed.

## Stage 8 â€” Money & Economy Foundation

Stage 8 adds the minimal server-authoritative money foundation, owned one-to-one by `character_id`. Migration `007_create_flux_money` creates `flux_character_money` for the current `cash` and `bank` balances, plus the append-only `flux_money_transactions` audit table. The transaction table uses public `TXN-...` identifiers, records the balance before and after each write, and remains intact when a character is soft-deleted.

`MoneyService` and `MoneyRepository` are internal only. At Player Runtime creation and restart rehydration, money is loaded after Player State and before the `FluxPlayer` becomes `ACTIVE`. A missing money row is created once with `Money.StartingCash` (`500`) and `Money.StartingBank` (`5000`); an existing row is never reset on reconnect or restart. Safe `money = { cash, bank }` copies are included in Player snapshots.

Only `cash` and `bank` exist in this stage. `AddMoney`, `RemoveMoney`, and `SetMoney` require an active runtime and derive the character only from that runtime. They validate an integer amount and a bounded printable reason, serialize operations with a per-character lock, write the balance and audit row in the same database transaction, and update the runtime cache only after that transaction succeeds. This prevents an in-process double-spend race and keeps money write-through; no money autosave or drop/deselect flush is needed.

External server resources receive safe APIs: `GetMoney(source, moneyType)`, `GetMoneyBalances(source)`, `AddMoney(source, moneyType, amount, reason)`, `RemoveMoney(source, moneyType, amount, reason)`, and `SetMoney(source, moneyType, amount, reason)`. Reads return a scalar/table copy (or `nil, error`); mutations return a copied `{ success, result }` transaction payload or `{ success = false, error }`. `MoneyService` and its repository are deliberately withheld by `GetService`.

When `Config.General.Debug` is true, temporary server-only commands are available after startup: `/fluxmoney`, `/fluxmoneyadd <cash|bank> <amount>`, `/fluxmoneyremove <cash|bank> <amount>`, and `/fluxmoneyset <cash|bank> <amount>`. They use the public API and a fixed `debug_command` reason; there are no money Net Events and clients cannot authorize a character or a money mutation.

## Stage 9 â€” Jobs Foundation

Stage 9 adds the lightweight character job foundation. Migration `008_create_flux_jobs` creates `flux_character_jobs`, where one character can own several registered jobs but exactly one is primary. The persisted row contains only the job name, grade, primary flag, duty flag, and timestamps; labels, grade names, and future fields such as salary, permissions, boss, department, and type remain runtime/config registry data.

`Config.Jobs` supplies the server registry. It currently defines only the required `unemployed` fallback and a minimal `police` definition for server-side foundation testing through grade `2` (`sergeant`). It introduces no police gameplay, salary, permission, boss menu, gang, society account, or client job system.

`JobService` initializes before `PlayerService`. Player Runtime creation and rehydration load Jobs after Player State and Money and before the runtime becomes `ACTIVE`. A character with no rows is initialized once as `unemployed`, grade `0`, primary, and off duty. Job writes are immediate database writes protected by a per-character lock; they do not require a drop/deselect flush. Removing a non-fallback primary job atomically assigns `unemployed` as the primary fallback before removal. The fallback primary itself cannot be removed.

Safe Player snapshots include `job` for the primary job and `jobs` for every owned job. Public server APIs are `GetJob`, `GetJobs`, `HasJob`, `HasJobGrade`, `SetPrimaryJob`, `AddJob`, `RemoveJob`, `SetJobGrade`, `SetDuty`, `SetJobDuty`, and `IsOnDuty`. Job services and repositories remain internal and are withheld through `GetService`; Stage 9 adds no job mutation Net Events.

When `Config.General.Debug` is true, server-only debug commands are `/fluxjob`, `/fluxjobs`, `/fluxjobadd <job> <grade>`, `/fluxjobremove <job>`, `/fluxjobgrade <job> <grade>`, `/fluxjobprimary <job>`, and `/fluxduty [on|off]`.

## Stage 10 â€” Permissions & Access Foundation

Migration `009_create_flux_permissions` creates `flux_character_permissions`, the persistent direct-override table. It has one exact permission override per character and records an `allow` or `deny` effect, optional reason, and timestamps. Permission definitions stay in `Config.Permissions.Definitions`; they are not stored in the database. Strict mode is enabled, so unknown keys and typos fail safely. Keys are normalized to lowercase and accept only `a-z`, `0-9`, `.`, `_`, and `-`; wildcard matching is intentionally absent.

`PermissionService` builds an effective O(1) runtime cache when Player Runtime is created or rehydrated, after State, Money, and Jobs but before `FluxPlayer` becomes active. It rebuilds that cache after every job add/remove/primary/grade/duty mutation and every direct or runtime override mutation. Effective snapshots are safe copies in `player.permissions`; internal mutable maps are never exposed.

Exact-key precedence is deterministic: **direct deny > direct allow > runtime deny/allow > job permission > default deny**. Job grade inheritance is explicit: a grade receives permission entries from every configured grade at or below it. Duty-sensitive definitions (`requiresDuty = true`) are effective only for the corresponding on-duty job; direct and runtime overrides remain explicit overrides. Default `unemployed` has no gameplay permissions. The test `police` registry grants grade 0 `police.duty` and basic armory, grade 1 impound, and grade 2 advanced armory plus employee management.

The public server API offers `HasPermission`, `HasAnyPermission`, `HasAllPermissions`, `GetPermissions`, direct-character grant/deny/remove functions, and runtime grant/deny/remove functions. Runtime overrides are memory-only and are cleared when Player Runtime is destroyed, on reconnect, and on resource restart. There are no permission Net Events, no client-trusted job/grade/permission values, no wildcards, no ACE replacement, and no admin UI.

When `Config.General.Debug` is true, server-only test commands are `/fluxpermissions`, `/fluxpermcheck <permission>`, `/fluxpermgrant <permission>`, `/fluxpermdeny <permission>`, `/fluxpermremove <permission>`, and `/fluxruntimeperm <permission> <allow|deny|remove>`. They reject console source `0`, call only the public API, and perform no direct SQL.

## Stage 11 â€” Groups & Organizations Foundation

Migration `010_create_flux_groups` creates the generic `flux_groups` directory and `flux_group_members` membership table. Public groups use server-generated `GRP-XXXXXXXXXXXX` identifiers rather than numeric database IDs. Group names are unique normalized names; labels are presentation data; types are validated against `Config.Groups.AllowedTypes` (`organization`, `gang`, `company`, `department`, and `crew` by default). Groups have no gameplay behavior in `flux-core`.

Characters can own zero or more persisted memberships. There is no default group: an empty `groups` snapshot and `primaryGroup = nil` are valid. Membership ranks are strictly validated integers from `0` to `32767` and represent only internal group authority—they do not grant framework permissions. A membership may be selected as the sole primary group through an atomic write. Removing a primary membership clears the primary group; Flux never invents a fallback organization. Deleting a group with members is explicitly refused.

Groups load after Permissions and before `FluxPlayer` becomes active, for both selection and resource rehydration. Player snapshots expose copied `groups` and `primaryGroup`; runtime mutation reloads copied membership state immediately after a successful write. Resource stop/drop cleanup releases only runtime mappings—persistent groups and memberships remain untouched. No group permissions, group gameplay, Net Events, or client-trusted membership mutations are included.

Public server APIs are `GetGroup`, `GetGroups`, `HasGroup`, `HasGroupRank`, `AddPlayerToGroup`, `RemovePlayerFromGroup`, `SetGroupRank`, `SetPrimaryGroup`, `CreateGroup`, `DeleteGroup`, `GetGroupById`, and `GetGroupByName`. Group services and repositories remain internal through `GetService`.

When `Config.General.Debug` is true, temporary server-only test commands are `/fluxgroups`, `/fluxgroup`, `/fluxgroupcreate <name> <label> <type>`, `/fluxgroupdelete <group>`, `/fluxgroupadd <group> <rank>`, `/fluxgroupremove <group>`, `/fluxgrouprank <group> <rank>`, and `/fluxgroupprimary <group>`. They reject console source `0`, call public APIs only, and contain no SQL.

## Stage 12 — Events, Callbacks & Resource API Foundation

Stage 12 adds no database migration; schema remains `10`. `EventService` is a server-only listener bus with isolated handlers, unique listener identifiers, one-shot listeners, safe removal, copied payloads, and safe listener iteration. Official names are centralized in `Flux.Events`: account/session/character/player lifecycle events, `flux:money:changed`, job add/remove/grade/primary/duty events, `flux:permissions:changed`, and group membership/rank/primary events.

Lifecycle events are emitted only after the corresponding successful state transition. A selected character emits only after its State, Money, Jobs, Permissions, Groups, and active Player Runtime are ready; the order is `CHARACTER_SELECTED` then `PLAYER_LOADED`. Runtime destruction emits `PLAYER_UNLOADED` before character deselection emits `CHARACTER_DESELECTED`. Money, job, permission, and group changes emit only after persistence and runtime snapshots have been updated. Payloads are copied data snapshots, never services, database rows, or mutable `FluxPlayer` objects.

External server resources use `exports['flux-core']:GetCoreObject()` for the existing API plus `On`, `Once`, `Off`, `RegisterServerCallback`, and `UnregisterServerCallback`. Explicit exports are available for safe player, money, job, permission, group reads and documented money mutation methods; no internal service object is exported.

```lua
local Flux = exports['flux-core']:GetCoreObject()
local listenerId = Flux.On(Flux.Events.PLAYER_LOADED, function(payload)
    print(payload.characterId)
end)

Flux.RegisterServerCallback('my-resource:getStatus', function(source)
    return { success = true, data = { loaded = Flux.IsPlayerLoaded(source) } }
end)
```

Client callback transport uses only `Flux.TriggerCallback(name, callback, ...)` for registered, read-only callbacks. Built-ins are `flux:getPlayer`, `flux:getMoney`, `flux:getJob`, `flux:getJobs`, `flux:getGroups`, and `flux:getPermissions`. The server gets the actual FiveM source, validates names and structured results, replies only to that source, rate-limits requests through `Callbacks.RateLimit`, and never offers client mutation callbacks or arbitrary event dispatch. Callback timeout defaults to `10000` ms.

With `Config.General.Debug` enabled, `/fluxevents` prints official listener counts and `/fluxcallbacktest` runs `flux:getPlayer` for the invoking player. Both reject console source `0`. No events or callbacks grant client authority to mutate Money, Jobs, Permissions, or Groups.

## Stage 13 — Items Foundation

Stage 13 introduces the immutable, server-owned item-definition registry only. It does **not** introduce an inventory system: there are no character item records, slots, containers, stashes, drops, shops, crafting, weapon storage, item-use effects, or item mutation APIs. The registry answers only which item definitions exist.

`Config.Items` provides definitions for the current test registry: `water`, `sandwich`, `bandage`, `radio`, and `phone`. Each normalized definition contains `name`, `label`, `description`, `weight`, `stack`, `unique`, `usable`, `consume`, `consumeAmount`, `category`, and a copied `metadata` table. Names are exact lowercase `a-z`, `0-9`, and underscore identifiers; categories are lowercase normalized identifiers; labels and descriptions must be printable; weight is a non-negative bounded integer; metadata is a bounded plain JSON-compatible table. `unique = true` and `stack = true` is rejected. Invalid or duplicate-normalized definitions fail startup instead of leaving a partial registry.

Safe public server APIs are `GetItem(itemName)`, `GetItems()`, `ItemExists(itemName)`, `GetItemsByCategory(category)`, and `GetItemCount()`. All item values are defensive copies. Matching read-only exports are available for the first four APIs plus `GetItemCount`; `ItemService` itself is withheld through `GetService`, and there is no `RegisterItem`, `RemoveItem`, or `UpdateItem` runtime API.

The Stage 12 callback layer adds read-only `flux:getItem`, `flux:getItems`, and `flux:getItemsByCategory` callbacks. These use the existing source validation, transport, timeout, and rate-limit rules. Stage 13 adds no item events because definitions cannot change at runtime, and adds no Net Events.

When `Config.General.Debug` is true, `/fluxitem <name>`, `/fluxitems`, and `/fluxitemcategory <category>` print deterministic alphabetically ordered registry data. They are read-only and may be run safely from the server console or in-game chat.

## Stage 14 — Inventory Foundation

Stage 14 adds the character-owned inventory runtime and its write-through persistence. Migration `011_create_flux_inventory` creates `flux_character_inventory`; every row has a server-generated `INV-XXXXXXXXXXXX` identifier, belongs to one character, has one unique slot, and stores only the item name, amount, and metadata required to restore ownership. The inventory is loaded after State, Money, Jobs, Permissions, and Groups but before `FluxPlayer` becomes active. A Player snapshot now includes copied `inventory`, `inventoryWeight`, and `inventorySlotsUsed` values.

`Config.Inventory` defines `MaxSlots = 40` and `MaxWeight = 30000` grams. Slot allocation is deterministic: compatible stacks use the lowest existing slot; otherwise the lowest free slot is chosen. Registry items always provide the effective label, weight, stacking, and unique rules. Stackable items combine only when their JSON-compatible metadata is deeply equivalent. Non-stackable and unique items always persist as one row with amount `1`; adding several creates several rows atomically. Weight and all required slots are checked before a mutation, so multi-item additions and insufficient removals cannot partially apply.

Public server APIs are `GetInventory(source)`, `GetInventoryItem(source, slot)`, `GetInventoryItemById(source, inventoryItemId)`, `GetInventoryWeight(source)`, `GetInventorySlotsUsed(source)`, `GetItemCount(source, itemName, metadata)`, `HasItem(source, itemName, amount, metadata)`, `CanCarryItem(source, itemName, amount, metadata)`, `AddItem(source, itemName, amount, metadata, slot, reason)`, `RemoveItem(source, itemName, amount, metadata, reason)`, `RemoveItemBySlot(source, slot, amount, reason)`, `RemoveItemById(source, inventoryItemId, amount, reason)`, and `MoveInventoryItem(source, fromSlot, toSlot)`. The Stage 13 zero-argument `GetItemCount()` remains the registry-count compatibility form. All values and results are defensive copies; `InventoryService` is withheld from `GetService`.

Successful mutations persist before the runtime cache changes and emit only server-side Stage 12 events: `flux:inventory:itemAdded`, `flux:inventory:itemRemoved`, and `flux:inventory:itemMoved`. Read-only callbacks are `flux:getInventory`, `flux:getInventoryWeight`, `flux:getItemCount`, and `flux:hasItem`. There are no mutation callbacks or client mutation Net Events. Per-character locks serialize add, remove, and move operations; swap operations use one database transaction and preserve each inventory item ID.

With `Config.General.Debug` enabled, `/fluxinventory`, `/fluxgiveitem <item> <amount>`, `/fluxremoveitem <item> <amount>`, `/fluxmoveitem <fromSlot> <toSlot>`, `/fluxitemcount <item>`, and `/fluxhasitem <item> <amount>` exercise the same server APIs used by trusted resources. They are test wrappers only and do not add shops, stashes, vehicle inventories, containers, crafting, drops, usable-item gameplay, weapon systems, or UI.

## Stage 15 — Usable Items Foundation

Stage 15 adds a runtime-only, server-authoritative handler registry for item definitions marked `usable = true`. It adds no migration and keeps Schema `11`; handler registrations are discarded on resource stop and must be registered again by trusted server resources. Item definitions now normalize optional `consume` (default `false`) and `consumeAmount` (default `1`) fields. The built-in test registry marks `water`, `sandwich`, and `bandage` usable and consuming one item; their debug handlers only log execution and intentionally do not implement health, hunger, thirst, phone, radio, weapon, or gameplay behavior.

Trusted server resources may register exactly one handler per usable registry item:

```lua
Flux.RegisterUsableItem('water', function(context)
    -- context is a defensive snapshot, never a FluxPlayer or repository.
    return { success = true }
end)
```

Use the same server API from trusted code with `Flux.UseItem(source, slot)` or `Flux.UseItemById(source, inventoryItemId)`. A handler receives copied source, account, session, character, inventory item, and item-definition data. It may return `true`, `false`, `{ success = true }`, or `{ success = true, consume = boolean, consumeAmount = integer }`. Handlers run under `xpcall`; exceptions and rejections leave inventory unchanged. After a successful handler, configured or validated override consumption uses `InventoryService:RemoveItemById` with the immutable inventory item ID, so it is write-through, item-specific, and happens only once after success.

`UsableItemService` keeps a use lock per `characterId + inventoryItemId`. The use lock is acquired before extension handler execution; the Inventory character lock is acquired only afterward for final consumption, and Inventory never calls the usable service. This one-way order prevents duplicate clicks and lock cycles. Safe events are `flux:item:useStarted`, `flux:item:used`, and `flux:item:useFailed`; callbacks remain read-only and no client mutation Net Event exists.

Public APIs/exports are `RegisterUsableItem`, `UnregisterUsableItem`, `IsUsableItemRegistered`, `GetRegisteredUsableItems`, `UseItem`, and `UseItemById`. Errors use `FLX-USE-001` through `FLX-USE-016`, covering source/runtime/item/handler/slot/concurrency/consumption/service validation. `UsableItemService` itself remains hidden from `GetService`.

With `Config.General.Debug` enabled, `/fluxusableitems`, `/fluxuseitem <slot>`, and `/fluxuseitemid <INV-...>` call those production APIs. There are still no shops, crafting, stashes, UI, weapon systems, phone/radio gameplay, or client-controlled item mutation endpoints.

## Stage 16 — Shared Inventories / Containers Foundation

Stage 16 adds a generic, server-authoritative storage layer, not UI or gameplay. Migration `012_create_flux_containers` adds persistent container definitions and `flux_container_inventory`; inventory rows retain the existing `INV-XXXXXXXXXXXX` format and all Stage 14 item, stacking, metadata, weight, and unique-item rules.

`ContainerService` lazy-loads individual containers and exposes copied server APIs for create/delete, reads, mutations, transfers, and runtime open-state. Player/container and container/container transfers use deterministic `player:CHR-...` / `container:CNT-...` locks plus one database transaction before either runtime cache changes. There are no container mutation Net Events or callbacks.

Container access defaults to denial except matching character/account/job/group ownership or explicit `metadata.public` / `metadata.access`; a declared `metadata.requiredPermission` uses the existing permission service. Player snapshots contain only `openContainerId`, never external contents. Persistent containers survive restarts, while non-persistent containers are deliberately deleted only on a controlled resource shutdown. Debug commands are `/fluxcontainercreate`, `/fluxcontainerlist`, `/fluxcontainer`, `/fluxcontaineropen`, `/fluxcontainerclose`, `/fluxcontainergive`, `/fluxcontainerremove`, `/fluxcontainerinventory`, `/fluxdeposit`, `/fluxwithdraw`, and `/fluxcontainermove`.

## Intentionally deferred

No character selector UI/NUI, spawn system, appearance, inventory UI, shops, crafting, weapon systems, phone/radio gameplay, vehicles, housing, admin/staff UI, ACE replacement, Discord roles, gang/police/company gameplay, boss menus, society accounts, death/hospital, or gameplay systems are included in this phase. Economy still excludes crypto, black money, shared/job accounts, wallets, ATM/bank UI, billing, salary, and all other economy gameplay systems.

## Server configuration

Install and configure `oxmysql` normally. Keep `mysql_connection_string` in `server.cfg` (never in Flux source), then ensure oxmysql starts before Flux:

```cfg
ensure oxmysql
ensure flux-core
```

With a valid database, startup logs report the driver, successful connection, current/pending schema versions, each applied migration (only on first run), `Database Ready`, account-service initialization, and `Flux Core Ready (READY)`. If oxmysql is absent or the connection/migration fails, Flux logs a database error and reaches `DEGRADED` or `ERROR` instead of claiming `READY`.
