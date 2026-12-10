(* Fixture for manual-list-take: positives carry the FIRE marker; every
   other binding is a negative lookalike from the spec plus adversarial
   extras. *)

let xs = [ 1; 2; 3; 4; 5 ]
let n = 2

(* The four relations, literal and variable bounds. *)
let p1 = List.filteri (fun i _ -> i < n) xs (* FIRE *)
let p2 = List.filteri (fun i _ -> i >= n) xs (* FIRE *)

(* [<= k] is [take (k + 1)], [> k] is [drop (k + 1)]: a literal folds. *)
let p3 = List.filteri (fun i _ -> i <= 2) xs (* FIRE *)
let p4 = List.filteri (fun i _ -> i > 2) xs (* FIRE *)

(* Operands in either order: [n > i] is [i < n]. *)
let p5 = List.filteri (fun i _ -> n > i) xs (* FIRE *)

(* An element variable the body never reads is ignored too. *)
let p6 = List.filteri (fun i _x -> i < 3) xs (* FIRE *)

(* The bound recomputed per element (quadratic, litany adapter.ml:975):
   effect-free, so evaluating it once is safe. *)
let p7 = List.filteri (fun i _ -> i < List.length xs - 1) xs (* FIRE *)

(* Partial application in a pipeline. *)
let p8 = xs |> List.filteri (fun i _ -> i < n) (* FIRE *)

(* In argument position: the parenthesis stays. *)
let p9 = List.length (List.filteri (fun i _ -> i < n) xs) (* FIRE *)

(* An alias resolves through. *)
module L = List

let p10 = L.filteri (fun i _ -> i >= 1) xs (* FIRE *)

(* A negative literal count is parenthesized. *)
let p11 = List.filteri (fun i _ -> i <= -3) xs (* FIRE *)

(* An immutable field bound is effect-free. *)
type limits = { keep : int }

let lim = { keep = 2 }
let p12 = List.filteri (fun i _ -> i < lim.keep) xs (* FIRE *)

(* Unsafe: a non-literal bound in the [+ 1] cells ([n + 1] wraps at
   [max_int], where [filteri] kept everything). *)
let u1 = List.filteri (fun i _ -> i <= n) xs (* FIRE *)
let u2 = List.filteri (fun i _ -> i > n) xs (* FIRE *)

(* Unsafe: an effectful bound is evaluated once instead of per element. *)
let counter = ref 0
let u3 = List.filteri (fun i _ -> i < (incr counter; !counter)) xs (* FIRE *)

(* A fix-site scope where [List.take] is not the standard library's: the
   fix spells [Stdlib.List.take]. *)
let s1 =
  let module List = struct
    let take _ l = l
  end in
  ignore (List.take 0 xs);
  Stdlib.List.filteri (fun i _ -> i < n) xs (* FIRE *)

(* A shadowed [+] that the [+ 1] cell would write: no fix, since an
   operator is written bare and the bare [+] is the local one. *)
let s2 =
  let ( + ) a b = a - b in
  List.filteri (fun i _ -> i <= n + 0) xs (* FIRE *)

(* A comment the rewrite would delete withholds the fix. *)
let c1 = List.filteri (fun i _ -> (* first two *) i < n) xs (* FIRE *)

(* negative: the predicate uses the element *)
let n1 = List.filteri (fun i x -> i < x) xs

(* negative: [i <> k] removes one element *)
let n2 = List.filteri (fun i _ -> i <> n) xs

(* negative: a compound bound is a slice, two calls *)
let n3 = List.filteri (fun i _ -> i >= 1 && i < 3) xs

(* negative: the bound mentions the index *)
let n4 = List.filteri (fun i _ -> i < i * 2) xs

(* negative: equality selects one index *)
let n5 = List.filteri (fun i _ -> i = 0) xs

(* negative: not a literal lambda *)
let keep i _ = i < n
let n6 = List.filteri keep xs

(* negative: a shadowed [filteri] *)
let n7 =
  let module List = struct
    let filteri f l = Stdlib.List.filteri f l
  end in
  List.filteri (fun i _ -> i < n) xs

(* negative: a shadowed comparison *)
let n8 =
  let ( < ) a b = a > b in
  List.filteri (fun i _ -> i < n) xs

(* negative: the labeled [ListLabels.filteri] *)
let n9 = ListLabels.filteri ~f:(fun i _ -> i < n) xs

(* negative: the element is destructured, not ignored *)
let n10 = List.filteri (fun i (_, _) -> i < n) [ (1, 2) ]

(* negative: [List.filter] has no index *)
let n11 = List.filter (fun x -> x < n) xs
