; extends

; The text between the `{{ }}` parts of a Go template is read as the language
; the template generates. The directive names that language, from the
; template's file name; it is in lua/config/template_host.lua. A template
; of another kind gets no language, and its text stays plain.
;
; All the text of a template is read as one document, so that what a `{{ }}`
; part interrupts carries on after it.
((text) @injection.content
  (#set-lang-from-template-name!)
  (#set! injection.combined))
