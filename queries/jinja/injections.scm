; extends

; The text between the Jinja parts of a template is read as the
; language the template generates. The directive names that language, from
; the template's file name; it is in lua/config/template_host.lua. A template
; of another kind gets no language, and its text stays plain. So do the
; strings of an Ansible file, which are read as Jinja too
; (queries/yaml/injections.scm) and are not templates.
;
; All the text of a template is read as one document, so that what a Jinja
; part interrupts carries on after it.
((content) @injection.content
  (#set-lang-from-template-name!)
  (#set! injection.combined))
