(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(* Engine-end-to-end suite for the dead-code project rule, over a compiled
   multi-unit fixture workspace: an unwrapped library holding a dead island
   (dci_a -> dci_b, dci_a -> dcx_lone) and intra-unit recursive cycles
   (dci_self), plus the executable root that keeps dcx_used alive. Every
   library is public, so the suite runs the rule closed-world to make the
   library's exports candidates; [open_rule] is the default. *)

open Windtrap
module Support = Rules_test_support

let rule = Litany_rules.Dead_code.v ~closed_world:true
let open_rule = Litany_rules.Dead_code.rule
let fx name = Filename.concat "fixtures" name
let obj name = Filename.concat "fixtures/.dcx.objs/byte" name

let units () =
  [
    Support.project_unit ~source:(fx "dcx_used.ml") ~cmt:(obj "dcx_used.cmt")
      ~cmti:(obj "dcx_used.cmti") ~interface_source:(fx "dcx_used.mli") ();
    Support.project_unit ~source:(fx "dcx_lone.ml") ~cmt:(obj "dcx_lone.cmt")
      ~cmti:(obj "dcx_lone.cmti") ~interface_source:(fx "dcx_lone.mli") ();
    Support.project_unit ~source:(fx "dci_a.ml") ~cmt:(obj "dci_a.cmt")
      ~cmti:(obj "dci_a.cmti") ~interface_source:(fx "dci_a.mli") ();
    Support.project_unit ~source:(fx "dci_b.ml") ~cmt:(obj "dci_b.cmt")
      ~cmti:(obj "dci_b.cmti") ~interface_source:(fx "dci_b.mli") ();
    Support.project_unit ~source:(fx "dci_self.ml") ~cmt:(obj "dci_self.cmt") ();
    Support.project_unit ~source:(fx "dcx_root.ml")
      ~cmt:"fixtures/.dcx_root.eobjs/byte/dune__exe__Dcx_root.cmt"
      ~kind:Litany.Roster.Executable ();
  ]

let view rep =
  List.map
    (fun (rule, f) ->
      let l = Litany.Finding.loc f in
      ( rule,
        l.Location.loc_start.pos_fname,
        l.Location.loc_start.pos_lnum,
        Litany.Finding.message f ))
    (Litany.Engine.Report.findings rep)

let no_failures rep =
  equal ~msg:"rule failures" (list string) []
    (List.map
       (fun (f : Litany.Engine.Report.failure) -> f.rule ^ ": " ^ f.message)
       (Litany.Engine.Report.failures rep))

let status rep =
  (* One project rule per suite run: its disposition is the run's story. *)
  match Litany.Engine.Report.project_rules rep with
  | [ (_, None) ] -> "ran"
  | [ (_, Some Litany.Engine.Report.Not_capable) ] -> "unavailable"
  | [ (_, Some (Litany.Engine.Report.Incomplete _)) ] -> "withheld"
  | [ (_, Some (Litany.Engine.Report.Ambiguous _)) ] -> "ambiguous"
  | [ (_, Some (Litany.Engine.Report.Collect_failed _)) ] -> "collect-failed"
  | _ -> "unexpected"

let dead name = name ^ " is unused"
let dead_by name user = Printf.sprintf "%s is used only by unused code (%s)" name user

let metadata =
  group "metadata"
    [
      test "declaration" (fun () ->
          equal ~msg:"name" string "dead-code" (Litany.Rule.name rule);
          equal ~msg:"group" string "suspicious"
            (Litany.Rule.Group.to_string (Litany.Rule.group rule));
          equal ~msg:"stability" string "nursery"
            (Litany.Rule.Stability.to_string (Litany.Rule.stability rule));
          equal ~msg:"since" string "1.0" (Litany.Rule.since rule);
          is_true ~msg:"fix never" (Litany.Rule.fix rule = Litany.Rule.Never);
          is_true ~msg:"is_project" (Litany.Rule.is_project rule));
    ]

let findings =
  group "findings"
    [
      test "reachability from the roots, islands whole" (fun () ->
          (* Fires: the island top (ping), its transitively-dead uses (pong,
             alone, each naming its dead user), the intra-unit recursive
             cycles (loop, odd, even — reported whole), spare (the
             executable's qualified use of Dcx_used names entry alone), and
             the executable's own dead export. Silent, pinned by absence:
             entry (used by the root), rooted_keep (an allow for
             dead-code), live_helper (the executable's module level runs
             it). *)
          let rep = Support.project_report [ rule ] (units ()) in
          no_failures rep;
          equal ~msg:"status" string "ran" (status rep);
          equal ~msg:"findings"
            (list (quad string string int string))
            [
              ("dead-code", fx "dci_a.mli", 1, dead "ping");
              ("dead-code", fx "dci_b.mli", 1, dead_by "pong" "ping");
              ("dead-code", fx "dci_self.ml", 3, dead "loop");
              ("dead-code", fx "dci_self.ml", 5, dead_by "odd" "even");
              ("dead-code", fx "dci_self.ml", 6, dead_by "even" "odd");
              ("dead-code", fx "dcx_lone.mli", 1, dead_by "alone" "ping");
              ("dead-code", fx "dcx_root.ml", 2, dead "dead_helper");
              ("dead-code", fx "dcx_used.mli", 2, dead "spare");
            ]
            (view rep));
      test "roster order does not matter" (fun () ->
          let rep = Support.project_report [ rule ] (List.rev (units ())) in
          no_failures rep;
          equal ~msg:"findings under reversed roster"
            (list (quad string string int string))
            (view (Support.project_report [ rule ] (units ())))
            (view rep));
      test "the open world roots every library" (fun () ->
          let rep = Support.project_report [ open_rule ] (units ()) in
          no_failures rep;
          (* Only the executable's own export stays a candidate. *)
          equal ~msg:"open world, every library public"
            (list (quad string string int string))
            [ ("dead-code", fx "dcx_root.ml", 2, dead "dead_helper") ]
            (view rep));
    ]

let contrast =
  group "against unused-export"
    [
      test "never on the same declaration" (fun () ->
          (* One run, both rules: unused-export reports only live exports
             every user of which is in their own unit — rooted_keep, alive
             by its allow for dead-code (which names dead-code alone) and
             used by nobody; every other declaration is dead-code's or
             used by another unit. *)
          let rep =
            Support.project_report
              [ rule; Litany_rules.Unused_export.v ~closed_world:true ]
              (units ())
          in
          no_failures rep;
          let by_rule name =
            List.filter_map
              (fun (r, p, l, _) ->
                if String.equal r name then Some (p, l) else None)
              (view rep)
          in
          equal ~msg:"dead-code set"
            (list (pair string int))
            [
              (fx "dci_a.mli", 1);
              (fx "dci_b.mli", 1);
              (fx "dci_self.ml", 3);
              (fx "dci_self.ml", 5);
              (fx "dci_self.ml", 6);
              (fx "dcx_lone.mli", 1);
              (fx "dcx_root.ml", 2);
              (fx "dcx_used.mli", 2);
            ]
            (by_rule "dead-code");
          equal ~msg:"unused-export set"
            (list (pair string int))
            [ (fx "dcx_lone.mli", 2) ]
            (by_rule "unused-export"));
    ]

let honesty =
  group "withhold"
    [
      test "one fact-skip withholds the report" (fun () ->
          let broken =
            Support.project_unit ~source:(fx "broken.ml")
              ~cmt:(fx "no-such.cmt") ()
          in
          let rep = Support.project_report [ rule ] (units () @ [ broken ]) in
          no_failures rep;
          equal ~msg:"status" string "withheld" (status rep);
          equal ~msg:"no findings when withheld"
            (list (quad string string int string))
            [] (view rep));
      test "a roster nothing vouches for is unavailable" (fun () ->
          let rep = Support.project_report ~vouched:false [ rule ] (units ()) in
          no_failures rep;
          equal ~msg:"status" string "unavailable" (status rep));
      test "duplicate unit names are engine-detected ambiguity, named"
        (fun () ->
          (* Compilation unit names are not workspace-unique (two
             executables both named main.ml); a byte-identical copy of
             dcx_lone.ml against the original's cmt admits fine and gives
             Dcx_lone two distinct declaring paths. The run must neither
             raise in the rule nor report over the collapsed identity: the
             engine tabulates admitted names itself and blocks the report
             with the duplicate named. *)
          let dup =
            Support.project_unit ~source:(fx "dcx_lone_dup.ml")
              ~cmt:(obj "dcx_lone.cmt") ()
          in
          let rep = Support.project_report [ rule ] (units () @ [ dup ]) in
          no_failures rep;
          equal ~msg:"status" string "ambiguous" (status rep);
          (match Litany.Engine.Report.project_rules rep with
          | [ ("dead-code", Some (Litany.Engine.Report.Ambiguous dups)) ] ->
              equal ~msg:"the duplicate is named, paths in roster order"
                (list (pair string (list string)))
                [ ("Dcx_lone", [ fx "dcx_lone.ml"; fx "dcx_lone_dup.ml" ]) ]
                dups
          | _ -> is_true ~msg:"exactly one ambiguous disposition" false);
          equal ~msg:"no findings under a collapsed identity"
            (list (quad string string int string))
            [] (view rep));
    ]

let facts =
  group "facts"
    [
      test "Marshal round-trip (the Marshal-safety law)" (fun () ->
          Support.check_project_marshal rule (units ()));
    ]

let () =
  run "dead-code" [ metadata; findings; contrast; honesty; facts ] |> exit
