(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Windtrap
module Rule = Litany.Rule
module Support = Rules_test_support

let rule = Litany_rules.Suspicious_float_min_max.rule
let source = "fixtures/fix_sfmm.ml"
let cmt = "fixtures/.fix_sfmm.objs/byte/fix_sfmm.cmt"

let () =
  Windtrap.run "suspicious-float-min-max"
    [
      test "declares its one metadata record" (fun () ->
          equal string "suspicious-float-min-max" (Rule.name rule);
          is_true ~msg:"group is Suspicious" (Rule.group rule = Rule.Suspicious);
          is_true ~msg:"stability is Nursery"
            (Rule.stability rule = Rule.Stability.Nursery);
          is_true ~msg:"fix promise is Sometimes"
            (Rule.fix rule = Rule.Sometimes);
          is_true ~msg:"local rule" (not (Rule.is_project rule));
          equal string "1.0" (Rule.since rule));
      test "fires exactly on the marked first-class min/max at float" (fun () ->
          Support.check_markers rule ~source ~cmt);
      test "no fix is Safe: the safe plan leaves the source unchanged"
        (fun () -> Support.check_fixed rule ~source ~cmt ~golden:source);
      test "unsafe fixes round-trip to the compiled unsafe golden" (fun () ->
          Support.check_fixed ~unsafe:true rule ~source ~cmt
            ~golden:"fixtures/fix_sfmm.unsafe.ml");
    ]
  |> exit
