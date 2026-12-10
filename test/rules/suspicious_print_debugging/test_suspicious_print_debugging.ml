(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Windtrap
module Rule = Litany.Rule
module Support = Rules_test_support

let rule = Litany_rules.Suspicious_print_debugging.rule
let source = "fixtures/fix_spd.ml"
let cmt = "fixtures/.fix_spd.objs/byte/fix_spd.cmt"

(* The kind gate is roster metadata, so the suite builds its own entry
   per kind over the same fixture artifact. The unknown-kind run names a
   copy of the artifact outside dune's object directory, which would
   otherwise name the kind; its load path stays anchored at the original's
   build context root. *)
let report ?(source = source) ?(cmt = cmt) ?preprocessed_source ?kind
    ?(kindless = false) () =
  let entry =
    Litany.Roster.Entry.v ~source
      ~cmt:(if kindless then Rules_test_support.outside_objs cmt else cmt)
      ?preprocessed_source ?kind ()
  in
  let compile_dir = Rules_test_support.compile_dir cmt in
  Rules_test_support.both_ways (fun ~first_sets ->
      Litany.Engine.run ~first_sets ~rules:[ rule ] ~catalog:[ rule ]
        ~roster:(Litany.Roster.v ~vouched:true ~compile_dir [ entry ])
        ~load:
          (Litany.Unit.load
             ~interfaces:(Litany.Naming.Interfaces.v ())
             ~compile_dir ~vouched:true)
        ())

let check_clean rep =
  equal ~msg:"rule failures" (list string) []
    (List.map
       (fun (f : Litany.Engine.Report.failure) -> f.rule ^ ": " ^ f.message)
       (Litany.Engine.Report.failures rep));
  equal ~msg:"dropped findings" int 0 (Litany.Engine.Report.dropped rep)

let finding_lines rep =
  List.map
    (fun (_, f) -> (Litany.Finding.loc f).Location.loc_start.Lexing.pos_lnum)
    (Litany.Engine.Report.findings rep)

let () =
  Windtrap.run "suspicious-print-debugging"
    [
      test "declares its one metadata record" (fun () ->
          equal string "suspicious-print-debugging" (Rule.name rule);
          is_true ~msg:"group is Restriction"
            (Rule.group rule = Rule.Restriction);
          is_true ~msg:"stable" (Rule.stability rule = Rule.Stability.Stable);
          is_true ~msg:"fix promise is Never" (Rule.fix rule = Rule.Never);
          is_true ~msg:"local rule" (not (Rule.is_project rule));
          equal string "1.0" (Rule.since rule));
      test "fires exactly on the marked references in a library" (fun () ->
          let rep = report ~kind:Litany.Roster.Library () in
          check_clean rep;
          List.iter
            (fun (_, f) ->
              equal ~msg:"message" string "library code prints to the console"
                (Litany.Finding.message f))
            (Litany.Engine.Report.findings rep);
          equal ~msg:"finding lines vs (* FIRE *) markers" (list int)
            (Support.fire_lines ~source)
            (finding_lines rep));
      test "inline test bodies are silent, their library's helpers fire"
        (fun () ->
          let source = "fixtures/fix_spd_inline.ml" in
          let rep =
            report ~source
              ~cmt:"fixtures/.fix_spd_inline.objs/byte/fix_spd_inline.cmt"
              ~preprocessed_source:"fixtures/fix_spd_inline.pp.ml"
              ~kind:Litany.Roster.Library ()
          in
          check_clean rep;
          equal ~msg:"finding lines vs (* FIRE *) markers" (list int)
            (Support.fire_lines ~source)
            (finding_lines rep));
      test "an executable unit is silent" (fun () ->
          let rep = report ~kind:Litany.Roster.Executable () in
          check_clean rep;
          equal (list int) [] (finding_lines rep));
      test "a test unit is silent" (fun () ->
          let rep = report ~kind:Litany.Roster.Test () in
          check_clean rep;
          equal (list int) [] (finding_lines rep));
      test "a unit without kind metadata is silent" (fun () ->
          let rep = report ~kindless:true () in
          check_clean rep;
          equal (list int) [] (finding_lines rep));
    ]
  |> exit
