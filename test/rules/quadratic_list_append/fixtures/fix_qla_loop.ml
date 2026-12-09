(* Fixture for quadratic-list-append's loop cell: a self-append of a list
   literal lexically inside a loop. Positives carry the FIRE marker; the
   rest are the spec's negatives. *)

let track i = i * 2
let gutter = 0

(* for and while bodies: the explicit_grid shape. *)
let p1 n =
  let tracks = ref [] in
  for i = 0 to n - 1 do
    tracks := !tracks @ [ track i ]; (* FIRE *)
    tracks := !tracks @ [ gutter ] (* FIRE *)
  done;
  !tracks

let p2 n =
  let acc = ref [] and i = ref 0 in
  while !i < n do
    acc := !acc @ [ !i; !i ]; (* FIRE *)
    incr i
  done;
  !acc

(* The function argument of an iterator. *)
let p3 xs =
  let acc = ref [] in
  List.iter (fun x -> acc := !acc @ [ x ]) xs; (* FIRE *)
  !acc

let p4 a =
  let acc = ref [] in
  Array.iteri (fun i x -> acc := List.append !acc [ (i, x) ]) a; (* FIRE *)
  !acc

let p5 (t : (int, int) Hashtbl.t) =
  let acc = ref [] in
  Hashtbl.iter (fun k _ -> acc := !acc @ [ k ]) t; (* FIRE *)
  !acc

let p6 s =
  let acc = ref [] in
  Seq.iter (fun x -> acc := !acc @ [ x ]) s; (* FIRE *)
  !acc

(* A field place: t.f <- t.f @ [e]. *)
type st = { mutable items : int list; mutable seen : int list }

let p7 st xs = List.iter (fun x -> st.items <- st.items @ [ x ]) xs (* FIRE *)

(* A closure defined inside the loop body is still inside it. *)
let p8 n =
  let acc = ref [] in
  for i = 1 to n do
    let push x = acc := !acc @ [ x ] in (* FIRE *)
    push i
  done;
  !acc

(* The same assignment outside a loop: one append per registration. *)
let registry : int list ref = ref []
let register x = registry := !registry @ [ x ]

(* The guarded form is already linear per insert: interning in
   first-seen order. *)
let n1 xs =
  let found = ref [] in
  List.iter
    (fun a -> if not (List.mem a !found) then found := !found @ [ a ])
    xs;
  !found

let n2 st xs =
  List.iter
    (fun a -> if List.mem a st.seen then () else st.seen <- st.seen @ [ a ])
    xs

(* A right operand that is not a list literal is the fold rule's business
   or none. *)
let n3 xs ys =
  let acc = ref [] in
  List.iter (fun x -> acc := !acc @ (x :: ys)) xs;
  !acc

(* Different places on the two sides. *)
let n4 xs =
  let a = ref [] and b = ref [] in
  List.iter (fun x -> a := !b @ [ x ]) xs;
  !a

(* Consing, and appending on the left of the accumulator. *)
let n5 xs =
  let acc = ref [] in
  List.iter (fun x -> acc := [ x ] @ !acc) xs;
  !acc

(* A closure only stored, outside any loop, called later. *)
let n6 () =
  let acc = ref [] in
  let push x = acc := !acc @ [ x ] in
  push 1;
  push 2;
  !acc

(* A shadowed (@) resolves elsewhere. *)
let n7 xs =
  let ( @ ) a b = List.rev_append b a in
  let acc = ref [] in
  List.iter (fun x -> acc := !acc @ [ x ]) xs;
  !acc
