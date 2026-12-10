(* Fixture for deep-nesting, configured (limit 1): an item fires, at its
   name, when an expression of it sits two branch levels deep. *)

(* One level: at the limit. *)
let one x = if x then 1 else 2

(* Each branch of an if is one level deeper. *)
let two x y = (* FIRE *)
  if x then
    if y then 1 else 2
  else 3

(* An else-if chain is flat: one level however long. *)
let chain x =
  if x = 0 then "zero"
  else if x = 1 then "one"
  else if x = 2 then "two"
  else "many"

(* A one-case match adds nothing. *)
let one_case p =
  match p with
  | a, b -> if a then b else not b

(* An or-pattern is one case. *)
let or_pattern x =
  match x with
  | `A | `B -> if x = `A then 1 else 2

(* Function literals add nothing, the item's own parameters among them. *)
let literals = fun xs -> fun z ->
  List.map (fun x -> fun y -> if x then y else z) xs

(* So do let, sequences, applications, && and ||. *)
let flat x y =
  let a = x && y in
  let b = x || y in
  print_string (string_of_bool a);
  if b then 1 else 0

(* Each case of a match with two or more cases is one level deeper. *)
let two_cases x y = (* FIRE *)
  match x with
  | Some v -> if y then v else 0
  | None -> 0

(* The guard too. *)
let guarded x y = (* FIRE *)
  match x with
  | Some v when (if y then v > 0 else false) -> v
  | _ -> 0

(* A function with two cases, after the item's own parameter. *)
let cases y = (* FIRE *)
  function
  | Some v -> if y then v else 0
  | None -> 0

(* A try with two cases; a try with one is flat. *)
let tried f y = (* FIRE *)
  try f () with
  | Not_found -> if y then 1 else 0
  | Exit -> 2

let tried_once f y =
  try f () with Not_found -> if y then 1 else 0

(* The body of a loop is one level deeper. *)
let looping n = (* FIRE *)
  for i = 1 to n do
    if i > 2 then print_int i
  done

let waiting r = (* FIRE *)
  while !r > 0 do
    if !r = 3 then print_int !r;
    decr r
  done

(* Each member of a let rec … and … is its own item. *)
let rec shallow n = n > 0 && deep (n - 1)

and deep n = (* FIRE *)
  if n > 3 then
    (match n with 4 -> shallow 0 | _ -> false)
  else false

(* Items are reached through modules and functors. *)
module Outer = struct
  module Make (X : sig
    val b : bool
  end) =
  struct
    let inner y = (* FIRE *)
      if X.b then begin
        if y then 1 else 2
      end
      else 3
  end
end
