(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Windtrap
module Support = Rules_test_support

let suite name rule =
  let source = Printf.sprintf "fixtures/fix_repr_%s.ml" name in
  let cmt =
    Printf.sprintf "fixtures/.fix_repr.objs/byte/fix_repr_%s.cmt" name
  in
  test
    (Printf.sprintf "%s fires on the marked Repr comparisons"
       (Litany.Rule.name rule))
    (fun () -> Support.check_markers rule ~source ~cmt)

let () =
  Windtrap.run "stdlib-repr"
    [
      suite "ifc" Litany_rules.Invalid_function_comparison.rule;
      suite "inc" Litany_rules.Invalid_nan_comparison.rule;
      suite "sfmm" Litany_rules.Suspicious_float_min_max.rule;
      suite "spco" Litany_rules.Suspicious_polymorphic_compare_on_opaque.rule;
      suite "spe" Litany_rules.Suspicious_physical_equality.rule;
    ]
  |> exit
