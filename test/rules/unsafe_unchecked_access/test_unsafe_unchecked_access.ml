(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Windtrap
module Rule = Litany.Rule
module Support = Rules_test_support

let rule = Litany_rules.Unsafe_unchecked_access.rule
let source = "fixtures/fix_uua.ml"
let cmt = "fixtures/.fix_uua.objs/byte/fix_uua.cmt"

let () =
  Windtrap.run "unsafe-unchecked-access"
    [
      test "declares its one metadata record" (fun () ->
          equal string "unsafe-unchecked-access" (Rule.name rule);
          is_true ~msg:"group is Restriction"
            (Rule.group rule = Rule.Restriction);
          is_true ~msg:"stability is Nursery"
            (Rule.stability rule = Rule.Stability.Nursery);
          is_true ~msg:"fix promise is Never" (Rule.fix rule = Rule.Never);
          is_true ~msg:"local rule" (not (Rule.is_project rule));
          equal string "1.0" (Rule.since rule));
      test "fires exactly on the marked unchecked accesses" (fun () ->
          Support.check_markers rule ~source ~cmt);
      test "each message names the value resolved" (fun () ->
          let rep = Support.report rule ~source ~cmt in
          equal (list string)
            (List.map
               (fun v -> v ^ " skips the bounds check")
               [
                 "Array.unsafe_get";
                 "Array.unsafe_set";
                 "Array.Floatarray.unsafe_get";
                 "Array.Floatarray.unsafe_set";
                 "ArrayLabels.unsafe_get";
                 "ArrayLabels.unsafe_set";
                 "ArrayLabels.Floatarray.unsafe_get";
                 "ArrayLabels.Floatarray.unsafe_set";
                 "Float.Array.unsafe_get";
                 "Float.Array.unsafe_set";
                 "Float.ArrayLabels.unsafe_get";
                 "Float.ArrayLabels.unsafe_set";
                 "Bytes.unsafe_get";
                 "Bytes.unsafe_set";
                 "Bytes.unsafe_blit";
                 "Bytes.unsafe_blit_string";
                 "Bytes.unsafe_fill";
                 "BytesLabels.unsafe_get";
                 "BytesLabels.unsafe_set";
                 "BytesLabels.unsafe_blit";
                 "BytesLabels.unsafe_blit_string";
                 "BytesLabels.unsafe_fill";
                 "String.unsafe_get";
                 "String.unsafe_blit";
                 "StringLabels.unsafe_get";
                 "StringLabels.unsafe_blit";
                 "Bigarray.Array1.unsafe_get";
                 "Bigarray.Array1.unsafe_set";
                 "Bigarray.Array2.unsafe_get";
                 "Bigarray.Array2.unsafe_set";
                 "Bigarray.Array3.unsafe_get";
                 "Bigarray.Array3.unsafe_set";
                 "Iarray.unsafe_get";
                 "Array.unsafe_get";
                 "Bytes.unsafe_get";
                 "Array.unsafe_get";
               ])
            (List.map
               (fun (_, f) -> Litany.Finding.message f)
               (Litany.Engine.Report.findings rep)));
    ]
  |> exit
