(* Fixture for suspicious-failwith-in-library's inline-test exemption: the
   bodies of let%expect_test, let%test and module%test items are test code,
   where failing fast is the test's job. The fixture's preprocessor stands
   in for the test ppx: it blanks the extension names byte for byte, so the
   compiler sees plain bindings and modules at the same offsets while the
   pre-PPX parse still sees the inline tests. *)

(* A toplevel helper of an inline-tests library is library code. *)
let parse s = if s = "" then failwith "empty" (* FIRE *) else s

let%expect_test _ = if parse "x" <> "x" then failwith "parse changed"

let%test _ =
  String.length (if true then "ok" else failwith "unreachable") = 2

module%test Group = struct
  let%test _ = parse "y" = "y" || failwith "nested"
end

(* After the tests, library code again. *)
let after () = failwith "after" (* FIRE *)
