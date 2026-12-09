(* The shape of Eio 1.6's main module (library [eio]): its own
   declarations ([traceln]) plus module aliases to units of the same
   wrapped library ([Path] is [Eio__Path]) and to the [eio.core] library
   ([Cancel] and [Fiber] are [Eio__core]'s). The stub reproduces the
   alias structure, not the code: a region test keyed on the unit name
   [Eio] alone misses every aliased operation. *)

module Cancel = Eio__core.Cancel
module Fiber = Eio__core.Fiber
module Path = Path

val traceln : string -> unit
