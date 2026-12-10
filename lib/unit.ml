(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

module Witness = struct
  type kind = Direct | Derived
  type t = { kind : kind; anchor : string; source_digest : string }

  let kind w = w.kind
  let anchor w = w.anchor
  let source_digest w = w.source_digest

  let pp ppf w =
    Format.fprintf ppf "@[<h>%s witness on %s (source digest %s)@]"
      (match w.kind with Direct -> "direct" | Derived -> "derived")
      w.anchor
      (Digest.to_hex w.source_digest)
end

module Skip = struct
  type t =
    | Stale
    | Stale_import of string
    | Missing_import of string
    | Wrong_magic of { found : string; expected : string }
    | Missing_source
    | Missing_artifact
    | Derived_needs_build
    | Unreadable of string
    | Partial_or_packed
    | Modified_during_run

  (* One exhaustive match is the whole slug table: a new skip arm fails to
     compile here instead of silently vanishing from the machine
     vocabulary. The rank is the declaration-order sort key summary
     listings group by. *)
  let rank_slug = function
    | Stale -> (0, "stale")
    | Stale_import _ -> (1, "stale-import")
    | Missing_import _ -> (2, "missing-import")
    | Wrong_magic _ -> (3, "wrong-magic")
    | Missing_source -> (4, "missing-source")
    | Missing_artifact -> (5, "missing-artifact")
    | Derived_needs_build -> (6, "derived-needs-build")
    | Unreadable _ -> (7, "unreadable")
    | Partial_or_packed -> (8, "partial-or-packed")
    | Modified_during_run -> (9, "modified-during-run")

  let slug sk = snd (rank_slug sk)
  let rank sk = fst (rank_slug sk)

  (* Known cmt/cmi magic numbers, rendered as compiler versions in
     [message]. cmi and cmt numbers move in lockstep; 036 and 037 are
     verified against the 5.4.1 and 5.5.0 sources in the lock, 035 is the
     5.3 release value. Anything else renders verbatim. *)
  let generation m =
    if
      String.length m = 12
      && String.starts_with ~prefix:"Caml1999" m
      && (m.[8] = 'I' || m.[8] = 'T')
    then Some (String.sub m 9 3)
    else None

  let version_of_magic m =
    match generation m with
    | None -> None
    | Some "035" -> Some "5.3"
    | Some "036" -> Some "5.4"
    | Some "037" -> Some "5.5"
    | Some _ -> None

  let same_generation m m' =
    match (generation m, generation m') with
    | Some g, Some g' -> String.equal g g'
    | None, None -> String.equal m m'
    | Some _, None | None, Some _ -> false

  let message = function
    | Stale -> "stale — the source changed since the compiler read it"
    | Stale_import name ->
        "stale import — the interface of " ^ name
        ^ " is not the one this unit was typed against"
    | Missing_import name ->
        "missing import — no interface of " ^ name
        ^ " on this unit's load path"
    | Wrong_magic { found; expected } -> (
        match (version_of_magic found, version_of_magic expected) with
        | Some f, Some e ->
            Printf.sprintf "built by OCaml %s; this litany reads %s" f e
        | None, Some e ->
            Printf.sprintf "built with magic %S; this litany reads OCaml %s"
              found e
        | Some f, None ->
            Printf.sprintf "built by OCaml %s; this litany reads magic %S" f
              expected
        | None, None ->
            Printf.sprintf "built with magic %S; this litany reads %S" found
              expected)
    | Missing_source -> "missing source — the source file cannot be read"
    | Missing_artifact -> "missing artifact — no cmt to admit for this unit"
    | Derived_needs_build ->
        "derived unit — no build-currency evidence for its preprocessed source"
    | Unreadable detail -> "unreadable artifact — " ^ detail
    | Partial_or_packed ->
        "partial or packed artifact — no whole implementation to lint"
    | Modified_during_run ->
        "modified during run — the source changed after it was admitted"

  let pp ppf sk = Format.pp_print_string ppf (message sk)
end

(* {1 The loader edge}

   Everything below and including [load] is the one place artifact bytes are
   read and Marshal-decoded. Exceptions from compiler-libs decoding are
   mapped to skips here and never escape. *)

let read_file path =
  match In_channel.with_open_bin path In_channel.input_all with
  | contents -> Some contents
  | exception Sys_error _ -> None

(* The cheap precheck: 12 bytes, no decode — wrong-generation artifacts
   were measured at 67% of a real shared store and must cost ~0.2 ms, not a
   decode attempt. A cmt whose module has no mli leads with a cmi block, so both of
   this compiler's magics admit; any other leading magic is a foreign
   generation. *)
let precheck_magic cmt_path =
  let len = String.length Config.cmt_magic_number in
  match
    In_channel.with_open_bin cmt_path (fun ic -> really_input_string ic len)
  with
  | exception Sys_error _ -> Error Skip.Missing_artifact
  | exception End_of_file -> Error (Skip.Unreadable "truncated artifact")
  | magic ->
      if
        String.equal magic Config.cmt_magic_number
        || String.equal magic Config.cmi_magic_number
      then Ok ()
      else
        Error
          (Skip.Wrong_magic
             { found = magic; expected = Config.cmt_magic_number })

let decode_cmt cmt_path =
  match Cmt_format.read cmt_path with
  | _, Some cmt -> Ok cmt
  | _, None ->
      (* The file decodes as a bare cmi: no typedtree was ever there. *)
      Error Skip.Missing_artifact
  | exception Cmi_format.Error _ ->
      Error (Skip.Unreadable "artifact failed to decode")
  | exception Cmt_format.Error (Not_a_typedtree detail) ->
      Error (Skip.Unreadable ("not a typedtree: " ^ detail))
  | exception End_of_file -> Error (Skip.Unreadable "truncated artifact")
  | exception Failure detail -> Error (Skip.Unreadable detail)
  | exception Sys_error detail -> Error (Skip.Unreadable detail)

(* The intra-unit bridge: inside the defining unit, use sites carry
   implementation uids, so each canonical (interface) uid this unit
   implements is extended with its [cmt_declaration_dependencies] reverse
   image. The filter is load-bearing: only [Definition_to_declaration] pairs
   whose definition side is an [Impl] [Item] of the linted unit and whose
   declaration side is an [Intf] [Item] — of any unit, because an [.mli] that
   [include]s a foreign signature declares its values under the foreign
   unit's interface uids. Ascriptions record pairs whose definition side is a
   foreign [Intf] item; admitting them would silently rewrite foreign
   identities, and the def side alone refuses them. *)
let intra_of_cmt (cmt : Cmt_format.cmt_infos) =
  let unit_name = cmt.cmt_modname in
  let tbl = Shape.Uid.Tbl.create 8 in
  List.iter
    (fun (dep_kind, def, decl) ->
      match (dep_kind, (def : Shape.Uid.t), (decl : Shape.Uid.t)) with
      | ( Shape.Uid.Deps.Definition_to_declaration,
          Item { comp_unit = def_unit; from = Unit_info.Impl; _ },
          Item { from = Unit_info.Intf; _ } )
        when String.equal def_unit unit_name ->
          Shape.Uid.Tbl.add tbl decl def
      | _ -> ())
    cmt.cmt_declaration_dependencies;
  if Shape.Uid.Tbl.length tbl = 0 then fun _ -> []
  else fun uid -> Shape.Uid.Tbl.find_all tbl uid

let args_have flag args = Array.exists (String.equal flag) args

(* The witness join, the flat three-way decision the mli states. Direct when
   the compiler read the editable source itself: no pp anchor named and no
   [-pp] in [cmt_args] — [-ppx] alone transforms the AST of the editable
   source, so such units join Direct. [-pp] with no named pp file has no
   Derived anchor at all. On a Direct digest miss, the recorded source name
   ([recorded_source], consulted as a string only — never resolved as a
   path) discriminates genuine staleness from a unit whose compiler input
   was a derived file the entry does not name ([*.pp.ml], [*.ml-gen],
   menhir outputs): such a unit has no Derived anchor either, and "the
   source changed" would be false — the compiler never read it. *)
let join_witness ~build_current ~recorded ~recorded_source ~path ~contents
    ~pp_arg entry =
  match (Roster.Entry.preprocessed_source entry, pp_arg) with
  | None, false ->
      if Digest0.matches ~recorded contents then
        Ok
          {
            Witness.kind = Witness.Direct;
            anchor = path;
            source_digest = recorded;
          }
      else
        let derived_unnamed =
          match recorded_source with
          | None -> false
          | Some recorded_source ->
              not
                (String.equal
                   (Filename.basename recorded_source)
                   (Filename.basename path))
        in
        if derived_unnamed then Error Skip.Missing_artifact
        else Error Skip.Stale
  | None, true -> Error Skip.Missing_artifact
  | Some pp_path, _ -> (
      match read_file pp_path with
      | None -> Error Skip.Missing_artifact
      | Some pp_contents ->
          if not (Digest0.matches ~recorded pp_contents) then Error Skip.Stale
          else if not build_current then Error Skip.Derived_needs_build
          else
            Ok
              {
                Witness.kind = Witness.Derived;
                anchor = pp_path;
                source_digest = Digest0.digest contents;
              })

(* {1 Exported declarations} *)

module Export = struct
  type kind = Value | Type | Module | Exception

  type t = {
    uid : Shape.Uid.t;
    name : string;
    kind : kind;
    loc : Location.t;
    implementation : (Shape.Uid.t * Location.t) option;
  }

  let uid x = x.uid
  let name x = x.name
  let kind x = x.kind
  let loc x = x.loc
  let implementation x = x.implementation

  let pp ppf x =
    Format.fprintf ppf "@[<h>%s %s (%a)@]"
      (match x.kind with
      | Value -> "value"
      | Type -> "type"
      | Module -> "module"
      | Exception -> "exception")
      x.name Shape.Uid.print x.uid
end

(* {1 Outgoing references} *)

module Dep = struct
  type t = { unit_name : string; uid : Shape.Uid.t }

  let unit_name d = d.unit_name
  let uid d = d.uid

  let compare a b =
    match String.compare a.unit_name b.unit_name with
    | 0 -> Shape.Uid.compare a.uid b.uid
    | c -> c

  let pp ppf d =
    Format.fprintf ppf "@[<h>%s (%a)@]" d.unit_name Shape.Uid.print d.uid
end

(* {1 Units} *)

type visibility = Roster.visibility = Public | Private | Unknown
type kind = Roster.kind = Library | Executable | Test

(* Demand-gated substrate cache: [Not_loaded] until first access, then the
   answer, including a remembered [None]. *)
type 'a demand = Not_loaded | Loaded of 'a

(* The two cmt tables [deps] reads, kept exactly as decoded until the first
   [deps] call computes the rows and releases them. The dependency kinds
   are never inspected — both kinds' foreign sides are references. *)
type raw_tables = {
  decl_deps : (Shape.Uid.Deps.kind * Shape.Uid.t * Shape.Uid.t) list;
  occurrences : (Longident.t Location.loc * Shape_reduce.result) list;
}

(* Item rows and unit-level reference names, computed together from the raw
   tables (ALT-PROJ-05: [deps] carries declaration-pinned rows only; the
   unit-level residue is [unit_refs]). *)
type deps_state =
  | Deps_raw of raw_tables
  | Deps_done of Dep.t list * string list

(* The generated-unit classification. Generated units (ocamllex, menhir,
   [(rule)] outputs) are not admission failures — they admit normally and
   take the facts-only outcome, because findings must not anchor in files
   the user cannot edit. Until build systems declare their generated
   outputs to the adapter, the closest sound rule reads the admitted bytes
   themselves: a source
   whose path ends in [.ml-gen] (dune-generated alias modules), or whose
   digest-verified bytes carry an OCaml line directive [# N "file"] naming
   an [.mll]/[.mly] file, identifies itself as ocamllex/menhir output.
   cppo and ppx outputs also carry line directives, but those name [.ml]
   files — hand-written, editable sources that must keep linting.

   The scan is lexical — raw bytes, no string/comment awareness — so a
   hand-written file *quoting* a directive line in a string literal
   classifies too (realistic exactly where litany operates: lexer-generator
   test suites, codegen goldens). The classification is
   therefore never anonymous: [generated]'s marker names what classified the
   unit, the engine notes it per unit in the report, and [--list-units]
   prints it — a user whose hand-written file went facts-only can see why
   without diffing counts. A top-of-file restriction would not fix the FP
   (real ocamllex output can place its first directive hundreds of lines
   in — recall requires the whole-file scan); string/comment-aware
   lexing is the sound refinement if the named residue ever bites. *)
let lex_yacc_directive contents =
  let len = String.length contents in
  let rec next_line i =
    match String.index_from_opt contents i '\n' with
    | None -> None
    | Some j -> at_line_start (j + 1)
  and at_line_start i =
    if i >= len then None
    else if contents.[i] = '#' then directive (i + 1)
    else next_line i
  and directive i =
    let digits = ref (skip_blanks i) in
    let start = !digits in
    while
      !digits < len && '0' <= contents.[!digits] && contents.[!digits] <= '9'
    do
      incr digits
    done;
    if !digits = start then next_line i
    else
      let k = skip_blanks !digits in
      if k < len && contents.[k] = '"' then
        match String.index_from_opt contents (k + 1) '"' with
        | None -> None
        | Some q ->
            let file = String.sub contents (k + 1) (q - k - 1) in
            if
              Filename.check_suffix file ".mll"
              || Filename.check_suffix file ".mly"
            then Some file
            else next_line q
      else next_line i
  and skip_blanks i =
    if i < len && (contents.[i] = ' ' || contents.[i] = '\t') then
      skip_blanks (i + 1)
    else i
  in
  at_line_start 0

let generated_marker_of ~path ~contents =
  if Filename.check_suffix path ".ml-gen" then Some "path ends in .ml-gen"
  else
    match lex_yacc_directive contents with
    | Some file ->
        (* Basename only: directives can carry whole build-tree paths, and
           the marker's job is naming the generator's input, not echoing a
           layout. *)
        Some (Printf.sprintf "line directive names %s" (Filename.basename file))
    | None -> None

type t = {
  path : string;
  name : string;
  source : Source.t;
  interface_source : Source.t option;
  witness : Witness.t;
  generated_marker : string option;
  preprocessed : bool;
  library : string option;
  visibility : visibility;
  kind : kind option;
  implementation : Typedtree.structure;
  cmti : string option;
  resolver : Naming.Resolver.t;
  scope : Naming.Scope.t;
  intra : Shape.Uid.t -> Shape.Uid.t list;
  mutable interface : Typedtree.signature option demand;
  mutable parsetree : Parsetree.structure option demand;
  mutable uses : Location.t list Shape.Uid.Tbl.t demand;
  mutable module_uses : Location.t list Ident.Tbl.t demand;
  mutable exports : Export.t list demand;
  mutable deps : deps_state;
}
(* Decode-and-drop: of the decoded [cmt_infos] a unit retains only
   [cmt_modname], the [Implementation] typedtree (the substrate itself), the
   filtered intra-unit uid table (a few entries), the [-pp]/[-ppx] bit from
   [cmt_args], the anchored load path and imports (inside the resolver), and —
   until the first [deps] call computes and replaces them — the
   declaration-dependency and occurrence tables. The heavy rest —
   [cmt_initial_env], [cmt_uid_to_decl] — is unreachable once [load] returns,
   so RSS stays bounded when the driver streams units. *)

(* An interface-only module — an [.mli] source with no [.cmt] — is not a
   unit this design lints yet: like a companion interface, it is neither
   judged nor skipped, provided its [.cmti] records the digest of the bytes
   on disk. A missing or stale [.cmti] stays a skip. *)
let interface_only entry =
  if not (Roster.Entry.interface_only entry) then None
  else
    let source = Roster.Entry.source entry in
    Some
      (match Roster.Entry.cmti entry with
      | None -> Error Skip.Missing_artifact
      | Some cmti_path -> (
          match precheck_magic cmti_path with
          | Error _ as e -> e
          | Ok () -> (
              match decode_cmt cmti_path with
              | Error _ as e -> e
              | Ok cmti -> (
                  match cmti.cmt_annots with
                  | Interface _ -> (
                      match (cmti.cmt_source_digest, read_file source) with
                      | _, None -> Error Skip.Missing_source
                      | None, Some _ ->
                          Error (Skip.Unreadable "no source digest recorded")
                      | Some recorded, Some contents ->
                          if Digest0.matches ~recorded contents then Ok ()
                          else Error Skip.Stale)
                  | Packed _ | Implementation _ | Partial_implementation _
                  | Partial_interface _ ->
                      Error Skip.Partial_or_packed))))

(* The unit's load path as its compiler searched it: visible entries, then
   hidden, each relative entry — the empty one is the compiler's working
   directory — anchored at the directory the compiler ran in. *)
let anchor ~compile_dir (paths : Load_path.paths) =
  List.map
    (fun dir ->
      if String.equal dir "" then compile_dir
      else if Filename.is_relative dir && not (String.equal compile_dir ".")
      then Filename.concat compile_dir dir
      else dir)
    (paths.visible @ paths.hidden)

(* The import filter: [cmt]'s resolver, once every interface it imported
   with a CRC — its own aside — is still the first along its load path. *)
let world ~interfaces ~compile_dir (cmt : Cmt_format.cmt_infos) =
  let resolver =
    Naming.Resolver.v interfaces
      ~load_path:(anchor ~compile_dir cmt.cmt_loadpath)
      ~imports:cmt.cmt_imports
  in
  match Naming.Resolver.check_imports resolver ~own:cmt.cmt_modname with
  | Ok () -> Ok resolver
  | Error (`Missing name) -> Error (Skip.Missing_import name)
  | Error (`Stale name) -> Error (Skip.Stale_import name)

let load ~interfaces ~compile_dir ~build_current entry =
  match Roster.Entry.cmt entry with
  | None -> Error Skip.Missing_artifact
  | Some cmt_path -> (
      match precheck_magic cmt_path with
      | Error _ as e -> e
      | Ok () -> (
          match decode_cmt cmt_path with
          | Error _ as e -> e
          | Ok cmt -> (
              match cmt.cmt_annots with
              | Packed _ | Interface _ | Partial_implementation _
              | Partial_interface _ ->
                  Error Skip.Partial_or_packed
              | Implementation implementation -> (
                  let path = Roster.Entry.source entry in
                  match read_file path with
                  | None -> Error Skip.Missing_source
                  | Some contents -> (
                      match cmt.cmt_source_digest with
                      | None ->
                          Error (Skip.Unreadable "no source digest recorded")
                      | Some recorded -> (
                          let pp_arg = args_have "-pp" cmt.cmt_args in
                          match
                            Result.bind
                              (join_witness ~build_current ~recorded
                                 ~recorded_source:cmt.cmt_sourcefile ~path
                                 ~contents ~pp_arg entry)
                              (fun witness ->
                                Result.map
                                  (fun resolver -> (witness, resolver))
                                  (world ~interfaces ~compile_dir cmt))
                          with
                          | Error _ as e -> e
                          | Ok (witness, resolver) ->
                              let intra = intra_of_cmt cmt in
                              Ok
                                {
                                  path;
                                  name = cmt.cmt_modname;
                                  source = Source.v ~path contents;
                                  interface_source =
                                    (* Read once, here — the loader is the
                                       IO place. The text lane needs no
                                       witness: its findings anchor in the
                                       exact bytes read, so staleness cannot
                                       misattribute; an unreadable named
                                       interface is absent, and the text
                                       lane sees nothing there. These bytes
                                       are also the [interface] substrate's
                                       witness: the demand-gated cmti decode
                                       checks its recorded source digest
                                       against them. *)
                                    (match
                                       Roster.Entry.interface_source entry
                                     with
                                    | None -> None
                                    | Some ipath ->
                                        Option.map
                                          (fun bytes ->
                                            Source.v ~path:ipath bytes)
                                          (read_file ipath));
                                  witness;
                                  generated_marker =
                                    generated_marker_of ~path ~contents;
                                  preprocessed =
                                    witness.Witness.kind = Derived
                                    || pp_arg
                                    || args_have "-ppx" cmt.cmt_args;
                                  library = Roster.Entry.library entry;
                                  visibility = Roster.Entry.visibility entry;
                                  kind = Roster.Entry.kind entry;
                                  implementation;
                                  cmti = Roster.Entry.cmti entry;
                                  resolver;
                                  scope =
                                    Naming.Scope.v ~resolver ~intra
                                      ~local:implementation.Typedtree.str_type;
                                  intra;
                                  interface = Not_loaded;
                                  parsetree = Not_loaded;
                                  uses = Not_loaded;
                                  module_uses = Not_loaded;
                                  exports = Not_loaded;
                                  deps =
                                    Deps_raw
                                      {
                                        decl_deps =
                                          cmt.cmt_declaration_dependencies;
                                        occurrences = cmt.cmt_ident_occurrences;
                                      };
                                }))))))

(* {1 Queries} *)

let path u = u.path
let name u = u.name
let source u = u.source
let interface_source u = u.interface_source
let witness u = u.witness
let generated u = u.generated_marker
let preprocessed u = u.preprocessed
let library u = u.library
let visibility u = u.visibility
let kind u = u.kind
let implementation u = u.implementation
let scope u = u.scope
let resolver u = u.resolver

(* {1 Demand-gated substrates} *)

let interface u =
  match u.interface with
  | Loaded v -> v
  | Not_loaded ->
      let v =
        match u.cmti with
        | None -> None
        | Some cmti_path -> (
            (* An unreadable or wrong-magic cmti degrades to [None]. A
               decodable one is witness-checked against the paired interface
               source read at load: a cmti whose recorded source digest no
               longer matches the [.mli] bytes describes an interface the
               user has since edited, and its rows would be fabricated
               inputs — stale degrades to [None] exactly like unreadable.
               When either half of the witness is missing (no interface
               source named, or no digest recorded) the decode is accepted
               unchecked — the caveat the interface doc states. The text
               lane is untouched either way: it linted [interface_source]'s
               exact bytes and never reads the cmti. *)
            match Cmt_format.read cmti_path with
            | _, Some ({ cmt_annots = Interface sg; _ } as info) ->
                let fresh =
                  match (info.cmt_source_digest, u.interface_source) with
                  | Some recorded, Some src ->
                      Digest0.matches ~recorded (Source.contents src)
                  | None, _ | _, None -> true
                in
                if fresh then Some sg else None
            | _ -> None
            | exception
                ( Cmi_format.Error _ | Cmt_format.Error _ | End_of_file
                | Failure _ | Sys_error _ ) ->
                None)
      in
      u.interface <- Loaded v;
      v

let parsetree u =
  match u.parsetree with
  | Loaded v -> v
  | Not_loaded ->
      let v =
        let lexbuf = Lexing.from_string (Source.contents u.source) in
        Lexing.set_filename lexbuf u.path;
        match Parse.implementation lexbuf with
        | tree -> Some tree
        | exception (Syntaxerr.Error _ | Lexer.Error _) -> None
      in
      u.parsetree <- Loaded v;
      v

(* {1 Use index} *)

(* One traversal on first demand; buckets accumulate reversed and are
   flipped in place once, so queries return the cached in-order lists
   without allocating. *)
let use_index u =
  match u.uses with
  | Loaded tbl -> tbl
  | Not_loaded ->
      let tbl = Shape.Uid.Tbl.create 64 in
      let default = Tast_iterator.default_iterator in
      let iterator =
        {
          default with
          Tast_iterator.expr =
            (fun sub e ->
              (match e.exp_desc with
              | Typedtree.Texp_ident (_, _, vd) ->
                  let uid = vd.Types.val_uid in
                  let seen =
                    Option.value ~default:[] (Shape.Uid.Tbl.find_opt tbl uid)
                  in
                  Shape.Uid.Tbl.replace tbl uid (e.exp_loc :: seen)
              | _ -> ());
              default.expr sub e);
        }
      in
      iterator.structure iterator u.implementation;
      Shape.Uid.Tbl.filter_map_inplace (fun _ locs -> Some (List.rev locs)) tbl;
      u.uses <- Loaded tbl;
      tbl

let uses u uid =
  Option.value ~default:[] (Shape.Uid.Tbl.find_opt (use_index u) uid)

let implementations u uid = u.intra uid

(* {1 Module-use index}

   Every stored [Path.t] of the implementation, bucketed under each ident it
   carries — root and prefix positions alike ([Pdot] members are strings,
   so idents occur only at [Pident] leaves, including both sides of
   [Papply]). Recording is uniform: a bare value or type ident occupies a
   bucket no module query ever hits ([Ident.same] is stamp identity), which
   costs a little memory and buys a carrier set with no per-node special
   cases — completeness is this index's correctness budget. [Ident.Tbl]'s
   equality is [Ident.same] (stamp-aware), so lookups need no re-filtering.

   Carriers — the contract is every stored [Path.t] the default iterator
   reaches: expression identifiers, [Tmod_ident]
   (open/include/aliases/functor arguments/packs), [Tmty_ident]/
   [Tmty_alias], [Ttyp_constr], class references ([Tcl_ident],
   [Tcty_constr], [Texp_new], [Ttyp_class]), the result-type head paths of
   constructor and label descriptions at both expression- and pattern-side
   use sites, plus the extension constructor's own tag path at those same
   sites (an exception's result-type head is the predef [exn]; only the
   [Cstr_extension] tag carries the module it is spelled through), the
   type- and pattern-level opens ([Ttyp_open], [Tpat_open]) and
   [Tpat_type], package types ([Ttyp_package]'s path), extension-constructor
   references
   ([Texp_extension_constructor]) and rebinds ([Text_rebind]), and the
   instance-variable paths ([Texp_instvar]/[Texp_setinstvar]/
   [Texp_override] — never module components today, recorded uniformly so
   the contract stays "every stored path"). Ghost locations count — a
   synthesized use is still a use. *)
let module_use_index u =
  match u.module_uses with
  | Loaded tbl -> tbl
  | Not_loaded ->
      let tbl = Ident.Tbl.create 32 in
      let record (loc : Location.t) (p : Path.t) =
        let rec go = function
          | Path.Pident id ->
              let seen = Option.value ~default:[] (Ident.Tbl.find_opt tbl id) in
              Ident.Tbl.replace tbl id (loc :: seen)
          | Path.Pdot (p', _) -> go p'
          | Path.Papply (f, x) ->
              go f;
              go x
          | Path.Pextra_ty (p', _) -> go p'
        in
        go p
      in
      let at (lid : _ Location.loc) p = record lid.Location.loc p in
      (* A description's use site stores the head path of its result
         type, when that is a type constructor; an extension
         constructor's also stores its own tag path. *)
      let head_use lid ty =
        match Types.get_desc ty with
        | Types.Tconstr (p, _, _) -> at lid p
        | _ -> ()
      in
      let cstr_use lid (cd : Data_types.constructor_description) =
        head_use lid cd.Data_types.cstr_res;
        match cd.Data_types.cstr_tag with
        | Data_types.Cstr_extension (p, _) -> at lid p
        | _ -> ()
      in
      let lbl_use lid (ld : Data_types.label_description) =
        head_use lid ld.Data_types.lbl_res
      in
      let default = Tast_iterator.default_iterator in
      let iterator =
        {
          default with
          Tast_iterator.expr =
            (fun sub e ->
              (match e.exp_desc with
              | Typedtree.Texp_ident (p, lid, _) -> at lid p
              | Typedtree.Texp_construct (lid, cd, _) -> cstr_use lid cd
              | Typedtree.Texp_field (_, lid, ld) -> lbl_use lid ld
              | Typedtree.Texp_setfield (_, lid, ld, _) -> lbl_use lid ld
              | Typedtree.Texp_record { fields; _ } ->
                  Array.iter
                    (fun (ld, def) ->
                      match def with
                      | Typedtree.Overridden (lid, _) -> lbl_use lid ld
                      | Typedtree.Kept _ -> ())
                    fields
              | Typedtree.Texp_new (p, lid, _) -> at lid p
              | Typedtree.Texp_extension_constructor (lid, p) -> at lid p
              | Typedtree.Texp_instvar (p1, p2, sloc) ->
                  record sloc.Location.loc p1;
                  record sloc.Location.loc p2
              | Typedtree.Texp_setinstvar (p1, p2, sloc, _) ->
                  record sloc.Location.loc p1;
                  record sloc.Location.loc p2
              | Typedtree.Texp_override (p, _) -> record e.exp_loc p
              | _ -> ());
              default.expr sub e);
          pat =
            (fun (type k) sub (gp : k Typedtree.general_pattern) ->
              List.iter
                (fun (extra, _, _) ->
                  match extra with
                  | Typedtree.Tpat_open (p, lid, _) -> at lid p
                  | Typedtree.Tpat_type (p, lid) -> at lid p
                  | _ -> ())
                gp.pat_extra;
              (match gp.pat_desc with
              | Typedtree.Tpat_construct (lid, cd, _, _) -> cstr_use lid cd
              | Typedtree.Tpat_record (fields, _) ->
                  List.iter (fun (lid, ld, _) -> lbl_use lid ld) fields
              | _ -> ());
              default.pat sub gp);
          module_expr =
            (fun sub me ->
              (match me.Typedtree.mod_desc with
              | Typedtree.Tmod_ident (p, lid) -> at lid p
              | _ -> ());
              default.module_expr sub me);
          module_type =
            (fun sub mt ->
              (match mt.Typedtree.mty_desc with
              | Typedtree.Tmty_ident (p, lid) | Typedtree.Tmty_alias (p, lid) ->
                  at lid p
              | _ -> ());
              default.module_type sub mt);
          typ =
            (fun sub ct ->
              (match ct.Typedtree.ctyp_desc with
              | Typedtree.Ttyp_constr (p, lid, _)
              | Typedtree.Ttyp_class (p, lid, _)
              | Typedtree.Ttyp_open (p, lid, _) ->
                  at lid p
              | _ -> ());
              default.typ sub ct);
          package_type =
            (fun sub pkg ->
              at pkg.Typedtree.tpt_txt pkg.Typedtree.tpt_path;
              default.package_type sub pkg);
          extension_constructor =
            (fun sub ec ->
              (match ec.Typedtree.ext_kind with
              | Typedtree.Text_rebind (p, lid) -> at lid p
              | _ -> ());
              default.extension_constructor sub ec);
          class_expr =
            (fun sub ce ->
              (match ce.Typedtree.cl_desc with
              | Typedtree.Tcl_ident (p, lid, _) -> at lid p
              | _ -> ());
              default.class_expr sub ce);
          class_type =
            (fun sub cty ->
              (match cty.Typedtree.cltyp_desc with
              | Typedtree.Tcty_constr (p, lid, _) -> at lid p
              | _ -> ());
              default.class_type sub cty);
        }
      in
      iterator.structure iterator u.implementation;
      Ident.Tbl.filter_map_inplace (fun _ locs -> Some (List.rev locs)) tbl;
      u.module_uses <- Loaded tbl;
      tbl

let module_uses u m =
  Option.value ~default:[] (Ident.Tbl.find_opt (module_use_index u) m)

(* {1 Export index} *)

(* Rows out of a [Types.signature], in signature order (the fold prepends,
   the caller reverses once). Exported-visibility value/type/module/exception
   items only ([Sig_typext] rows count exactly when their status is
   [Text_exception] — a [type t += …] constructor is not an exception);
   module rows recurse into literal sub-signatures ([Mty_signature]),
   never through aliases, named module types, or functor results — the
   wildcard also absorbs [Hidden] items and the item kinds 1.0 does not
   index. *)
let rec exports_of_signature ~implementation prefix acc (sg : Types.signature) =
  List.fold_left
    (fun acc (item : Types.signature_item) ->
      match item with
      | Sig_value (id, vd, Exported) ->
          {
            Export.uid = vd.val_uid;
            name = prefix ^ Ident.name id;
            kind = Export.Value;
            loc = vd.val_loc;
            implementation = implementation vd.val_uid;
          }
          :: acc
      | Sig_type (id, td, _, Exported) ->
          {
            Export.uid = td.type_uid;
            name = prefix ^ Ident.name id;
            kind = Export.Type;
            loc = td.type_loc;
            implementation = implementation td.type_uid;
          }
          :: acc
      | Sig_typext (id, ec, Text_exception, Exported) ->
          {
            Export.uid = ec.ext_uid;
            name = prefix ^ Ident.name id;
            kind = Export.Exception;
            loc = ec.ext_loc;
            implementation = implementation ec.ext_uid;
          }
          :: acc
      | Sig_module (id, _, md, _, Exported) -> (
          let name = prefix ^ Ident.name id in
          let acc =
            {
              Export.uid = md.md_uid;
              name;
              kind = Export.Module;
              loc = md.md_loc;
              implementation = None;
            }
            :: acc
          in
          match md.md_type with
          | Mty_signature sub ->
              exports_of_signature ~implementation (name ^ ".") acc sub
          | _ -> acc)
      | _ -> acc)
    acc sg

(* The implementation's declarations by definition UID, with the location
   of each declared name: the binders of [let] items, externals, types,
   and exceptions, in the root structure and every structure it reaches
   through module bindings, [include]s and ascriptions — where export rows
   can come from. Functor bodies and expressions are not reached. *)
let declarations (str : Typedtree.structure) =
  let tbl = Shape.Uid.Tbl.create 64 in
  let add uid (name : string Location.loc) =
    Shape.Uid.Tbl.replace tbl uid name.loc
  in
  let rec structure (str : Typedtree.structure) =
    List.iter item str.Typedtree.str_items
  and item (it : Typedtree.structure_item) =
    match it.Typedtree.str_desc with
    | Typedtree.Tstr_value (_, vbs) ->
        List.iter
          (fun (vb : Typedtree.value_binding) ->
            List.iter
              (fun (_, name, _, uid) -> add uid name)
              (Typedtree.pat_bound_idents_full vb.vb_pat))
          vbs
    | Typedtree.Tstr_primitive vd -> add vd.val_val.Types.val_uid vd.val_name
    | Typedtree.Tstr_type (_, ds) ->
        List.iter
          (fun (d : Typedtree.type_declaration) ->
            add d.typ_type.Types.type_uid d.typ_name)
          ds
    | Typedtree.Tstr_exception te ->
        let ext = te.Typedtree.tyexn_constructor in
        add ext.ext_type.Types.ext_uid ext.ext_name
    | Typedtree.Tstr_module mb -> module_expr mb.mb_expr
    | Typedtree.Tstr_recmodule mbs ->
        List.iter
          (fun (mb : Typedtree.module_binding) -> module_expr mb.mb_expr)
          mbs
    | Typedtree.Tstr_include incl -> module_expr incl.incl_mod
    | _ -> ()
  and module_expr (me : Typedtree.module_expr) =
    match me.mod_desc with
    | Typedtree.Tmod_structure str -> structure str
    | Typedtree.Tmod_constraint (me, _, _, _) -> module_expr me
    | _ -> ()
  in
  structure str;
  tbl

let exports u =
  match u.exports with
  | Loaded v -> v
  | Not_loaded ->
      let decls = declarations u.implementation in
      let declared uid =
        Option.map (fun loc -> (uid, loc)) (Shape.Uid.Tbl.find_opt decls uid)
      in
      (* A derived row's UID is its definition's; an interface row's
         definition is the one the artifact pairs with it ([intra]). *)
      let sg, implementation =
        match interface u with
        | Some sg ->
            ( sg.Typedtree.sig_type,
              fun uid -> List.find_map declared (u.intra uid) )
        | None -> (u.implementation.Typedtree.str_type, declared)
      in
      let v = List.rev (exports_of_signature ~implementation "" [] sg) in
      u.exports <- Loaded v;
      v

(* {1 Outgoing references} *)

(* [foreign_item ~name uid] classifies [uid] against the unit's own name:
   [`Item unit_name] for a declaration of another unit, [`Unit unit_name]
   for another unit's own [Compilation_unit] identity (a unit-level
   reference, no declaration pinned — an [unit_refs] contribution, never a
   [deps] row), [`Skip] otherwise. The wildcard drops [Internal], [Predef],
   and 5.5's [Local_opaque_item] (a usage identity minted in the using unit
   — never a cross-unit reference), keeping the match compilable across the
   support window. *)
let foreign_item ~name (uid : Shape.Uid.t) =
  match uid with
  | Item { comp_unit; _ } when not (String.equal comp_unit name) ->
      `Item comp_unit
  | Compilation_unit cu when not (String.equal cu name) -> `Unit cu
  | _ -> `Skip

(* Compilation units named by an unreduced shape: every [Comp_unit] head
   reachable through the structural constructors. The wildcard covers the
   leaves ([Var], [Leaf], [Error]) and 5.5's [Pack]. *)
let rec shape_units acc (s : Shape.t) =
  match s.desc with
  | Comp_unit cu -> cu :: acc
  | Abs (_, t) | Alias t | Proj (t, _) -> shape_units acc t
  | App (f, x) -> shape_units (shape_units acc f) x
  | Struct items ->
      Shape.Item.Map.fold (fun _ t acc -> shape_units acc t) items acc
  | _ -> acc

(* One occurrence reduction: resolved UIDs on the left accumulator (an alias
   chain contributes every step), units named by unresolved shapes on the
   right. The wildcard covers [Approximated None] and
   [Internal_error_missing_uid], and on 5.5 also [Resolved_local_use] (a
   locally-minted usage identity) and [Missing_uid]. *)
let rec harvest_reduction ((uids, units) as acc) (r : Shape_reduce.result) =
  match r with
  | Resolved uid -> (uid :: uids, units)
  | Resolved_alias (uid, r) -> harvest_reduction (uid :: uids, units) r
  | Approximated (Some uid) -> (uid :: uids, units)
  | Unresolved s -> (uids, shape_units units s)
  | _ -> acc

let compute_deps u { decl_deps; occurrences } =
  let name = u.name in
  let add (items, units) uid =
    match foreign_item ~name uid with
    | `Item unit_name -> ({ Dep.unit_name; uid } :: items, units)
    | `Unit cu -> (items, cu :: units)
    | `Skip -> (items, units)
  in
  let acc =
    List.fold_left
      (fun acc (_, def, decl) -> add (add acc def) decl)
      ([], []) decl_deps
  in
  let acc =
    Shape.Uid.Tbl.fold (fun uid _ acc -> add acc uid) (use_index u) acc
  in
  let items, unit_names =
    List.fold_left
      (fun acc (_, r) ->
        let uids, units = harvest_reduction ([], []) r in
        let acc = List.fold_left add acc uids in
        List.fold_left
          (fun (items, names) cu ->
            if String.equal cu name then (items, names) else (items, cu :: names))
          acc units)
      acc occurrences
  in
  (List.sort_uniq Dep.compare items, List.sort_uniq String.compare unit_names)

let deps_and_refs u =
  match u.deps with
  | Deps_done (items, refs) -> (items, refs)
  | Deps_raw raw ->
      let ((items, refs) as v) = compute_deps u raw in
      u.deps <- Deps_done (items, refs);
      v

let deps u = fst (deps_and_refs u)
let unit_refs u = snd (deps_and_refs u)

(* {1 Source slicing} *)

(* One outer bracket pair delimiting the whole slice; refuse when a string
   literal could hide a bracket. [atomic]'s bracketed case — where a wrong
   [false] only costs a harmless wrap. *)
let outer_pair text =
  let len = String.length text in
  len >= 2
  && (match (text.[0], text.[len - 1]) with
    | '(', ')' | '[', ']' | '{', '}' -> not (String.contains text '"')
    | _ -> false)
  &&
  let depth = ref 0 and ok = ref true in
  String.iteri
    (fun i c ->
      (match c with
      | '(' | '[' | '{' -> incr depth
      | ')' | ']' | '}' -> decr depth
      | _ -> ());
      if !depth = 0 && i < len - 1 then ok := false)
    text;
  !ok && !depth = 0

(* Conservative atomicity: splicing a wrapped atom is always safe, failing
   to wrap is not, so anything unrecognized gets parentheses. *)
let atomic text =
  let len = String.length text in
  let is_token_char = function
    | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '\'' | '.' -> true
    | _ -> false
  in
  let all_token () = String.for_all is_token_char text in
  let bracketed () = outer_pair text in
  let string_literal () =
    len >= 2
    && text.[0] = '"'
    && text.[len - 1] = '"'
    &&
    let quotes = ref 0 in
    String.iter (fun c -> if c = '"' then incr quotes) text;
    !quotes = 2
  in
  len > 0 && (all_token () || bracketed () || string_literal ())

(* The guarded raw slice both source-text views share: [None] for
   preprocessed units, ghost or inconsistent endpoints, reversed pairs,
   and unsliceable spans. *)
let sliced u (loc : Location.t) =
  if u.preprocessed then None
  else if loc.Location.loc_ghost then None
  else if
    not
      (Source.consistent u.source loc.Location.loc_start
      && Source.consistent u.source loc.Location.loc_end)
  then None
  else if
    (* Reversed locations: [consistent] checks each endpoint
       independently, so only the pair ordering is left to guard. After
       it, [Span.of_location] cannot raise — [consistent] already
       excludes negative offsets. *)
    loc.Location.loc_end.pos_cnum < loc.Location.loc_start.pos_cnum
  then None
  else
    match Source.slice u.source (Span.of_location loc) with
    | None | Some "" -> None
    | Some text -> Some text

(* The location of [e] as the author wrote it. A type constraint or
   coercion ([(x :> wide)], [(c : bool)]) is not a node of its own in the
   typedtree: it rides on the inner expression's [exp_extra], whose
   [exp_loc] stays the inner expression's. Slicing [exp_loc] alone would
   drop the annotation — and with it the type the author wrote — from
   every splice, so the slice extends to the outermost non-ghost extra
   that encloses it. *)
let written_loc (e : Typedtree.expression) =
  let cnum (p : Lexing.position) = p.pos_cnum in
  List.fold_left
    (fun (acc : Location.t) (_, (l : Location.t), _) ->
      if
        (not l.loc_ghost)
        && cnum l.loc_start <= cnum acc.loc_start
        && cnum acc.loc_end <= cnum l.loc_end
      then l
      else acc)
    e.exp_loc e.exp_extra

let text u (e : Typedtree.expression) = sliced u (written_loc e)

let splice u (e : Typedtree.expression) =
  match sliced u (written_loc e) with
  | None -> None
  | Some text -> if atomic text then Some text else Some ("(" ^ text ^ ")")

(* The parser's delimiter pairs: [( e )] and [begin e end] are relocated
   alike to the span including the delimiters ([reloc_exp]). The test is
   deliberately liberal — the slice starts with an opening delimiter and
   ends with a closing one, no pairing scan: a string, comment, or
   character literal could hide a delimiter from a scan, and where the
   scan would be wrong the liberal answer is merely cosmetic (restoring
   parentheses the author did not write, as in [(a) = (b)]) while the
   scan's wrong [false] breaks the program. *)
let delimiter_framed text =
  let len = String.length text in
  let is_token_char = function
    | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '\'' -> true
    | _ -> false
  in
  let keyword_at i w =
    let m = String.length w in
    i >= 0
    && i + m <= len
    && String.equal (String.sub text i m) w
    && (i = 0 || not (is_token_char text.[i - 1]))
    && (i + m = len || not (is_token_char text.[i + m]))
  in
  len >= 2
  && (text.[0] = '(' || keyword_at 0 "begin")
  && (text.[len - 1] = ')' || keyword_at (len - 3) "end")

let parenthesized u (e : Typedtree.expression) =
  match sliced u e.exp_loc with
  | None -> false
  | Some text -> delimiter_framed text

let delimited u (e : Typedtree.expression) text =
  if parenthesized u e && not (atomic text) then "(" ^ text ^ ")" else text

(* {2 Fix pieces} *)

let lparen = Fix.tok "("
let rparen = Fix.tok ")"
let slice u loc = sliced u loc

let operand u (e : Typedtree.expression) =
  let l = written_loc e in
  match sliced u l with
  | Some text when not (atomic text) -> [ lparen; Fix.src l; rparen ]
  | Some _ | None -> [ Fix.src l ]

let written _u (e : Typedtree.expression) = Fix.src (written_loc e)

(* One atomic piece, or one slice in parentheses — {!operand}'s wrapping,
   bracketed as [atomic] reads a parenthesized text. *)
let atomic_pieces u = function
  | [ Fix.Src l ] -> (
      match sliced u l with Some text -> atomic text | None -> false)
  | [ Fix.Tok "("; Fix.Src _; Fix.Tok ")" ] -> true
  | [ Fix.Name (Fix.Value n) ] -> not (Naming.Name.is_operator n)
  | [ Fix.Name Fix.Nil ] -> true
  | _ -> false

let delimit u (e : Typedtree.expression) pieces =
  if parenthesized u e && not (atomic_pieces u pieces) then
    (lparen :: pieces) @ [ rparen ]
  else pieces

(* {2 Names} *)

let resolves u env ~modules (n : Fix.name) =
  match n with
  | Fix.Value name ->
      Naming.Scope.resolves u.scope env ~modules ~leaf:(Naming.Name.leaf name)
        name
  | Fix.Nil -> modules = [] && Naming.Scope.resolves_nil u.scope env

(* The candidate qualifications, shortest first: none, then each longer
   suffix of the canonical module path. An operator is written infix, where
   only its bare form parses. *)
let spellings (n : Fix.name) =
  match n with
  | Fix.Nil -> [ ([], "[]") ]
  | Fix.Value name when Naming.Name.is_operator name ->
      [ ([], Naming.Name.leaf name) ]
  | Fix.Value name ->
      let leaf = Naming.Name.leaf name in
      let rec suffixes = function
        | [] -> [ [] ]
        | _ :: rest as ms -> ms :: suffixes rest
      in
      List.rev_map
        (fun ms -> (ms, String.concat "." (ms @ [ leaf ])))
        (suffixes (Naming.Name.modules name))

let spell u env n =
  List.find_map
    (fun (modules, text) ->
      if resolves u env ~modules n then Some text else None)
    (spellings n)

(* The comments of an OCaml text, outermost only, each with its
   delimiters — or [None] when the scan cannot tell (an unterminated
   string or comment). String literals (double-quoted with escapes, and
   quoted strings) and
   character literals are skipped, so a "(*" inside them is no comment;
   inside a comment, nesting is counted and strings are skipped as the
   lexer does. A prime that opens no character literal ([x'], ['a]) is
   a plain character. *)
let comments text =
  let len = String.length text in
  let exception Unterminated in
  let rec string_end i =
    if i >= len then raise Unterminated
    else
      match text.[i] with
      | '\\' -> string_end (i + 2)
      | '"' -> i + 1
      | _ -> string_end (i + 1)
  in
  (* The quoted-string opener (brace, identifier, bar), if one starts at
     [i]: its identifier and the index after the bar. *)
  let quoted_open i =
    if i < len && text.[i] = '{' then begin
      let j = ref (i + 1) in
      while
        !j < len
        && match text.[!j] with 'a' .. 'z' | '_' -> true | _ -> false
      do
        incr j
      done;
      if !j < len && text.[!j] = '|' then
        Some (String.sub text (i + 1) (!j - i - 1), !j + 1)
      else None
    end
    else None
  in
  let quoted_end id i =
    let closer = "|" ^ id ^ "}" in
    let m = String.length closer in
    let rec go i =
      if i + m > len then raise Unterminated
      else if String.equal (String.sub text i m) closer then i + m
      else go (i + 1)
    in
    go i
  in
  (* A character literal at [i] (a prime): its end, or [None] for a
     prime that is part of an identifier or a type variable. *)
  let char_end i =
    if i + 2 < len && text.[i + 1] = '\\' then begin
      let j = ref (i + 2) in
      while !j < len && text.[!j] <> '\'' && !j - i < 6 do
        incr j
      done;
      if !j < len && text.[!j] = '\'' then Some (!j + 1) else None
    end
    else if i + 2 < len && text.[i + 2] = '\'' then Some (i + 3)
    else None
  in
  let rec comment_end depth i =
    if i + 1 >= len then raise Unterminated
    else if text.[i] = '(' && text.[i + 1] = '*' then
      comment_end (depth + 1) (i + 2)
    else if text.[i] = '*' && text.[i + 1] = ')' then
      if depth = 1 then i + 2 else comment_end (depth - 1) (i + 2)
    else if text.[i] = '"' then comment_end depth (string_end (i + 1))
    else
      match quoted_open i with
      | Some (id, j) -> comment_end depth (quoted_end id j)
      | None -> comment_end depth (i + 1)
  in
  let rec code acc i =
    if i >= len then List.rev acc
    else
      match text.[i] with
      | '(' when i + 1 < len && text.[i + 1] = '*' ->
          let j = comment_end 1 (i + 2) in
          code (String.sub text i (j - i) :: acc) j
      | '"' -> code acc (string_end (i + 1))
      | '\'' -> (
          match char_end i with
          | Some j -> code acc j
          | None -> code acc (i + 1))
      | '{' -> (
          match quoted_open i with
          | Some (id, j) -> code acc (quoted_end id j)
          | None -> code acc (i + 1))
      | _ -> code acc (i + 1)
  in
  match code [] 0 with
  | found -> Some found
  | exception Unterminated -> None

let keeps_comments u (loc : Location.t) text =
  match sliced u loc with
  | None -> false
  | Some original -> (
      match (comments original, comments text) with
      | Some [], Some _ -> true
      | Some removed, Some kept ->
          (* A multiset inclusion: every comment of the replaced bytes
             reappears in the replacement as many times as it occurred. *)
          let rec consume kept = function
            | [] -> true
            | c :: rest -> (
                match List.partition (String.equal c) kept with
                | _ :: again, others -> consume (again @ others) rest
                | [], _ -> false)
          in
          consume kept removed
      | None, _ | _, None -> false)
