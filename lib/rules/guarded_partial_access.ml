(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"guarded-partial-access" ~group:Rule.Style
    ~stability:Rule.Stability.Nursery ~since:"1.0" ~fix:Rule.Never
    ~summary:"a partial accessor guarded by a test of the same value"
    ~doc:
      {|Testing a value and then extracting from it with a partial function
splits one question in two: `Option.get` cannot raise only while the
`Option.is_some` test stays next to it, and nothing checks that it does.
A `match` asks once and binds the payload in a form the compiler checks
for exhaustiveness; for the keyed lookups the test also runs the lookup
twice.

    (* bad *)  if Option.is_some cfg.timeout then wait (Option.get cfg.timeout)
               else forever ()
               | Escape when Option.is_some default -> Ok (Option.get default)
    (* good *) match cfg.timeout with Some t -> wait t | None -> forever ()
               | Escape -> (match default with Some d -> Ok d | None -> …)

The code is correct — the accessor cannot raise — so this is style, not
suspicious.

Fires on a test of a subject in an `if` condition, a `when` guard
(of a `match` or `function` case), or the left operand of `&&`, paired
with the matching partial accessor on the same subject in the guarded
part — the `then` branch, the case's right-hand side, or the right
operand of `&&` — anchored at the test:

- `Option.is_some s`, `s <> None`, or `None <> s` with `Option.get s`;
- `s <> []` or `[] <> s` with `List.hd s`;
- `List.mem_assoc k l` with `List.assoc k l` (same `k`, same `l`);
- `Hashtbl.mem t k` with `Hashtbl.find t k` (same `t`, same `k`),
  through `Stdlib.Hashtbl` and the `mem`/`find` of any
  `Hashtbl.Make`/`MakeSeeded` instance.

Each operator and function resolves to its `Stdlib` declaration. A
subject is an identifier or a path of immutable record fields over one
(`s`, `cfg.timeout`); a test that is one conjunct of a longer `&&`
condition counts. One finding per test.

Deliberately does not fire on: a subject that is an application or a
dereference (`Option.get (f x)`, `!r`) or a path through a `mutable`
field, where the second read may see a different value; the
`else` branch and the inverted test (`if Option.is_none s then … else
Option.get s`); a `&&` inside a `while` condition (the worklist pop
`while !l <> [] && …` over a `ref` is already excluded by the
dereference rule; a `while` condition is never the reported shape); the
aggregate form `List.for_all Option.is_some l` guarding
`List.map Option.get l`, which has no total stdlib spelling;
`List.mem_assoc` as one arm of an `else if` chain of three or more arms
(rewriting it nests one `match` per arm); shadowed operators and
functions. No fix: the rewrite restructures the branch. With
`unsafe-partial-stdlib` also selected, a guarded `List.hd` is reported
by both rules; a guarded `Option.get` only here, since that rule takes
the test as proof that the call cannot raise.

References: OCaml 5.5 stdlib, `option.mli:39`, on `Option.get`: "@raise
Invalid_argument if [o] is [None]." HLint ships these pairs as default
warnings while its general partial-function group is off —
`{lhs: if isJust x then fromJust x else y, rhs: fromMaybe y x}` and its
siblings (`data/hlint.yaml`). Clippy `unnecessary_unwrap`: "Using
`if let` or `match` is more idiomatic."|}
    ()

type kind = Option_get | List_hd | Assoc | Find

let message = function
  | Option_get ->
      "Option.get after a test that the option is Some; match on the option \
       instead"
  | List_hd ->
      "List.hd after a test that the list is non-empty; match on the list \
       instead"
  | Assoc ->
      "List.assoc after List.mem_assoc on the same key and list; one \
       List.assoc_opt does both"
  | Find ->
      "Hashtbl.find after Hashtbl.mem on the same table and key; one \
       Hashtbl.find_opt does both"

let hashtbl name =
  List.map
    (fun m -> m ^ "." ^ name)
    [ "Stdlib.Hashtbl"; "Stdlib.Hashtbl.Make"; "Stdlib.Hashtbl.MakeSeeded" ]

let is_some = Pat.(apply (ident "Stdlib.Option.is_some") (__ ^:: nil))
let not_equal = Pat.(apply (ident "Stdlib.(<>)") (__ ^:: __ ^:: nil))
let mem_assoc = Pat.(apply (ident "Stdlib.List.mem_assoc") (__ ^:: __ ^:: nil))
let mem = Pat.(apply (idents (hashtbl "mem")) (__ ^:: __ ^:: nil))
let get = Pat.(apply (ident "Stdlib.Option.get") (__ ^:: nil))
let hd = Pat.(apply (ident "Stdlib.List.hd") (__ ^:: nil))
let assoc = Pat.(apply (ident "Stdlib.List.assoc") (__ ^:: __ ^:: nil))
let find = Pat.(apply (idents (hashtbl "find")) (__ ^:: __ ^:: nil))
let conj = Pat.(apply (ident "Stdlib.(&&)") (__ ^:: __ ^:: nil))
let if_then = Pat.(if_ __ __ drop)
let if_else = Pat.(if_ drop drop __)
let match_cases = Pat.(match_ drop __)
let function_cases = Pat.(fun_cases drop __)

let places u es =
  let ps = List.filter_map (Place.of_expr ~immutable:true u) es in
  if List.length ps = List.length es then Some ps else None

(* [test u c] is the kind and subjects of [c] when it is one of the
   tests. *)
let test u (c : Typedtree.expression) =
  let some k es = Option.map (fun ps -> (k, ps)) (places u es) in
  let is_none x = Pat.run Pat.enone u x () <> None in
  let is_nil x = Pat.run Pat.enil u x () <> None in
  let first =
    [
      (fun () -> Pat.run is_some u c (fun s -> some Option_get [ s ]));
      (fun () ->
        Pat.run not_equal u c (fun l r ->
            match (l, r) with
            | s, x when is_none x && not (is_none s) -> some Option_get [ s ]
            | x, s when is_none x && not (is_none s) -> some Option_get [ s ]
            | s, x when is_nil x && not (is_nil s) -> some List_hd [ s ]
            | x, s when is_nil x && not (is_nil s) -> some List_hd [ s ]
            | _ -> None));
      (fun () -> Pat.run mem_assoc u c (fun k l -> some Assoc [ k; l ]));
      (fun () -> Pat.run mem u c (fun t k -> some Find [ t; k ]));
    ]
  in
  List.find_map (fun f -> Option.join (f ())) first

(* [accessor u (kind, ps) x] is [true] when [x] applies [kind]'s partial
   accessor to the subjects [ps]. *)
let accessor u (kind, ps) x =
  let all es =
    List.length es = List.length ps
    && List.for_all2 (fun p e -> Place.matches u p e) ps es
  in
  let run p k = Option.value ~default:false (Pat.run p u x k) in
  match kind with
  | Option_get -> run get (fun s -> all [ s ])
  | List_hd -> run hd (fun s -> all [ s ])
  | Assoc -> run assoc (fun k l -> all [ k; l ])
  | Find -> run find (fun t k -> all [ t; k ])

let accessed u t e = Loop_context.exists (accessor u t) e

let rec conjuncts u e =
  match Pat.run conj u e (fun l r -> (l, r)) with
  | Some (l, r) -> conjuncts u l @ conjuncts u r
  | None -> [ e ]

(* [guarded u cs body] is the tests among the conjuncts [cs] whose
   accessor occurs in [body] — skipping a test whose accessor already
   occurs in a later conjunct, which the [&&] node between them
   reports. *)
let guarded u cs body =
  let rec go acc = function
    | [] -> List.rev acc
    | c :: rest -> (
        match test u c with
        | Some t
          when (not (List.exists (accessed u t) rest)) && accessed u t body ->
            go ((c, t) :: acc) rest
        | Some _ | None -> go acc rest)
  in
  go [] cs

let finding (c : Typedtree.expression) (kind, _) =
  Finding.v ~loc:c.exp_loc (message kind)

(* The number of arms of the else-if chain [e] heads or sits in. *)
let chain_arms u (e : Typedtree.expression) =
  let rec below (e : Typedtree.expression) =
    match Pat.run if_else u e Fun.id with
    | Some (Some no) -> 1 + below no
    | Some None -> 1
    | None -> 1 (* the final else *)
  in
  let above =
    match Loop_context.of_expr u e with Some ctx -> ctx.else_depth | None -> 0
  in
  above + below e

let in_while_condition u e =
  match Loop_context.of_expr u e with
  | Some ctx -> ctx.in_while_condition
  | None -> false

let of_cases u cases =
  List.concat_map
    (fun (c : _ Typedtree.case) ->
      match c.c_guard with
      | Some g ->
          List.map
            (fun (t, k) -> finding t k)
            (guarded u (conjuncts u g) c.c_rhs)
      | None -> [])
    cases

let rule =
  Rule.expr meta @@ fun ctx e ->
  let u = Ctx.unit ctx in
  match e.exp_desc with
  | Typedtree.Texp_ident _ | Typedtree.Texp_constant _
  | Typedtree.Texp_construct _ | Typedtree.Texp_let _
  | Typedtree.Texp_sequence _ | Typedtree.Texp_field _ | Typedtree.Texp_tuple _
    ->
      []
  | _ -> (
      match Pat.run if_then u e (fun c yes -> (c, yes)) with
      | Some (cond, yes) -> (
          match guarded u (conjuncts u cond) yes with
          | [] -> []
          | hits ->
              let hits =
                if
                  List.exists (fun (_, (k, _)) -> k = Assoc) hits
                  && chain_arms u e >= 3
                then List.filter (fun (_, (k, _)) -> k <> Assoc) hits
                else hits
              in
              List.map (fun (t, k) -> finding t k) hits)
      | None -> (
          match Pat.run conj u e (fun l r -> (l, r)) with
          | Some (l, r) -> (
              match guarded u (conjuncts u l) r with
              | [] -> []
              | hits ->
                  if in_while_condition u e then []
                  else List.map (fun (t, k) -> finding t k) hits)
          | None -> (
              match Pat.run match_cases u e Fun.id with
              | Some cases -> of_cases u cases
              | None -> (
                  match Pat.run function_cases u e Fun.id with
                  | Some cases -> of_cases u cases
                  | None -> []))))
