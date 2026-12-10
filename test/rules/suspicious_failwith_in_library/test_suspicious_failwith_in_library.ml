(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Windtrap
module Rule = Litany.Rule
module Support = Rules_test_support

let rule = Litany_rules.Suspicious_failwith_in_library.rule
let source = "fixtures/fix_sfil.ml"
let cmt = "fixtures/.fix_sfil.objs/byte/fix_sfil.cmt"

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
  Windtrap.run "suspicious-failwith-in-library"
    [
      test "declares its one metadata record" (fun () ->
          equal string "suspicious-failwith-in-library" (Rule.name rule);
          is_true ~msg:"group is Restriction"
            (Rule.group rule = Rule.Restriction);
          is_true ~msg:"stable" (Rule.stability rule = Rule.Stability.Stable);
          is_true ~msg:"fix promise is Never" (Rule.fix rule = Rule.Never);
          is_true ~msg:"local rule" (not (Rule.is_project rule));
          equal string "1.0" (Rule.since rule));
      test "fires exactly on the marked references in a library" (fun () ->
          Support.check_markers rule ~kind:Litany.Roster.Library
            ~message:"failwith in library code raises the anonymous Failure"
            ~source ~cmt);
      test "inline test bodies are silent, their library's helpers fire"
        (fun () ->
          let source = "fixtures/fix_sfil_inline.ml" in
          let entry =
            Litany.Roster.Entry.v ~source
              ~cmt:"fixtures/.fix_sfil_inline.objs/byte/fix_sfil_inline.cmt"
              ~preprocessed_source:"fixtures/fix_sfil_inline.pp.ml"
              ~kind:Litany.Roster.Library ()
          in
          let compile_dir = Support.compile_dir cmt in
          let rep =
            Support.both_ways (fun ~first_sets ->
                Litany.Engine.run ~first_sets ~rules:[ rule ] ~catalog:[ rule ]
                  ~roster:(Litany.Roster.v ~vouched:true ~compile_dir [ entry ])
                  ~load:
                    (Litany.Unit.load
                       ~interfaces:(Litany.Naming.Interfaces.v ())
                       ~compile_dir ~vouched:true)
                  ())
          in
          check_clean rep;
          equal ~msg:"finding lines vs (* FIRE *) markers" (list int)
            (Support.fire_lines ~source)
            (finding_lines rep));
      test "an executable unit is silent" (fun () ->
          let rep =
            Support.report rule ~kind:Litany.Roster.Executable ~source ~cmt
          in
          check_clean rep;
          equal (list int) [] (finding_lines rep));
      test "a test unit is silent" (fun () ->
          let rep = Support.report rule ~kind:Litany.Roster.Test ~source ~cmt in
          check_clean rep;
          equal (list int) [] (finding_lines rep));
      test "a unit without kind metadata is silent" (fun () ->
          let rep = Support.report ~kindless:true rule ~source ~cmt in
          check_clean rep;
          equal (list int) [] (finding_lines rep));
    ]
  |> exit
