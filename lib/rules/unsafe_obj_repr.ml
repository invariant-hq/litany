(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"unsafe-obj-repr" ~group:Rule.Restriction
    ~stability:Rule.Stability.Nursery ~since:"1.0" ~fix:Rule.Never
    ~summary:"use of an Obj representation primitive"
    ~doc:
      {|`Obj.repr` and `Obj.obj` are `Obj.magic` split into two halves, and
`Obj.field`, `Obj.set_field`, `Obj.tag`, `Obj.size` and their peers read
and write the runtime representation of a value below the type system:
the checker accepts any use, and a mistake is memory corruption at run
time, not a compile error. `obj.mli` opens with the warning: "Operations
on internal representations of values. Not for the casual user."

    (* bad *)  let tag_of (v : t) = Obj.tag (Obj.repr v)
    (* good *) a match on the variant, or a documented unsafe module
               boundary reviewed on its own

Why restrict this? Like `Obj.magic`, every real use is a deliberate
kernel — a serializer, a hash-consing table, a generic printer — that was
justified where it was written, so "no `Obj`" is a house ban a workspace
adopts, not a universal improvement. And a ban that only names
`Obj.magic` misses most of what it means to inventory: the same cast is
spelled `Obj.repr`/`Obj.obj` more often than `Obj.magic`. So this rule
is `restriction`-tier policy beside `unsafe-obj-magic`: off even under
`--select all`, cherry-picked by exact name, with the reviewed boundary
carrying its `[@litany.allow]` justification.

Fires at every identifier expression whose resolved identity is one of
`Stdlib.Obj`'s `repr`, `obj`, `field`, `set_field`, `tag`, `size`,
`is_block`, `is_int`, `double_field`, `set_double_field`, `raw_field`,
`set_raw_field`, `new_block`, `dup`, `with_tag`, or `add_offset` —
direct calls, opened uses, and first-class references alike, at the
identifier itself. `Obj.magic` (its own rule, `unsafe-obj-magic`),
`Obj.reachable_words`, the tag constants, the `Obj.Extension_constructor`
and `Obj.Ephemeron` submodules, shadowed same-spelling definitions, and
unresolved identities deliberately do not fire. There is no automatic
fix.

References: OCaml 5.5 stdlib, `obj.mli:16-18`: "Operations on internal
representations of values. Not for the casual user."; `obj.mli:43-45`,
when using flambda: "[set_field] MUST NOT be called on immutable
blocks."|}
    ()

let members =
  [
    "repr";
    "obj";
    "field";
    "set_field";
    "tag";
    "size";
    "is_block";
    "is_int";
    "double_field";
    "set_double_field";
    "raw_field";
    "set_raw_field";
    "new_block";
    "dup";
    "with_tag";
    "add_offset";
  ]

(* One pattern per member, so the message names the member resolved —
   [Obj.tag] even when the author spelled it through an alias. *)
let table = List.map (fun n -> (Pat.ident ("Stdlib.Obj." ^ n), n)) members

(* A path always ends in the declared value's name (a renaming [let] mints
   a new identity), so the last component is a sound, string-cheap
   prefilter before the identity test. *)
let rule =
  Rule.expr meta @@ fun u e ->
  match e.exp_desc with
  | Typedtree.Texp_ident (p, _, _) when List.mem (Path.last p) members -> (
      match List.find_opt (fun (p, _) -> Pat.run p u e () <> None) table with
      | Some (_, n) ->
          [
            Finding.v ~loc:e.exp_loc
              ("Obj." ^ n
             ^ " works on the runtime representation, below the type system");
          ]
      | None -> [])
  | _ -> []
