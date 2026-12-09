type t = A | B

external to_int : t -> int = "%identity"

let to_int_hidden = to_int
let v = if Sys.opaque_identity true then A else B
