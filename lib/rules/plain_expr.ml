(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

(* A format is a string until its type is known. *)
let is_format (e : Typedtree.expression) =
  match e.exp_desc with
  | Texp_construct (_, { cstr_res; _ }, _) -> (
      match Types.get_desc cstr_res with
      | Tconstr (p, _, _) -> Path.last p = "format6"
      | _ -> false)
  | _ -> false

(* The type checker adds a parameter of its own, with no location, around a
   function whose optional arguments the expected type leaves out. *)
let is_variable (p : Typedtree.function_param) =
  match p.fp_kind with
  | Tparam_pat { pat_desc = Tpat_var _ | Tpat_any; pat_loc; _ } ->
      not pat_loc.loc_ghost
  | _ -> false

let is u ?bound e =
  let is_bound id =
    Option.fold ~none:false ~some:(fun (x, _) -> Ident.same id x) bound
  in
  let rec plain (e : Typedtree.expression) =
    let means lid uid = Unit.denotes u e.exp_env lid.Location.txt uid in
    List.for_all
      (function
        | (Typedtree.Texp_constraint _ | Texp_coerce (Some _, _)), _, _ -> true
        | _ -> false)
      e.exp_extra
    &&
    match e.exp_desc with
    | Texp_constant _ | Texp_variant (_, None) -> true
    | Texp_ident (Pident id, _, _) when is_bound id ->
        Option.fold ~none:true bound ~some:(fun (_, ty) ->
            Types.eq_type e.exp_type ty || Ctype.closed_type_expr ty)
    | Texp_ident _ -> true
    | Texp_tuple es -> List.for_all (fun (l, e) -> l = None && plain e) es
    | Texp_variant (_, Some e) -> plain e
    | Texp_ifthenelse (c, t, f) ->
        plain c && plain t && Option.fold ~none:true ~some:plain f
    | Texp_function (params, Tfunction_body body) ->
        List.for_all is_variable params && plain body
    | Texp_construct (lid, c, es) ->
        (not (is_format e)) && means lid c.cstr_uid && List.for_all plain es
    | Texp_field (r, lid, l) -> means lid l.lbl_uid && plain r
    | Texp_record { fields; extended_expression; _ } ->
        Option.fold ~none:true ~some:plain extended_expression
        && Array.for_all
             (function
               | _, Typedtree.Kept _ -> true
               | l, Overridden (lid, e) ->
                   means lid l.Data_types.lbl_uid && plain e)
             fields
    (* A function named through a module has the type it was declared with.
       A variable may have the type the context gives it, which supplies
       labels, optional arguments and formats: its call takes none of them. *)
    | Texp_apply (({ exp_desc = Texp_ident (Pdot _, _, _); _ } as f), args) ->
        let args =
          match args with
          | (_, Arg a) :: rest when is_format a -> rest
          | _ -> args
        in
        plain f && List.for_all argument args
    | Texp_apply (({ exp_desc = Texp_ident _; _ } as f), args) ->
        plain f
        && List.for_all
             (function
               | Asttypes.Nolabel, Typedtree.Arg a -> plain a | _ -> false)
             args
    | _ -> false
  and argument = function _, Arg e -> plain e | _, Omitted () -> true in
  plain e

let generalised ctx (e : Typedtree.expression) =
  let poly (l : Data_types.label_description) =
    match Types.get_desc l.lbl_arg with Tpoly (_, _ :: _) -> true | _ -> false
  in
  let rec bound = function
    | Ctx.Node.Expression { exp_desc = Texp_function _; _ } :: _ -> false
    | Expression { exp_desc = Texp_record { fields; _ }; _ } :: outer ->
        Array.exists (fun (l, _) -> poly l) fields || bound outer
    | Value_binding vb :: outer ->
        (not (Ctype.closed_type_expr vb.vb_expr.exp_type)) || bound outer
    | Class_field _ :: _ -> true
    | _ :: outer -> bound outer
    | [] -> false
  in
  Typecore.is_nonexpansive e && bound (Ctx.ancestors ctx)

let rewrite (e : Typedtree.expression) pieces ~title ~safe =
  if safe then Fix.safe e.exp_loc pieces ~title
  else
    Fix.safe e.exp_loc pieces ~title:(title ^ ", which may not type-check")
    |> Fix.downgrade
