; Text objects for Vim mode: af/if (symbol, its proof or body),
; ac/ic (inductive type, its definitions), gc (comment).

(symbol_command
  (proof)? @function.inside) @function.around

(symbol_def_command
  (term_proof) @function.inside) @function.around

(inductive_command
  (inductive_def) @class.inside) @class.around

(comment)+ @comment.around
