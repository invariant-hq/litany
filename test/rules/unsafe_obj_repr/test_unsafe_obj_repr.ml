(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Windtrap
module Rule = Litany.Rule
module Support = Rules_test_support

let rule = Litany_rules.Unsafe_obj_repr.rule
let source = "fixtures/fix_uor.ml"
let cmt = "fixtures/.fix_uor.objs/byte/fix_uor.cmt"

let () =
  Windtrap.run "unsafe-obj-repr"
    [
      test "declares its one metadata record" (fun () ->
          equal string "unsafe-obj-repr" (Rule.name rule);
          is_true ~msg:"group is Restriction"
            (Rule.group rule = Rule.Restriction);
          is_true ~msg:"nursery" (Rule.stability rule = Rule.Stability.Nursery);
          is_true ~msg:"fix promise is Never" (Rule.fix rule = Rule.Never);
          is_true ~msg:"local rule" (not (Rule.is_project rule));
          equal string "1.0" (Rule.since rule));
      test "fires exactly on the marked Obj references" (fun () ->
          Support.check_markers rule ~source ~cmt);
      test "the message names the member" (fun () ->
          let rep = Support.report rule ~source ~cmt in
          let messages =
            List.map
              (fun (_, f) -> Litany.Finding.message f)
              (Litany.Engine.Report.findings rep)
          in
          is_true
            (List.mem
               "Obj.set_field works on the runtime representation, below the \
                type system"
               messages));
    ]
  |> exit
