(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta ~closed_world =
  Rule.meta ~name:"dead-code" ~group:Rule.Suspicious
    ~stability:Rule.Stability.Nursery ~since:"1.0" ~fix:Rule.Never
    ~summary:"value declaration no root reaches"
    ~doc:
      (Printf.sprintf
         {|A value declaration that no chain of uses reaches from a root is
dead: nothing uses it, or only dead code does. Uses are read from the
typed tree, so a use a rewriter wrote counts, and a group of
declarations that only use each other (a dead island, mutual recursion
included) is reported whole.

    (* bad *)  let helper x = x + 1   (* nothing live uses it *)
    (* good *) delete it

Roots: every module-level effect of every unit (`let () = ...`, an
expression, a functor application), tests included; the exports of
libraries (every library is public)%s; and declarations carrying
`[@@litany.allow "dead-code: reason"]` in the `.ml` or the `.mli` (what
such a declaration uses stays alive too). An inclusion check (a module
ascription, a functor application, packing a first-class module) uses
the definitions it requires.

Value declarations of the unit's own files only: a functor instance's
members, values inside a functor's body, and generated declarations are
never reported, and constructors, fields, types and modules are out of
scope. The rule runs only on a vouched run over the whole workspace in
which every unit was judged; otherwise it is withheld. No fix: deleting
code is a judgment about intent.

References: the OCaml dead-code analyzers reanalyze and LexiFi's
dead_code_analyzer read uses from typed trees; Error Prone
`UnusedMethod`; elm-review `NoUnused.Exports`.|}
         (if closed_world then " (closed-world here: they are candidates)"
          else ""))
    ()

let report facts =
  List.map
    (fun (f : Project_facts.finding) ->
      Finding.v ~loc:f.anchor
        (match f.user with
        | None -> Printf.sprintf "%s is unused" f.name
        | Some user ->
            Printf.sprintf "%s is used only by unused code (%s)" f.name user))
    (fst (Project_facts.solve facts))

let v ~closed_world =
  Rule.project (meta ~closed_world)
    ~collect:(Project_facts.collect ~closed_world)
    ~report

let rule = v ~closed_world:false
