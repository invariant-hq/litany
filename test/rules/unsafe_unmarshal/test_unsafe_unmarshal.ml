(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Windtrap
module Rule = Litany.Rule
module Support = Rules_test_support

let rule = Litany_rules.Unsafe_unmarshal.rule
let source = "fixtures/fix_uum.ml"
let cmt = "fixtures/.fix_uum.objs/byte/fix_uum.cmt"

let () =
  Windtrap.run "unsafe-unmarshal"
    [
      test "declares its one metadata record" (fun () ->
          equal string "unsafe-unmarshal" (Rule.name rule);
          is_true ~msg:"group is Restriction"
            (Rule.group rule = Rule.Restriction);
          is_true ~msg:"nursery" (Rule.stability rule = Rule.Stability.Nursery);
          is_true ~msg:"fix promise is Never" (Rule.fix rule = Rule.Never);
          is_true ~msg:"local rule" (not (Rule.is_project rule));
          equal string "1.0" (Rule.since rule));
      test "fires exactly on the marked unmarshaling references" (fun () ->
          Support.check_markers rule ~source ~cmt);
      test "input_value is named as spelled" (fun () ->
          let rep = Support.report rule ~source ~cmt in
          is_true
            (List.exists
               (fun (_, f) ->
                 Litany.Finding.message f
                 = "input_value returns whatever type the context asks for, \
                    unchecked")
               (Litany.Engine.Report.findings rep)));
    ]
  |> exit
