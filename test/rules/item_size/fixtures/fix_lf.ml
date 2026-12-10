(* Fixture for long-function, configured (limit 3): an item fires when more
   than three of its lines hold code, at its name. *)

(* Comments and blank lines are not code: three lines, at the limit. *)
let three x =
  (* a comment line *)

  let y = x + 1 in
  (* a comment
     over two lines *)
  y * 2

(* Four lines of code. *)
let four x = (* FIRE *)
  let y = x + 1 in
  let z = y + 1 in
  z * 2

(* A line holding code and a comment is a line of code. *)
let mixed x = (* FIRE *)
  let y = x in (* trailing *)
  (* leading *) let z = y in
  z

(* A comment opener inside a string literal opens nothing. *)
let stringy x = (* FIRE *)
  let opener = "(*" in
  let s = x ^ opener in
  s ^ "*)"

(* No parameter and no branch: data, not measured. *)
let table =
  [
    (1, "one");
    (2, "two");
    (3, "three");
  ]

(* No parameter, but a branch: measured. *)
let chosen = (* FIRE *)
  if Sys.word_size = 64 then
    [ 1; 2; 3 ]
  else [ 4; 5; 6 ]

(* No parameter, but function literals: measured. *)
let handlers = (* FIRE *)
  [
    (fun x -> x + 1);
    (fun x -> x * 2);
  ]

(* No parameter, and a local function whose location the compiler marks
   ghost: still a function literal, so measured. *)
let v = (* FIRE *)
  let g y =
    y + 1
  in
  g 2

(* A pattern without a name: the finding names the binding. *)
let () = (* FIRE *)
  let a = Array.length Sys.argv in
  let b = a + 1 in
  if b = 0 then print_string "none"

(* Each member of a let rec … and … is its own item. *)
let rec even n = (* FIRE *)
  if n = 0 then true
  else
    odd (n - 1)

and odd n = n <> 0 && even (n - 1)

let rec short n = n <= 0 || long (n - 1)

and long n = (* FIRE *)
  let m = n - 1 in
  let k = m - 1 in
  short k

(* A local function belongs to its item. *)
let outer x = (* FIRE *)
  let inner y =
    let z = y in
    z
  in
  inner x

(* Items are reached through modules, functors, include and constraints. *)
module Outer = struct
  module Inner = struct
    let nested x = (* FIRE *)
      let y = x in
      let z = y in
      z
  end
end

module Make (X : sig
  val v : int
end) =
struct
  let made x = (* FIRE *)
    let y = x + X.v in
    let z = y in
    z
end

include struct
  let included x = (* FIRE *)
    let y = x in
    let z = y in
    z
end

module Constrained : sig
  val hidden : int -> int
end = struct
  let hidden x = (* FIRE *)
    let y = x in
    let z = y in
    z
end
