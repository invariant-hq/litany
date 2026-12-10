(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(* A pattern is a CPS matcher over a typed capture stack: feed it the unit
   (for identity scope), the node, and the captures collected so far; it
   returns the stack extended with its own captures, or backtracks by
   raising [Fail]. The continuation is applied exactly once, by [run], at
   commit — after the whole pattern has matched — so an arm that ultimately
   fails never applies it; its abandoned [Snoc]s are garbage, not calls.
   [Fail] never escapes this module — [run] fences it, nested [run]s fence
   their own, and rule code cannot name it — so [ ||| ]'s handler can only
   ever catch a combinator's own refusal.

   [('b, 'j) stack] is the typed snoc-list: applying a continuation of
   type ['b] to the captures in order (oldest first) yields ['j]. A
   pattern [('m, 'k, 'r) t] extends a [('b, 'k) stack] to a
   [('b, 'r) stack] — the same continuation-type bookkeeping the eager
   encoding did by partial application, without running ['k]. The base
   type ['b] is no business of any pattern, hence the polymorphic
   [exec] field. *)

type ('b, 'j) stack =
  | Nil : ('b, 'b) stack
  | Snoc : ('b, 'a -> 'j) stack * 'a -> ('b, 'j) stack

type ('m, 'k, 'r) t = {
  first : First.t;
  exec : 'b. Unit.t -> 'm -> ('b, 'k) stack -> ('b, 'r) stack;
}

exception Fail

let fail () = raise_notrace Fail

(* [apply k s] is [k c1 ... cn] for the captures of [s], oldest first —
   the one commit point. *)
let rec apply : type b j. b -> (b, j) stack -> j =
 fun k -> function Nil -> k | Snoc (s, x) -> (apply k s) x

type first = First.t

let first p = p.first

let run p u x k =
  match p.exec u x Nil with s -> Some (apply k s) | exception Fail -> None

let __ = { first = First.all; exec = (fun _ x s -> Snoc (s, x)) }
let drop = { first = First.all; exec = (fun _ _ s -> s) }
let as__ p = { first = p.first; exec = (fun u x s -> p.exec u x (Snoc (s, x))) }

let ( ||| ) p p' =
  {
    first = First.union p.first p'.first;
    exec = (fun u x s -> try p.exec u x s with Fail -> p'.exec u x s);
  }

(* Creation-time literal registry (the rule harness's audit substrate):
   every name the raising literal combinators accept — [ident]/[idents]
   in the value namespace, [typ] in the type namespace — is recorded at
   combinator construction, deduplicated by rendering. [reference]-built
   patterns are configuration, not literals, and stay out. Under the
   hoisting discipline recording happens at module initialization,
   before any parallelism. *)
module Registry = struct
  let values : (string, Naming.Name.t) Hashtbl.t = Hashtbl.create 64
  let types : (string, Naming.Name.t) Hashtbl.t = Hashtbl.create 16

  let record tbl n =
    let key = Naming.Name.to_string n in
    if not (Hashtbl.mem tbl key) then Hashtbl.add tbl key n

  let sorted tbl =
    List.sort Naming.Name.compare
      (Hashtbl.fold (fun _ n acc -> n :: acc) tbl [])

  let names () = sorted values
  let type_names () = sorted types
end

(* The name is parsed at combinator construction, once per hoisted pattern.
   Per node the test is a UID equality against the name's 1-2 element set.
   The set is fetched from the unit's scope once per unit and kept here
   with the scope it came from, so the per-node path does no table lookup:
   a pattern runs at every identifier of every unit, and a rule with a
   dozen names otherwise pays a dozen string-keyed lookups per identifier.
   The cached pair is immutable and replaced whole, so a race between
   domains sharing a pattern can only cost a re-fetch. *)
let ident_of_name n =
  let last = ref None in
  let uids u =
    let sc = Unit.scope u in
    match !last with
    | Some (sc', uids) when sc' == sc -> uids
    | _ ->
        let uids = Naming.Scope.uids sc n in
        last := Some (sc, uids);
        uids
  in
  {
    first = First.ident;
    exec =
      (fun u (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_ident (_, _, vd)
          when List.exists (Shape.Uid.equal vd.Types.val_uid) (uids u) ->
            s
        | _ -> fail ());
  }

let ident name =
  match Naming.Name.of_string name with
  | Error e ->
      invalid_arg (Format.asprintf "Pat.ident: %a" Naming.Name.pp_error e)
  | Ok n ->
      Registry.record Registry.values n;
      ident_of_name n

let idents = function
  | [] -> invalid_arg "Pat.idents: empty name list"
  | first :: rest ->
      List.fold_left (fun p name -> p ||| ident name) (ident first) rest

(* The argument views of the two apply combinators; both refuse any
   labeled or omitted-unlabeled argument. The callee pattern runs before
   the argument view so the common failing path — an application whose
   callee is not the sought identity — allocates nothing; the argument
   list is built only after the callee matched, and allocation is
   proportional to the prefix scanned. *)

(* [unlabeled_all args] is every argument, in source order, when each is
   unlabeled and evaluated, and [None] otherwise. The list is non-empty:
   [Texp_apply] carries at least one argument. *)
let unlabeled_all args =
  let rec go acc = function
    | [] -> Some (List.rev acc)
    | (Asttypes.Nolabel, Typedtree.Arg (e : Typedtree.expression)) :: rest ->
        go (e :: acc) rest
    | _ -> None
  in
  go [] args

(* [unlabeled_opt_all args] is every unlabeled, evaluated argument, in
   source order, in any interleaving with optional arguments — omitted or
   evaluated, all skipped. A labeled argument, or an omitted unlabeled
   argument, refuses. *)
let unlabeled_opt_all args =
  let rec go acc = function
    | [] -> Some (List.rev acc)
    | (Asttypes.Nolabel, Typedtree.Arg (e : Typedtree.expression)) :: rest ->
        go (e :: acc) rest
    | (Asttypes.Optional _, _) :: rest -> go acc rest
    | ((Asttypes.Nolabel | Asttypes.Labelled _), _) :: _ -> None
  in
  go [] args

let apply pf pargs =
  {
    first = First.apply;
    exec =
      (fun u (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_apply (callee, args) -> (
            let s = pf.exec u callee s in
            match unlabeled_all args with
            | Some xs -> pargs.exec u xs s
            | None -> fail ())
        | _ -> fail ());
  }

(* [apply_opt]'s argument view skips optional arguments — omitted or
   evaluated — so a saturated call to a function with [?opt] parameters
   (whose omission the compiler records in the argument list) still
   matches on its positionals. Labeled arguments, and omitted unlabeled
   ones, refuse. *)
let apply_opt pf pargs =
  {
    first = First.apply;
    exec =
      (fun u (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_apply (callee, args) -> (
            let s = pf.exec u callee s in
            match unlabeled_opt_all args with
            | Some xs -> pargs.exec u xs s
            | None -> fail ())
        | _ -> fail ());
  }

(* Like [ident], the name is parsed once per hoisted pattern; per node the
   test is [Scope.matches_type] — a predefined-ident equality or a
   memoized-signature walk of the head path. The unit's scope carries its
   own signature as the local-alias context, so a head module the unit
   itself binds by alias or functor application resolves too. *)
let typ name =
  match Naming.Name.of_string name with
  | Error e ->
      invalid_arg (Format.asprintf "Pat.typ: %a" Naming.Name.pp_error e)
  | Ok n ->
      Registry.record Registry.types n;
      {
        first = First.all;
        exec =
          (fun u (ty : Types.type_expr) s ->
            match Types.get_desc ty with
            | Types.Tconstr (p, _, _)
              when Naming.Scope.matches_type (Unit.scope u) n p ->
                s
            | _ -> fail ());
      }

let abstract_typ =
  {
    first = First.all;
    exec =
      (fun u (ty : Types.type_expr) s ->
        match Types.get_desc ty with
        | Types.Tconstr (p, _, _) -> (
            match Naming.Scope.abstract_equality (Unit.scope u) p with
            | Some (a, f) -> Snoc (Snoc (s, a), f)
            | None -> fail ())
        | _ -> fail ());
  }

let bound_var (p : Typedtree.pattern) =
  match p.pat_desc with
  | Typedtree.Tpat_var (_, name, uid) | Typedtree.Tpat_alias (_, _, name, uid, _)
    ->
      Some (name, uid)
  | _ -> None

(* Literal views, payload-pattern shape (the simplification pass): the
   view matches the literal node and delegates its value to a payload
   pattern — [cst v] for a known value, [__] to capture — so every
   literal kind has one export, not a test form and a capture form. *)

let cst v =
  { first = First.all; exec = (fun _ x s -> if x = v then s else fail ()) }

let eint p =
  {
    first = First.constant;
    exec =
      (fun u (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_constant (Asttypes.Const_int m) -> p.exec u m s
        | _ -> fail ());
  }

let estring p =
  {
    first = First.constant;
    exec =
      (fun u (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_constant (Asttypes.Const_string (v, _, _)) ->
            p.exec u v s
        | _ -> fail ());
  }

(* ------------------------------------------------------------------ *)
(* Constructor and literal views. Representation, refusal, and        *)
(* hoisting contracts are those of the core combinators above.        *)
(* ------------------------------------------------------------------ *)

(* Predefined-constructor identity: the description's result-type head is
   compared with [Path.same] against the [Predef] path, plus a name
   equality — never the spelled [Longident], and never predef [cstr_uid]s
   (their cross-session stability is undocumented; [Predef] paths are the
   contract). *)

(* [res_head ty] is the head path of [ty] when it is a type constructor,
   and [None] otherwise: a description's result-type head. *)
let res_head ty =
  match Types.get_desc ty with Types.Tconstr (p, _, _) -> Some p | _ -> None

let predef_cstr (cd : Data_types.constructor_description) path name =
  String.equal cd.Data_types.cstr_name name
  &&
  match res_head cd.Data_types.cstr_res with
  | Some p -> Path.same p path
  | None -> false

(* Global-path identity for constructors of non-predef stdlib types
   ([Stdlib.result], [CamlinternalFormatBasics.format6]): the result-type
   head must be a [Pdot] rooted at a persistent ident of the expected
   name. Persistent unit names are link-unique, so this is identity, not
   spelling. *)
let global_cstr (cd : Data_types.constructor_description) ~unit_name ~type_name
    ~name =
  String.equal cd.Data_types.cstr_name name
  &&
  match res_head cd.Data_types.cstr_res with
  | Some (Path.Pdot (Path.Pident id, ty)) ->
      String.equal ty type_name && Ident.persistent id
      && String.equal (Ident.name id) unit_name
  | Some _ | None -> false

(* Generic views. *)

let nil =
  {
    first = First.all;
    exec = (fun _ x s -> match x with [] -> s | _ :: _ -> fail ());
  }

let ( ^:: ) p ps =
  {
    first = First.all;
    exec =
      (fun u x s ->
        match x with h :: t -> ps.exec u t (p.exec u h s) | [] -> fail ());
  }

let last p =
  {
    first = First.all;
    exec =
      (fun u x s ->
        let rec go = function
          | [] -> fail ()
          | [ v ] -> p.exec u v s
          | _ :: t -> go t
        in
        go x);
  }

let some p =
  {
    first = First.all;
    exec =
      (fun u x s -> match x with Some v -> p.exec u v s | None -> fail ());
  }

let none =
  {
    first = First.all;
    exec = (fun _ x s -> match x with None -> s | Some _ -> fail ());
  }

(* Further expression patterns. *)

let var =
  {
    first = First.ident;
    exec =
      (fun _ (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_ident (p, _, _) -> Snoc (s, p)
        | _ -> fail ());
  }

(* The per-node test is [Scope.matches_module] — UID and unit-name
   equalities against the boundary memoized at the run's first resolution
   of the path. *)
let from_module_path p =
  {
    first = First.ident;
    exec =
      (fun u (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_ident (_, _, vd)
          when Naming.Scope.matches_module (Unit.scope u) p vd.Types.val_uid ->
            s
        | _ -> fail ());
  }

(* Sugar over the single-component module-path boundary
   ([matches_module]'s unit case — no cmi read): a unit name is the
   [Module_path] grammar's one-component form, and the dot guard keeps
   [from_unit] a unit-name form, never a path form. *)
let from_unit unit_name =
  let malformed () =
    invalid_arg
      (Format.asprintf "Pat.from_unit: %S is not a module name" unit_name)
  in
  if String.contains unit_name '.' then malformed ()
  else
    match Naming.Module_path.of_string unit_name with
    | Error _ -> malformed ()
    | Ok p -> from_module_path p

(* Data is total: a reference is well-formed by construction, and each
   arm is exactly the relation its grammar half denotes. *)
let of_ref = function
  | Naming.Ref.Value n -> ident_of_name n
  | Naming.Ref.Module p -> from_module_path p

(* Sugar over the data pair: [Naming.Ref.of_string] classifies and
   parses — the char-level classifier lives in the grammar module — and
   [of_ref] is the pattern. The error stays a rendered string because
   its consumers are configuration surfaces mid-refusal;
   [Ref.pp_error] names the classified grammar. *)
let reference path =
  match Naming.Ref.of_string path with
  | Ok r -> Ok (of_ref r)
  | Error e -> Error (Format.asprintf "%a" Naming.Ref.pp_error e)

(* The boolean literal view: either literal, by predefined-bool identity,
   value to the payload pattern — [ebool (cst true)] is the known-literal
   test, [ebool __] the either-literal capture. *)
let ebool p =
  {
    first = First.construct;
    exec =
      (fun u (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_construct (_, cd, [])
          when predef_cstr cd Predef.path_bool "true" ->
            p.exec u true s
        | Typedtree.Texp_construct (_, cd, [])
          when predef_cstr cd Predef.path_bool "false" ->
            p.exec u false s
        | _ -> fail ());
  }

let enil =
  {
    first = First.construct;
    exec =
      (fun _ (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_construct (_, cd, [])
          when predef_cstr cd Predef.path_list "[]" ->
            s
        | _ -> fail ());
  }

let econs ph pt =
  {
    first = First.construct;
    exec =
      (fun u (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_construct (_, cd, [ h; t ])
          when predef_cstr cd Predef.path_list "::" ->
            pt.exec u t (ph.exec u h s)
        | _ -> fail ());
  }

let esome p =
  {
    first = First.construct;
    exec =
      (fun u (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_construct (_, cd, [ v ])
          when predef_cstr cd Predef.path_option "Some" ->
            p.exec u v s
        | _ -> fail ());
  }

let enone =
  {
    first = First.construct;
    exec =
      (fun _ (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_construct (_, cd, [])
          when predef_cstr cd Predef.path_option "None" ->
            s
        | _ -> fail ());
  }

let eok p =
  {
    first = First.construct;
    exec =
      (fun u (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_construct (_, cd, [ v ])
          when global_cstr cd ~unit_name:"Stdlib" ~type_name:"result" ~name:"Ok"
          ->
            p.exec u v s
        | _ -> fail ());
  }

let eerror p =
  {
    first = First.construct;
    exec =
      (fun u (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_construct (_, cd, [ v ])
          when global_cstr cd ~unit_name:"Stdlib" ~type_name:"result"
                 ~name:"Error" ->
            p.exec u v s
        | _ -> fail ());
  }

let if_ pc pt pe =
  {
    first = First.ifthenelse;
    exec =
      (fun u (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_ifthenelse (c, t, els) ->
            pe.exec u els (pt.exec u t (pc.exec u c s))
        | _ -> fail ());
  }

(* [match_] refuses effect-handler cases; [try_] tolerates them. The
   asymmetry is the mli's contract: a match's cases are the object of
   study and a handler must not be misread as one, while a try's
   exception cases mean what they always mean. *)

let match_ ps pcs =
  {
    first = First.match_;
    exec =
      (fun u (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_match (scrut, ccases, [], _) ->
            pcs.exec u ccases (ps.exec u scrut s)
        | _ -> fail ());
  }

let try_ pb pcs =
  {
    first = First.try_;
    exec =
      (fun u (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_try (body, exn_cases, _) ->
            pcs.exec u exn_cases (pb.exec u body s)
        | _ -> fail ());
  }

(* Statement-spine views: the spine strippers care only where a
   sequence or let ends; bindings and left legs stay unexamined until a
   rule needs them. *)
let seq_ p1 p2 =
  {
    first = First.sequence;
    exec =
      (fun u (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_sequence (l, r) -> p2.exec u r (p1.exec u l s)
        | _ -> fail ());
  }

let let_body p =
  {
    first = First.let_;
    exec =
      (fun u (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_let (_, _, body) -> p.exec u body s
        | _ -> fail ());
  }

let fun_body pps pb =
  {
    first = First.function_;
    exec =
      (fun u (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_function (params, Tfunction_body b) ->
            pb.exec u b (pps.exec u params s)
        | _ -> fail ());
  }

let fun_cases pps pcs =
  {
    first = First.function_;
    exec =
      (fun u (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_function (params, Tfunction_cases fc) ->
            pcs.exec u fc.cases (pps.exec u params s)
        | _ -> fail ());
  }

let format =
  {
    first = First.construct;
    exec =
      (fun _ (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_construct (_, cd, [ _fmt; lit ])
          when global_cstr cd ~unit_name:"CamlinternalFormatBasics"
                 ~type_name:"format6" ~name:"Format" -> (
            match lit.exp_desc with
            | Typedtree.Texp_constant (Asttypes.Const_string (str, _, _)) ->
                Snoc (s, str)
            | _ -> fail ())
        | _ -> fail ());
  }

(* Parameter and case patterns. *)

let param pp =
  {
    first = First.all;
    exec =
      (fun u (fp : Typedtree.function_param) s ->
        match (fp.fp_arg_label, fp.fp_kind) with
        | Asttypes.Nolabel, Typedtree.Tparam_pat p -> pp.exec u p s
        | _ -> fail ());
  }

let case pp pg pr =
  {
    first = First.all;
    exec =
      (fun u (c : _ Typedtree.case) s ->
        pr.exec u c.Typedtree.c_rhs
          (pg.exec u c.Typedtree.c_guard (pp.exec u c.Typedtree.c_lhs s)));
  }

(* Typed-pattern patterns. None match through [Tpat_alias] or [Tpat_or]:
   an aliased or or-composed pattern is a different shape and refuses. *)

let pany =
  {
    first = First.all;
    exec =
      (fun _ (p : Typedtree.pattern) s ->
        match p.pat_desc with Typedtree.Tpat_any -> s | _ -> fail ());
  }

let pvar =
  {
    first = First.all;
    exec =
      (fun _ (p : Typedtree.pattern) s ->
        match p.pat_desc with
        | Typedtree.Tpat_var (id, _, _) -> Snoc (s, id)
        | _ -> fail ());
  }

let pnil =
  {
    first = First.all;
    exec =
      (fun _ (p : Typedtree.pattern) s ->
        match p.pat_desc with
        | Typedtree.Tpat_construct (_, cd, [], _)
          when predef_cstr cd Predef.path_list "[]" ->
            s
        | _ -> fail ());
  }

let pcons ph pt =
  {
    first = First.all;
    exec =
      (fun u (p : Typedtree.pattern) s ->
        match p.pat_desc with
        | Typedtree.Tpat_construct (_, cd, [ h; t ], _)
          when predef_cstr cd Predef.path_list "::" ->
            pt.exec u t (ph.exec u h s)
        | _ -> fail ());
  }

let pbool b =
  let name = if b then "true" else "false" in
  {
    first = First.all;
    exec =
      (fun _ (p : Typedtree.pattern) s ->
        match p.pat_desc with
        | Typedtree.Tpat_construct (_, cd, [], _)
          when predef_cstr cd Predef.path_bool name ->
            s
        | _ -> fail ());
  }

let psome pp =
  {
    first = First.all;
    exec =
      (fun u (p : Typedtree.pattern) s ->
        match p.pat_desc with
        | Typedtree.Tpat_construct (_, cd, [ v ], _)
          when predef_cstr cd Predef.path_option "Some" ->
            pp.exec u v s
        | _ -> fail ());
  }

let pnone =
  {
    first = First.all;
    exec =
      (fun _ (p : Typedtree.pattern) s ->
        match p.pat_desc with
        | Typedtree.Tpat_construct (_, cd, [], _)
          when predef_cstr cd Predef.path_option "None" ->
            s
        | _ -> fail ());
  }

(* Pattern-side [Stdlib.result] constructors: global-path identity as
   [eok]/[eerror]. *)
let pok pp =
  {
    first = First.all;
    exec =
      (fun u (p : Typedtree.pattern) s ->
        match p.pat_desc with
        | Typedtree.Tpat_construct (_, cd, [ v ], _)
          when global_cstr cd ~unit_name:"Stdlib" ~type_name:"result" ~name:"Ok"
          ->
            pp.exec u v s
        | _ -> fail ());
  }

let perror pp =
  {
    first = First.all;
    exec =
      (fun u (p : Typedtree.pattern) s ->
        match p.pat_desc with
        | Typedtree.Tpat_construct (_, cd, [ v ], _)
          when global_cstr cd ~unit_name:"Stdlib" ~type_name:"result"
                 ~name:"Error" ->
            pp.exec u v s
        | _ -> fail ());
  }

let pvalue pp =
  {
    first = First.all;
    exec =
      (fun u (cp : Typedtree.computation Typedtree.general_pattern) s ->
        match cp.pat_desc with
        | Typedtree.Tpat_value arg -> pp.exec u (arg :> Typedtree.pattern) s
        | _ -> fail ());
  }

(* Tuple views. The payloads carry labeled components
   ([(string option * _) list]); the views admit unlabeled tuples only:
   one [Some _] component label refuses the node, because a labeled tuple
   is a different shape from the [(a, b)] every rule speaks about. *)

(* [unlabeled cs] is the components of [cs], in order, when none is
   labeled, and [None] otherwise. *)
let unlabeled cs =
  let rec go acc = function
    | [] -> Some (List.rev acc)
    | (None, x) :: rest -> go (x :: acc) rest
    | (Some _, _) :: _ -> None
  in
  go [] cs

let ptuple pps =
  {
    first = First.all;
    exec =
      (fun u (p : Typedtree.pattern) s ->
        match p.pat_desc with
        | Typedtree.Tpat_tuple cs -> (
            match unlabeled cs with
            | Some xs -> pps.exec u xs s
            | None -> fail ())
        | _ -> fail ());
  }

let etuple pes =
  {
    first = First.tuple;
    exec =
      (fun u (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_tuple cs -> (
            match unlabeled cs with
            | Some xs -> pes.exec u xs s
            | None -> fail ())
        | _ -> fail ());
  }

let ttuple pts =
  {
    first = First.all;
    exec =
      (fun u (t : Typedtree.core_type) s ->
        match t.ctyp_desc with
        | Typedtree.Ttyp_tuple cs -> (
            match unlabeled cs with
            | Some xs -> pts.exec u xs s
            | None -> fail ())
        | _ -> fail ());
  }

let typ_tuple pts =
  {
    first = First.all;
    exec =
      (fun u (ty : Types.type_expr) s ->
        match Types.get_desc ty with
        | Types.Ttuple cs -> (
            match unlabeled cs with
            | Some xs -> pts.exec u xs s
            | None -> fail ())
        | _ -> fail ());
  }

(* Record views. [Lbl.t] keeps the [label_description] record out of rule
   code; [Field.t] is a thin pair so the fields-array shape and the
   [record_label_definition] payloads never reach rule code. *)

module Lbl = struct
  type t = Data_types.label_description

  let name (l : t) = l.Data_types.lbl_name
  let res_head (l : t) = res_head l.Data_types.lbl_res

  let is_mutable (l : t) =
    match l.Data_types.lbl_mut with
    | Asttypes.Mutable -> true
    | Asttypes.Immutable -> false
end

module Field = struct
  type t = Lbl.t * Typedtree.expression option

  let label ((l, _) : t) = l
  let definition ((_, d) : t) = d
end

let erecord pext =
  {
    first = First.record;
    exec =
      (fun u (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_record { fields; extended_expression; _ } ->
            (* Declaration order — the typedtree does not record source order. *)
            let fs =
              Array.to_list
                (Array.map
                   (fun (l, def) ->
                     ( l,
                       match def with
                       | Typedtree.Overridden (_, d) -> Some d
                       | Typedtree.Kept _ -> None ))
                   fields)
            in
            pext.exec u extended_expression (Snoc (s, fs))
        | _ -> fail ());
  }

let efield pe =
  {
    first = First.field;
    exec =
      (fun u (e : Typedtree.expression) s ->
        match e.exp_desc with
        | Typedtree.Texp_field (subject, _, l) ->
            pe.exec u subject (Snoc (s, l))
        | _ -> fail ());
  }

let pexception pp =
  {
    first = First.all;
    exec =
      (fun u (cp : Typedtree.computation Typedtree.general_pattern) s ->
        match cp.pat_desc with
        | Typedtree.Tpat_exception p -> pp.exec u p s
        | _ -> fail ());
  }

(* Queries: bounded [Tast_iterator] sub-walks of the given node, default
   iterator coverage, [Ident.same] identity — a same-spelled rebinding is
   a different ident and does not count as an occurrence. *)

let occurs id e =
  let found = ref false in
  let default = Tast_iterator.default_iterator in
  let iterator =
    {
      default with
      Tast_iterator.expr =
        (fun sub (ex : Typedtree.expression) ->
          (match ex.exp_desc with
          | Typedtree.Texp_ident (Path.Pident id', _, _) when Ident.same id id'
            ->
              found := true
          | _ -> ());
          if not !found then default.expr sub ex);
    }
  in
  iterator.expr iterator e;
  !found

let case_occurs id (c : _ Typedtree.case) =
  (match c.Typedtree.c_guard with Some g -> occurs id g | None -> false)
  || occurs id c.Typedtree.c_rhs

(* The declaration-wide reference query, over the default iterator's
   [type_declaration] coverage: this module never names the declaration's
   fields. *)
let type_refs (d : Typedtree.type_declaration) =
  let acc = ref [] in
  let default = Tast_iterator.default_iterator in
  let iterator =
    {
      default with
      Tast_iterator.typ =
        (fun sub (ct : Typedtree.core_type) ->
          (match ct.ctyp_desc with
          | Typedtree.Ttyp_constr (p, _, _) -> acc := p :: !acc
          | _ -> ());
          default.typ sub ct);
    }
  in
  iterator.type_declaration iterator d;
  List.rev !acc

let payload_string = function
  | Parsetree.PStr
      [
        {
          pstr_desc =
            Pstr_eval
              ( {
                  pexp_desc =
                    Pexp_constant { pconst_desc = Pconst_string (s, loc, _); _ };
                  _;
                },
                _ );
          _;
        };
      ] ->
      Some (s, loc)
  | Parsetree.PStr _ | Parsetree.PSig _ | Parsetree.PTyp _ | Parsetree.PPat _ ->
      None
