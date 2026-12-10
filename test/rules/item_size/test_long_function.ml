(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Windtrap
module Rule = Litany.Rule
module Support = Rules_test_support

let rule = Litany_rules.Long_function.rule
let source = "fixtures/fix_lf.ml"
let cmt = "fixtures/.fix_lf.objs/byte/fix_lf.cmt"
let pp_source = "fixtures/fix_size_pp.ml"
let pp_cmt = "fixtures/.fix_size_pp.objs/byte/fix_size_pp.cmt"

(* Payload constructors: positioned s-expressions as the config parser hands
   them to the schema, at synthetic positions. *)
let atom ?(col = 1) s = { Litany.Sexp.desc = Litany.Sexp.Atom s; line = 1; col }
let form xs = { Litany.Sexp.desc = Litany.Sexp.List xs; line = 1; col = 20 }
let limit n = form [ atom "limit"; atom (string_of_int n) ]
let head = atom ~col:7 "long-function"

let configured payload =
  match Rule.configure rule ~at:head payload with
  | Ok r -> r
  | Error e -> failf "schema refused: %s" (Rule.Options.to_string e)

let refused payload =
  match Rule.configure rule ~at:head payload with
  | Ok _ -> fail "schema accepted; expected a refusal"
  | Error e -> Rule.Options.to_string e

let messages rep =
  List.map
    (fun (_, f) -> Litany.Finding.message f)
    (Litany.Engine.Report.findings rep)

let () =
  Windtrap.run "long-function"
    [
      test "declares its one metadata record" (fun () ->
          equal string "long-function" (Rule.name rule);
          is_true ~msg:"group is Style" (Rule.group rule = Rule.Style);
          is_true ~msg:"nursery" (Rule.stability rule = Rule.Stability.Nursery);
          is_true ~msg:"fix promise is Never" (Rule.fix rule = Rule.Never);
          is_true ~msg:"inert until configured" (Rule.requires_options rule);
          is_true ~msg:"off by default" (not (Rule.on_by_default rule));
          equal string "1.0" (Rule.since rule));
      test "unconfigured, it reports nothing" (fun () ->
          let rep = Support.report rule ~source ~cmt in
          equal (list string) [] (messages rep));
      test "fires exactly on the marked items" (fun () ->
          Support.check_markers (configured [ limit 3 ]) ~source ~cmt);
      test "says the count and the limit" (fun () ->
          let rep = Support.report (configured [ limit 3 ]) ~source ~cmt in
          let ms = messages rep in
          is_true ~msg:"four's message"
            (List.mem "four holds 4 lines of code, over the limit of 3" ms);
          is_true ~msg:"an unnamed binding's message"
            (List.mem "this binding holds 4 lines of code, over the limit of 3"
               ms));
      test "a preprocessed unit is counted from its editable source" (fun () ->
          (* Ghost items are not measured; an item holding a ghost function
             literal is. *)
          let rep =
            Support.report
              (configured [ limit 1 ])
              ~source:pp_source ~cmt:pp_cmt
          in
          equal (list string)
            [
              "helper holds 2 lines of code, over the limit of 1";
              "registered holds 5 lines of code, over the limit of 1";
            ]
            (messages rep));
      test "a form without limit is refused at the rule's name" (fun () ->
          equal string
            "litany:1:7: rule \"long-function\" needs the option (limit <n>); \
             it has no default"
            (refused []));
      test "schema refusals name the option" (fun () ->
          equal string
            "litany:1:20: unknown option \"limt\" (did you mean \"limit\"?)"
            (refused [ form [ atom "limt"; atom "3" ] ]);
          equal string
            "litany:1:1: limit wants a non-negative integer, not \"-1\""
            (refused [ form [ atom "limit"; atom "-1" ] ]);
          equal string "litany:1:20: limit is set twice"
            (refused [ limit 3; limit 4 ]));
      test "the reconfigured rule re-attaches the schema" (fun () ->
          match
            Rule.configure (configured [ limit 3 ]) ~at:head [ limit 5 ]
          with
          | Ok _ -> ()
          | Error e ->
              failf "second configure refused: %s" (Rule.Options.to_string e));
    ]
  |> exit
