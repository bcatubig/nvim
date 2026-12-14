-- queries/yaml/injections.scm also asks whether it is looking at a workflow
-- or at the metadata of an action, which lua/config/github_actions.lua
-- answers. Neovim reads the query whenever this config is on its runtimepath,
-- and asking unanswered is an error in every piece of YAML. So the answer is
-- loaded from here as well as from init.lua, for the same reason and in the
-- same way as the one in plugin/ansible.lua.
require('config.github_actions')
