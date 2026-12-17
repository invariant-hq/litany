(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Windtrap
module Rule = Litany.Rule
module Support = Rules_test_support

let rule = Litany_rules.Suspicious_physical_equality.rule
let source = "fixtures/fix_spe.ml"
let cmt = "fixtures/.fix_spe.objs/byte/fix_spe.cmt"

let () =
  Windtrap.run "suspicious-physical-equality"
    [
      test "declares its one metadata record" (fun () ->
          equal string "suspicious-physical-equality" (Rule.name rule);
          is_true ~msg:"group is Correctness"
            (Rule.group rule = Rule.Correctness);
          is_true
            ~msg:"stable — narrowed to the always-wrong shape, then graduated"
            (Rule.stability rule = Rule.Stability.Stable);
          is_true ~msg:"fix promise is Never" (Rule.fix rule = Rule.Never);
          equal string "1.0" (Rule.since rule));
      test "fires exactly on comparisons with a value built in place" (fun () ->
          Support.check_markers rule ~source ~cmt);
      test "the message names the fixed answer" (fun () ->
          let messages =
            List.sort_uniq String.compare
              (List.map
                 (fun (_, f) -> Litany.Finding.message f)
                 (Litany.Engine.Report.findings
                    (Support.report rule ~source ~cmt)))
          in
          equal (list string)
            [
              "physical comparison with a value built in place is always \
               false; compare with =";
              "physical comparison with a value built in place is always true; \
               compare with <>";
            ]
            messages);
    ]
  |> exit
