Flux.ItemService = Flux.ItemService or {}

local ItemService = Flux.ItemService
local HealthStates = Flux.Constants.HealthStates

local MAX_NAME_LENGTH = 64
local MAX_LABEL_LENGTH = 128
local MAX_DESCRIPTION_LENGTH = 512
local MAX_CATEGORY_LENGTH = 64
local MAX_WEIGHT = 1000000
local MAX_METADATA_DEPTH = 8
local MAX_METADATA_ENTRIES = 128

local function copyValue(value)
    if type(value) ~= 'table' then
        return value
    end

    local copy = {}
    for key, nestedValue in pairs(value) do
        copy[key] = copyValue(nestedValue)
    end
    return copy
end

local function isFiniteInteger(value)
    return type(value) == 'number'
        and value == value
        and value ~= math.huge
        and value ~= -math.huge
        and value % 1 == 0
end

local function hasControlCharacters(value)
    return value:find('%c') ~= nil
end

local function normalizeCategory(value)
    if type(value) ~= 'string' then
        return nil
    end
    local category = value:lower():gsub('^%s+', ''):gsub('%s+$', '')
    if category == '' or #category > MAX_CATEGORY_LENGTH or hasControlCharacters(category)
        or not category:match('^[a-z0-9][a-z0-9_-]*$') then
        return nil
    end
    return category
end

local function copyMetadata(value, depth, seen, counter)
    if type(value) ~= 'table' or getmetatable(value) ~= nil then
        return nil, 'Metadata must be a plain table.'
    end
    if depth > MAX_METADATA_DEPTH then
        return nil, 'Metadata nesting exceeds the supported depth.'
    end
    if seen[value] then
        return nil, 'Metadata cannot contain circular table references.'
    end

    seen[value] = true
    local copy = {}
    for key, nestedValue in pairs(value) do
        counter.count = counter.count + 1
        if counter.count > MAX_METADATA_ENTRIES then
            seen[value] = nil
            return nil, 'Metadata contains too many entries.'
        end
        local keyType = type(key)
        if keyType ~= 'string' and keyType ~= 'number' then
            seen[value] = nil
            return nil, 'Metadata keys must be strings or numbers.'
        end
        local valueType = type(nestedValue)
        if valueType == 'table' then
            local nestedCopy, nestedError = copyMetadata(nestedValue, depth + 1, seen, counter)
            if not nestedCopy then
                seen[value] = nil
                return nil, nestedError
            end
            copy[key] = nestedCopy
        elseif valueType == 'string' or valueType == 'boolean' or nestedValue == nil then
            copy[key] = nestedValue
        elseif valueType == 'number' and nestedValue == nestedValue and nestedValue ~= math.huge and nestedValue ~= -math.huge then
            copy[key] = nestedValue
        else
            seen[value] = nil
            return nil, 'Metadata values must be JSON-compatible primitives or plain tables.'
        end
    end
    seen[value] = nil
    return copy
end

function ItemService:_Failure(error)
    return { success = false, error = error }
end

function ItemService:ValidateItemName(itemName)
    if type(itemName) ~= 'string'
        or itemName == ''
        or #itemName > MAX_NAME_LENGTH
        or itemName ~= itemName:lower()
        or not itemName:match('^[a-z0-9][a-z0-9_]*$') then
        return false, nil, Flux.CreateItemError('INVALID_ITEM_NAME', 'Item name must be lowercase and contain only a-z, 0-9, and underscores.')
    end
    return true, itemName
end

function ItemService:NormalizeDefinition(itemName, definition)
    local validName, normalizedName, nameError = self:ValidateItemName(itemName)
    if not validName then
        return nil, nameError
    end
    if type(definition) ~= 'table' or getmetatable(definition) ~= nil then
        return nil, Flux.CreateItemError('INVALID_ITEM_DEFINITION', 'Item definition must be a plain table.')
    end
    if definition.name ~= nil and definition.name ~= normalizedName then
        return nil, Flux.CreateItemError('INVALID_ITEM_DEFINITION', 'Item definition name must match its registry key.')
    end

    local label = definition.label
    if type(label) ~= 'string' or label == '' or #label > MAX_LABEL_LENGTH or hasControlCharacters(label) then
        return nil, Flux.CreateItemError('INVALID_ITEM_LABEL', 'Item label must be a non-empty printable string.')
    end
    local description = definition.description
    if description == nil then
        description = ''
    end
    if type(description) ~= 'string' or #description > MAX_DESCRIPTION_LENGTH or hasControlCharacters(description) then
        return nil, Flux.CreateItemError('INVALID_ITEM_DEFINITION', 'Item description must be a printable string within the supported length.')
    end
    if not isFiniteInteger(definition.weight) or definition.weight < 0 or definition.weight > MAX_WEIGHT then
        return nil, Flux.CreateItemError('INVALID_ITEM_WEIGHT', ('Item weight must be an integer from 0 to %d.'):format(MAX_WEIGHT))
    end
    if type(definition.stack) ~= 'boolean' or type(definition.unique) ~= 'boolean' then
        return nil, Flux.CreateItemError('INVALID_ITEM_DEFINITION', 'Item stack and unique fields must be booleans.')
    end
    if definition.unique and definition.stack then
        return nil, Flux.CreateItemError('INVALID_ITEM_DEFINITION', 'A unique item cannot be stackable.')
    end
    local usable = definition.usable
    if usable == nil then
        usable = false
    end
    if type(usable) ~= 'boolean' then
        return nil, Flux.CreateItemError('INVALID_ITEM_DEFINITION', 'Item usable field must be a boolean when supplied.')
    end
    local consume = definition.consume
    if consume == nil then
        consume = false
    end
    if type(consume) ~= 'boolean' then
        return nil, Flux.CreateItemError('INVALID_ITEM_DEFINITION', 'Item consume field must be a boolean when supplied.')
    end
    local consumeAmount = definition.consumeAmount
    if consumeAmount == nil then
        consumeAmount = 1
    end
    if not isFiniteInteger(consumeAmount) or consumeAmount < 1 or consumeAmount > MAX_WEIGHT then
        return nil, Flux.CreateItemError('INVALID_ITEM_DEFINITION', 'Item consumeAmount must be a positive bounded integer.')
    end

    local category = normalizeCategory(definition.category)
    if not category then
        return nil, Flux.CreateItemError('INVALID_ITEM_CATEGORY', 'Item category must be a lowercase normalized category string.')
    end
    local metadataInput = definition.metadata
    if metadataInput == nil then
        metadataInput = {}
    end
    local metadata, metadataError = copyMetadata(metadataInput, 1, {}, { count = 0 })
    if not metadata then
        return nil, Flux.CreateItemError('INVALID_METADATA', metadataError)
    end

    return {
        name = normalizedName,
        label = label,
        description = description,
        weight = definition.weight,
        stack = definition.stack,
        unique = definition.unique,
        usable = usable,
        consume = consume,
        consumeAmount = consumeAmount,
        category = category,
        metadata = metadata
    }
