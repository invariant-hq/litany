(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta ~closed_world =
  Rule.meta ~name:"unused-export" ~group:Rule.Suspicious
    ~stability:Rule.Stability.Nursery ~since:"1.0" ~fix:Rule.Never
    ~summary:"exported value used only inside its own unit"
    ~doc:
      (Printf.sprintf
         {|An exported value that only its own unit uses is surface a
maintainer must read, document, and keep compiling for nobody. The
finding anchors at the declaration — the `.mli` line when the unit has
one. A value nothing live uses is `dead-code`'s finding, never this
one.

    (* bad *)  val helper : int -> int   (* only its own unit calls it *)
    (* good *) drop it from the interface

The rule needs `(closed-world true)`: every library is public, and its
exports have consumers outside every universe litany can enumerate%s.
An allow for `dead-code` keeps a declaration alive; it names that rule,
so it does not exempt the declaration from this one. Executables and
tests have no interface surface. Value declarations only. The rule runs
only on a vouched run over the whole workspace in which every unit was
judged; otherwise it is withheld. No fix: deleting an export is an
interface decision.

References: elm-review `NoUnused.Exports`, reanalyze and LexiFi's
dead_code_analyzer report unused exports; Error Prone `UnusedMethod` is
the Java counterpart.|}
         (if closed_world then " (this catalog was configured closed-world)"
          else ""))
    ()

let report ~closed_world facts =
  if not closed_world then []
  else
    List.map
      (fun (f : Project_facts.finding) ->
        Finding.v ~loc:f.anchor
          (Printf.sprintf
             "%s is exported but never used by another unit in this workspace"
             f.name))
      (snd (Project_facts.solve facts))

let v ~closed_world =
  Rule.project (meta ~closed_world)
    ~collect:(Project_facts.collect ~closed_world)
    ~report:(report ~closed_world)

let rule = v ~closed_world:false
