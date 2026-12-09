(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Windtrap
module Rule = Litany.Rule
module Support = Rules_test_support

let rule = Litany_rules.Unsafe_identity_external.rule
let source = "fixtures/fix_uie.ml"
let cmt = "fixtures/.fix_uie.objs/byte/fix_uie.cmt"
let cast = "is a %identity external: an unchecked cast, as Obj.magic"

let () =
  Windtrap.run "unsafe-identity-external"
    [
      test "declares its one metadata record" (fun () ->
          equal string "unsafe-identity-external" (Rule.name rule);
          is_true ~msg:"group is Restriction"
            (Rule.group rule = Rule.Restriction);
          is_true ~msg:"stability is Nursery"
            (Rule.stability rule = Rule.Stability.Nursery);
          is_true ~msg:"fix promise is Never" (Rule.fix rule = Rule.Never);
          is_true ~msg:"local rule" (not (Rule.is_project rule));
          equal string "1.0" (Rule.since rule));
      test "fires exactly on the first use of each cast" (fun () ->
          Support.check_markers rule ~source ~cmt);
      test "a cluster's message carries its count" (fun () ->
          let rep = Support.report rule ~source ~cmt in
          equal (list string)
            [
              "no_token " ^ cast;
              "code " ^ cast ^ " (used 3 times in this unit)";
              "to_int " ^ cast ^ " (used 2 times in this unit)";
              "of_int " ^ cast;
              "cast " ^ cast;
            ]
            (List.map
               (fun (_, f) -> Litany.Finding.message f)
               (Litany.Engine.Report.findings rep)));
    ]
  |> exit
