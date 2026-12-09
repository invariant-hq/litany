(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Windtrap
module Rule = Litany.Rule
module Support = Rules_test_support

let rule = Litany_rules.Suspicious_write_only_ref.rule
let source = "fixtures/fix_swor.ml"
let cmt = "fixtures/.fix_swor.objs/byte/fix_swor.cmt"

let () =
  Windtrap.run "suspicious-write-only-ref"
    [
      test "declares its one metadata record" (fun () ->
          equal string "suspicious-write-only-ref" (Rule.name rule);
          is_true ~msg:"group is Suspicious" (Rule.group rule = Rule.Suspicious);
          is_true ~msg:"nursery" (Rule.stability rule = Rule.Stability.Nursery);
          is_true ~msg:"fix promise is Never" (Rule.fix rule = Rule.Never);
          is_true ~msg:"local rule" (not (Rule.is_project rule));
          equal string "1.0" (Rule.since rule));
      test "fires exactly on the marked write-only refs" (fun () ->
          Support.check_markers rule ~source ~cmt);
      test "names the ref in the message" (fun () ->
          let rep = Support.report rule ~source ~cmt in
          match Litany.Engine.Report.findings rep with
          | (_, f) :: _ ->
              equal string
                "parent_fired is assigned but never read; its updates are lost"
                (Litany.Finding.message f)
          | [] -> fail "no finding");
    ]
  |> exit
