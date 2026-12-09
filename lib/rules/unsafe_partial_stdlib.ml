(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"unsafe-partial-stdlib" ~group:Rule.Restriction ~since:"1.0"
    ~fix:Rule.Never ~summary:"reference to a partial stdlib eliminator"
    ~doc:
      {|The stdlib's partial eliminators raise on the case their type admits
but their contract excludes: `List.hd` and `List.tl` raise `Failure` on
`[]`, `List.nth` raises on short lists and negative indices, `Option.get`
raises `Invalid_argument` on `None`, and `Result.get_ok`/`get_error`
raise on the other constructor. The string conversions
`int_of_string`, `float_of_string`, `bool_of_string`, and
`Int32`/`Int64`/`Nativeint`/`Float.of_string` raise on malformed input.
Each has a total spelling — a match, `List.nth_opt`, `Option.value`,
`Result.get_ok'` with its carried message, or the conversion's `_opt`
sibling.

    (* bad *)  Option.get (find_user id)
    (* good *) match find_user id with Some u -> … | None -> …

Why restrict this? Partiality is a legitimate tool — a raise in a
failing test is the test doing its job, and field review measured
exactly that population (261 findings on one real workspace, 246 of
them in test code, the sampled remainder contract-true). A partial
eliminator is a finding only where the house has banned the idiom in
favor of total spellings, so the rule is house policy in the
`restriction` tier — off even under `--select all`, cherry-picked by
exact name, with `[@litany.expect]` as the per-call justification
trail.

Fires once per reference that resolves to a listed `Stdlib` declaration
— saturated calls, partial applications, and first-class uses alike, and
through aliases and `open`. Shadowed modules, values merely named `hd`,
the `_opt`/`value` siblings, and the `Not_found` retrieval protocol
(`List.find`, `Hashtbl.find`, `Sys.getenv`, …) deliberately do not fire.
No fix: each remedy restructures control flow.

References: OCaml 5.5 stdlib, the `@raise` clauses at `list.mli:78`,
`:83`, `:89-90`, `option.mli:39`, `result.mli:40`, and `stdlib.mli:744-745`
("Same as {!Stdlib.int_of_string_opt}, but raise [Failure
"int_of_string"] instead of returning [None]."). Counterparts, all
opt-in: Clippy `unwrap_used`, `expect_used`, `get_unwrap` and
`indexing_slicing`; HLint's `partial` group; WartRemover
`OptionPartial`; FSharpLint `NoPartialFunctions`. When GHC made its
warning on `head` and `tail` default, the proposal noted that turning
it off is "a sensible thing to do, for example, in a test suite"
(https://github.com/haskell/core-libraries-committee/issues/87).|}
    ()

(* One pattern and one remedy-naming message per listed declaration;
   reference-level matching is the outdated-str-module mechanism. *)
let table =
  List.map
    (fun (name, message) -> (Pat.ident name, message))
    [
      ("Stdlib.List.hd", "List.hd raises on []; match on the list");
      ("Stdlib.List.tl", "List.tl raises on []; match on the list");
      ( "Stdlib.List.nth",
        "List.nth raises on short lists and negative indices; use List.nth_opt"
      );
      ( "Stdlib.Option.get",
        "Option.get raises on None; match or use Option.value" );
      ( "Stdlib.Result.get_ok",
        "Result.get_ok raises on Error; match or use Result.get_ok'" );
      ( "Stdlib.Result.get_error",
        "Result.get_error raises on Ok; match on the result" );
      ( "Stdlib.int_of_string",
        "int_of_string raises on malformed input; use int_of_string_opt" );
      ( "Stdlib.float_of_string",
        "float_of_string raises on malformed input; use float_of_string_opt" );
      ( "Stdlib.bool_of_string",
        "bool_of_string raises on malformed input; use bool_of_string_opt" );
      ( "Stdlib.Int32.of_string",
        "Int32.of_string raises on malformed input; use Int32.of_string_opt" );
      ( "Stdlib.Int64.of_string",
        "Int64.of_string raises on malformed input; use Int64.of_string_opt" );
      ( "Stdlib.Nativeint.of_string",
        "Nativeint.of_string raises on malformed input; use \
         Nativeint.of_string_opt" );
      ( "Stdlib.Float.of_string",
        "Float.of_string raises on malformed input; use Float.of_string_opt" );
    ]

let rule =
  Rule.expr meta @@ fun u e ->
  let rec first = function
    | [] -> []
    | (p, message) :: rest -> (
        match Pat.run p u e () with
        | Some () -> [ Finding.v ~loc:e.exp_loc message ]
        | None -> first rest)
  in
  first table
