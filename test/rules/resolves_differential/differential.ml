(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(* The differential oracle for fix-name proofs: at a site, does a spelling
   of a fix's name resolve to the standard library's declaration? Once by
   the engine's proof ([Unit.resolves], a replay of the typing
   environment's summary), once by the compiler's own lookup over the
   environment [Envaux] rebuilds from the same summary along the unit's
   load path. The compiler side lives here, in the suite: the library
   never rebuilds an environment. *)

module Fix = Litany.Fix
module Name = Litany.Naming.Name
module Unit = Litany.Unit

type tally = {
  mutable sites : int;
  mutable compared : int;
  mutable disagreements : string list;
}

let tally () = { sites = 0; compared = 0; disagreements = [] }

(* Every spelling the engine may write: an operator bare, [[]] as itself,
   otherwise each module suffix — the leaf, then longer qualifications. *)
let candidates = function
  | Fix.Nil -> [ [] ]
  | Fix.Value n when Name.is_operator n -> [ [] ]
  | Fix.Value n ->
      let ms = Name.modules n in
      let k = List.length ms in
      List.init (k + 1) (fun i -> List.filteri (fun j _ -> j >= k - i) ms)

let lid modules leaf =
  match Longident.unflatten (modules @ [ leaf ]) with
  | Some l -> l
  | None -> invalid_arg "Differential.lid"

let value_uid env modules leaf =
  match Env.find_value_by_name (lid modules leaf) env with
  | _, vd -> Some vd.Types.val_uid
  | exception _ -> None

(* The environment of the initial [Stdlib] open: the oldest open of the
   summary, where the full name means the standard library's. *)
let root_env (env : Env.t) =
  let rec oldest_open best (s : Env.summary) =
    let best = match s with Env_open _ -> Some s | _ -> best in
    match s with
    | Env_empty -> best
    | Env_value (r, _, _)
    | Env_type (r, _, _)
    | Env_extension (r, _, _)
    | Env_module (r, _, _, _)
    | Env_modtype (r, _, _)
    | Env_class (r, _, _)
    | Env_cltype (r, _, _)
    | Env_open (r, _)
    | Env_not_aliasable (r, _)
    | Env_constraints (r, _)
    | Env_copy_types r
    | Env_persistent (r, _)
    | Env_value_unbound (r, _, _)
    | Env_module_unbound (r, _, _) ->
        oldest_open best r
  in
  Option.map
    (fun s -> Envaux.env_from_summary s Subst.identity)
    (oldest_open None (Env.summary env))

let compiler_resolves ~root env n modules =
  match n with
  | Fix.Nil -> (
      match Env.find_constructor_by_name (Longident.Lident "[]") env with
      | cd -> Path.same (Data_types.cstr_res_type_path cd) Predef.path_list
      | exception _ -> false)
  | Fix.Value nm -> (
      let leaf = Name.leaf nm in
      match
        (value_uid root (Name.modules nm) leaf, value_uid env modules leaf)
      with
      | Some a, Some b -> Shape.Uid.equal a b
      | _ -> false)

let spelling n modules =
  match n with
  | Fix.Nil -> "[]"
  | Fix.Value nm -> String.concat "." (modules @ [ Name.leaf nm ])

(* The innermost expression enclosing [loc], by character span. *)
let site (str : Typedtree.structure) (loc : Location.t) =
  let start = loc.loc_start.pos_cnum and stop = loc.loc_end.pos_cnum in
  let best = ref None in
  let expr self (e : Typedtree.expression) =
    let l = e.exp_loc in
    if
      (not l.loc_ghost)
      && l.loc_start.pos_cnum <= start
      && stop <= l.loc_end.pos_cnum
    then begin
      let width = l.loc_end.pos_cnum - l.loc_start.pos_cnum in
      match !best with
      | Some (w, _) when w <= width -> ()
      | _ -> best := Some (width, e.exp_env)
    end;
    Tast_iterator.default_iterator.expr self e
  in
  let it = { Tast_iterator.default_iterator with expr } in
  it.structure it str;
  Option.map snd !best

(* Compare at each site of [u] (the locations of a rule's findings), for
   every registered fix name and each of its spellings. *)
let compare t u ~label locs =
  let lp = Litany.Naming.Resolver.load_path (Unit.resolver u) in
  Load_path.init ~auto_include:Load_path.no_auto_include ~visible:lp ~hidden:[];
  Envaux.reset_cache ();
  let names =
    Fix.nil :: List.map (fun n -> Fix.value (Name.to_string n)) (Fix.names ())
  in
  List.iter
    (fun (loc : Location.t) ->
      match site (Unit.implementation u) loc with
      | None -> ()
      | Some env0 -> (
          t.sites <- t.sites + 1;
          let env = Envaux.env_of_only_summary env0 in
          match root_env env0 with
          | None -> ()
          | Some root ->
              List.iter
                (fun n ->
                  List.iter
                    (fun modules ->
                      t.compared <- t.compared + 1;
                      let ours = Unit.resolves u env0 ~modules n
                      and theirs = compiler_resolves ~root env n modules in
                      if ours <> theirs then
                        t.disagreements <-
                          Printf.sprintf "%s:%d:%d %s engine=%b compiler=%b"
                            label loc.loc_start.pos_lnum
                            (loc.loc_start.pos_cnum - loc.loc_start.pos_bol)
                            (spelling n modules) ours theirs
                          :: t.disagreements)
                    (candidates n))
                names))
    locs
