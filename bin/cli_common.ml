(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Cmdliner

(* The stable exit contract: 0 clean, 1 not clean (an open finding,
   something not judged, or a run nothing vouches for), 2 could not run — one table, declared on every
   command. The codes themselves live with the driver ([Litany.Driver] —
   its results are these codes); this module re-exports them beside the
   cmdliner-facing mapping below. *)
let exit_ok = Litany.Driver.exit_ok
let exit_unclean = Litany.Driver.exit_unclean
let exit_refusal = Litany.Driver.exit_refusal

let exits =
  [
    Cmd.Exit.info exit_ok
      ~doc:
        "the run is vouched, every selected rule judged every unit the run was \
         asked about, and no finding is open.";
    Cmd.Exit.info exit_unclean
      ~doc:
        "not clean: at least one open finding, something was not judged (a \
         skipped unit, a withheld rule, a rule that raised on a unit, a failed \
         build), or nothing vouches for the build. A $(b,--fix) run inside \
         dune that wrote corrections exits 0: dune processes corrections only \
         from actions that exit 0.";
    Cmd.Exit.info exit_refusal
      ~doc:
        "litany could not run: bad arguments, a configuration that does not \
         parse, an adapter refusal, or an internal error outside a rule.";
  ]

(* cmdliner reserves 124 for command-line parse errors and 125 for
   unexpected exceptions; both fold into could-not-run (2) — an exception
   that escapes to cmdliner is an internal error outside any rule. The
   mapping lives here so the contract has one home. *)
let code_of_eval = function 124 | 125 -> exit_refusal | code -> code
let refuse = Litany.Driver.refuse

let root =
  let doc = "Run against the workspace rooted at $(docv)." in
  Arg.(value & opt dir "." & info [ "root" ] ~docv:"DIR" ~doc)

(* Any value counts as set and is never parsed — dune's own declared
   contract for "you are running as an action" (the single-writer model's
   ownership signal, doc/dev/design.md, Fixes). *)
let inside_dune () = Sys.getenv_opt "INSIDE_DUNE" <> None

(* The two [Rule.meta]-vocabulary helpers more than one command renders:
   the fix-promise word and name-or-alias resolution
   over the built-in catalog. Refusal wording (did-you-mean, rename
   warnings) stays with each caller — the voices differ, the lookup must
   not. *)
let fix_word r = Litany.Fix.availability_to_string (Litany.Rule.fix r)

(* The built-in catalog, spelled once for the whole CLI:
   every subcommand reads it here, so a custom binary's full-CLI
   copy extends the catalog at exactly one site. *)
let catalog = Litany_rules.all

let find_rule name =
  match
    List.find_opt (fun r -> String.equal (Litany.Rule.name r) name) catalog
  with
  | Some r -> Some (`Exact r)
  | None ->
      Option.map
        (fun r -> `Renamed r)
        (List.find_opt
           (fun r -> List.mem name (Litany.Rule.renamed_from r))
           catalog)
