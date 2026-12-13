; extends

; gcc prefers the injected language at the cursor. A host comment would
; leave the Go actions on the same line active.
((text) @_host
  (#set! @_host bo.commentstring "{{/* %s */}}"))
