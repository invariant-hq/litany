(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"unsafe-identity-external" ~group:Rule.Restriction
    ~stability:Rule.Stability.Nursery ~since:"1.0" ~fix:Rule.Never
    ~summary:"use of a %identity external declared outside Stdlib"
    ~doc:
      {|An `external` bound to the `"%identity"` primitive is `Obj.magic`
under another name: the stdlib declares `Obj.magic` exactly that way, and
the declared type is whatever the author wrote, so the checker accepts a
cast between any two types and a wrong one is memory corruption at run
time, not a compile error.

    (* bad *)  external fd_number : Unix.file_descr -> int = "%identity"
               … fd_number fd …
    (* good *) a typed conversion, or a documented unsafe module boundary
               reviewed on its own

Why restrict this? The population is deliberate representation casts —
an enum to its index, a tagged union of small and big integers, a file
descriptor to its number — each justified where it was written. A house
that bans `Obj.magic` (`unsafe-obj-magic`) bans the cast, not the
spelling; without this rule the same cast spelled `"%identity"` passes.
It is `restriction`-tier policy: off even under `--select all`,
cherry-picked by exact name.

Fires once per `%identity` external per unit: every identifier
expression whose value description is an `external` with the
`"%identity"` primitive, declared outside the stdlib's compilation units
with different argument and result types, joins its declaration's
cluster — direct calls and first-class references alike, in the
declaring unit and in every unit that sees the declaration through an
interface written `external` — and the cluster is one finding at the
first use, its message carrying the count. The cast is decided once,
where it is declared; one reviewed unit uses four such casts 90 times,
and a finding per use would bury the four. In preprocessed units the
collapse is off and every use reports individually.

The stdlib's own `%identity` externals (`Obj.magic`, `Obj.repr`,
`Obj.obj`: `unsafe-obj-magic`'s and `unsafe-obj-repr`'s;
`Char.unsafe_chr` and kin; `CamlinternalOO`'s), an identity from a type
to itself (`external id : 'a -> 'a`, `int -> int`: Base declares a
dozen, none a cast), the `external` declaration itself, a value
re-exported through `val` (the interface hides the primitive), and later
uses of a value bound to a call (`let none = no_token ()`: the call
already fired) deliberately do not fire. The same-type test reads the
declared types without expanding abbreviations, so `seed -> state` over
one `int` still fires. There is no automatic fix.

References: OCaml 5.5 stdlib, `obj.mli:25-27`: `external repr : 'a -> t
= "%identity"`, `external obj : t -> 'a = "%identity"`, `external magic
: 'a -> 'b = "%identity"`. The compiler is silent under `-w +A`.|}
    ()

(* The declaring compilation unit is the boundary, as [Pat.from_unit]'s
   is: the stdlib library's units are [Stdlib], its [Stdlib__*] members,
   and the [Camlinternal*] support units. *)
let in_stdlib (uid : Shape.Uid.t) =
  match uid with
  | Shape.Uid.Item { comp_unit; _ } | Shape.Uid.Compilation_unit comp_unit ->
      String.equal comp_unit "Stdlib"
      || String.starts_with ~prefix:"Stdlib__" comp_unit
      || String.starts_with ~prefix:"Camlinternal" comp_unit
  | _ -> false

(* [same a b] is type identity read structurally off the declared scheme:
   the same type variable, or the same constructor over the same
   arguments. No abbreviation is expanded, so a [seed -> state] pair over
   one [int] reads as two types: conservative, it fires. Since OCaml 5.5
   an arrow's argument type is a trivial [Tpoly] node. *)
let rec same a b =
  let strip t =
    match Types.get_desc t with Types.Tpoly (body, []) -> body | _ -> t
  in
  let a = strip a and b = strip b in
  Types.eq_type a b
  ||
  match (Types.get_desc a, Types.get_desc b) with
  | Types.Tconstr (p, xs, _), Types.Tconstr (q, ys, _) ->
      Path.same p q
      && List.compare_lengths xs ys = 0
      && List.for_all2 same xs ys
  | _ -> false

(* An identity from a type to itself ([external id : 'a -> 'a], Base's
   kind) casts nothing. *)
let casts (vd : Types.value_description) =
  match Types.get_desc vd.val_type with
  | Types.Tarrow (_, a, r, _) -> not (same a r)
  | _ -> true

let message name =
  name ^ " is a %identity external: an unchecked cast, as Obj.magic"

(* The non-ghost uses of [uid] in [u], in traversal order: the cluster a
   finding speaks for (the [outdated-str-module] precedent — a ghost use
   neither anchors, since the emit contract would drop the anchor and the
   cluster with it, nor counts). *)
let spelled u uid =
  List.filter (fun (l : Location.t) -> not l.loc_ghost) (Unit.uses u uid)

let rule =
  Rule.expr ~first:[ Pat.first Pat.var ] meta @@ fun ctx e ->
  let u = Ctx.unit ctx in
  match e.exp_desc with
  | Typedtree.Texp_ident (path, _, vd) -> (
      match vd.val_kind with
      | Types.Val_prim p
        when String.equal (Primitive.byte_name p) "%identity"
             && (not (in_stdlib vd.val_uid))
             && casts vd -> (
          let name = Path.last path in
          if Unit.preprocessed u then
            (* Collapse off: rewriter-spliced locations cannot be trusted
               to anchor a whole cluster. *)
            [ Finding.v ~loc:e.exp_loc (message name) ]
          else
            match spelled u vd.val_uid with
            | anchor :: _ when anchor <> e.exp_loc -> []
            | _ :: _ :: _ as cluster ->
                [
                  Finding.v ~loc:e.exp_loc
                    (message name ^ " (used "
                    ^ string_of_int (List.length cluster)
                    ^ " times in this unit)");
                ]
            | [ _ ] | [] -> [ Finding.v ~loc:e.exp_loc (message name) ])
      | _ -> [])
  | _ -> []
