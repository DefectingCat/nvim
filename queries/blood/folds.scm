; Every bracketed part that spans lines folds, from the line with its opening bracket: an item's name
; stays visible under its attributes. So does a doc comment of two or more lines.
(_ "{" @fold "}" @fold)
(_ "[" @fold "]" @fold)
(_ "(" @fold ")" @fold)
(doc_comment)+ @fold
