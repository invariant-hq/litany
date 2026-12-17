(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

type unit_id = { dir : string; name : string }

type decl = {
  uid : Shape.Uid.t;
  name : string;
  anchor : Location.t option;
  root : bool;
  exported : bool;
}

type target = { unit_name : string; dir : string option; uid : Shape.Uid.t }

type t = {
  unit : unit_id;
  decls : decl list;
  same : (Shape.Uid.t * Shape.Uid.t) list;
  uses : (Shape.Uid.t option * target) list;
}

(* {1 Roots by attribute}

   An [allow] (or its spelling [expect]) whose payload names [dead-code]
   with a reason, read by the engine's grammar ("rule: reason"); a malformed
   one roots nothing, and the engine reports it. On a module it roots every
   value beneath. *)

let is_root_attr (a : Parsetree.attribute) =
  let payload =
    match a.attr_payload with
    | Parsetree.PStr
        [
          {
            pstr_desc =
              Parsetree.Pstr_eval
                ( {
                    pexp_desc =
                      Parsetree.Pexp_constant
                        { pconst_desc = Parsetree.Pconst_string (s, _, _); _ };
                    _;
                  },
                  _ );
            _;
          };
        ] ->
        Some s
    | _ -> None
  in
  match (a.attr_name.txt, payload) with
  | ("litany.allow" | "litany.expect"), Some s -> (
      match String.index_opt s ':' with
      | None -> false
      | Some i ->
          String.equal (String.trim (String.sub s 0 i)) "dead-code"
          && String.trim (String.sub s (i + 1) (String.length s - i - 1)) <> "")
  | _ -> false

let has_root attrs = List.exists is_root_attr attrs

(* The interface's rooted value UIDs: value descriptions carrying the
   attribute, and every value of a module that carries it. *)
let rec rooted_of_signature ~all tbl (sg : Typedtree.signature) =
  List.iter
    (fun (item : Typedtree.signature_item) ->
      match item.sig_desc with
      | Typedtree.Tsig_value vd ->
          if all || has_root vd.val_attributes then
            Shape.Uid.Tbl.replace tbl vd.val_val.Types.val_uid ()
      | Typedtree.Tsig_module md -> (
          match md.md_type.mty_desc with
          | Typedtree.Tmty_signature sg ->
              rooted_of_signature ~all:(all || has_root md.md_attributes) tbl sg
          | _ -> ())
      | _ -> ())
    sg.sig_items

(* {1 Check sites}

   The values a module expression offers to an inclusion check: those of
   its module type, through the module bindings the walk has seen. An alias
   it cannot follow offers nothing, and what the check required then falls
   to the unit's module level. *)

let rec offered modules depth acc (mty : Types.module_type) =
  if depth > 16 then acc
  else
    match mty with
    | Types.Mty_signature sg ->
        List.fold_left
          (fun acc (item : Types.signature_item) ->
            match item with
            | Types.Sig_value (_, vd, _) -> vd.Types.val_uid :: acc
            | Types.Sig_module (_, _, md, _, _) ->
                offered modules (depth + 1) acc md.Types.md_type
            | _ -> acc)
          acc sg
    | Types.Mty_alias p -> (
        match bound modules depth p with
        | Some mty -> offered modules (depth + 1) acc mty
        | None -> acc)
    | Types.Mty_ident _ | Types.Mty_functor _ -> acc

and bound modules depth (p : Path.t) =
  if depth > 16 then None
  else
    match p with
    | Path.Pident id -> Ident.Tbl.find_opt modules id
    | Path.Pdot (p, s) -> (
        match bound modules (depth + 1) p with
        | Some (Types.Mty_signature sg) ->
            List.find_map
              (function
                | Types.Sig_module (id, _, md, _, _)
                  when String.equal (Ident.name id) s ->
                    Some md.Types.md_type
                | _ -> None)
              sg
        | Some (Types.Mty_alias p) -> bound modules (depth + 1) p
        | Some _ | None -> None)
    | Path.Papply _ | Path.Pextra_ty _ -> None

(* {1 Collection} *)

let rewrite_to file (l : Location.t) =
  {
    l with
    loc_start = { l.loc_start with pos_fname = file };
    loc_end = { l.loc_end with pos_fname = file };
  }

let is_self name (uid : Shape.Uid.t) =
  match uid with
  | Item { comp_unit; _ } -> String.equal comp_unit name
  | _ -> false

let collect_unit ~closed_world u =
  let name = Unit.name u in
  let unit = { dir = Unit.object_dir u; name } in
  let path = Unit.path u in
  let library = Unit.kind u = Some Unit.Library in
  let judged = Unit.generated u = None in
  let interface = Unit.interface u in
  (* A candidate's location is not ghost and lies in the unit's origin: its
     own [.ml], or its [.mli] for an export row. A functor instance's
     members carry the functor's locations, which lie elsewhere. *)
  let anchor ~file (l : Location.t) =
    if
      judged && (not l.loc_ghost)
      && String.equal
           (Filename.basename l.loc_start.pos_fname)
           (Filename.basename file)
    then Some (rewrite_to file l)
    else None
  in
  (* A use names a unit, and the directory the compiler found its
     interface in says which. *)
  let dirs = Hashtbl.create 16 in
  let dir_of comp_unit =
    match Hashtbl.find_opt dirs comp_unit with
    | Some d -> d
    | None ->
        let d = Unit.import_dir u comp_unit in
        Hashtbl.add dirs comp_unit d;
        d
  in
  let uses = ref [] and seen = Hashtbl.create 64 in
  let use user (uid : Shape.Uid.t) =
    match uid with
    | Item { comp_unit; _ } ->
        if not (Hashtbl.mem seen (user, uid)) then begin
          Hashtbl.add seen (user, uid) ();
          let dir =
            if String.equal comp_unit name then Some unit.dir
            else dir_of comp_unit
          in
          uses := (user, { unit_name = comp_unit; dir; uid }) :: !uses
        end
    | _ -> ()
  in
  let exported = Shape.Uid.Tbl.create 64 in
  if library then
    List.iter
      (fun x ->
        match Unit.Export.kind x with
        | Unit.Export.Value ->
            Shape.Uid.Tbl.replace exported (Unit.Export.uid x) ()
        | _ -> ())
      (Unit.exports u);
  let decls = ref [] and declared = Shape.Uid.Tbl.create 64 in
  let add_decl (d : decl) =
    Shape.Uid.Tbl.replace declared d.uid ();
    decls := d :: !decls
  in
  (* {2 The implementation walk}

     [users] is the declarations whose definition is being walked; empty,
     the unit's module level. *)
  let users = ref [] in
  let used uid =
    match !users with
    | [] -> use None uid
    | us -> List.iter (fun user -> use (Some user) uid) us
  in
  let modules = Ident.Tbl.create 16 in
  let bind (mb : Typedtree.module_binding) =
    Option.iter
      (fun id -> Ident.Tbl.replace modules id mb.mb_expr.mod_type)
      mb.mb_id
  in
  let sites = ref [] in
  let site (me : Typedtree.module_expr) =
    sites := (!users, me.mod_type) :: !sites
  in
  let default = Tast_iterator.default_iterator in
  let it =
    {
      default with
      expr =
        (fun sub e ->
          (match e.exp_desc with
          | Typedtree.Texp_ident (_, _, vd) -> used vd.Types.val_uid
          | Typedtree.Texp_letop { let_; ands; _ } ->
              (* A binding operator names its value outside any ident. *)
              List.iter
                (fun (b : Typedtree.binding_op) ->
                  used b.bop_op_val.Types.val_uid)
                (let_ :: ands)
          | _ -> ());
          default.expr sub e);
      module_expr =
        (fun sub me ->
          (match me.mod_desc with
          | Typedtree.Tmod_constraint (src, _, _, _) -> site src
          | Typedtree.Tmod_apply (_, arg, _) -> site arg
          | _ -> ());
          default.module_expr sub me);
      module_binding =
        (fun sub mb ->
          bind mb;
          default.module_binding sub mb);
    }
  in
  let at_module_level f =
    let saved = !users in
    users := [];
    f ();
    users := saved
  in
  let decl ~prefix ~rooted (id : Ident.t) (loc : Location.t) uid =
    (* With an interface, the export is its item, not this definition. *)
    let exp = Option.is_none interface && Shape.Uid.Tbl.mem exported uid in
    add_decl
      {
        uid;
        name = prefix ^ Ident.name id;
        anchor = anchor ~file:path loc;
        root = rooted || ((not closed_world) && exp);
        exported = exp;
      }
  in
  let rec structure ~prefix ~rooted (str : Typedtree.structure) =
    List.iter (structure_item ~prefix ~rooted) str.str_items
  and structure_item ~prefix ~rooted (item : Typedtree.structure_item) =
    match item.str_desc with
    | Typedtree.Tstr_value (_, vbs) ->
        List.iter
          (fun (vb : Typedtree.value_binding) ->
            let rooted = rooted || has_root vb.vb_attributes in
            let named =
              List.filter
                (fun (id, _, _, _) ->
                  not (String.starts_with ~prefix:"_" (Ident.name id)))
                (Typedtree.let_bound_idents_full [ vb ])
            in
            List.iter
              (fun (id, (n : string Location.loc), _, uid) ->
                decl ~prefix ~rooted id n.loc uid)
              named;
            (* A binding that names nothing is a module-level effect. *)
            users := List.map (fun (_, _, _, uid) -> uid) named;
            it.value_binding it vb;
            users := [])
          vbs
    | Typedtree.Tstr_primitive vd ->
        decl ~prefix
          ~rooted:(rooted || has_root vd.val_attributes)
          vd.val_id vd.val_name.loc vd.val_val.val_uid
    | Typedtree.Tstr_module mb -> module_binding ~prefix ~rooted mb
    | Typedtree.Tstr_recmodule mbs ->
        List.iter bind mbs;
        List.iter (module_binding ~prefix ~rooted) mbs
    | Typedtree.Tstr_include incl -> module_expr ~prefix ~rooted incl.incl_mod
    | Typedtree.Tstr_open od -> module_expr ~prefix ~rooted od.open_expr
    | _ -> at_module_level (fun () -> it.structure_item it item)
  and module_binding ~prefix ~rooted (mb : Typedtree.module_binding) =
    bind mb;
    let prefix =
      match mb.mb_name.txt with Some n -> prefix ^ n ^ "." | None -> prefix
    in
    module_expr ~prefix ~rooted:(rooted || has_root mb.mb_attributes) mb.mb_expr
  and module_expr ~prefix ~rooted (me : Typedtree.module_expr) =
    match me.mod_desc with
    | Typedtree.Tmod_structure str -> structure ~prefix ~rooted str
    | Typedtree.Tmod_constraint (inner, _, _, _) ->
        site inner;
        module_expr ~prefix ~rooted inner
    | _ ->
        (* A functor, an application, a first-class module: no candidates,
           and what it uses is used at module level. *)
        at_module_level (fun () -> it.module_expr it me)
  in
  structure ~prefix:"" ~rooted:false (Unit.implementation u);
  (* {2 The interface} *)
  (match interface with
  | None ->
      (* An export row the walk did not declare: an ascribed signature's
         item, a member of a functor's result. *)
      List.iter
        (fun x ->
          let uid = Unit.Export.uid x in
          match (Unit.Export.kind x, anchor ~file:path (Unit.Export.loc x)) with
          | Unit.Export.Value, (Some _ as anchor)
            when not (Shape.Uid.Tbl.mem declared uid) ->
              add_decl
                {
                  uid;
                  name = Unit.Export.name x;
                  anchor;
                  root = (not closed_world) && library;
                  exported = library;
                }
          | _ -> ())
        (Unit.exports u)
  | Some sg ->
      let rooted = Shape.Uid.Tbl.create 8 in
      rooted_of_signature ~all:false rooted sg;
      let file =
        match Unit.interface_source u with
        | Some s -> Source.path s
        | None -> path
      in
      List.iter
        (fun x ->
          match Unit.Export.kind x with
          | Unit.Export.Value ->
              let uid = Unit.Export.uid x in
              add_decl
                {
                  uid;
                  name = Unit.Export.name x;
                  anchor = anchor ~file (Unit.Export.loc x);
                  root =
                    Shape.Uid.Tbl.mem rooted uid
                    || ((not closed_world) && library);
                  exported = library;
                }
          | _ -> ())
        (Unit.exports u));
  (* {2 Inclusion checks}

     A pair of the unit against its own interface makes a use of the
     interface item a use of its definition. Any other pair is a use of the
     definition by the declaration that contains the check, or, when no
     check site offers it, by the unit's module level. *)
  let same = ref [] and required = Shape.Uid.Tbl.create 8 in
  List.iter
    (fun ((_ : Shape.Uid.Deps.kind), (src : Shape.Uid.t), (dst : Shape.Uid.t))
       ->
      match dst with
      | Item { comp_unit; from = Unit_info.Intf; _ }
        when String.equal comp_unit name -> (
          match src with
          | Item { comp_unit; from = Unit_info.Impl; _ }
            when String.equal comp_unit name ->
              same := (dst, src) :: !same
          | _ -> use (Some dst) src)
      | _ -> Shape.Uid.Tbl.replace required src false)
    (Unit.declaration_dependencies u);
  List.iter
    (fun (site_users, mty) ->
      List.iter
        (fun uid ->
          if Shape.Uid.Tbl.mem required uid then begin
            Shape.Uid.Tbl.replace required uid true;
            users := site_users;
            used uid
          end)
        (offered modules 0 [] mty))
    (List.rev !sites);
  users := [];
  Shape.Uid.Tbl.iter
    (fun uid covered -> if not covered then use None uid)
    required;
  (* A use of a value of this unit that is no declaration (a parameter, a
     local) joins nothing. *)
  let uses =
    List.filter
      (fun (_, (t : target)) ->
        (not (is_self name t.uid)) || Shape.Uid.Tbl.mem declared t.uid)
      !uses
  in
  [
    {
      unit;
      decls = List.rev !decls;
      same = List.rev !same;
      uses = List.sort_uniq compare uses;
    };
  ]

(* Both rules collect the same facts from a unit, one after the other: the
   walk runs once. *)
let last = ref None

let collect ~closed_world u =
  match !last with
  | Some (u', world, facts) when u' == u && Bool.equal world closed_world ->
      facts
  | Some _ | None ->
      let facts = collect_unit ~closed_world u in
      last := Some (u, closed_world, facts);
      facts

(* {1 Solving} *)

type finding = { anchor : Location.t; name : string; user : string option }

let solve facts =
  (* One node per declaration, one per unit's module level (a root). *)
  let index = Hashtbl.create 4096 in
  let nodes = ref [] and count = ref 0 in
  let node unit (d : decl) =
    match Hashtbl.find_opt index (unit, d.uid) with
    | Some i -> i
    | None ->
        let i = !count in
        incr count;
        Hashtbl.add index (unit, d.uid) i;
        nodes := (unit, d) :: !nodes;
        i
  in
  let merged = ref [] in
  let effects = Hashtbl.create 64 in
  List.iter
    (fun f ->
      let level =
        {
          uid = Shape.Uid.of_compilation_unit_id (Ident.create_persistent "");
          name = "";
          anchor = None;
          root = true;
          exported = false;
        }
      in
      if not (Hashtbl.mem effects f.unit) then
        Hashtbl.add effects f.unit (node f.unit level);
      List.iter
        (fun (d : decl) ->
          match Hashtbl.find_opt index (f.unit, d.uid) with
          | None -> ignore (node f.unit d)
          | Some i -> merged := (i, d) :: !merged)
        f.decls)
    facts;
  let n = !count in
  let units = Array.make n { dir = ""; name = "" } in
  let decls =
    Array.make n
      {
        uid = Shape.Uid.internal_not_actually_unique;
        name = "";
        anchor = None;
        root = false;
        exported = false;
      }
  in
  List.iteri
    (fun k (unit, d) ->
      units.(n - 1 - k) <- unit;
      decls.(n - 1 - k) <- d)
    !nodes;
  List.iter
    (fun (i, (d : decl)) ->
      let e = decls.(i) in
      decls.(i) <-
        {
          e with
          anchor = (match e.anchor with None -> d.anchor | a -> a);
          root = e.root || d.root;
          exported = e.exported || d.exported;
        })
    (List.rev !merged);
  (* A declaration is a group: an interface item and its definition are
     one. An interface item without a node of its own answers for its
     definition. *)
  let parent = Array.init n Fun.id in
  let rec find i =
    if parent.(i) = i then i
    else
      let r = find parent.(i) in
      parent.(i) <- r;
      r
  in
  let aliases = Hashtbl.create 64 in
  List.iter
    (fun f ->
      List.iter
        (fun (decl, def) ->
          match
            ( Hashtbl.find_opt index (f.unit, decl),
              Hashtbl.find_opt index (f.unit, def) )
          with
          | Some d, Some i ->
              let d = find d and i = find i in
              if d <> i then parent.(d) <- i
          | None, Some i -> Hashtbl.replace aliases (f.unit, decl) i
          | (Some _ | None), None -> ())
        f.same)
    facts;
  let lookup unit uid =
    match Hashtbl.find_opt index (unit, uid) with
    | Some i -> Some i
    | None -> Hashtbl.find_opt aliases (unit, uid)
  in
  (* A use names a unit, and its directory when the compiler's lookup
     found one among the units: units of one name it cannot tell apart are
     all reached, and a declaration its unit does not hold (an interface
     that includes another unit's signature) reaches every node of that
     UID. *)
  let by_name = Hashtbl.create 64 in
  Hashtbl.iter
    (fun (unit : unit_id) _ ->
      Hashtbl.replace by_name unit.name
        (unit :: Option.value ~default:[] (Hashtbl.find_opt by_name unit.name)))
    effects;
  let by_uid = Hashtbl.create 4096 in
  Array.iteri (fun i (d : decl) -> Hashtbl.add by_uid d.uid i) decls;
  Hashtbl.iter (fun (_, uid) i -> Hashtbl.add by_uid uid i) aliases;
  let resolve (t : target) =
    let named =
      Option.value ~default:[] (Hashtbl.find_opt by_name t.unit_name)
    in
    let units =
      match t.dir with
      | Some dir
        when List.exists (fun (u : unit_id) -> String.equal u.dir dir) named ->
          [ { dir; name = t.unit_name } ]
      | Some _ | None -> named
    in
    match List.filter_map (fun unit -> lookup unit t.uid) units with
    | [] -> Hashtbl.find_all by_uid t.uid
    | found -> found
  in
  let succ = Array.make n [] and users = Array.make n [] in
  let edges = Hashtbl.create 4096 in
  List.iter
    (fun f ->
      List.iter
        (fun (user, target) ->
          let from =
            match Option.bind user (lookup f.unit) with
            | Some i -> find i
            | None -> Hashtbl.find effects f.unit
          in
          List.iter
            (fun i ->
              let i = find i in
              if i <> from && not (Hashtbl.mem edges (from, i)) then begin
                Hashtbl.add edges (from, i) ();
                succ.(from) <- i :: succ.(from);
                users.(i) <- from :: users.(i)
              end)
            (resolve target))
        f.uses)
    facts;
  (* Forward reachability from the roots. *)
  let live = Array.make n false in
  let stack = ref [] in
  let reach i =
    if not live.(i) then begin
      live.(i) <- true;
      stack := i :: !stack
    end
  in
  Array.iteri (fun i (d : decl) -> if d.root then reach (find i)) decls;
  let rec drain () =
    match !stack with
    | [] -> ()
    | i :: rest ->
        stack := rest;
        List.iter reach succ.(i);
        drain ()
  in
  drain ();
  (* Each group's members, and the one it is reported at: the interface
     item when it is a candidate, else the definition. *)
  let members = Array.make n [] in
  for i = n - 1 downto 0 do
    members.(find i) <- i :: members.(find i)
  done;
  let is_intf i =
    match decls.(i).uid with
    | Shape.Uid.Item { from = Unit_info.Intf; _ } -> true
    | _ -> false
  in
  let shown g =
    let anchored =
      List.filter (fun i -> Option.is_some decls.(i).anchor) members.(g)
    in
    match List.find_opt is_intf anchored with
    | Some i -> Some i
    | None -> ( match anchored with i :: _ -> Some i | [] -> None)
  in
  let label g =
    match shown g with
    | Some i -> decls.(i).name
    | None -> ( match members.(g) with i :: _ -> decls.(i).name | [] -> "")
  in
  let finding ?user i =
    { anchor = Option.get decls.(i).anchor; name = decls.(i).name; user }
  in
  let dead = ref [] and unused_exports = ref [] in
  for g = n - 1 downto 0 do
    if find g = g then
      match shown g with
      | None -> ()
      | Some i ->
          if not live.(g) then
            (* Every user of a dead declaration is dead. *)
            let user =
              List.nth_opt
                (List.sort_uniq String.compare (List.map label users.(g)))
                0
            in
            dead := finding ?user i :: !dead
          else if
            List.exists (fun i -> decls.(i).exported) members.(g)
            && List.for_all (fun u -> units.(u) = units.(g)) users.(g)
          then
            let i =
              Option.value ~default:i
                (List.find_opt
                   (fun i ->
                     decls.(i).exported && Option.is_some decls.(i).anchor)
                   members.(g))
            in
            unused_exports := finding i :: !unused_exports
  done;
  (!dead, !unused_exports)
