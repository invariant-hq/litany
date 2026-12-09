(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Windtrap
module Rule = Litany.Rule
module Support = Rules_test_support

let rule = Litany_rules.Guarded_partial_access.rule
let source = "fixtures/fix_gpa.ml"
let cmt = "fixtures/.fix_gpa.objs/byte/fix_gpa.cmt"

let messages =
  [
    "Option.get after a test that the option is Some; match on the option \
     instead";
    "List.hd after a test that the list is non-empty; match on the list instead";
    "List.assoc after List.mem_assoc on the same key and list; one \
     List.assoc_opt does both";
    "Hashtbl.find after Hashtbl.mem on the same table and key; one \
     Hashtbl.find_opt does both";
  ]

let () =
  Windtrap.run "guarded-partial-access"
    [
      test "declares its one metadata record" (fun () ->
          equal string "guarded-partial-access" (Rule.name rule);
          is_true ~msg:"group is Style" (Rule.group rule = Rule.Style);
          is_true ~msg:"nursery" (Rule.stability rule = Rule.Stability.Nursery);
          is_true ~msg:"fix promise is Never" (Rule.fix rule = Rule.Never);
          is_true ~msg:"local rule" (not (Rule.is_project rule));
          equal string "1.0" (Rule.since rule));
      test "fires exactly on the marked tests" (fun () ->
          Support.check_markers rule ~source ~cmt);
      test "every message names its pair" (fun () ->
          let rep = Support.report rule ~source ~cmt in
          List.iter
            (fun (_, f) ->
              let m = Litany.Finding.message f in
              is_true ~msg:m (List.mem m messages))
            (Litany.Engine.Report.findings rep));
    ]
  |> exit
