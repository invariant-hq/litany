(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Windtrap
module Rule = Litany.Rule
module Support = Rules_test_support

let rule = Litany_rules.Deep_nesting.rule
let source = "fixtures/fix_dn.ml"
let cmt = "fixtures/.fix_dn.objs/byte/fix_dn.cmt"
let pp_source = "fixtures/fix_size_pp.ml"
let pp_cmt = "fixtures/.fix_size_pp.objs/byte/fix_size_pp.cmt"

(* The schema is long-function's ([Item_size.with_limit]); its refusals are
   pinned in that suite. *)
let atom ?(col = 1) s = { Litany.Sexp.desc = Litany.Sexp.Atom s; line = 1; col }
let form xs = { Litany.Sexp.desc = Litany.Sexp.List xs; line = 1; col = 20 }
let limit n = form [ atom "limit"; atom (string_of_int n) ]
let head = atom ~col:7 "deep-nesting"

let configured payload =
  match Rule.configure rule ~at:head payload with
  | Ok r -> r
  | Error e -> failf "schema refused: %s" (Rule.Options.to_string e)

let messages rep =
  List.map
    (fun (_, f) -> Litany.Finding.message f)
    (Litany.Engine.Report.findings rep)

let () =
  Windtrap.run "deep-nesting"
    [
      test "declares its one metadata record" (fun () ->
          equal string "deep-nesting" (Rule.name rule);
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
          Support.check_markers (configured [ limit 1 ]) ~source ~cmt);
      test "says the depth, the limit and the deepest path" (fun () ->
          let rep = Support.report (configured [ limit 1 ]) ~source ~cmt in
          let ms = messages rep in
          is_true ~msg:"an if in an if"
            (List.mem "two nests 2 deep, over the limit of 1: lines 9, 10" ms);
          is_true ~msg:"an if in a loop"
            (List.mem "looping nests 2 deep, over the limit of 1: lines 70, 71"
               ms);
          is_true ~msg:"a match in an if"
            (List.mem "deep nests 2 deep, over the limit of 1: lines 84, 85" ms));
      test "ghost code adds nothing" (fun () ->
          (* The inline test is a ghost item; the item holding one inside a
             let module meets only its ghost match. *)
          let rep =
            Support.report
              (configured [ limit 0 ])
              ~source:pp_source ~cmt:pp_cmt
          in
          equal (list string)
            [ "branchy nests 1 deep, over the limit of 0: lines 11" ]
            (messages rep));
      test "a form without limit is refused at the rule's name" (fun () ->
          match Rule.configure rule ~at:head [] with
          | Ok _ -> fail "schema accepted; expected a refusal"
          | Error e ->
              equal string
                "litany:1:7: rule \"deep-nesting\" needs the option (limit \
                 <n>); it has no default"
                (Rule.Options.to_string e));
    ]
  |> exit
