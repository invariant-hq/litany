(* Fixture for suspicious-float-min-max: polymorphic min/max passed as a
   function at type float. *)

let errors = [| 1.; nan; 2. |]
let scores = [ 3.; nan; 1. ]
let check (_ : float) = ()

(* The fold shapes of the corpus sites: an error bound, a minimum score. *)
let p1 = Array.fold_left Float.max 0. errors (* FIRE *)
let p2 = List.fold_left Float.min infinity scores (* FIRE *)

(* Qualified, aliased, and opened spellings resolve to the same identity. *)
let p3 = Array.fold_left Float.max 0. errors (* FIRE *)

module S = Stdlib

let p4 = List.fold_left Float.min infinity scores (* FIRE *)
let p5 = Stdlib.(Array.fold_left Float.max 0. errors) (* FIRE *)

(* Any argument position, not only folds; the rewrite sits inside an
   application, so the golden proves it still parses there. *)
let p6 = List.map2 Float.max [ 1. ] [ 2. ] (* FIRE *)
let () = check (Array.fold_left Float.max 0. errors) (* FIRE *)

(* A local [Float] without [max]: [Float.max] would not resolve to the
   stdlib's, so the fix spells [Stdlib.Float.max]. *)
let p7 =
  let module Float = struct end in
  Array.fold_left Stdlib.Float.max 0. errors (* FIRE *)

(* At int, string, or any other type the result is specified. *)
let n1 = Array.fold_left max 0 [| 1; 2 |]
let n2 = List.fold_left min "" [ "a" ]

(* A direct call is the clamp: it already returns a nan [x]. *)
let n3 x = max 0. x

(* The remedy itself. *)
let n4 = Array.fold_left Float.max 0. errors

(* A shadowed max is someone else's function. *)
let n5 =
  let max (a : float) b = if a > b then a else b in
  Array.fold_left max 0. errors

(* A polymorphic helper: [max] is at ['a] where it is passed; the caller
   instantiates the helper, not [max]. *)
let biggest init l = List.fold_left max init l
let n6 = biggest 0. scores

(* A type abbreviation over float is not expanded (a recorded false
   negative). *)
type celsius = float

let n7 = Array.fold_left max (0. : celsius) [| (1. : celsius) |]

(* Labeled arguments refuse the application (a recorded false negative). *)
let n8 = ListLabels.fold_left ~f:max ~init:0. scores

(* A lambda wrapper is a direct call inside. *)
let n9 = Array.fold_left (fun acc x -> max acc x) 0. errors

(* Bound, not passed. *)
let n10 : float -> float -> float = max
