(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Windtrap
module Rule = Litany.Rule
module Support = Rules_test_support

let rule = Litany_rules.Suspicious_iteration_mutation.rule
let source = "fixtures/fix_sim.ml"
let cmt = "fixtures/.fix_sim.objs/byte/fix_sim.cmt"

(* Each FIRE line carries the tag of the cell it must report; the message
   is the cell's. *)
let cells =
  [
    ("[visited]", "the callback replaces or removes the visited binding");
    ("[other]", "the callback adds or removes bindings");
    ("[length]", "the callback changes the length of the Dynarray");
  ]

let contains s sub =
  let n = String.length s and m = String.length sub in
  let rec at i = i + m <= n && (String.sub s i m = sub || at (i + 1)) in
  at 0

let lines =
  lazy
    (In_channel.with_open_bin source In_channel.input_all
    |> String.split_on_char (Char.chr 10)
    |> Array.of_list)

let () =
  Windtrap.run "suspicious-iteration-mutation"
    [
      test "declares its one metadata record" (fun () ->
          equal string "suspicious-iteration-mutation" (Rule.name rule);
          is_true ~msg:"group is Suspicious" (Rule.group rule = Rule.Suspicious);
          is_true ~msg:"nursery" (Rule.stability rule = Rule.Stability.Nursery);
          is_true ~msg:"fix promise is Never" (Rule.fix rule = Rule.Never);
          is_true ~msg:"local rule" (not (Rule.is_project rule));
          equal string "1.0" (Rule.since rule));
      test "fires exactly on the marked iterations" (fun () ->
          Support.check_markers rule ~source ~cmt);
      test "each finding speaks for its line's cell" (fun () ->
          let rep = Support.report rule ~source ~cmt in
          List.iter
            (fun (_, f) ->
              let line =
                (Lazy.force lines).((Litany.Finding.loc f)
                                      .Litany.Location.loc_start
                                      .Lexing.pos_lnum - 1)
              in
              match List.find_opt (fun (tag, _) -> contains line tag) cells with
              | None -> failf "no cell tag on line: %s" line
              | Some (tag, prefix) ->
                  is_true
                    ~msg:(tag ^ ": " ^ Litany.Finding.message f)
                    (String.starts_with ~prefix (Litany.Finding.message f)))
            (Litany.Engine.Report.findings rep));
    ]
  |> exit
