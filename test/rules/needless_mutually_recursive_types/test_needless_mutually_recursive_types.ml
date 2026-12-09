(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Windtrap
module Rule = Litany.Rule
module Support = Rules_test_support

let rule = Litany_rules.Needless_mutually_recursive_types.rule
let source = "fixtures/fix_nmrt.ml"
let cmt = "fixtures/.fix_nmrt.objs/byte/fix_nmrt.cmt"

let message name =
  Printf.sprintf
    "%s is declared with 'and' but is not mutually recursive with its group — \
     declare it as its own type"
    name

let whole names =
  Printf.sprintf
    "%s are declared with 'and' but none is mutually recursive with another \
     — declare each as its own type"
    names

let some names =
  Printf.sprintf
    "%s are declared with 'and' but are not mutually recursive with their \
     group — declare each as its own type"
    names

let () =
  Windtrap.run "needless-mutually-recursive-types"
    [
      test "declares its one metadata record" (fun () ->
          equal string "needless-mutually-recursive-types" (Rule.name rule);
          is_true ~msg:"group is Style" (Rule.group rule = Rule.Style);
          is_true ~msg:"stable" (Rule.stability rule = Rule.Stability.Stable);
          is_true ~msg:"fix promise is Never" (Rule.fix rule = Rule.Never);
          is_true ~msg:"local rule" (not (Rule.is_project rule));
          equal string "1.0" (Rule.since rule));
      test "fires exactly on the marked extractable declarations" (fun () ->
          Support.check_markers rule ~source ~cmt);
      test "one message per group names every extractable declaration" (fun () ->
          let rep = Support.report rule ~source ~cmt in
          equal (list string)
            [
              whole "t1, t2 and t3";
              message "q3";
              some "g1, g2, g3, g4, g7, g8 and g9";
              whole "na and nb";
              message "sc";
            ]
            (List.map
               (fun (_, f) -> Litany.Finding.message f)
               (Litany.Engine.Report.findings rep)));
    ]
  |> exit
