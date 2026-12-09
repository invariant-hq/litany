(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

type t = {
  in_loop : bool;
  conditions : Typedtree.expression list;
  in_while_condition : bool;
  else_depth : int;
}

let iterators =
  let fns m = List.map (fun f -> m ^ "." ^ f) [ "iter"; "iteri" ] in
  Pat.idents
    (List.concat_map fns
       [
         "Stdlib.List";
         "Stdlib.Array";
         "Stdlib.Seq";
         "Stdlib.String";
         "Stdlib.Bytes";
         "Stdlib.Dynarray";
       ]
    @ [
        "Stdlib.List.iter2";
        "Stdlib.Array.iter2";
        "Stdlib.Seq.iter2";
        "Stdlib.Hashtbl.iter";
        "Stdlib.Hashtbl.Make.iter";
        "Stdlib.Hashtbl.MakeSeeded.iter";
        "Stdlib.Queue.iter";
        "Stdlib.Stack.iter";
      ])

let iteration = Pat.(apply iterators __)

let is_function (e : Typedtree.expression) =
  match e.exp_desc with Typedtree.Texp_function _ -> true | _ -> false

let of_expr u (target : Typedtree.expression) =
  let result = ref None in
  let in_loop = ref false
  and conditions = ref []
  and in_while_condition = ref false
  (* The else-if depth the next visited expression inherits: set just
     before descending into an [if]'s else branch, consumed (and reset)
     by the first expression the walk enters. *)
  and chain_next = ref 0 in
  let within ?(loop = false) ?(while_condition = false) ?condition f =
    let saved_loop = !in_loop
    and saved_conditions = !conditions
    and saved_while = !in_while_condition in
    if loop then in_loop := true;
    if while_condition then in_while_condition := true;
    Option.iter (fun c -> conditions := c :: !conditions) condition;
    f ();
    in_loop := saved_loop;
    conditions := saved_conditions;
    in_while_condition := saved_while
  in
  let encloses (outer : Location.t) =
    outer.loc_ghost
    || outer.loc_start.pos_cnum <= target.exp_loc.loc_start.pos_cnum
       && target.exp_loc.loc_end.pos_cnum <= outer.loc_end.pos_cnum
  in
  let default = Tast_iterator.default_iterator in
  let iterator =
    {
      default with
      Tast_iterator.expr =
        (fun sub (e : Typedtree.expression) ->
          let chain = !chain_next in
          chain_next := 0;
          if Option.is_none !result && encloses e.exp_loc then
            if e == target then
              result :=
                Some
                  {
                    in_loop = !in_loop;
                    conditions = !conditions;
                    in_while_condition = !in_while_condition;
                    else_depth = chain;
                  }
            else
              match e.exp_desc with
              | Typedtree.Texp_for (_, _, low, high, _, body) ->
                  sub.expr sub low;
                  sub.expr sub high;
                  within ~loop:true (fun () -> sub.expr sub body)
              | Typedtree.Texp_while (cond, body) ->
                  within ~while_condition:true (fun () -> sub.expr sub cond);
                  within ~loop:true (fun () -> sub.expr sub body)
              | Typedtree.Texp_ifthenelse (cond, yes, no) ->
                  sub.expr sub cond;
                  within ~condition:cond (fun () ->
                      sub.expr sub yes;
                      Option.iter
                        (fun no ->
                          chain_next := chain + 1;
                          sub.expr sub no)
                        no)
              | _ -> (
                  match Pat.run iteration u e Fun.id with
                  | Some args ->
                      List.iter
                        (fun a ->
                          if is_function a then
                            within ~loop:true (fun () -> sub.expr sub a)
                          else sub.expr sub a)
                        args
                  | None -> default.expr sub e));
      case =
        (fun (type k) sub (c : k Typedtree.case) ->
          sub.Tast_iterator.pat sub c.c_lhs;
          match c.c_guard with
          | None -> sub.expr sub c.c_rhs
          | Some g ->
              sub.expr sub g;
              within ~condition:g (fun () -> sub.expr sub c.c_rhs));
    }
  in
  iterator.structure iterator (Unit.implementation u);
  !result

let exists f (e : Typedtree.expression) =
  let found = ref false in
  let default = Tast_iterator.default_iterator in
  let iterator =
    {
      default with
      Tast_iterator.expr =
        (fun sub e ->
          if not !found then if f e then found := true else default.expr sub e);
    }
  in
  iterator.expr iterator e;
  !found
