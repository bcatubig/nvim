; extends

; The backslash of an escaped character is markup, like the asterisks around
; bold text, and is hidden where they are: in the windows that show
; documentation, `\[defaults\]` reads `[defaults]`. A Markdown buffer shows
; its text as it is, backslashes included, unless 'conceallevel' is set.
((backslash_escape) @string.escape
  (#offset! @string.escape 0 0 0 -1)
  (#set! conceal ""))
