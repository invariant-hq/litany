(* Fixture for manual-boolean-operator: positives carry the FIRE marker;
   every other line is a negative lookalike from the spec plus one
   adversarial extra. Every fix cell is Unsafe, so the .fixed golden's
   bytes equal this file's — --fix without --unsafe changes nothing. *)

let retry () = true
let compute () = false

(* All four rewrite cells. *)
let p1 found = if found then true else retry () (* FIRE *)
let p2 valid = if valid then compute () else false (* FIRE *)
let p3 c t = if c then t else true (* FIRE *)
let p4 c t = if c then false else t (* FIRE *)

(* Argument position: the parenthesized if's location includes the
   parentheses, and the operator replacement is not self-delimiting —
   the fix restores the pair (pinned by the unsafe golden). *)
let p5 found = string_of_bool (if found then true else retry ()) (* FIRE *)

(* Trailing-open operand: the if is the unparenthesized right operand of
   an infix operator. The bare rewrite would re-associate — `a && c || e`
   is `(a && c) || e` — so the fix adds the pair; the truth table below
   pins the semantics, and the fixture's runtest leg executes it on both
   this file and the unsafe golden. *)
let p6 a c e = a && if c then true else e (* FIRE *)
let p7 a c e = a || if c then false else e (* FIRE *)

(* A let body is not an operand: the bare rewrite, no pair added. *)
let p8 c e =
  let b (* FIRE *) = if c then true else e in
  b

(* Already parenthesized under &&: the author's pair is restored once,
   never doubled (ocamlformat would strip the pair, hence the opt-out). *)
let p9 a c e = a && (if c then true else e) (* FIRE *)
[@@ocamlformat "disable"]

let () =
  List.iter
    (fun a ->
      List.iter
        (fun c ->
          List.iter
            (fun e ->
              assert (p6 a c e = (a && (c || e)));
              assert (p7 a c e = (a || ((not c) && e)));
              assert (p8 c e = (c || e));
              assert (p9 a c e = (a && (c || e))))
            [ true; false ])
        [ true; false ])
    [ true; false ]

(* negative: two-literal branches are redundant-if-bool's *)
let n1 c = if c then true else false

(* negative: a literal condition is suspicious-literal-condition's *)
let n2 = if true then true else retry ()

(* negative: equal literals in both branches — degenerate *)
let n3 c = if c then true else true

(* negative: no literal branch *)
let n4 c f g = if c then f () else g ()

(* negative: integer literals are not booleans *)
let n5 c = if c then 1 else 0

(* negative: user constructors, not the predefined booleans *)
type t = True | False

let n6 c = if c then True else False

(* negative (adversarial extra): polymorphic-variant lookalikes *)
let n7 c = if c then `True else `False

(* negative: else-if ladders. The outer if's surviving branch is another
   if, and the last rung is the else branch of an enclosing if — the
   operator rewrite would leave the ladder standing, one rung respelled. *)
let ladder i n s =
  if i = n then true else if s.[i] = ' ' then false else retry ()

(* negative: a surviving match, let, sequence, or raise is control flow,
   not an operand. *)
let n8 c o = if c then true else match o with Some b -> b | None -> false
let n9 c = if c then false else let v = compute () in v
let n10 c = if c then true else (ignore (compute ()); retry ())
let n11 c = if c then true else raise Not_found

(* A fix-site scope that shadows a spliced operator:
   the operator rewrites are Unsafe, so --fix leaves the line alone. *)
let cor02 c t =
  let ( || ) a _ = a in
  if c then true (* FIRE *) else t || false

(* A negated cell folds into a condition that already negates: never
   [not (not c)], and [a = b] for [not (a <> b)], [a == b] for
   [not (a != b)] — the same functions, nan included. The assertions
   below run on this file and on the unsafe golden. *)
let p10 c t = if not c then false else t (* FIRE *)
let p11 a b t = if a <> b then t else true (* FIRE *)
let p12 (a : float) b t = if a <> b then t else true (* FIRE *)
let p13 a b t = if a != b then false else t (* FIRE *)

let () =
  let bools = [ true; false ] in
  let floats = [ (nan, nan); (1., 1.); (0., -0.); (1., 2.); (nan, 1.) ] in
  List.iter
    (fun t ->
      List.iter (fun c -> assert (p10 c t = (c && t))) bools;
      List.iter
        (fun (a, b) ->
          assert (p11 a b t = (a = b || t));
          assert (p12 a b t = (a = b || t)))
        floats;
      let r = ref 0 in
      List.iter
        (fun (a, b) -> assert (p13 a b t = (a == b && t)))
        [ (r, r); (r, ref 0) ])
    bools

(* negative: a diverging arm is control flow, not an operand —
   [not (x >= 15) || failwith "broken"] reads as a boolean it is not. *)
let n12 x = if x >= 15 then failwith "broken" else true
let n13 c = if c then invalid_arg "c" else false
let n14 c = if c then true else exit 1
let n15 c = if c then assert false else true
