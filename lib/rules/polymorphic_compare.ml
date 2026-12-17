(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

type stdlib = Opaque | Closure

let comparison =
  Pat.(
    apply
      (idents
         ([
            "Stdlib.(=)";
            "Stdlib.(<>)";
            "Stdlib.(<)";
            "Stdlib.(>)";
            "Stdlib.(<=)";
            "Stdlib.(>=)";
            "Stdlib.compare";
            "Stdlib.min";
            "Stdlib.max";
          ]
         @ Stdlib_repr.equal @ Stdlib_repr.compare @ Stdlib_repr.min
         @ Stdlib_repr.max))
      (__ ^:: __ ^:: nil))

let membership =
  Pat.(
    apply
      (idents
         [
           "Stdlib.List.mem";
           "Stdlib.List.assoc";
           "Stdlib.List.assoc_opt";
           "Stdlib.List.mem_assoc";
         ])
      (__ ^:: drop ^:: nil))

(* The opaque heads, by declaration identity through the head unit's cmi:
   all instances of a functor application share the functor body's
   interface UIDs, so one canonical name covers every [Set.Make]/[Map.Make]
   instance — cross-unit ones, and those the linted unit binds by a plain
   alias or functor application (the matches_type local-alias hop). An
   inline-signature ascription mints fresh identities and stays clean. *)
let opaque_head =
  Pat.(
    typ "Stdlib.Hashtbl.t" ||| typ "Stdlib.Set.Make.t"
    ||| typ "Stdlib.Map.Make.t" ||| typ "Stdlib.Buffer.t"
    ||| typ "Stdlib.Dynarray.t")

(* A sequence is a closure under an abbreviation: comparing it raises
   rather than misreading. *)
let seq_head = Pat.typ "Stdlib.Seq.t"

let stdlib_head u ty =
  match Pat.run opaque_head u ty () with
  | Some () -> Some Opaque
  | None -> (
      match Pat.run seq_head u ty () with
      | Some () -> Some Closure
      | None -> None)

(* Predefined containers the polymorphic primitives walk into. *)
let container_paths = Predef.[ path_list; path_array; path_option ]
let tuple_type = Pat.(typ_tuple __)

(* The walk reads visible structure only: no abbreviation expansion, no
   variable guessing — unknown heads stay clean. *)
let rec walk u head ty =
  match head ty with
  | Some _ as proof -> proof
  | None -> (
      match Types.get_desc ty with
      | Types.Tconstr (p, args, _)
        when List.exists (Path.same p) container_paths ->
          List.find_map (walk u head) args
      | _ -> (
          match Pat.run tuple_type u ty Fun.id with
          | Some tys -> List.find_map (walk u head) tys
          | None -> None))

(* An operand built only of literals, constructors, tuples and arrays
   over scalar leaves ([[]], [None], [[||]], [Some []], [Int n] with
   [n : int]) holds no opaque value, so comparison stops where its
   structure ends, before the other side's opaque value is read. The
   components are reached through the iterator, whose tuple and array
   payloads are version-stable where the constructors' are not. *)
let scalar_paths =
  Predef.
    [
      path_int;
      path_char;
      path_string;
      path_bytes;
      path_float;
      path_bool;
      path_unit;
      path_int32;
      path_int64;
      path_nativeint;
    ]

let rec closed (e : Typedtree.expression) =
  match e.exp_desc with
  | Typedtree.Texp_constant _ -> true
  | Typedtree.Texp_construct _ | Typedtree.Texp_variant _
  | Typedtree.Texp_tuple _ | Typedtree.Texp_array _ ->
      let all = ref true in
      let it =
        {
          Tast_iterator.default_iterator with
          expr = (fun _ c -> if not (closed c) then all := false);
        }
      in
      Tast_iterator.default_iterator.expr it e;
      !all
  | _ -> (
      match Types.get_desc e.exp_type with
      | Types.Tconstr (p, [], _) -> List.exists (Path.same p) scalar_paths
      | _ -> false)

(* The operands a comparison at [e] walks: both sides of a binary
   comparison, the key of a membership test; none when one is closed. *)
let compared u e =
  match Pat.run comparison u e (fun l r -> [ l; r ]) with
  | Some ops -> if List.exists closed ops then [] else ops
  | None -> (
      match Pat.run membership u e Fun.id with
      | Some key when not (closed key) -> [ key ]
      | Some _ | None -> [])

let first = [ Pat.first comparison; Pat.first membership ]

let find u e head =
  List.find_map
    (fun (operand : Typedtree.expression) -> walk u head operand.exp_type)
    (compared u e)
