(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"invalid-hashtable-key" ~group:Rule.Suspicious ~since:"1.0"
    ~fix:Rule.Never
    ~summary:"polymorphic Hashtbl lookup on a key proved functional"
    ~doc:
      {|`Stdlib.Hashtbl`'s default operations hash and compare keys with the
polymorphic primitives. A functional key breaks the lookups: comparing
two distinct closures raises `Invalid_argument`, so `find`, `mem`,
`remove`, and `replace` raise when a distinct functional key shares the
bucket, miss when none does, and succeed only on the very same closure.
Adding and hashing do not compare: a table filled with `add` and read
with `iter` or `fold` works, and `Hashtbl.hash` of a closure is stable
within a run (it changes between runs).

    (* bad *)  Hashtbl.mem callbacks handler
    (* good *) Hashtbl.mem callbacks (Handler.id handler)

Fires when `Hashtbl.find`, `find_opt`, `find_all`, `mem`, `remove`, or
`replace` resolves to its `Stdlib` declaration at exact arity and the
key argument's type proves a function: an arrow, or a `list`, `array`,
or `option` of one. The proof never guesses — type variables and
abbreviations (`type callback = int -> int`) stay clean, as do shadowed
`Hashtbl` modules, partial applications, and `Hashtbl.Make` instances,
whose operations carry the functor's own identities and whose custom
hash is exactly the remedy. `Hashtbl.add`, `hash`, `seeded_hash`, and
`hash_param` deliberately do not fire: they never compare keys. No fix:
choosing a hashable key needs domain intent.

References: OCaml 5.5 stdlib, `hashtbl.mli:37-39`, on the polymorphic
table: "It uses the polymorphic {!hash} function defined in the OCaml
runtime (at the time of writing, it's SipHash), as well as the
polymorphic equality [(=)]."; `repr.mli:38`: "Equality between
functional values raises [Invalid_argument]." Error Prone
`DiscouragedHashKey`.|}
    ()

(* Tuple components are not walked — a recorded false negative. *)
let keyed =
  Pat.(
    apply
      (idents
         [
           "Stdlib.Hashtbl.find";
           "Stdlib.Hashtbl.find_opt";
           "Stdlib.Hashtbl.find_all";
           "Stdlib.Hashtbl.mem";
           "Stdlib.Hashtbl.remove";
         ])
      (drop ^:: __ ^:: nil)
    ||| apply (ident "Stdlib.Hashtbl.replace") (drop ^:: __ ^:: drop ^:: nil))

(* Predefined containers whose elements the polymorphic hash walks. *)
let container_paths = Predef.[ path_list; path_array; path_option ]

(* The proof walks visible structure only: no abbreviation expansion, no
   variable guessing — unknown immediacy stays clean. *)
let rec proves_function ty =
  match Types.get_desc ty with
  | Types.Tarrow _ -> true
  | Types.Tconstr (p, args, _) when List.exists (Path.same p) container_paths ->
      List.exists proves_function args
  | _ -> false

let rule =
  Rule.expr ~first:[ Pat.first keyed ] meta @@ fun ctx e ->
  let u = Ctx.unit ctx in
  match
    Pat.run keyed u e (fun (subject : Typedtree.expression) ->
        proves_function subject.exp_type)
  with
  | Some true ->
      [
        Finding.v ~loc:e.exp_loc
          "Hashtbl lookup on a functional key raises Invalid_argument when \
           a distinct closure shares the bucket";
      ]
  | Some false | None -> []
