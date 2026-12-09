(* A library's own [Option] module. Dune compiles every sibling under
   [-open Fix_mov_open_lib], whose alias [Option = Fix_mov_open_lib__Option]
   shadows [Stdlib.Option] there. *)
let value _ ~default = default
