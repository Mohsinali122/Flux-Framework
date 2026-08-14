Flux.IdentifierErrors = {
    INVALID_SOURCE = 'FLX-ID-001',
    NO_LICENSE = 'FLX-ID-002',
    INVALID_IDENTIFIER = 'FLX-ID-003',
    DUPLICATE_IDENTIFIER_TYPE = 'FLX-ID-004'
}

function Flux.CreateIdentifierError(kind, message)
    return {
        code = Flux.IdentifierErrors[kind] or Flux.IdentifierErrors.INVALID_IDENTIFIER,
        type = kind,
        message = message or 'Identifier validation failed.'
    }
end
