(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

type t =
  (* One per [exp_desc] constructor. *)
  | Texp_ident
  | Texp_constant
  | Texp_let
  | Texp_function
  | Texp_apply
  | Texp_match
  | Texp_try
  | Texp_tuple
  | Texp_construct
  | Texp_variant
  | Texp_record
  | Texp_atomic_loc
  | Texp_field
  | Texp_setfield
  | Texp_array
  | Texp_ifthenelse
  | Texp_sequence
  | Texp_while
  | Texp_for
  | Texp_send
  | Texp_new
  | Texp_instvar
  | Texp_setinstvar
  | Texp_override
  | Texp_assert
  | Texp_lazy
  | Texp_object
  | Texp_pack
  | Texp_letop
  | Texp_unreachable
  | Texp_extension_constructor
  | Texp_struct_item
  (* One per [pat_desc] constructor. *)
  | Tpat_any
  | Tpat_var
  | Tpat_alias
  | Tpat_constant
  | Tpat_tuple
  | Tpat_construct
  | Tpat_variant
  | Tpat_record
  | Tpat_array
  | Tpat_lazy
  | Tpat_value
  | Tpat_exception
  | Tpat_or
  (* One per [str_desc] constructor. *)
  | Tstr_eval
  | Tstr_value
  | Tstr_primitive
  | Tstr_type
  | Tstr_typext
  | Tstr_exception
  | Tstr_module
  | Tstr_recmodule
  | Tstr_modtype
  | Tstr_open
  | Tstr_class
  | Tstr_class_type
  | Tstr_include
  | Tstr_attribute
  (* The sorts without constructors. *)
  | Value_binding
  | Value_description
  | Type_declaration
  | Constructor_declaration
  | Label_declaration
  | Extension_constructor
  | Module_binding
  | Core_type
  | Name

(* {1 Typed heads} *)

let of_expression (e : Typedtree.expression) =
  match e.exp_desc with
  | Typedtree.Texp_ident _ -> Texp_ident
  | Typedtree.Texp_constant _ -> Texp_constant
  | Typedtree.Texp_let _ -> Texp_let
  | Typedtree.Texp_function _ -> Texp_function
  | Typedtree.Texp_apply _ -> Texp_apply
  | Typedtree.Texp_match _ -> Texp_match
  | Typedtree.Texp_try _ -> Texp_try
  | Typedtree.Texp_tuple _ -> Texp_tuple
  | Typedtree.Texp_construct _ -> Texp_construct
  | Typedtree.Texp_variant _ -> Texp_variant
  | Typedtree.Texp_record _ -> Texp_record
  | Typedtree.Texp_atomic_loc _ -> Texp_atomic_loc
  | Typedtree.Texp_field _ -> Texp_field
  | Typedtree.Texp_setfield _ -> Texp_setfield
  | Typedtree.Texp_array _ -> Texp_array
  | Typedtree.Texp_ifthenelse _ -> Texp_ifthenelse
  | Typedtree.Texp_sequence _ -> Texp_sequence
  | Typedtree.Texp_while _ -> Texp_while
  | Typedtree.Texp_for _ -> Texp_for
  | Typedtree.Texp_send _ -> Texp_send
  | Typedtree.Texp_new _ -> Texp_new
  | Typedtree.Texp_instvar _ -> Texp_instvar
  | Typedtree.Texp_setinstvar _ -> Texp_setinstvar
  | Typedtree.Texp_override _ -> Texp_override
  | Typedtree.Texp_assert _ -> Texp_assert
  | Typedtree.Texp_lazy _ -> Texp_lazy
  | Typedtree.Texp_object _ -> Texp_object
  | Typedtree.Texp_pack _ -> Texp_pack
  | Typedtree.Texp_letop _ -> Texp_letop
  | Typedtree.Texp_unreachable -> Texp_unreachable
  | Typedtree.Texp_extension_constructor _ -> Texp_extension_constructor
  | Typedtree.Texp_struct_item _ -> Texp_struct_item

let of_pattern : type k. k Typedtree.general_pattern -> t =
 fun p ->
  match p.pat_desc with
  | Typedtree.Tpat_any -> Tpat_any
  | Typedtree.Tpat_var _ -> Tpat_var
  | Typedtree.Tpat_alias _ -> Tpat_alias
  | Typedtree.Tpat_constant _ -> Tpat_constant
  | Typedtree.Tpat_tuple _ -> Tpat_tuple
  | Typedtree.Tpat_construct _ -> Tpat_construct
  | Typedtree.Tpat_variant _ -> Tpat_variant
  | Typedtree.Tpat_record _ -> Tpat_record
  | Typedtree.Tpat_array _ -> Tpat_array
  | Typedtree.Tpat_lazy _ -> Tpat_lazy
  | Typedtree.Tpat_value _ -> Tpat_value
  | Typedtree.Tpat_exception _ -> Tpat_exception
  | Typedtree.Tpat_or _ -> Tpat_or

let of_structure_item (i : Typedtree.structure_item) =
  match i.str_desc with
  | Typedtree.Tstr_eval _ -> Tstr_eval
  | Typedtree.Tstr_value _ -> Tstr_value
  | Typedtree.Tstr_primitive _ -> Tstr_primitive
  | Typedtree.Tstr_type _ -> Tstr_type
  | Typedtree.Tstr_typext _ -> Tstr_typext
  | Typedtree.Tstr_exception _ -> Tstr_exception
  | Typedtree.Tstr_module _ -> Tstr_module
  | Typedtree.Tstr_recmodule _ -> Tstr_recmodule
  | Typedtree.Tstr_modtype _ -> Tstr_modtype
  | Typedtree.Tstr_open _ -> Tstr_open
  | Typedtree.Tstr_class _ -> Tstr_class
  | Typedtree.Tstr_class_type _ -> Tstr_class_type
  | Typedtree.Tstr_include _ -> Tstr_include
  | Typedtree.Tstr_attribute _ -> Tstr_attribute

(* {1 Anchors} *)

type 'a anchor = 'a -> Ctx.frame -> start:int -> stop:int -> t option

let at (l : Location.t) ~start ~stop =
  l.loc_start.pos_cnum = start && l.loc_end.pos_cnum = stop

exception Found of t

(* [search ~start ~stop walk] is the head of the first node at the span that
   [walk] enters, in the iterator's preorder: a node is tested before its
   children, and a pattern before its own name. *)
let search ~start ~stop walk =
  let check l h = if at l ~start ~stop then raise_notrace (Found h) in
  let name (n : _ Location.loc) = check n.loc Name in
  let default = Tast_iterator.default_iterator in
  let it =
    {
      default with
      Tast_iterator.expr =
        (fun sub e ->
          check e.exp_loc (of_expression e);
          default.expr sub e);
      pat =
        (fun (type k) sub (p : k Typedtree.general_pattern) ->
          check p.pat_loc (of_pattern p);
          (match p.pat_desc with
          | Typedtree.Tpat_var (_, n, _) | Typedtree.Tpat_alias (_, _, n, _, _)
            ->
              name n
          | _ -> ());
          default.pat sub p);
      structure_item =
        (fun sub i ->
          check i.str_loc (of_structure_item i);
          default.structure_item sub i);
      typ =
        (fun sub t ->
          check t.ctyp_loc Core_type;
          default.typ sub t);
      item_declaration =
        (fun sub d ->
          (match d with
          | Typedtree.Value_binding vb -> check vb.vb_loc Value_binding
          | Typedtree.Value vd ->
              check vd.val_loc Value_description;
              name vd.val_name
          | Typedtree.Type td ->
              check td.typ_loc Type_declaration;
              name td.typ_name
          | Typedtree.Constructor cd ->
              check cd.cd_loc Constructor_declaration;
              name cd.cd_name
          | Typedtree.Label ld ->
              check ld.ld_loc Label_declaration;
              name ld.ld_name
          | Typedtree.Extension_constructor ec ->
              check ec.ext_loc Extension_constructor;
              name ec.ext_name
          | Typedtree.Module_binding mb ->
              check mb.mb_loc Module_binding;
              name mb.mb_name
          | Typedtree.Module _ | Typedtree.Module_substitution _
          | Typedtree.Module_type _ | Typedtree.Class _ | Typedtree.Class_type _
            ->
              ());
          default.item_declaration sub d);
    }
  in
  match walk it with () -> None | exception Found h -> Some h

(* [enclosing frame ~start ~stop] is the head of the nearest enclosing node at
   the span. Cases, binding operators, module and class nodes have no head. *)
let rec enclosing (frame : Ctx.frame) ~start ~stop =
  let up f = enclosing f ~start ~stop in
  let here l h f = if at l ~start ~stop then Some h else up f in
  match frame with
  | Ctx.Root -> None
  | Ctx.Expression (e, f) -> here e.exp_loc (of_expression e) f
  | Ctx.Pattern (p, f) -> here p.pat_loc (of_pattern p) f
  | Ctx.Value_binding (vb, f) -> here vb.vb_loc Value_binding f
  | Ctx.Structure_item (i, f) -> here i.str_loc (of_structure_item i) f
  | Ctx.Module_binding (mb, f) -> here mb.mb_loc Module_binding f
  | Ctx.Case (_, f)
  | Ctx.Binding_op (_, f)
  | Ctx.Module_expr (_, f)
  | Ctx.Class_expr (_, f)
  | Ctx.Class_field (_, f) ->
      up f

let within walk frame ~start ~stop =
  match search ~start ~stop walk with
  | Some _ as h -> h
  | None -> enclosing frame ~start ~stop

let expression e = within (fun it -> it.expr it e)
let pattern p = within (fun it -> it.pat it p)
let value_binding vb = within (fun it -> it.value_binding it vb)

let type_declarations ds =
  within (fun it -> List.iter (it.type_declaration it) ds)

let let_group h (loc, _, vbs) frame ~start ~stop =
  if at loc ~start ~stop then Some h
  else within (fun it -> List.iter (it.value_binding it) vbs) frame ~start ~stop

let let_expression = let_group Texp_let
let let_item = let_group Tstr_value

let module_binding mb frame ~start ~stop =
  if at (Rule.Module_binding.name_loc mb) ~start ~stop then Some Name
  else if at (Rule.Module_binding.loc mb) ~start ~stop then
    Some
      (match Rule.Module_binding.position mb with
      | Rule.Module_binding.Local -> Texp_struct_item
      | Rule.Module_binding.Toplevel | Rule.Module_binding.Nested ->
          Module_binding)
  else enclosing frame ~start ~stop

let export x _ ~start ~stop =
  match Unit.Export.implementation x with
  | Some (_, l) when at l ~start ~stop -> Some Name
  | Some _ | None -> None

(* {1 The table}

   The typed heads each parse head types to, read from 5.5's [Typecore],
   [Typemod] and [Typedecl]: a typed node takes its parse node's location
   unless noted. The constraint forms ([Pexp_constraint], [Pexp_coerce],
   [Pexp_poly], [Ppat_constraint], [Ppat_open]) type to their operand at the
   operand's own span — the constraint is an [exp_extra] or [pat_extra] — so
   no typed node has their span. Every value pattern in a computation
   position (a [match] case) is wrapped in a [Tpat_value] at its own span. *)

let of_parse_expression (e : Parsetree.expression) =
  match e.pexp_desc with
  (* An instance variable read inside a method. *)
  | Pexp_ident _ -> [ Texp_ident; Texp_instvar ]
  (* A string typed as a format is the [CamlinternalFormatBasics] value that
     spells it, its outermost constructor at the string's span. *)
  | Pexp_constant _ -> [ Texp_constant; Texp_construct ]
  (* A non-recursive [let] of one binding whose pattern holds a constructor
     (or an open or labelled tuple) is typed as a [match] at the [let]'s
     span: [let () = e in b]. *)
  | Pexp_let _ -> [ Texp_let; Texp_match ]
  | Pexp_function _ -> [ Texp_function ]
  (* [x |> f] and [f @@ x] are typed as [f x] at the application's span. *)
  | Pexp_apply _ -> [ Texp_apply ]
  | Pexp_match _ -> [ Texp_match ]
  | Pexp_try _ -> [ Texp_try ]
  | Pexp_tuple _ -> [ Texp_tuple ]
  | Pexp_construct _ -> [ Texp_construct ]
  | Pexp_variant _ -> [ Texp_variant ]
  | Pexp_record _ -> [ Texp_record ]
  | Pexp_field _ -> [ Texp_field ]
  | Pexp_setfield _ -> [ Texp_setfield ]
  | Pexp_array _ -> [ Texp_array ]
  | Pexp_ifthenelse _ -> [ Texp_ifthenelse ]
  | Pexp_sequence _ -> [ Texp_sequence ]
  | Pexp_while _ -> [ Texp_while ]
  | Pexp_for _ -> [ Texp_for ]
  | Pexp_constraint _ | Pexp_coerce _ | Pexp_poly _ -> []
  | Pexp_send _ -> [ Texp_send ]
  | Pexp_new _ -> [ Texp_new ]
  | Pexp_setinstvar _ -> [ Texp_setinstvar ]
  | Pexp_override _ -> [ Texp_override ]
  | Pexp_struct_item _ -> [ Texp_struct_item ]
  | Pexp_assert _ -> [ Texp_assert ]
  | Pexp_lazy _ -> [ Texp_lazy ]
  | Pexp_object _ -> [ Texp_object ]
  (* The body is typed at the [Pexp_newtype]'s span: whatever its head. *)
  | Pexp_newtype _ ->
      [
        Texp_ident;
        Texp_constant;
        Texp_let;
        Texp_function;
        Texp_apply;
        Texp_match;
        Texp_try;
        Texp_tuple;
        Texp_construct;
        Texp_variant;
        Texp_record;
        Texp_atomic_loc;
        Texp_field;
        Texp_setfield;
        Texp_array;
        Texp_ifthenelse;
        Texp_sequence;
        Texp_while;
        Texp_for;
        Texp_send;
        Texp_new;
        Texp_instvar;
        Texp_setinstvar;
        Texp_override;
        Texp_assert;
        Texp_lazy;
        Texp_object;
        Texp_pack;
        Texp_letop;
        Texp_unreachable;
        Texp_extension_constructor;
        Texp_struct_item;
      ]
  | Pexp_pack _ -> [ Texp_pack ]
  | Pexp_letop _ -> [ Texp_letop ]
  (* The compiler's built-in extensions; every other extension node is a
     rewriter's, never typed. *)
  | Pexp_extension
      ({ txt = "ocaml.extension_constructor" | "extension_constructor"; _ }, _)
    ->
      [ Texp_extension_constructor ]
  | Pexp_extension ({ txt = "ocaml.atomic.loc" | "atomic.loc"; _ }, _) ->
      [ Texp_atomic_loc ]
  | Pexp_extension _ -> []
  | Pexp_unreachable -> [ Texp_unreachable ]

let of_parse_pattern (p : Parsetree.pattern) =
  match p.ppat_desc with
  | Ppat_any -> [ Tpat_any; Tpat_value ]
  | Ppat_var _ -> [ Tpat_var; Tpat_value ]
  | Ppat_alias _ -> [ Tpat_alias; Tpat_value ]
  | Ppat_constant _ -> [ Tpat_constant; Tpat_value ]
  (* ['a'..'z'] is the or-pattern of its characters, at the interval's span;
     ['a'..'a'] is the one constant. *)
  | Ppat_interval _ -> [ Tpat_or; Tpat_constant; Tpat_value ]
  | Ppat_tuple _ -> [ Tpat_tuple; Tpat_value ]
  | Ppat_construct _ -> [ Tpat_construct; Tpat_value ]
  | Ppat_variant _ -> [ Tpat_variant; Tpat_value ]
  | Ppat_record _ -> [ Tpat_record; Tpat_value ]
  | Ppat_array _ -> [ Tpat_array; Tpat_value ]
  (* A value or-pattern, or [p | exception q] in a [match]. *)
  | Ppat_or _ -> [ Tpat_or; Tpat_value ]
  | Ppat_constraint _ | Ppat_open _ -> []
  (* [#t] is the or-pattern of [t]'s tags, at its span; one tag is the tag. *)
  | Ppat_type _ -> [ Tpat_or; Tpat_variant; Tpat_value ]
  | Ppat_lazy _ -> [ Tpat_lazy; Tpat_value ]
  (* [(module M)] binds [M]; [(module _)] binds nothing. *)
  | Ppat_unpack _ -> [ Tpat_var; Tpat_any; Tpat_value ]
  | Ppat_exception _ -> [ Tpat_exception ]
  (* [effect p k]: [p] is typed at its own span, [k] is no pattern. *)
  | Ppat_effect _ -> []
  | Ppat_extension _ -> []

let of_parse_structure_item (i : Parsetree.structure_item) =
  match i.pstr_desc with
  | Pstr_eval _ -> [ Tstr_eval ]
  | Pstr_value _ -> [ Tstr_value ]
  | Pstr_primitive _ -> [ Tstr_primitive ]
  | Pstr_type _ -> [ Tstr_type ]
  | Pstr_typext _ -> [ Tstr_typext ]
  | Pstr_exception _ -> [ Tstr_exception ]
  | Pstr_module _ -> [ Tstr_module ]
  | Pstr_recmodule _ -> [ Tstr_recmodule ]
  | Pstr_modtype _ -> [ Tstr_modtype ]
  | Pstr_open _ -> [ Tstr_open ]
  | Pstr_class _ -> [ Tstr_class ]
  | Pstr_class_type _ -> [ Tstr_class_type ]
  | Pstr_include _ -> [ Tstr_include ]
  | Pstr_attribute _ -> [ Tstr_attribute ]
  | Pstr_extension _ -> []

type table = (int * int, t) Hashtbl.t

let table str =
  let tbl = Hashtbl.create 512 in
  let add (l : Location.t) h =
    Hashtbl.add tbl (l.loc_start.pos_cnum, l.loc_end.pos_cnum) h
  in
  let name (n : _ Location.loc) = add n.loc Name in
  (* An expression the type checker types as an argument — of an
     application, a constructor (each component of its tuple too), a
     variant, a record field, a constraint — whose type has optional
     parameters the expected type lacks is eta-expanded at its span:
     [let arg = e in fun eta -> arg ?l:None eta], the [let] and each [None]
     at that span. An application's argument passed to an optional
     parameter as [~l:e] is [Some e] at [e]'s span. *)
  let argument (a : Parsetree.expression) =
    add a.pexp_loc Texp_let;
    add a.pexp_loc Texp_construct
  in
  let default = Ast_iterator.default_iterator in
  let it =
    {
      default with
      Ast_iterator.expr =
        (fun sub e ->
          List.iter (add e.pexp_loc) (of_parse_expression e);
          (match e.pexp_desc with
          | Pexp_apply (_, args) -> List.iter (fun (_, a) -> argument a) args
          | Pexp_construct (_, Some a) -> (
              argument a;
              match a.pexp_desc with
              | Pexp_tuple es -> List.iter (fun (_, a) -> argument a) es
              | _ -> ())
          | Pexp_variant (_, Some a)
          | Pexp_setfield (_, _, a)
          | Pexp_constraint (a, _)
          | Pexp_coerce (a, _, _) ->
              argument a
          | Pexp_record (fields, _) ->
              List.iter (fun (_, a) -> argument a) fields
          | _ -> ());
          default.expr sub e);
      pat =
        (fun sub p ->
          List.iter (add p.ppat_loc) (of_parse_pattern p);
          (match p.ppat_desc with
          | Ppat_var n | Ppat_alias (_, n) -> name n
          | Ppat_unpack (n, _) -> name n
          | _ -> ());
          default.pat sub p);
      structure_item =
        (fun sub i ->
          List.iter (add i.pstr_loc) (of_parse_structure_item i);
          default.structure_item sub i);
      typ =
        (fun sub t ->
          add t.ptyp_loc Core_type;
          default.typ sub t);
      (* [(module M : S)] and [(module M) : (module S)] type [S] as a core
         type at the package type's span. *)
      package_type =
        (fun sub pt ->
          add pt.ppt_loc Core_type;
          default.package_type sub pt);
      value_binding =
        (fun sub vb ->
          add vb.pvb_loc Value_binding;
          default.value_binding sub vb);
      value_description =
        (fun sub vd ->
          add vd.pval_loc Value_description;
          name vd.pval_name;
          default.value_description sub vd);
      type_declaration =
        (fun sub td ->
          add td.ptype_loc Type_declaration;
          name td.ptype_name;
          default.type_declaration sub td);
      constructor_declaration =
        (fun sub cd ->
          add cd.pcd_loc Constructor_declaration;
          name cd.pcd_name;
          default.constructor_declaration sub cd);
      label_declaration =
        (fun sub ld ->
          add ld.pld_loc Label_declaration;
          name ld.pld_name;
          default.label_declaration sub ld);
      extension_constructor =
        (fun sub ec ->
          add ec.pext_loc Extension_constructor;
          name ec.pext_name;
          default.extension_constructor sub ec);
      module_binding =
        (fun sub mb ->
          add mb.pmb_loc Module_binding;
          name mb.pmb_name;
          default.module_binding sub mb);
    }
  in
  it.structure it str;
  tbl

let corresponds tbl ~start ~stop h =
  List.mem h (Hashtbl.find_all tbl (start, stop))
