(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"suspicious-variant-arity-tuple" ~group:Rule.Perf
    ~since:"1.0" ~fix:Rule.Never
    ~summary:"constructor whose one argument is a parenthesized tuple"
    ~doc:
      {|`C of int * int` declares a two-field constructor — one block,
fields inline. `C of (int * int)` declares a one-field constructor
whose field is a boxed tuple — an extra allocation and an extra
indirection on every construction and every match, invisible at most
use sites because the pattern `C (x, y)` happens to typecheck against
both.

    (* bad *)  type t = Pair of (int * int)
    (* good *) type t = Pair of int * int
    (* good *) type point = int * int
               type t = Pair of point

Fires once per constructor whose argument list is exactly one
parenthesized tuple type, at that type — GADT constructors included:
`B : (int * int) -> t` draws the same representation line as
`D of (int * int)`. Declarations under `[@@unboxed]` are exempt (the
attribute requires the single-argument form, so the boxing complaint
is void), as is a tuple among several fields (`C of (int * int) *
string` has no flat spelling — the parentheses are load-bearing), a
named tuple type (`C of point` — the sanctioned spelling when the
tuple-as-one-value is the choice), a labelled tuple (`C of (int *
ms:int)`, OCaml 5.4: constructor fields cannot carry labels, so there
is no flat spelling either), and a re-export with a manifest (`type t =
M.t = C of (int * int)` must repeat `M.t`'s constructors; the finding
belongs at `M.t`). No fix: flattening changes the
runtime representation and breaks every `C p`-as-value use site; the
remedy is a decision, stated in the message.|}
    ()

let message name =
  Printf.sprintf
    "%s of (a * b) declares one boxed tuple field — %s of a * b declares two \
     inline fields; name the tuple type if the boxing is deliberate"
    name name

let unboxed (attrs : Parsetree.attributes) =
  List.exists
    (fun (a : Parsetree.attribute) ->
      String.equal a.attr_name.txt "unboxed"
      || String.equal a.attr_name.txt "ocaml.unboxed")
    attrs

(* [Pat.ttuple] admits unlabeled tuple types only: a labelled one (5.4)
   refuses, and the component list is never read. *)
let tuple = Pat.(ttuple drop)

(* A manifest ([type t = M.t = …]) repeats another declaration's
   constructors: the spelling is fixed there. *)
let decl_findings u (d : Typedtree.type_declaration) =
  match d.typ_kind with
  | Typedtree.Ttype_variant cds
    when Option.is_none d.typ_manifest && not (unboxed d.typ_attributes) ->
      List.filter_map
        (fun (cd : Typedtree.constructor_declaration) ->
          match cd.cd_args with
          | Typedtree.Cstr_tuple [ ct ]
            when Option.is_some (Pat.run tuple u ct ()) ->
              Some (Finding.v ~loc:ct.ctyp_loc (message cd.cd_name.txt))
          | _ -> None)
        cds
  | _ -> []

let rule =
  Rule.type_decl meta @@ fun ctx ds ->
  List.concat_map (decl_findings (Ctx.unit ctx)) ds
