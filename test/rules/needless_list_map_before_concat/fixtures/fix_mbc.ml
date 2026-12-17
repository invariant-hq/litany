(* Fixture for needless-list-map-before-concat: positives carry the FIRE
   marker; every other case is a negative lookalike ported from the old
   rule's conservative exclusions, plus fresh shadowing/aliasing
   adversaries. *)

let xs = [ 1; 2; 3 ]
let dup x = [ x; x ]

(* Both concatenation spellings, with named and literal functions. *)
let p1 = List.concat (List.map dup xs) (* FIRE *)
let p2 = List.flatten (List.map dup xs) (* FIRE *)
let p3 = List.concat (List.map (fun x -> [ x; x + 1 ]) xs) (* FIRE *)

(* Module aliases carry the aliased declarations' identities. *)
module L = List

let p4 = L.concat (L.map dup xs) (* FIRE *)

(* The fused form is the fix target, not a positive. *)
let n1 = List.concat_map dup xs

(* The compiler collapses [|>] on a saturated map into a direct
   application — a positive under the typed view (delta from the old
   syntax-view rule, which kept pipelines clean). *)
let p5 = List.map dup xs |> List.concat (* FIRE *)

(* Piping the input leaves [List.map dup] a partial-application callee, a
   nested apply node the two-argument shape refuses. *)
let n3 = xs |> List.map dup |> List.concat

(* The concatenated argument must be exactly a two-argument map. *)
let n4 = List.concat [ List.map dup xs ]
let n5 = List.concat (List.rev (List.map dup xs))

(* map-map and filter_map are different shapes. *)
let n6 = List.map dup (List.map succ xs)
let n7 = List.filter_map (fun x -> Some [ x ]) xs

(* ListLabels.map is a different declaration. *)
let n8 = List.concat (ListLabels.map ~f:dup xs)

(* Let-bound aliases mint fresh declarations and never match. *)
let n9 =
  let concat = List.concat in
  concat (List.map dup xs)

let n10 =
  let map = List.map in
  List.concat (map dup xs)

(* Shadowed identities never match. *)
let n11 =
  let module List = struct
    let map = Stdlib.List.map
    let concat _ = ([] : int list)
  end in
  List.concat (List.map dup xs)

(* Under a local [List] the fix spells [Stdlib.List.concat_map]. *)
module Shadow = struct
  module List = struct
    let concat_map _ _ = ([] : int list)
  end

  let p6 = Stdlib.List.concat (Stdlib.List.map dup xs) (* FIRE *)
end

(* In argument and operand position the fix keeps the parentheses; an
   operand that isn't atomic gets its own. *)
let p7 = List.length (List.concat (List.map dup xs)) (* FIRE *)
let p8 = 0 :: List.concat (List.map dup xs) @ [ 4 ] (* FIRE *)
let p9 = List.map (fun x -> dup x) (succ 0 :: xs) |> List.concat |> List.rev (* FIRE *)

(* The list, then the function, then one call per element, in order. *)
let trace () =
  let log = ref [] in
  let say s = log := s :: !log in
  let f () = say "f"; fun x -> say (string_of_int x); dup x in
  let arg () = say "xs"; xs in
  let _ = List.concat (List.map (f ()) (arg ())) in (* FIRE *)
  let _ = List.map (f ()) (arg ()) |> List.concat in (* FIRE *)
  List.rev !log

(* A comment the rewrite would delete withholds the fix. *)
let c1 = List.concat (* keep *) (List.map dup xs) (* FIRE *)

(* So does an annotation or an attribute on a node it would drop. *)
type r = { a : int }
type s = { a : int; b : int }

let k1 = List.concat (List.map (fun _ -> [ { a = 1 } ]) xs : r list list) (* FIRE *)
let k2 = (List.concat [@inlined never]) (List.map dup xs) (* FIRE *)

let results () =
  (p1, p2, p3, p4, p5, Shadow.p6, (p7, p8, p9), c1, List.length k1, k2)

(* An attribute on the whole expression would be lost: no fix. *)
let k3 = (List.concat (List.map (fun (x :: _) -> [ x ]) [ xs ]) [@warning "-8"]) (* FIRE *)

(* [module type of List] keeps List's declarations, so the finding stands, but
   a module of that type may define its own [map]: no fix. *)
module Reversed : module type of List = struct
  include List

  let map f l = map f (rev l)
end

let k4 = Reversed.concat (Reversed.map dup xs) (* FIRE *)

(* A name the fix writes must not be such a module's. *)
let k5 =
  let module List = Reversed in
  Stdlib.List.concat (Stdlib.List.map dup xs) (* FIRE *)
