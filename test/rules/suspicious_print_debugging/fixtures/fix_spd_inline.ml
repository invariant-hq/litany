(* Fixture for suspicious-print-debugging's inline-test exemption: the
   bodies of let%expect_test, let%test and module%test items are test code,
   and an expect test's prints are its output. The fixture's preprocessor
   stands in for the test ppx: it blanks the extension names byte for byte,
   so the compiler sees plain bindings and modules at the same offsets while
   the pre-PPX parse still sees the inline tests. *)

(* A toplevel helper of an inline-tests library is library code. *)
let show n = print_endline (string_of_int n) (* FIRE *)

let%expect_test _ =
  print_string "expected";
  show 1

let%test _ =
  print_endline "checked";
  true

module%test Group = struct
  let%expect_test _ = Printf.printf "%d\n" 42
end

(* After the tests, library code again. *)
let after () = prerr_endline "after" (* FIRE *)
