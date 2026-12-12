; extends

; A trial: the text between the Jinja parts of a template is read as the
; language the template generates. The directive names that language, from
; the template's file name; it is in plugin/template_host.lua. A template of
; another kind gets no language, and its text stays plain.
;
; All the text of a template is read as one document, so that what a Jinja
; part interrupts carries on after it.
;
; The strings of an Ansible file are read as Jinja too
; (queries/yaml/injections.scm), so this is asked about them as well. They
; are not templates. The test for an Ansible buffer comes first and ends the
; matter there, before the directive is reached: Neovim started with
; --noplugin has no such directive, and reaching it is an error. The test is
; defined in lua/config/ansible.lua.
((content) @injection.content
  (#not-ansible-buffer?)
  (#set-lang-from-template-name!)
  (#set! injection.combined))
