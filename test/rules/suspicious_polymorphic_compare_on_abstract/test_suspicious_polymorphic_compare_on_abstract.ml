(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Windtrap
module Rule = Litany.Rule
module Support = Rules_test_support

let rule = Litany_rules.Suspicious_polymorphic_compare_on_abstract.rule
let source = "fixtures/fix_spca.ml"
let cmt = "fixtures/.fix_spca.objs/byte/fix_spca.cmt"

let own t f =
  Printf.sprintf
    "polymorphic comparison reads the representation of the abstract type \
     Spca_lib.%s; use Spca_lib.%s"
    t f

let () =
  Windtrap.run "suspicious-polymorphic-compare-on-abstract"
    [
      test "declares its one metadata record" (fun () ->
          equal string "suspicious-polymorphic-compare-on-abstract"
            (Rule.name rule);
          is_true ~msg:"group is Suspicious" (Rule.group rule = Rule.Suspicious);
          is_true ~msg:"stability is Nursery"
            (Rule.stability rule = Rule.Stability.Nursery);
          is_true ~msg:"fix promise is Never" (Rule.fix rule = Rule.Never);
          is_true ~msg:"local rule" (not (Rule.is_project rule));
          equal string "1.0" (Rule.since rule));
      test "fires exactly on the marked comparisons" (fun () ->
          Support.check_markers rule ~source ~cmt);
      test "a finding names the module's own function" (fun () ->
          (* The one [Ordered] positive is the only [compare]-only line. *)
          let lines =
            String.split_on_char '\n'
              (In_channel.with_open_bin source In_channel.input_all)
          in
          List.iter
            (fun (_, f) ->
              let line =
                (Litany.Finding.loc f).Litany.Location.loc_start.Lexing.pos_lnum
              in
              let ordered =
                List.mem "Spca_lib.Ordered.v"
                  (String.split_on_char ' ' (List.nth lines (line - 1)))
              in
              equal
                ~msg:(Printf.sprintf "message at line %d" line)
                string
                (if ordered then own "Ordered.t" "Ordered.compare"
                 else own "t" "equal")
                (Litany.Finding.message f))
            (Litany.Engine.Report.findings (Support.report rule ~source ~cmt)));
    ]
  |> exit
