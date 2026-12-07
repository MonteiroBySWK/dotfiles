; extends
; Restringe o spellcheck a comentarios e strings em Rust.
[
  (line_comment)
  (block_comment)
] @spell
(string_literal) @spell
(raw_string_literal) @spell
