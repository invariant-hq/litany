(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"manual-record-update" ~group:Rule.Style ~since:"1.0"
    ~fix:Rule.Never ~summary:"record rebuilt field by field from one base"
    ~doc:
      {|A record expression that copies two or more fields verbatim from one
base record is `{ base with ... }` written longhand: more text, and the
reader must verify field by field that the copies are copies. When every
field is a verbatim copy of an immutable record, the expression is the
base itself.

    (* bad *)  { x = r.x; y = r.y; z = 15 }
    (* good *) { r with z = 15 }

Fires once per extension-less record expression in which some identifier
base has at least two fields copied verbatim, and more copied fields than
other fields — `l = b.l`, same label by
declaration identity: equal name and the same record type, so the
base necessarily has the constructed type and a cross-type rewrite —
suggesting `{ b with … }` against a different record type — is
structurally impossible. Fields copied from a different base, and
punned fields (which elaborate to bare identifiers, not accesses),
count as overrides and simply stay spelled out. When every field is a
copy the message says the record is the base itself — unless some
label is mutable, where the full rebuild is the deliberate copy idiom,
or the rebuilt record's type is not provably the base's (a rebuild
that changes a phantom parameter, `[ `ro ] t` to `[ `rw ] t`, or
leaves it free, `'a t -> 'b t`): there the base would not type-check
in its place, or would narrow the type, and the rule stays silent. A
base that is not an identifier (`(get r).x`) never counts:
re-evaluating it under `with` would change
effects. A one-copy record does not fire, nor one whose other fields
are as many as its copies (`{ x = r.x; y = r.y; z = 0; w = 0 }`) —
`{ b with ... }` would respell most of the literal, a deliberate
narrowing: a rebuild that mostly overrides is not an update idiom. No fix: the rewrite deletes
and reorders fields;
the message shows the target form. Fields arrive in the record type's
declaration order (the typedtree does not record source order), so
multi-override messages list overrides in declaration order — a
cosmetic note, not a defect. Same-typed serialization boilerplate that
copies deliberately for explicitness is what Style/off respects.

References: staticcheck S1016 (manually copied struct fields); zanuda
`record_punning`, whose text describes `{ r with … }`.|}
    ()

(* A record literal with no [with] extension — an expression already
   using [with] is the remedy and refuses at the view. *)
let plain_record = Pat.(erecord none)

(* One candidate copy source: a field access [b.l], capturing the
   accessed label and the subject, which must be an identifier. *)
let copy_source = Pat.(efield __)

(* Same label by declaration identity: equal name and [Path.same]
   record-type head. Same label implies same record type, so the base
   has the constructed type — the probe-pinned cross-type refusal. *)
let same_label l l' =
  String.equal (Pat.Lbl.name l) (Pat.Lbl.name l')
  &&
  match (Pat.Lbl.res_head l, Pat.Lbl.res_head l') with
  | Some p, Some p' -> Path.same p p'
  | _, _ -> false

(* [copy_base u f] is the base path and the base's type when field [f]
   is defined as a verbatim copy [l = b.l] of the very label it defines,
   and [None] when the field is an override of any kind. *)
let copy_base u f =
  match Pat.Field.definition f with
  | None -> None
  | Some d ->
      Option.join
        (Pat.run copy_source u d (fun lbl subject ->
             if same_label (Pat.Field.label f) lbl then
               Option.map
                 (fun base -> (base, subject.Typedtree.exp_type))
                 (Pat.run Pat.var u subject Fun.id)
             else None))

(* [same_type a b] proves two types equal, conservatively: one node
   after unification, or equal constructor heads over equal arguments,
   or two closed rows with the same present tags. Anything else refuses
   — two distinct type variables (a phantom parameter left free on each
   side, [let f r = { px = r.px; … }] : ['a ph -> 'b ph]), an
   abbreviation on one side only, objects, functions. Refusing is the
   safe direction: the message it gates claims [b] could replace the
   rebuild, which needs the two types equal. *)
let rec same_type a b =
  Types.eq_type a b
  ||
  match (Types.get_desc a, Types.get_desc b) with
  | Types.Tconstr (p, args, _), Types.Tconstr (q, brgs, _) ->
      Path.same p q
      && List.length args = List.length brgs
      && List.for_all2 same_type args brgs
  | Types.Tvariant r, Types.Tvariant r' -> same_row r r'
  | _ -> false

and same_row r r' =
  let present r =
    List.sort
      (fun (l, _) (l', _) -> String.compare l l')
      (List.filter_map
         (fun (l, f) ->
           match Types.row_field_repr f with
           | Types.Rabsent -> None
           | view -> Some (l, view))
         (Types.row_fields r))
  in
  let fields = present r and fields' = present r' in
  Types.row_closed r && Types.row_closed r'
  && List.length fields = List.length fields'
  && List.for_all2
       (fun (l, v) (l', v') ->
         String.equal l l'
         &&
         match (v, v') with
         | Types.Rpresent None, Types.Rpresent None -> true
         | Types.Rpresent (Some t), Types.Rpresent (Some t') -> same_type t t'
         | _ -> false)
       fields fields'

let count_copies base sources =
  List.length
    (List.filter
       (function Some (p, _) -> Path.same p base | None -> false)
       sources)

(* The base with the most verbatim copies; ties resolve to the first
   base in field order, keeping the finding deterministic. *)
let best_base sources =
  let distinct =
    List.rev
      (List.fold_left
         (fun acc -> function
           | Some (p, ty)
             when not (List.exists (fun (q, _) -> Path.same p q) acc) ->
               (p, ty) :: acc
           | _ -> acc)
         [] sources)
  in
  List.fold_left
    (fun best (p, ty) ->
      let n = count_copies p sources in
      match best with
      | Some (_, _, m) when m >= n -> best
      | _ -> Some (p, ty, n))
    None distinct

let rule =
  Rule.expr ~first:[ Pat.first plain_record ] meta @@ fun ctx e ->
  let u = Ctx.unit ctx in
  match Pat.run plain_record u e Fun.id with
  | None -> []
  | Some fields -> (
      let sources = List.map (copy_base u) fields in
      match best_base sources with
      | Some (base, base_ty, n) when n >= 2 && n > List.length fields - n ->
          let b = Path.name base in
          if n = List.length fields then
            if
              List.exists
                (fun f -> Pat.Lbl.is_mutable (Pat.Field.label f))
                fields
            then [] (* full rebuild of a mutable record: the copy idiom *)
            else if not (same_type base_ty e.exp_type) then []
              (* the rebuild changes the type (a phantom parameter): it is
                 not the base, and [= b] would not type-check *)
            else
              [
                Finding.v ~loc:e.exp_loc
                  (Printf.sprintf
                     "this record rebuilds %s field by field; it is %s itself" b
                     b);
              ]
          else
            let overrides =
              List.filter_map
                (fun (f, src) ->
                  match src with
                  | Some (p, _) when Path.same p base -> None
                  | Some _ | None -> Some (Pat.Lbl.name (Pat.Field.label f)))
                (List.combine fields sources)
            in
            [
              Finding.v ~loc:e.exp_loc
                (Printf.sprintf "copy the base with { %s with %s }" b
                   (String.concat "; "
                      (List.map (fun l -> l ^ " = ...") overrides)));
            ]
      | Some _ | None -> [])
