(* Fixture for suspicious-lost-backtrace: positives carry the FIRE marker;
   every other binding is a negative lookalike from the spec plus
   adversarial extras. *)

let log_error e = prerr_endline (Printexc.to_string e)
let cleanup () = ()
let restore () = ()
let m = Mutex.create ()

(* The classic: logging between catch and reraise. *)
let p1 f =
  try f ()
  with e ->
    log_error e;
    raise e (* FIRE *)

(* Cleanup-then-reraise through a function that can catch inside. *)
let p2 f =
  try f ()
  with e ->
    cleanup ();
    Mutex.unlock m;
    raise e (* FIRE *)

(* A match exception arm. *)
let p3 job =
  match job () with
  | v -> v
  | exception e ->
      cleanup ();
      raise e (* FIRE *)

(* A let spine. *)
let p4 f =
  try f ()
  with e ->
    let () = restore () in
    raise e (* FIRE *)

(* The sharpest form: a caught raise inside the work still rewrites the
   buffer the reraise preserves. *)
let p5 f g =
  try f ()
  with e ->
    (try g () with _ -> ());
    raise e (* FIRE *)

(* negative: the bare reraise is already backtrace-preserving *)
let n1 f = try f () with e -> raise e

(* negative: the remedy — capture first, raise_with_backtrace last *)
let n2 f =
  try f ()
  with e ->
    let bt = Printexc.get_raw_backtrace () in
    cleanup ();
    Printexc.raise_with_backtrace e bt

(* negative: a different (wrapped) exception is a fresh raise site *)
exception Wrapped of exn

let n3 f =
  try f ()
  with e ->
    log_error e;
    raise (Wrapped e)

(* negative: raise_notrace is an explicit discard *)
let n4 f =
  try f ()
  with e ->
    log_error e;
    raise_notrace e

(* negative (adversarial): a shadowed raise resolves locally *)
let n5 my_raise f =
  let raise = my_raise in
  try f ()
  with e ->
    log_error e;
    raise e

(* negative: no bound exception variable — a fresh raise, not a reraise *)
let n6 f =
  try f ()
  with Failure msg ->
    cleanup ();
    raise (Failure msg)

(* negative: the if-guarded reraise is outside the v1 spine (recorded
   false negative) *)
let retriable _ = false
let n7 f = try f () with e -> if retriable e then 0 else raise e

(* negative: a guarded handler is clean in v1 *)
let n8 p f =
  try f ()
  with e when p e ->
    log_error e;
    raise e

(* negative (adversarial extra): re-raising a different bound exception *)
let n9 e2 f =
  try f ()
  with e ->
    log_error e;
    raise e2

(* negative: every statement is a primitive that cannot catch inside —
   a raise in it escapes instead of rewriting the buffer *)
type gate = { fd : Unix.file_descr; lock : Mutex.t; mutable busy : bool }

let n10 f =
  try f ()
  with e ->
    Mutex.unlock m;
    raise e

let n11 g f =
  match f () with
  | v -> v
  | exception e ->
      g.busy <- false;
      Unix.close g.fd;
      Mutex.unlock g.lock;
      raise e

let n12 count f =
  try f ()
  with e ->
    decr count;
    raise e

(* close_out_noerr is two [try … with _ -> ()]: the hidden caught raise
   itself, never on the allowlist (mosaic frame_dump.ml's shape). *)
let p6 oc f =
  try f ()
  with e ->
    close_out_noerr oc;
    raise e (* FIRE *)

(* An allowlisted primitive on a computed operand runs that code first. *)
let fd_of () = Unix.stdin

let p7 f =
  try f ()
  with e ->
    Unix.close (fd_of ());
    raise e (* FIRE *)

(* negative: an [external] (Sys.remove), an allocation of plain operands
   ([state := Failed e]: raven lz_bytesrw.ml, the compiler's
   lazy_backtrack.ml), and [ignore] of an inert call run no OCaml code
   that could catch *)
type state = Running | Failed of exn

let n13 path f =
  try f ()
  with e ->
    Sys.remove path;
    raise e

let n14 st f =
  try f ()
  with e ->
    st := Failed e;
    raise e

let n15 r f =
  match f () with
  | v -> v
  | exception e ->
      ignore (Sys.opaque_identity (r, e));
      raise e

(* An [external] that applies its function argument runs arbitrary code;
   so may one handed a closure. *)
let p8 f =
  try f ()
  with e ->
    log_error @@ e;
    raise e (* FIRE *)

let p9 f =
  try f ()
  with e ->
    ignore (log_error e);
    raise e (* FIRE *)

let p10 f =
  try f ()
  with e ->
    Sys.opaque_identity log_error e;
    raise e (* FIRE *)

let p11 l f =
  try f ()
  with e ->
    Lazy.force l;
    raise e (* FIRE *)