end

function ItemService:ValidateRegistry(registry)
    if type(registry) ~= 'table' or getmetatable(registry) ~= nil then
        return nil, Flux.CreateItemError('INVALID_REGISTRY', 'Items configuration must be a plain table registry.')
    end

    local normalized = {}
    for itemName, definition in pairs(registry) do
        local item, itemError = self:NormalizeDefinition(itemName, definition)
        if not item then
            return nil, itemError
        end
        if normalized[item.name] then
            return nil, Flux.CreateItemError('DUPLICATE_ITEM_DEFINITION', ('Duplicate item definition for "%s".'):format(item.name))
        end
        normalized[item.name] = item
    end
    if next(normalized) == nil then
        return nil, Flux.CreateItemError('INVALID_REGISTRY', 'Items configuration cannot be empty.')
    end
    return normalized
end

function ItemService:Initialize()
    local registry, registryError = self:ValidateRegistry(Flux.Config and Flux.Config.Items)
    if not registry then
        self.initialized = false
        self.items = {}
        self.categories = {}
        self.itemNames = {}
        return false, registryError
    end

    self.name = 'ItemService'
    self.items = registry
    self.categories = {}
    self.itemNames = {}
    for itemName, item in pairs(registry) do
        self.itemNames[#self.itemNames + 1] = itemName
        self.categories[item.category] = self.categories[item.category] or {}
        self.categories[item.category][#self.categories[item.category] + 1] = itemName
    end
    table.sort(self.itemNames)
    for _, itemNames in pairs(self.categories) do
        table.sort(itemNames)
    end
    self.initialized = true
    return true
end

function ItemService:_EnsureReady()
    if not self.initialized then
        return nil, self:_Failure(Flux.CreateItemError('SERVICE_UNAVAILABLE', 'Item service is not ready.'))
    end
    return true
end

function ItemService:GetItem(itemName)
    local ready, failure = self:_EnsureReady()
    if not ready then return failure end
    local validName, normalizedName, nameError = self:ValidateItemName(itemName)
    if not validName then return self:_Failure(nameError) end
    local item = self.items[normalizedName]
    if not item then
        return self:_Failure(Flux.CreateItemError('ITEM_NOT_FOUND', ('Item "%s" was not found.'):format(normalizedName)))
    end
    return { success = true, item = copyValue(item) }
end

function ItemService:GetItems()
    local ready, failure = self:_EnsureReady()
    if not ready then return failure end
    local items = {}
    for _, itemName in ipairs(self.itemNames) do
        items[#items + 1] = copyValue(self.items[itemName])
    end
    return { success = true, items = items }
end

function ItemService:Exists(itemName)
    local ready, failure = self:_EnsureReady()
    if not ready then return failure end
    local validName, normalizedName, nameError = self:ValidateItemName(itemName)
    if not validName then return self:_Failure(nameError) end
    return { success = true, exists = self.items[normalizedName] ~= nil }
end

function ItemService:GetCount()
    local ready, failure = self:_EnsureReady()
    if not ready then return failure end
    return { success = true, count = #self.itemNames }
end

function ItemService:GetByCategory(category)
    local ready, failure = self:_EnsureReady()
    if not ready then return failure end
    local normalizedCategory = normalizeCategory(category)
    if not normalizedCategory then
        return self:_Failure(Flux.CreateItemError('INVALID_ITEM_CATEGORY', 'Item category must be a lowercase normalized category string.'))
    end
    local items = {}
    for _, itemName in ipairs(self.categories[normalizedCategory] or {}) do
        items[#items + 1] = copyValue(self.items[itemName])
    end
    return { success = true, category = normalizedCategory, items = items }
end

function ItemService:GetHealth()
    if self.initialized and type(self.items) == 'table' and #self.itemNames > 0 then
        return { status = HealthStates.HEALTHY, message = ('Item service initialized with %d item(s).'):format(#self.itemNames) }
    end
    return { status = HealthStates.UNHEALTHY, message = 'Item service is unavailable.' }
end

function ItemService:Stop()
    self.items = {}
    self.categories = {}
    self.itemNames = {}
    self.initialized = false
end
