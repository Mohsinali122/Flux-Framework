Flux.Repository = Flux.Repository or {}

-- Base pattern for future repositories. It deliberately depends on Flux.Database,
-- never on oxmysql, so domain repositories remain driver-agnostic.
function Flux.Repository:Create(name)
    if type(name) ~= 'string' or name == '' then
        return nil, 'Repository name must be a non-empty string.'
    end

    return {
        name = name,
        database = Flux.Database,
        query = function(self, sql, params) return self.database:Query(sql, params) end,
        single = function(self, sql, params) return self.database:Single(sql, params) end,
        transaction = function(self, queries) return self.database:Transaction(queries) end
    }
end
