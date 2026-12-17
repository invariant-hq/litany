(* Fixture for manual-string-prefix: positives carry the FIRE marker;
   every other binding is a negative lookalike from the spec plus
   adversarial extras. *)

(* The standard guard: the pair is starts_with exactly (render.ml:318). *)
let p1 name = String.starts_with ~prefix:"litany." name (* FIRE *)

(* A strict guard says more than starts_with: it is kept, and only the
   comparison is replaced (suppress.ml:222). *)
let p2 name = String.length name > 7 && String.starts_with ~prefix:"litany." name (* FIRE *)

(* The negated pair under [||], the length let-bound (engine.ml:1259). *)
let magic = "LITANY01"

let p3 bytes =
  let m = String.length magic in
  if
    not (String.starts_with ~prefix:magic bytes) (* FIRE *)
  then None
  else Some m

(* [<>] under the [||] guard. *)
let p4 s = not (String.starts_with ~prefix:"HEAP" s) (* FIRE *)

(* [String.length p] written in place, String.equal, a flipped guard. *)
let p5 s prefix =
  String.starts_with ~prefix s (* FIRE *)

(* The suffix dual. *)
let p6 s = String.ends_with ~suffix:".ml" s (* FIRE *)

(* [<>] under an [&&] guard: the guard protects the comparison, which is
   replaced alone. *)
let p7 s = String.length s >= 4 && not (String.starts_with ~prefix:"HEAP" s) (* FIRE *)

(* The guarded pair in argument position: the parenthesis stays. *)
let p8 s = not (String.starts_with ~prefix:"0x" s) (* FIRE *)

(* The guard's length let-bound (mosaic reply.ml:217): strict, kept. *)
let p9 spec =
  let n = String.length spec in
  n > 4 && String.starts_with ~prefix:"rgb:" spec (* FIRE *)

(* The guard's length let-bound, standard: the pair goes. *)
let p10 s =
  let len = String.length s in
  if String.starts_with ~prefix:"HEAP" s (* FIRE *) then len else 0

(* The pair holds every use of the let-bound length: collapsing it would
   leave [m] unused, so the guard is kept (engine.ml:1292). *)
let p11 b =
  let m = String.length magic in
  String.length b >= m && String.starts_with ~prefix:magic b (* FIRE *)

(* Unsafe: no guard, the old form raised on a short string; either operand
   order. *)
let u1 s = String.starts_with ~prefix:"./" s (* FIRE *)
let u2 s = if not (String.starts_with ~prefix:"HEAP" s) then 1 else 0 (* FIRE *)
let u3 s = not (String.starts_with ~prefix:"HEAP" s) (* FIRE *)

(* Unsafe: the guard is in another expression, out of the rule's sight. *)
let u4 s = if String.length s < 4 then false else String.starts_with ~prefix:"HEAP" s (* FIRE *)

(* Unsafe: a suffix without a guard. *)
let u5 s = String.ends_with ~suffix:".ml" s (* FIRE *)

(* No fix: the comparison holds the let-bound length's only use. *)
let u6 b =
  let m = String.length magic in
  String.sub b 0 m = magic (* FIRE *)

(* A fix-site scope where [String.starts_with] is not the standard
   library's: the fix spells [Stdlib.String.starts_with]. *)
let s1 s =
  let module String = struct
    let starts_with ~prefix:_ _ = false
  end in
  String.starts_with ~prefix:"" s
  || Stdlib.String.starts_with ~prefix:"./" s (* FIRE *)

(* A shadowed [not] that the negated rewrite would write: the fix spells
   [Stdlib.not]. *)
let s2 s =
  let not b = b in
  not (Stdlib.not (String.starts_with ~prefix:"HEAP" s)) (* FIRE *)

(* A comment the rewrite would delete withholds the fix. *)
let c1 s = String.length s >= 2 (* guard *) && String.sub s 0 2 = "./" (* FIRE *)

(* negative: an offset other than 0 *)
let n1 s = String.sub s 1 3 = "abc"

(* negative: the literal's length is not the slice's *)
let n2 s = String.sub s 0 3 = "abcd"

(* negative: a length from String.index_opt (a key/value split) *)
let n3 l key =
  match String.index_opt l '=' with
  | Some i when String.sub l 0 i = key -> true
  | _ -> false

(* negative: the operand under String.trim *)
let n4 s = String.sub (String.trim s) 0 2 = "./"

(* negative: the slice under String.lowercase_ascii *)
let n5 s = String.lowercase_ascii (String.sub s 0 4) = "http"

(* negative: a byte field compared with a computed string *)
let n6 g = String.sub g 0 10 = String.make 10 '\000'

(* negative: a shadowed String.sub *)
let n7 s =
  let module String = struct
    let sub _ _ _ = ""
  end in
  String.sub s 0 2 = "./"

(* negative: physical equality *)
let n8 s = String.sub s 0 2 == "./"

(* negative: the suffix offset with another length *)
let n9 s = String.sub s (String.length s - 2) 3 = "abc"

(* negative: a length bound to anything but String.length p *)
let n10 s =
  let m = 3 in
  String.sub s 0 m = "abc"

(* negative: a shadowed comparison *)
let n11 s =
  let ( = ) _ _ = false in
  String.sub s 0 2 = "./"

(* The guard holds the only use of [s]'s let-bound length: without it [n]
   would be unused, so it is kept. *)
let l1 s =
  let n = String.length s in
  n >= 4 && String.starts_with ~prefix:"http" s (* FIRE *)
