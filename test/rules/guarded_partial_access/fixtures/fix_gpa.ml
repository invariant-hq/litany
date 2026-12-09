(* Fixture for guarded-partial-access: positives carry the FIRE marker on
   the test's line; every other line is a spec negative. *)

type cfg = { timeout : int option; mutable last : int option }

let wait t = t
let forever () = 0

(* The spec's two positives: an if condition and a when guard. *)
let p1 cfg = if Option.is_some cfg.timeout (* FIRE *) then wait (Option.get cfg.timeout) else forever ()

type key = Escape | Enter

let p2 default key =
  match key with
  | Escape when Option.is_some default (* FIRE *) -> Ok (Option.get default)
  | Escape | Enter -> Error ()

(* The comparison spellings, either operand order. *)
let p3 s = if s <> None (* FIRE *) then Option.get s else 0
let p4 s = if None <> s (* FIRE *) then Option.get s else 0
let p5 s = if s <> [] (* FIRE *) then List.hd s else 0
let p6 s = if [] <> s (* FIRE *) then List.hd s else 0

(* The keyed pairs: same key, same collection. *)
let p7 k l = if List.mem_assoc k l (* FIRE *) then List.assoc k l else 0

let p8 (t : (string, int) Hashtbl.t) k =
  if Hashtbl.mem t k (* FIRE *) then Hashtbl.find t k else 0

(* Resolved functor instances. *)
module Tbl = Hashtbl.Make (Int)

let p9 (t : int Tbl.t) k = if Tbl.mem t k (* FIRE *) then 1 + Tbl.find t k else 0

(* A conjunct of a longer condition, and a && whose right operand
   extracts: one finding per test, even when both parts extract. *)
let p10 ready s = if ready && Option.is_some s (* FIRE *) then Option.get s else 0
let p11 s = Option.is_some s (* FIRE *) && Option.get s > 0

let p12 s =
  if Option.is_some s (* FIRE *) && Option.get s > 0 then Option.get s else 0

(* function cases, and the accessor nested deeper in the branch. *)
let p13 o = function
  | 0 when Option.is_some o (* FIRE *) -> [ Option.get o + 1 ]
  | _ -> []

(* A two-arm mem_assoc is not a chain. *)
let p14 k l = if List.mem_assoc k l (* FIRE *) then List.assoc k l else -1

(* The chain exclusion is mem_assoc's alone. *)
let p15 a b s =
  if a then 0 else if b then 1 else if Option.is_some s (* FIRE *) then Option.get s else 2

(* Module aliases resolve to the same identities. *)
module O = Option

let p16 s = if O.is_some s (* FIRE *) then O.get s else 0

(* A subject that is an application or a dereference. *)
let f x = if x > 0 then Some x else None
let n1 x = if Option.is_some (f x) then Option.get (f x) else 0
let n2 r = if Option.is_some !r then Option.get !r else 0

(* A path through a mutable field may change between the two reads. *)
let n3 cfg = if Option.is_some cfg.last then Option.get cfg.last else 0

(* while conditions. *)
let n4 s =
  let go = ref true in
  while s <> [] && List.hd s > 0 && !go do
    go := false
  done

(* The aggregate form has no total stdlib spelling. *)
let n5 l = if List.for_all Option.is_some l then List.map Option.get l else []

let n6 l =
  match l with
  | tokens when List.for_all Option.is_some tokens ->
      List.map (fun t -> Option.get t) tokens
  | _ -> []

(* mem_assoc as one arm of an else-if chain of three or more arms. *)
let n7 current ones tens =
  if current = "" then 0
  else if List.mem_assoc current ones then List.assoc current ones
  else if List.mem_assoc current tens then List.assoc current tens
  else -1

(* The else branch and the inverted test. *)
let n8 s = if Option.is_some s then 0 else Option.get s
let n9 s = if Option.is_none s then 0 else Option.get s

(* Different subjects, different keys. *)
let n10 a b = if Option.is_some a then Option.get b else 0

let n11 (t : (string, int) Hashtbl.t) k j =
  if Hashtbl.mem t k then Hashtbl.find t j else 0

(* A disjunct guards nothing. *)
let n12 b s = if Option.is_some s || b then Option.get s else 0

(* A rebinding of the subject's name is another subject. *)
let n13 s =
  if Option.is_some s then
    let s = None in
    Option.get s
  else 0

(* A shadowing Option module mints its own identities. *)
module Shadow = struct
  module Option = struct
    let is_some = Stdlib.Option.is_some
    let get = Stdlib.Option.get
  end

  let n14 s = if Option.is_some s then Option.get s else 0
end
