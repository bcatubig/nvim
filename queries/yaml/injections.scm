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

; An expression of GitHub Actions in a workflow or in the metadata of an
; action: "${{ … }}", in a string of any kind and in a script. The test for
; such a buffer is defined in lua/config/github_actions.lua. The parser reads
; the whole string and gives the text around an expression no highlight, so
; that text keeps the one it has as YAML or as shell.
([
  (double_quote_scalar)
  (single_quote_scalar)
  (block_scalar)
  (string_scalar)
] @injection.content
  (#github-actions-buffer?)
  (#lua-match? @injection.content "[$]{{")
  (#set! injection.language "ghactions"))

; A condition that is written without "${{ }}": `if: github.ref == 'main'`.
; Another parser reads it, and takes the key with it, which is how it knows
; that what follows is a condition. A key named `if` is one in two places,
; and only where its value is written without quotes: in a job, which is a
; key of `jobs`, and in a step, which is an item of `steps`, in a job or in a
; composite action. Anywhere else it is a name like any other (an input of an
; action under `with`), and its value stays a string, as the same words do in
; the value of another key.
((block_mapping_pair
  key: (flow_node) @_jobs
  value: (block_node
    (block_mapping
      (block_mapping_pair
        value: (block_node
          (block_mapping
            (block_mapping_pair
              key: (flow_node) @_key
              value: (flow_node
                (plain_scalar
                  (string_scalar) @_value))) @injection.content))))))
  (#github-actions-buffer?)
  (#eq? @_jobs "jobs")
  (#eq? @_key "if")
  (#not-lua-match? @_value "[$]{{")
  (#set! injection.language "gh_actions_expressions")
  (#set! injection.include-children))

((block_mapping_pair
  key: (flow_node) @_steps
  value: (block_node
    (block_sequence
      (block_sequence_item
        (block_node
          (block_mapping
            (block_mapping_pair
              key: (flow_node) @_key
              value: (flow_node
                (plain_scalar
                  (string_scalar) @_value))) @injection.content))))))
  (#github-actions-buffer?)
  (#eq? @_steps "steps")
  (#eq? @_key "if")
  (#not-lua-match? @_value "[$]{{")
  (#set! injection.language "gh_actions_expressions")
  (#set! injection.include-children))
