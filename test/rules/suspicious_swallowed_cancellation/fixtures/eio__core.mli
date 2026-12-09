(* The shape of Eio 1.6's [eio.core] library (library name [eio__core]):
   a hand-written interface that declares the scheduler-facing modules
   in one compilation unit, [Eio__core] — so [Eio.Cancel.Cancelled] and
   [Eio.Fiber.yield] are declared there, not in a unit named [Eio].
   Nothing here runs; the fixture only compiles. *)

module Cancel : sig
  exception Cancelled of exn
end

module Fiber : sig
  val yield : unit -> unit
end
