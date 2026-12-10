(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"suspicious-iteration-mutation" ~group:Rule.Suspicious
    ~stability:Rule.Stability.Nursery ~since:"1.0" ~fix:Rule.Never
    ~summary:"a collection mutated by the callback iterating over it"
    ~doc:
      {|A callback that mutates the collection it is iterating over leaves
the traversal to the container's implementation. `hashtbl.mli` on `iter`
and `fold`: "The behavior is not specified if the hash table is modified
by [f] during the iteration." `dynarray.mli`: "It is a programming error
to change the length of an array (by adding or removing elements) during
an iteration on the array. Any iteration function will fail with
[Invalid_argument] if it detects such a length change."

    (* bad *)  Hashtbl.iter (fun k v -> Hashtbl.replace t k (norm v)) t
    (* good *) Hashtbl.filter_map_inplace (fun _ v -> Some (norm v)) t

The finding says which of three cases it is, because they differ in
consequence:

- a `Dynarray` whose length changes raises `Invalid_argument` (measured
  on OCaml 5.5: `Dynarray.iter` with `add_last` raises);
- a `Hashtbl` that gains or loses other bindings is traversed
  unpredictably (measured: adding fresh keys during `iter` over 100,000
  bindings visited 126,200; removing another key visited 628 of 1,000);
- a `Hashtbl` whose *visited* binding is replaced or removed is
  unspecified by the interface but works in OCaml 5.5 (every binding was
  visited exactly once at every size tried). The finding says so and
  offers `Hashtbl.filter_map_inplace`, which states the same update in
  one call; it does not claim a failure.

Only the `Dynarray` cell is certain to fail, hence `suspicious-` and not
`invalid-`. The check is typed and same-collection only.

Fires on an application of `Hashtbl.iter` or `Hashtbl.fold` (the
`Stdlib.Hashtbl` declarations, and the `iter`/`fold` of any
`Hashtbl.Make`/`MakeSeeded` instance) or of a `Dynarray` iterator
(`iter`, `iteri`, `map`, `mapi`, `fold_left`, `fold_right`, `filter`,
`filter_map`, `exists`, `for_all`, `exists2`, `for_all2`, `find_opt`,
`find_index`, `find_map`, `find_mapi`) whose callback is a literal
`fun`, when that callback's body applies, to the same table or array, a
`Hashtbl` mutator (`add`, `replace`, `remove`, `clear`, `reset`,
`filter_map_inplace`, `add_seq`, `replace_seq`) or a length-changing
`Dynarray` operation (`add_last`, the `append` family, `pop_last`,
`pop_last_opt`, `remove_last`, `truncate`, `clear`, `reset`,
`set_capacity`). "The same" means the same variable or the same field
path over one (`t`, `st.table`). The body is searched through nested
code and through a nested `fun` passed directly as an argument (an inner
`List.iter (fun k -> Hashtbl.remove t k) ks` runs during the
traversal). One finding per iteration, at the iterator, in the most
serious cell any mutation reaches; "visited binding" means the key
argument is the callback's own key parameter.

Deliberately does not fire on: mutation of another table (most mutating
callbacks in the measured code fill a second table); a mutation inside a
nested closure that is only stored (bound by `let`, put in a record) and
not run by the traversal; a callback that is not a literal `fun`
(a named function, a partial application); subjects that are
applications or dereferences (`Hashtbl.iter f (get ())`, `!r`); labeled
applications (`Dynarray.blit`) and `Hashtbl.filter_map_inplace` itself,
which is the remedy. No fix: the remedy restructures the callback.

References: OCaml 5.5 stdlib, `hashtbl.mli:183-184` (`iter`; the same
sentence at `:217-218` for `fold`) and `dynarray.mli:245-248`, both
quoted above. Error Prone `ModifyCollectionInEnhancedForLoop` (warning)
is the Java counterpart. Ruff keeps its untyped versions (B909,
PLE4703) in preview: without types it cannot tell what is being
mutated.|}
    ()

type cell = Visited_key | Other_binding | Length_change

(* The traversal's callback is its first argument; the collections it
   walks are at fixed argument positions (0-based, callback at 0). *)
let hashtbl_iters =
  let fns m = [ m ^ ".iter"; m ^ ".fold" ] in
  [
    ( Pat.idents
        (fns "Stdlib.Hashtbl" @ fns "Stdlib.Hashtbl.Make"
        @ fns "Stdlib.Hashtbl.MakeSeeded"),
      [ 1 ] );
  ]

let dynarray_iters =
  let at positions names =
    (Pat.idents (List.map (fun n -> "Stdlib.Dynarray." ^ n) names), positions)
  in
  [
    at [ 1 ]
      [
        "iter";
        "iteri";
        "map";
        "mapi";
        "filter";
        "filter_map";
        "exists";
        "for_all";
        "find_opt";
        "find_index";
        "find_map";
        "find_mapi";
        "fold_right";
      ];
    at [ 2 ] [ "fold_left" ];
    at [ 1; 2 ] [ "exists2"; "for_all2" ];
  ]

let hashtbl_mutators names =
  Pat.idents
    (List.concat_map
       (fun m -> List.map (fun n -> m ^ "." ^ n) names)
       [ "Stdlib.Hashtbl"; "Stdlib.Hashtbl.Make"; "Stdlib.Hashtbl.MakeSeeded" ])

(* [replace t k v] and [remove t k] carry the key: the visited-key cell. *)
let keyed_mutation =
  Pat.(apply (hashtbl_mutators [ "replace"; "remove" ]) (__ ^:: __ ^:: drop))

let table_mutation =
  Pat.(
    apply
      (hashtbl_mutators
         [
           "add";
           "replace";
           "remove";
           "clear";
           "reset";
           "add_seq";
           "replace_seq";
         ])
      (__ ^:: drop)
    ||| apply (hashtbl_mutators [ "filter_map_inplace" ]) (drop ^:: __ ^:: drop))

let length_change =
  Pat.(
    apply
      (idents
         (List.map
            (fun n -> "Stdlib.Dynarray." ^ n)
            [
              "add_last";
              "append_array";
              "append_list";
              "append";
              "append_seq";
              "append_iter";
              "pop_last_opt";
              "pop_last";
              "remove_last";
              "truncate";
              "clear";
              "reset";
              "set_capacity";
            ]))
      (__ ^:: drop))

let iteration iters u e =
  List.find_map
    (fun (callee, positions) ->
      Pat.run
        Pat.(apply callee __)
        u e
        (fun args ->
          match args with
          | callback :: _ -> (
              match (callback : Typedtree.expression).exp_desc with
              | Typedtree.Texp_function _ ->
                  let subjects =
                    List.filter_map
                      (fun i ->
                        Option.bind (List.nth_opt args i) (Place.of_expr u))
                      positions
                  in
                  if subjects = [] then None else Some (callback, subjects)
              | _ -> None)
          | [] -> None)
      |> Option.join)
    iters

(* The callback's key parameter, when it is a plain variable. *)
let key_param = Pat.(fun_body (param pvar ^:: drop) drop)
let rank = function Visited_key -> 0 | Other_binding -> 1 | Length_change -> 2

let message = function
  | Length_change ->
      "the callback changes the length of the Dynarray it iterates over; \
       Dynarray iterators raise Invalid_argument on a length change"
  | Other_binding ->
      "the callback adds or removes bindings of the Hashtbl it iterates over; \
       which bindings the traversal then visits is unspecified"
  | Visited_key ->
      "the callback replaces or removes the visited binding of the Hashtbl it \
       iterates over: unspecified by hashtbl.mli, though it works in OCaml \
       5.5; Hashtbl.filter_map_inplace does this in one call"

(* [worst u ~classify root] walks the callback [root]: its own body,
   nested code, and nested [fun]s passed directly as unlabeled arguments
   (they run during the traversal), but not a nested [fun] in any other
   position (bound or stored, it may never run). [classify] maps one
   application to the cell it reaches. *)
let worst u ~classify (root : Typedtree.expression) =
  let best = ref None in
  let run_now = ref [ root ] in
  let default = Tast_iterator.default_iterator in
  let iterator =
    {
      default with
      Tast_iterator.expr =
        (fun sub (e : Typedtree.expression) ->
          match e.exp_desc with
          | Typedtree.Texp_function _
            when not (List.exists (fun f -> f == e) !run_now) ->
              ()
          | _ ->
              (match classify e with
              | Some c -> (
                  match !best with
                  | Some b when rank b >= rank c -> ()
                  | _ -> best := Some c)
              | None -> ());
              (match Pat.run Pat.(apply drop __) u e Fun.id with
              | Some args ->
                  run_now :=
                    List.filter
                      (fun (a : Typedtree.expression) ->
                        match a.exp_desc with
                        | Typedtree.Texp_function _ -> true
                        | _ -> false)
                      args
                    @ !run_now
              | None -> ());
              default.expr sub e);
    }
  in
  iterator.expr iterator root;
  !best

let hashtbl_cell u ~key subjects e =
  let same x = List.exists (fun p -> Place.matches u p x) subjects in
  match
    Pat.run keyed_mutation u e (fun t k ->
        if not (same t) then None
        else
          match (key, Pat.run Pat.var u k Fun.id) with
          | Some id, Some (Path.Pident id') when Ident.same id id' ->
              Some Visited_key
          | _ -> Some Other_binding)
  with
  | Some c -> c
  | None -> (
      match Pat.run table_mutation u e same with
      | Some true -> Some Other_binding
      | Some false | None -> None)

let dynarray_cell u subjects e =
  match
    Pat.run length_change u e (fun a ->
        List.exists (fun p -> Place.matches u p a) subjects)
  with
  | Some true -> Some Length_change
  | Some false | None -> None

let rule =
  Rule.expr meta @@ fun ctx e ->
  let u = Ctx.unit ctx in
  let found =
    match e.exp_desc with
    | Typedtree.Texp_apply _ -> (
        match iteration hashtbl_iters u e with
        | Some (callback, subjects) ->
            let key = Pat.run key_param u callback Fun.id in
            worst u ~classify:(hashtbl_cell u ~key subjects) callback
        | None -> (
            match iteration dynarray_iters u e with
            | Some (callback, subjects) ->
                worst u ~classify:(dynarray_cell u subjects) callback
            | None -> None))
    | _ -> None
  in
  match found with
  | Some c -> [ Finding.v ~loc:e.exp_loc (message c) ]
  | None -> []
