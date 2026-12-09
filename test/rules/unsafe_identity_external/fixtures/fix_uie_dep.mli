(* The other side of an interface: one cast exported as an external, one
   hidden behind [val]. *)

type t

external to_int : t -> int = "%identity"
val to_int_hidden : t -> int
val v : t
