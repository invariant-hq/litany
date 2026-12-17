(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Windtrap
module Rule = Litany.Rule
module Support = Rules_test_support

let rule = Litany_rules.Eta_reducible_forwarding.rule
let source = "fixtures/fix_erf.ml"
let cmt = "fixtures/.fix_erf.objs/byte/fix_erf.cmt"

let () =
  Windtrap.run "eta-reducible-forwarding"
    [
      test "declares its one metadata record" (fun () ->
          equal string "eta-reducible-forwarding" (Rule.name rule);
          is_true ~msg:"group is Style" (Rule.group rule = Rule.Style);
          is_true ~msg:"nursery" (Rule.stability rule = Rule.Stability.Nursery);
          is_true ~msg:"fix promise is Never" (Rule.fix rule = Rule.Never);
          is_true ~msg:"local rule" (not (Rule.is_project rule));
          equal string "1.0" (Rule.since rule));
      test "fires exactly on the marked forwarding bindings" (fun () ->
          Support.check_markers rule ~source ~cmt);
      test "messages name the forwarding target" (fun () ->
          let rep = Support.report rule ~source ~cmt in
          let prefix = "this binding only forwards its arguments; it is " in
          let messages =
            List.map
              (fun (_, f) -> Litany.Finding.message f)
              (Litany.Engine.Report.findings rep)
          in
          List.iter
            (fun m ->
              is_true ~msg:"message carries the eta-reduction claim"
                (String.starts_with ~prefix m))
            messages;
          is_true ~msg:"an opened callee is named as written"
            (List.mem (prefix ^ "eta-reducible to twice") messages);
          is_true ~msg:"the operator forward names ( + ) as written"
            (List.mem (prefix ^ "eta-reducible to ( + )") messages));
      cases "an operator is named as an expression" ~id:Fun.id
        [
          "( mod )";
          "( land )";
          "( lor )";
          "( lxor )";
          "( lsl )";
          "( lsr )";
          "( asr )";
          "( or )";
          "( * )";
          "( ** )";
          "( ! )";
          "( let* )";
          "( and+ )";
          "( .%() )";
          "Ops.( + )";
          "Ops.( mod )";
          "Ops.( let* )";
          {|\#method|};
          {|Raw.\#val|};
          "modulo";
          "letter";
        ] (fun name ->
          let rep = Support.report rule ~source ~cmt in
          let named =
            List.filter_map
              (fun (_, f) ->
                let m = Litany.Finding.message f in
                let suffix = " eta-reducible to " ^ name in
                if String.ends_with ~suffix m then Some name else None)
              (Litany.Engine.Report.findings rep)
          in
          equal (list string) [ name ] named);
    ]
  |> exit
