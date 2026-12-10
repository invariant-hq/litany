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

(* [is child x] is [true] iff the node [child] is the expression [x]. *)
let is (child : Ctx.Node.t) (x : Typedtree.expression) =
  match child with Ctx.Node.Expression c -> c == x | _ -> false

(* Each step outward looks at one (child, parent) pair: a loop body, a
   while condition, an if branch, a guarded case's right-hand side, or a
   literal [fun] passed to an iterator. *)
let of_ctx ctx (target : Typedtree.expression) =
  let u = Ctx.unit ctx in
  let rec outward acc child = function
    | [] -> acc
    | parent :: rest ->
        let acc =
          match (parent : Ctx.Node.t) with
          | Expression p -> (
              match p.exp_desc with
              | Typedtree.Texp_for (_, _, _, _, _, body) when is child body ->
                  { acc with in_loop = true }
              | Typedtree.Texp_while (cond, body) ->
                  if is child cond then { acc with in_while_condition = true }
                  else if is child body then { acc with in_loop = true }
                  else acc
              | Typedtree.Texp_ifthenelse (cond, yes, no)
                when is child yes
                     || match no with Some no -> is child no | None -> false ->
                  { acc with conditions = cond :: acc.conditions }
              | _ -> (
                  match child with
                  | Ctx.Node.Expression a when is_function a -> (
                      match Pat.run iteration u p Fun.id with
                      | Some args when List.exists (fun x -> x == a) args ->
                          { acc with in_loop = true }
                      | Some _ | None -> acc)
                  | _ -> acc))
          | Case { c_guard = Some g; c_rhs; _ } when is child c_rhs ->
              { acc with conditions = g :: acc.conditions }
          | _ -> acc
        in
        outward acc parent rest
  in
  (* The else-if depth: how many [if]s above [target] each hold the one
     below as their else branch. *)
  let rec else_depth child = function
    | (Ctx.Node.Expression p as parent) :: rest -> (
        match p.exp_desc with
        | Typedtree.Texp_ifthenelse (_, _, Some no) when is child no ->
            1 + else_depth parent rest
        | _ -> 0)
    | _ -> 0
  in
  let ancestors = Ctx.ancestors ctx in
  let target = Ctx.Node.Expression target in
  let ctx =
    outward
      {
        in_loop = false;
        conditions = [];
        in_while_condition = false;
        else_depth = else_depth target ancestors;
      }
      target ancestors
  in
  { ctx with conditions = List.rev ctx.conditions }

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
