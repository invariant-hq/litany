(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(* The command line: cmdliner group, one [Cli_*] module per subcommand,
   every one over the catalog [main] is given. Adapters, loader, engine and
   renderer are assembled here and only here — no [lib/] domain has a
   process entry; a binary is [main] applied to a catalog. *)

open Cmdliner

(* dune-build-info is not in the lock; the version is pinned at the first
   release. *)
let version = "dev"

let man =
  [
    `S Manpage.s_description;
    `P
      "$(mname) lints OCaml through the compiler's own artifacts: it joins \
       each compilation unit's editable source with its compiled .cmt and runs \
       rules over the typedtree the compiler already built.";
    `P
      "$(b,litany check) runs the built-in rules over every admitted unit \
       ($(b,--list-units) prints the admission listing; $(b,--fix) applies the \
       findings' safe fixes; $(b,--format) picks the report surface). \
       $(b,litany rules) lists the catalog and $(b,litany explain) prints one \
       rule's full documentation — both derive from the declarations the \
       engine runs.";
    `P
      "The build-integration commands: $(b,litany unit) lints one unit inside \
       the build (its argv is the roster), and $(b,litany units) saves the \
       workspace roster as the unit file any build system can produce for \
       $(b,litany check --units). Under dune, $(b,litany check) itself runs as \
       a build action through one user-written rule (see the build-integration \
       manual).";
  ]

(* [`Auto]: pager on a terminal, plain text into a pipe. *)
let default = Term.(ret (const (`Help (`Auto, None))))

(* The public surface is exactly these five (maintainer directive): the
   linter and its build integration, no developer workflows. *)
let tool ~name ~catalog =
  let info =
    Cmd.info name ~version ~doc:"Lint OCaml from its compiled artifacts." ~man
      ~exits:Cli_common.exits
  in
  Cmd.group ~default info
    [
      Cli_check.cmd ~catalog;
      Cli_rules.cmd ~catalog;
      Cli_explain.cmd ~catalog;
      Cli_unit.cmd ~catalog;
      Cli_units.cmd;
    ]

(* A name answers to one rule: configuration, selection, suppression and
   [explain] each resolve a name or a tombstone alias to one rule, so a
   second claim would be shadowed without a word (or, two rules selected
   under one name, the engine's internal error). Each rule's own claims are
   deduplicated: a rule listing its name among its aliases shadows nothing. *)
let clash catalog =
  let claimed = Hashtbl.create 128 in
  let exception Clash of string * (int * Litany.Rule.t) * (int * Litany.Rule.t)
    in
  let claim entry n =
    match Hashtbl.find_opt claimed n with
    | Some first -> raise_notrace (Clash (n, first, entry))
    | None -> Hashtbl.replace claimed n entry
  in
  match
    List.iteri
      (fun i r ->
        List.iter
          (claim (i + 1, r))
          (List.sort_uniq String.compare
             (Litany.Rule.name r :: Litany.Rule.renamed_from r)))
      catalog
  with
  | () -> None
  | exception Clash (n, first, second) -> Some (n, first, second)

(* Both claimants by catalog position: two rules declared under one name
   differ in nothing else the message could print. *)
let claimant n (i, r) =
  Printf.sprintf "%s of rule %S (catalog entry %d)"
    (if String.equal (Litany.Rule.name r) n then "the name" else "a former name")
    (Litany.Rule.name r) i

(* The compiler's lexer keeps its keyword table in process-global state,
   filled by the first parse — and [Path.name], [Pprintast] and [Oprint]
   consult it to decide whether a name prints raw-escaped ([\#mod]). Left
   to the first parse, a message's bytes would depend on which unit this
   process happened to parse first: on [-j], on the cache. Filled once here,
   before anything runs, every process — workers are forks — prints the
   same bytes. *)
let main ?(name = "litany") catalog =
  Lexer.init ();
  exit
    (match clash catalog with
    | Some (n, first, second) ->
        Cli_common.refuse "the catalog claims %S twice: %s and %s" n
          (claimant n first) (claimant n second)
    | None -> Cli_common.code_of_eval (Cmd.eval' (tool ~name ~catalog)))
