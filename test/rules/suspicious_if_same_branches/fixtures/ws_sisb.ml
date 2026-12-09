(* Whitespace-only differences between the branches: normalization
   equates the slices. Layout is load-bearing here, so this file is
   listed in .ocamlformat-ignore. *)

let choose c x = if c then max x   1 else max x 1 (* FIRE *)

let spread c x =
  if c (* FIRE *) then min (x + 1)
    (x + 2)
  else min (x + 1) (x + 2)

(* Literal bytes are compared as written: the whitespace inside a string
   or quoted-string literal is the value, not layout. *)
let n_string wide = if wide then "a  b" else "a b"
let n_quoted wide = if wide then {|a  b|} else {|a b|}

(* A character literal holding a double quote opens no string: the
   whitespace after it is still layout. *)
let quote c = if c then String.make 1 '"' ^  "x" else String.make 1 '"' ^ "x" (* FIRE *)

let f x = x

(* A comment between [then] and the first branch marks the arm meant to
   change, exactly as one before [else] does. *)
let n_then_comment c x = if c then (* fast *) f x else f x
let n_else_comment c x = if c then f x else (* slow *) f x

(* A comment inside one branch only: a comment-only difference. *)
let n_inner_comment c x = if c then f (* fast *) x else f x
