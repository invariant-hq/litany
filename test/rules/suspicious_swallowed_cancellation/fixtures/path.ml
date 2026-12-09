(* One module of the wrapped [eio] library: dune compiles it as the unit
   [Eio__Path], and [Eio.Path] is an alias to it — the declarations below
   belong to [Eio__Path], never to [Eio]. *)

let read_dir path = [ path ]
let stat path = String.length path
