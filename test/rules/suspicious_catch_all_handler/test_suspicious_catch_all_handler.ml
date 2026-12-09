(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Windtrap
module Rule = Litany.Rule
module Support = Rules_test_support

let rule = Litany_rules.Suspicious_catch_all_handler.rule
let source = "fixtures/fix_scah.ml"
let cmt = "fixtures/.fix_scah.objs/byte/fix_scah.cmt"

let () =
  Windtrap.run "suspicious-catch-all-handler"
    [
      test "declares its one metadata record" (fun () ->
          equal string "suspicious-catch-all-handler" (Rule.name rule);
          is_true ~msg:"group is Restriction — off by default"
            (Rule.group rule = Rule.Restriction);
          is_true ~msg:"stable — graduated on reviewed field evidence"
            (Rule.stability rule = Rule.Stability.Stable);
          is_true ~msg:"fix promise is Never" (Rule.fix rule = Rule.Never);
          is_true ~msg:"local rule" (not (Rule.is_project rule));
          equal string "1.0" (Rule.since rule));
      test "fires exactly on the marked catch-all handlers" (fun () ->
          Support.check_markers rule ~source ~cmt);
      test "an unused binder carries its own message" (fun () ->
          let messages =
            List.sort_uniq String.compare
              (List.map
                 (fun (_, f) -> Litany.Finding.message f)
                 (Litany.Engine.Report.findings
                    (Support.report rule ~source ~cmt)))
          in
          equal (list string)
            [
              "handler binds the exception and never uses it: it swallows \
               every exception";
              "wildcard handler swallows every exception";
            ]
            messages);
    ]
  |> exit
