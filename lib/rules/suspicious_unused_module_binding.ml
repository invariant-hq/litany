(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"suspicious-unused-module-binding" ~group:Rule.Suspicious
    ~since:"1.0" ~fix:Rule.Never
    ~summary:"module binding the unit never uses and never exports"
    ~doc:
      {|A named module binding that the unit never references, and that
nothing outside the unit can reference, is dead text: a local
`let module M = … in e` whose body never mentions `M`, or a toplevel
`module M = …` in a unit whose interface does not export `M`. The
compiler's warning 60 makes exactly this judgment soundly — and ships
disabled in every mainstream default, so in practice no one has ever
seen it. This rule makes the same judgment from the artifact,
config-independently: uses are counted by resolved identity over every
path the typedtree stores, and export is read from the unit's own
compiled interface.

    (* bad *)  let module Tbl = Hashtbl.Make (Int) in body  (* Tbl unseen *)
    (* good *) module _ = struct let () = register () end   (* effect-only *)

Fires at the binder's name when it is never used: for a `let module`
unit-wide emptiness is exactly body emptiness; for a toplevel binding
the interface must exist and hide the name — a unit without an `.mli`
exports everything through its inferred signature and stays silent,
exactly where an enabled warning 60 is also silent. Module bindings
nested inside sub-structures need per-path signature reasoning and are
recorded false negatives; `module rec` groups are not checked.
The anonymous `module _ = …` is the sanctioned effect-only spelling
and refuses by construction. A toplevel `module List = struct end` is
a deliberate shadow — it makes every later `List.x` an error — and does
not fire. A binding under `[@@@warning "-60"]` (the compiler's ocamldep
idiom, `module Str = Ast_helper.Str`) is a known false positive: the
rule does not read warning attributes; allow it with its reason. A
stale `.cmti` can misreport what the interface exports and skew the
gate. No fix: a module body can perform
effects at initialization, so deletion is never mechanical.

References: OCaml 5.5 `utils/warnings.ml:485-486`, warning 60
`unused-module`: "Unused module declaration."; `utils/warnings.ml:884`,
the compiler's default set, which leaves 60 off:
`+a-4-7-9-27-29-30-32..42-44-45-48-50-60-66..70-74`.|}
    ()

let local_message = "this local module is never used"

let toplevel_message =
  "this module is never used in the unit and its interface does not export it"

(* Export is by name at the interface; signature [include]s arrive
   pre-expanded in [sig_type]. Only [Exported]-visibility rows count —
   the hand-rolled walk carries the visibility filter. *)
let exports_module (sg : Typedtree.signature) name =
  List.exists
    (function
      | Types.Sig_module (id, _, _, _, Types.Exported) ->
          String.equal (Ident.name id) name
      | _ -> false)
    sg.sig_type

(* [empty_shadow u m] is [true] iff the unit's root binds [m] to
   [struct end]: a deliberate shadow, unused by design. *)
let empty_shadow u m =
  List.exists
    (fun (item : Typedtree.structure_item) ->
      match item.str_desc with
      | Typedtree.Tstr_module
          {
            mb_id = Some id;
            mb_expr =
              {
                mod_desc = Typedtree.Tmod_structure { str_items = []; _ };
                _;
              };
            _;
          } ->
          Ident.same id m
      | _ -> false)
    (Unit.implementation u).str_items

(* Structural gates first, [module_uses] last: units that
   cannot fire never build the index. *)
let rule =
  Rule.module_binding meta @@ fun ctx mb ->
  let u = Ctx.unit ctx in
  match Rule.Module_binding.id mb with
  | None -> []
  | Some m ->
      let position = Rule.Module_binding.position mb in
      let eligible =
        (not (Rule.Module_binding.loc mb).Location.loc_ghost)
        &&
        match position with
        | Rule.Module_binding.Local -> true
        | Rule.Module_binding.Nested -> false
        | Rule.Module_binding.Toplevel -> (
            match Unit.interface u with
            | None -> false
            | Some sg -> not (exports_module sg (Ident.name m)))
      in
      if
        eligible
        && Unit.module_uses u m = []
        && not (position = Rule.Module_binding.Toplevel && empty_shadow u m)
      then
        let message =
          match position with
          | Rule.Module_binding.Local -> local_message
          | Rule.Module_binding.Toplevel | Rule.Module_binding.Nested ->
              toplevel_message
        in
        [ Finding.v ~loc:(Rule.Module_binding.name_loc mb) message ]
      else []
