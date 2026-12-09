(* Stdlib.Repr names, 5.4/5.5 leg: the module exists (since 5.4) and
   declares its own comparisons. Selected by a copy rule in [dune]; 5.3
   keeps every list empty (see stdlib_repr_53.ml). *)

let equal = [ "Stdlib.Repr.equal" ]
let compare = [ "Stdlib.Repr.compare" ]
let min = [ "Stdlib.Repr.min" ]
let max = [ "Stdlib.Repr.max" ]
let phys_equal = [ "Stdlib.Repr.phys_equal" ]
