(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(* The differential test of fix-name proofs over the naming rules'
   fixtures: at each finding's site, every registered fix name and every
   spelling of it, the engine's proof against the compiler's lookup. *)

open Windtrap
module Support = Rules_test_support

let fixtures =
  [
    ( Litany_rules.Manual_input_all.rule,
      "../manual_input_all/fixtures/fix_mia.ml",
      "../manual_input_all/fixtures/.fix_mia.objs/byte/fix_mia.cmt" );
    ( Litany_rules.Manual_list_take.rule,
      "../manual_list_take/fixtures/fix_mlt.ml",
      "../manual_list_take/fixtures/.fix_mlt.objs/byte/fix_mlt.cmt" );
    ( Litany_rules.Manual_option_map.rule,
      "../manual_option_map/fixtures/fix_mom.ml",
      "../manual_option_map/fixtures/.fix_mom.objs/byte/fix_mom.cmt" );
    ( Litany_rules.Manual_option_value.rule,
      "../manual_option_value/fixtures/fix_mov.ml",
      "../manual_option_value/fixtures/.fix_mov.objs/byte/fix_mov.cmt" );
    ( Litany_rules.Manual_result_map.rule,
      "../manual_result_map/fixtures/fix_mrm.ml",
      "../manual_result_map/fixtures/.fix_mrm.objs/byte/fix_mrm.cmt" );
    ( Litany_rules.Manual_string_prefix.rule,
      "../manual_string_prefix/fixtures/fix_msp.ml",
      "../manual_string_prefix/fixtures/.fix_msp.objs/byte/fix_msp.cmt" );
    ( Litany_rules.Manual_temp_dir.rule,
      "../manual_temp_dir/fixtures/fix_mtd.ml",
      "../manual_temp_dir/fixtures/.fix_mtd.objs/byte/fix_mtd.cmt" );
    ( Litany_rules.Needless_list_length.rule,
      "../needless_list_length/fixtures/fix_nll.ml",
      "../needless_list_length/fixtures/.fix_nll.objs/byte/fix_nll.cmt" );
    ( Litany_rules.Redundant_boolean_comparison.rule,
      "../redundant_boolean_comparison/fixtures/fix_rbc.ml",
      "../redundant_boolean_comparison/fixtures/.fix_rbc.objs/byte/fix_rbc.cmt"
    );
    ( Litany_rules.Redundant_if_bool.rule,
      "../redundant_if_bool/fixtures/fix_rib.ml",
      "../redundant_if_bool/fixtures/.fix_rib.objs/byte/fix_rib.cmt" );
    ( Litany_rules.Redundant_nested_if.rule,
      "../redundant_nested_if/fixtures/fix_rni.ml",
      "../redundant_nested_if/fixtures/.fix_rni.objs/byte/fix_rni.cmt" );
    ( Litany_rules.Redundant_option_comparison.rule,
      "../redundant_option_comparison/fixtures/fix_roc.ml",
      "../redundant_option_comparison/fixtures/.fix_roc.objs/byte/fix_roc.cmt"
    );
    ( Litany_rules.Suspicious_float_min_max.rule,
      "../suspicious_float_min_max/fixtures/fix_sfmm.ml",
      "../suspicious_float_min_max/fixtures/.fix_sfmm.objs/byte/fix_sfmm.cmt" );
    ( Litany_rules.Manual_option_value.rule,
      "../manual_option_value/fixtures/fix_mov_open.ml",
      "../manual_option_value/fixtures/.fix_mov_open_lib.objs/byte/fix_mov_open_lib__Fix_mov_open.cmt"
    );
  ]

let () =
  Windtrap.run "resolves-differential"
    [
      test "the engine's proof agrees with the compiler's lookup" (fun () ->
          let t = Differential.tally () in
          List.iter
            (fun (rule, source, cmt) ->
              let rep = Support.report rule ~source ~cmt in
              let locs =
                List.map
                  (fun (_, f) -> Litany.Finding.loc f)
                  (Litany.Engine.Report.findings rep)
              in
              let entry = Litany.Roster.Entry.v ~source ~cmt () in
              match
                Litany.Unit.load
                  ~interfaces:(Litany.Naming.Interfaces.v ())
                  ~compile_dir:(Support.compile_dir cmt) ~build_current:true
                  entry
              with
              | Error _ -> fail ("fixture not admitted: " ^ cmt)
              | Ok u ->
                  Differential.compare t u ~label:(Filename.basename source)
                    locs)
            fixtures;
          Printf.printf "%d sites, %d comparisons, %d disagreements\n%!" t.sites
            t.compared
            (List.length t.disagreements);
          is_true ~msg:"sites compared" (t.sites > 0);
          equal (list string) [] (List.rev t.disagreements));
    ]
  |> exit
