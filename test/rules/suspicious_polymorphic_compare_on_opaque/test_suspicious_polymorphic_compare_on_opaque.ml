(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Windtrap
module Rule = Litany.Rule
module Support = Rules_test_support

let rule = Litany_rules.Suspicious_polymorphic_compare_on_opaque.rule
let source = "fixtures/fix_spco.ml"
let cmt = "fixtures/.fix_spco.objs/byte/fix_spco.cmt"

let () =
  Windtrap.run "suspicious-polymorphic-compare-on-opaque"
    [
      test "declares its one metadata record" (fun () ->
          equal string "suspicious-polymorphic-compare-on-opaque"
            (Rule.name rule);
          is_true ~msg:"group is Suspicious" (Rule.group rule = Rule.Suspicious);
          is_true ~msg:"stable" (Rule.stability rule = Rule.Stability.Stable);
          is_true ~msg:"fix promise is Never" (Rule.fix rule = Rule.Never);
          is_true ~msg:"local rule" (not (Rule.is_project rule));
          equal string "1.0" (Rule.since rule));
      test "fires exactly on the marked opaque comparisons" (fun () ->
          Support.check_markers rule ~source ~cmt);
      test "a Seq.t operand carries the closure message" (fun () ->
          (* The Seq.t positives are the marked lines comparing [q1]. *)
          let lines =
            String.split_on_char '\n'
              (In_channel.with_open_bin source In_channel.input_all)
          in
          let mentions_q1 l =
            List.exists (String.equal "q1")
              (String.split_on_char ' ' (List.nth lines (l - 1)))
          in
          let seq_lines =
            List.filter mentions_q1 (Support.fire_lines ~source)
          in
          equal ~msg:"Seq.t positives" int 2 (List.length seq_lines);
          List.iter
            (fun (_, f) ->
              let line =
                (Litany.Finding.loc f).Litany.Location.loc_start.Lexing.pos_lnum
              in
              equal
                ~msg:(Printf.sprintf "message at line %d" line)
                string
                (if List.mem line seq_lines then
                   "polymorphic comparison of a Seq.t compares closures and \
                    raises Invalid_argument; use Seq.equal or Seq.compare"
                 else
                   "polymorphic comparison reads an opaque representation, not \
                    its contents")
                (Litany.Finding.message f))
            (Litany.Engine.Report.findings (Support.report rule ~source ~cmt)));
    ]
  |> exit
