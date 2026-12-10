(* Fixture for long-function (limit 1) and deep-nesting (limit 0) over a
   preprocessed unit. The compiler read fix_size_pp.pp.ml, a binary AST that
   holds no comment: lines are counted in this file. *)

(* Two lines of code, not three, and no branch. *)
let helper x =
  (* a comment the compiler's input does not hold *)
  x + 1

(* One line of code, one branch level. *)
let branchy b = if b then helper 1 else 0

(* An inline test expands to a ghost item: neither rule measures it. *)
let%expect_test _ =
  if helper 1 = 2 then print_string "two"
  else print_string "other"

(* The test's expansion is ghost code inside this item: its two-case match
   adds no depth and no branch, but its function literals make the item no
   data, so it is measured. *)
let registered =
  let module M = struct
    let%expect_test _ = print_string "registered"
  end in
  ()
