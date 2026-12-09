(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Windtrap
module Rule = Litany.Rule
module Support = Rules_test_support

let rule = Litany_rules.Manual_input_all.rule
let source = "fixtures/fix_mia.ml"
let cmt = "fixtures/.fix_mia.objs/byte/fix_mia.cmt"

let () =
  Windtrap.run "manual-input-all"
    [
      test "declares its one metadata record" (fun () ->
          equal string "manual-input-all" (Rule.name rule);
          is_true ~msg:"group is Suspicious" (Rule.group rule = Rule.Suspicious);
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
            ~golden:"fixtures/fix_mia.fixed.ml");
      test "unsafe fixes round-trip to the compiled unsafe golden" (fun () ->
          Support.check_fixed ~unsafe:true rule ~source ~cmt
            ~golden:"fixtures/fix_mia.unsafe.ml");
    ]
  |> exit
