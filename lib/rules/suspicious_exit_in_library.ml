(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"suspicious-exit-in-library" ~group:Rule.Restriction
    ~since:"1.0" ~fix:Rule.Never ~summary:"exit referenced in library code"
    ~doc:
      {|`Stdlib.exit` terminates the process, runs the `at_exit` handlers,
and denies every caller above the library a say. Inside library code
that is a policy usurpation and a classic source of test hostility:
the test runner dies with the library. Executables own their exit;
libraries raise.

    (* bad *)  let load path = if bad path then exit 1 else parse path
    (* good *) let load path = if bad path then invalid_arg "load" else parse path

Why restrict this? Exiting is the right call for some libraries: an
inline-test runner whose job is to end the process, a CLI-support
library, a signal handler that re-raises the signal's default action
and exits if it returns. The claim is a boundary policy about which
layer owns the process, and the rule is kind-gated to libraries — the
gate is the tell that it is policy, not defect detection (the
suspicious-print-debugging page's test) — so it sits in the
`restriction` tier: off even under `--select all`, cherry-picked by a
workspace that has adopted the boundary.

Fires once per resolved reference to `Stdlib.exit` — aliasing an exit
is an exit — and only in units whose roster kind is `Library`; a unit
whose roster carries no kind is deliberately silent: a metadata-gated
rule degrades to silence, never to guessing. `raise Exit` constructs
the `Stdlib.Exit` exception, not a reference to `exit`; `at_exit` is a
different declaration; a shadowing local `exit` resolves to a local
declaration — none fire. A library's deliberate `fatal`/`usage` helper
is what `[@litany.allow "suspicious-exit-in-library: ..."]` with a
reason documents. No fix: the replacement error path is a design
decision.

References: OCaml 5.5 `stdlib.mli:1332-1334`, on `exit`: "All open
output channels are flushed with [flush_all]. The callbacks registered
with {!Domain.at_exit} are called followed by those registered with
{!Stdlib.at_exit}." Clippy `exit` (restriction).|}
    ~kind_gated:true ()

let exit_ident = Pat.(ident "Stdlib.exit")

let rule =
  Rule.expr ~first:[ Pat.first exit_ident ] meta @@ fun ctx e ->
  let u = Ctx.unit ctx in
  match Unit.kind u with
  | Some Unit.Library -> (
      match Pat.run exit_ident u e () with
      | Some () ->
          [
            Finding.v ~loc:e.exp_loc
              "exit in library code terminates the whole process";
          ]
      | None -> [])
  | Some Unit.Executable | Some Unit.Test | None -> []
