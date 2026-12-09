(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Windtrap
module Rule = Litany.Rule
module Support = Rules_test_support

let rule = Litany_rules.Manual_list_take.rule
let source = "fixtures/fix_mlt.ml"
let cmt = "fixtures/.fix_mlt.objs/byte/fix_mlt.cmt"

let () =
  Windtrap.run "manual-list-take"
    [
      test "declares its one metadata record" (fun () ->
          equal string "manual-list-take" (Rule.name rule);
          is_true ~msg:"group is Perf" (Rule.group rule = Rule.Perf);
          is_true ~msg:"stability is Nursery"
            (Rule.stability rule = Rule.Stability.Nursery);
          is_true ~msg:"fix promise is Sometimes"
            (Rule.fix rule = Rule.Sometimes);
          is_true ~msg:"local rule" (not (Rule.is_project rule));
          equal string "1.0" (Rule.since rule));
      test "fires exactly on the marked sites" (fun () ->
          Support.check_markers rule ~source ~cmt);
      test "safe fixes round-trip to the compiled golden" (fun () ->
          Support.check_fixed rule ~source ~cmt
            ~golden:"fixtures/fix_mlt.fixed.ml");
      test "unsafe fixes round-trip to the compiled unsafe golden" (fun () ->
          Support.check_fixed ~unsafe:true rule ~source ~cmt
            ~golden:"fixtures/fix_mlt.unsafe.ml");
    ]
  |> exit
