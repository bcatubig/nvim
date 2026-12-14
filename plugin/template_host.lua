-- The files in queries/jinja and queries/gotmpl ask for the language of a
-- template's text, which lua/config/template_host.lua names. Neovim reads
-- them whenever this config is on its runtimepath, and asking unanswered is
-- an error in every template. So the answer is loaded from here as well as
-- from init.lua, for the same reason and in the same way as the one in
-- plugin/ansible.lua.
require('config.template_host')
