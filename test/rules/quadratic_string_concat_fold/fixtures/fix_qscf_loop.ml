(* Fixture for quadratic-string-concat-fold's loop cell: a string
   accumulator concatenated onto itself lexically inside a loop. Positives
   carry the FIRE marker; the rest are negatives. *)

let p1 n =
  let s = ref "" in
  for i = 0 to n - 1 do
    s := !s ^ string_of_int i (* FIRE *)
  done;
  !s

let p2 parts =
  let s = ref "" in
  List.iter (fun p -> s := !s ^ p ^ ",") parts; (* FIRE *)
  !s

type st = { mutable out : string }

let p3 st parts = Array.iter (fun p -> st.out <- st.out ^ p) parts (* FIRE *)

let p4 ic =
  let s = ref "" and continue = ref true in
  while !continue do
    match input_line ic with
    | line -> s := !s ^ line ^ "\n" (* FIRE *)
    | exception End_of_file -> continue := false
  done;
  !s

(* Outside a loop: one concatenation. *)
let log = ref ""
let note x = log := !log ^ x

(* The accumulator on the right is a prepend, a different shape. *)
let n1 parts =
  let s = ref "" in
  List.iter (fun p -> s := p ^ !s) parts;
  !s

(* Buffer accumulation is already the linear idiom. *)
let n2 parts =
  let b = Buffer.create 16 in
  List.iter (Buffer.add_string b) parts;
  Buffer.contents b

(* Different places on the two sides. *)
let n3 parts =
  let a = ref "" and b = ref "" in
  List.iter (fun p -> a := !b ^ p) parts;
  !a

(* A shadowed (^) resolves elsewhere. *)
let n4 parts =
  let ( ^ ) = Filename.concat in
  let s = ref "" in
  List.iter (fun p -> s := !s ^ p) parts;
  !s
