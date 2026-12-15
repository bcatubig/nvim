; extends

; Jinja in the strings of an Ansible file: "{{ … }}" and "{% … %}". This file
; is read for every YAML buffer, so the test for an Ansible one comes first.
; It is defined in lua/config/ansible.lua.
;
; A condition that Ansible reads as Jinja without braces (`when: x is defined`)
; is left as a string: neither Jinja parser can read a bare expression.
([
  (double_quote_scalar)
  (single_quote_scalar)
  (block_scalar)
  (string_scalar)
] @injection.content
  (#ansible-buffer?)
  (#lua-match? @injection.content "{[{%%]")
  (#set! injection.language "jinja"))
