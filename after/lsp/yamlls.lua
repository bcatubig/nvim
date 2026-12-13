local catalog

return {
  settings = {
    yaml = {
      format = { enable = false },
      schemaStore = { enable = false },
    },
  },
  on_init = function(client)
    -- nvim-lspconfig otherwise advertises formatting even when disabled.
    client.server_capabilities.documentFormattingProvider = false

    -- Only prepare the catalog for the first YAML client. The broad action.yml
    -- match also covers unrelated configuration files. Reserve it for explicit
    -- associations, which yamlls ranks above this notification and below a
    -- document's own schema declaration.
    catalog = catalog or require('schemastore').yaml.schemas({ ignore = { 'GitHub Action' } })
    client:notify('json/schemaAssociations', catalog)
  end,
}
