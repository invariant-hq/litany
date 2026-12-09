(* Fixture for suspicious-catch-all-handler: positives carry the FIRE
   marker; every other case is a negative lookalike from the spec plus
   one adversarial extra. *)

let f () = 1
let g m = String.length m
let log e = ignore (Printexc.to_string e)
let debug = false

(* The single-case swallow. *)
let p1 = try f () with _ -> 0 (* FIRE *)

(* Wildcard among specific handlers: only the wildcard case fires. *)
let p2 = try f () with Failure m -> g m | _ -> 0 (* FIRE *)

(* The exception arm of a match — in scope. *)
let p3 = match f () with x -> x | exception _ -> 0 (* FIRE *)

(* Fires inside functor bodies. *)
module FOO (_ : sig end) = struct
  let x = try f () with _ -> 2 (* FIRE *)
end

(* negative: a specific exception *)
let n1 = try f () with Not_found -> 0

(* negative: named binder, the re-raise idiom *)
let n2 =
  try f ()
  with e ->
    log e;
    raise e

(* A named binder the body never reads swallows the same set; warning 27
   is off in the compiler's default set, so nothing else reports it. *)
let p6 = try f () with _e -> 2 (* FIRE *)
let p7 = try f () with exn -> 3 (* FIRE *)
let p8 = match f () with x -> x | exception e -> 0 (* FIRE *)

(* negative: a guarded wildcard is conditional, not a swallow-all *)
let n4 = try f () with _ when debug -> 0

(* negative: wildcard value cases are not exception handling *)
let n5 = match f () with _ -> 0

(* negative: or-patterns of specific exceptions; and the wildcard hidden
   in an or-pattern stays clean in v1 (recorded false negative —
   or-pattern wildcards are a separate rule candidate) *)
let n6 = try f () with Not_found | Failure _ -> 0
let n7 = try f () with Not_found | _ -> 0

(* negative (adversarial extra): an aliased wildcard is a named binder —
   Tpat_alias, not Tpat_any — and names at least admit re-raising *)
let n8 =
  try f ()
  with _ as e ->
    log e;
    3

(* Effect-handler cases neither block nor surface: the wildcard
   exception case still fires (the try_ view's contract, pinned). *)
type _ Effect.t += Ask : int Effect.t

let p5 h =
  try h () with _ -> 0 (* FIRE *) | effect Ask, k -> Effect.Deep.continue k 4

(* negative: a handler that does not return — a call whose declared
   result is a free type variable, or assert false — swallows nothing *)
let n9 = try f () with _ -> exit 2
let n10 = try f () with _ -> failwith "f failed"
let n11 = try f () with _ -> invalid_arg "f"

let n12 =
  try f ()
  with _ ->
    prerr_endline "fatal";
    Unix._exit 2

let n13 = match f () with x -> x | exception _ -> assert false
let die () = raise Exit
let n14 = try f () with _ -> die ()

(* An unsafe cast has a free result type too, and returns; a result
   variable a parameter mentions is an ordinary polymorphic function. *)
let p9 = try f () with _ -> Obj.magic () (* FIRE *)
let p13 = try f () with _ -> List.hd [ 0 ] (* FIRE *)
let id x = x
let p14 = try f () with _ -> id 0 (* FIRE *)

(* negative: a teardown guard — one unit-returning call, handler () *)
let close () = ()
let n15 = try close () with _ -> ()
let n16 fd = try Unix.close fd with _exn -> ()

(* A guard around more than one call, or whose handler does more than
   [()], is no teardown guard. *)
let p10 =
  try
    close ();
    close ()
  with _ -> () (* FIRE *)

let p11 = try close () with _ -> prerr_endline "close failed" (* FIRE *)

(* negative: a guarded cleanup inside a handler that re-raises the held
   exception — the protected form of suspicious-lost-backtrace's remedy *)
let n17 undo g =
  try g ()
  with exn ->
    let bt = Printexc.get_raw_backtrace () in
    (try undo () with _ -> ());
    Printexc.raise_with_backtrace exn bt

let n18 undo g =
  match g () with
  | v -> v
  | exception exn ->
      (try
         undo ();
         undo ()
       with _ -> ());
      raise exn

(* The same cleanup under a handler that does not re-raise its own
   exception still swallows. *)
let p12 undo g =
  try g ()
  with exn ->
    (try
       undo ();
       undo ()
     with _ -> ()); (* FIRE *)
    log exn;
    0
