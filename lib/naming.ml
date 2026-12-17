(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

module Name = struct
  (* The leaf keeps the operator symbol bare (["="], not ["(=)"]): signature
     items name operators by their symbol, so [Resolver] looks the bare form
     up directly. *)
  type leaf = Lident of string | Operator of string

  (* [repr] is the canonical rendering, fixed at construction so that
     [to_string] allocates nothing. [id] is the name's rank among the names
     this process has made, dense from 0 — the index of the scope's
     per-name tables. A name parsed twice has two ids, whose entries agree. *)
  type t = { id : int; modules : string list; leaf : leaf; repr : string }
  type error = Malformed of { input : string; at : int; reason : string }

  let made = Atomic.make 0
  let count () = Atomic.get made
  let is_uident_start c = 'A' <= c && c <= 'Z'
  let is_lident_start c = ('a' <= c && c <= 'z') || c = '_'

  let is_ident_char c =
    ('a' <= c && c <= 'z')
    || ('A' <= c && c <= 'Z')
    || ('0' <= c && c <= '9')
    || c = '_' || c = '\''

  let is_symbol_char c = String.contains "!$%&*+-./:<=>?@^|~#" c
  let leaf_body = function Lident l -> l | Operator s -> s

  let of_string input =
    let len = String.length input in
    let err at reason = Error (Malformed { input; at; reason }) in
    let scan_ident i =
      let j = ref i in
      while !j < len && is_ident_char input.[!j] do
        incr j
      done;
      !j
    in
    let scan_symbol i =
      let j = ref i in
      while !j < len && is_symbol_char input.[!j] do
        incr j
      done;
      !j
    in
    let finish acc i leaf =
      match acc with
      | [] -> err i "expected at least two components, e.g. Stdlib.length"
      | _ ->
          let id = Atomic.fetch_and_add made 1 in
          Ok { id; modules = List.rev acc; leaf; repr = input }
    in
    let rec go acc i =
      if i >= len then err i "expected a name component"
      else
        match input.[i] with
        | c when is_uident_start c ->
            let j = scan_ident (i + 1) in
            if j < len && input.[j] = '.' then
              go (String.sub input i (j - i) :: acc) (j + 1)
            else if j < len then err j "expected '.' after a module name"
            else if acc = [] then
              err i "expected at least two components, e.g. Stdlib.length"
            else
              err i
                "expected a value leaf: a module name cannot end a canonical \
                 name"
        | c when is_lident_start c ->
            let j = scan_ident (i + 1) in
            if j < len && input.[j] = '.' then
              err i "expected a capitalized module name before '.'"
            else if j < len then err j "expected end of input after the leaf"
            else if j - i = 1 && input.[i] = '_' then
              err i "'_' is not a value name"
            else finish acc i (Lident (String.sub input i (j - i)))
        | '(' ->
            let j = scan_symbol (i + 1) in
            if j = i + 1 then err j "expected an operator symbol inside '()'"
            else if j >= len || input.[j] <> ')' then
              err j "expected an operator character or ')'"
            else if j + 1 < len then
              err (j + 1) "expected end of input after the operator leaf"
            else finish acc i (Operator (String.sub input (i + 1) (j - i - 1)))
        | c when is_symbol_char c ->
            err i "bare operator: use the parenthesized form, e.g. (=)"
        | _ -> err i "expected an identifier"
    in
    go [] 0

  let to_string n = n.repr
  let modules n = n.modules
  let leaf n = leaf_body n.leaf
  let is_operator n = match n.leaf with Operator _ -> true | Lident _ -> false
  let components n = n.modules @ [ leaf_body n.leaf ]
  let equal n n' = String.equal n.repr n'.repr
  let compare n n' = List.compare String.compare (components n) (components n')
  let pp ppf n = Format.pp_print_string ppf n.repr

  let pp_error ppf (Malformed { input; at; reason }) =
    Format.fprintf ppf "malformed canonical name %S at offset %d: %s" input at
      reason
end

module Module_path = struct
  (* [repr] is the parse input, fixed at construction — the memo key on
     the match path, exactly as [Name.repr]. *)
  type t = { components : string list; repr : string }

  let of_string input =
    let len = String.length input in
    let err at reason = Error (Name.Malformed { input; at; reason }) in
    let rec go acc i =
      if i >= len then err i "expected a module name"
      else if Name.is_uident_start input.[i] then begin
        let j = ref (i + 1) in
        while !j < len && Name.is_ident_char input.[!j] do
          incr j
        done;
        let comp = String.sub input i (!j - i) in
        if !j < len && input.[!j] = '.' then go (comp :: acc) (!j + 1)
        else if !j < len then
          err !j "expected '.' or end of input after a module name"
        else Ok { components = List.rev (comp :: acc); repr = input }
      end
      else err i "expected a capitalized module name"
    in
    go [] 0

  let to_string p = p.repr
  let components p = p.components
  let pp ppf p = Format.pp_print_string ppf p.repr
end

module Ref = struct
  type t = Value of Name.t | Module of Module_path.t

  (* Classification is by the last component's shape alone — a capitalized
     last component is a module path, anything else (an operator leaf
     included: '(' never occurs in a module path) is a canonical value
     name — and each class is then validated by its own grammar. The
     operator guard comes first because [rindex] would find the dot inside
     an operator like [(|.)]. *)
  let module_shaped s =
    (not (String.contains s '('))
    &&
    match String.rindex_opt s '.' with
    | Some i -> i + 1 < String.length s && Name.is_uident_start s.[i + 1]
    | None -> s <> "" && Name.is_uident_start s.[0]

  let of_string input =
    if module_shaped input then
      Result.map (fun p -> Module p) (Module_path.of_string input)
    else Result.map (fun n -> Value n) (Name.of_string input)

  let to_string = function
    | Value n -> Name.to_string n
    | Module p -> Module_path.to_string p

  let pp ppf r = Format.pp_print_string ppf (to_string r)

  (* The classified rendering: the error's input re-classifies exactly as
     [of_string] classified it, so the message names the grammar the parse
     ran under. Configuration surfaces print through here. *)
  let pp_error ppf (Name.Malformed { input; at; reason } as e) =
    if module_shaped input then
      Format.fprintf ppf "malformed module path %S at offset %d: %s" input at
        reason
    else Name.pp_error ppf e
end

(* Predefined types are declared in no cmi; their canonical spelling is
   [Stdlib.<name>] and their use sites carry the predefined [Pident].
   [builtin_idents] also lists predefined exceptions, but those are
   uidents and cannot collide with a type leaf. Two consumers:
   [Scope.matches_type]'s accepted set and [Resolver.probe_type]'s
   audit. *)
let predef_type_ident (n : Name.t) =
  match n.Name.modules with
  | [ "Stdlib" ] ->
      List.assoc_opt (Name.leaf_body n.Name.leaf) Predef.builtin_idents
  | _ -> None

module Interfaces = struct
  type read = {
    unit_name : string;
    file : string option;
    crc : Digest.t option;
  }

  (* A name's walk along one load path, reading the first interface of
     each unit it consults whether imported or not: its answer, and the
     (unit name, file, why the file's signature cannot be read) it
     consulted, in walk order. All are functions of the load path and the
     name alone. *)
  type 'a walk = {
    trail : (string * string option * string option) list;
    answer : 'a;
  }

  (* Files are keyed by path, never by unit name: one compilation unit name
     maps to a different file in each load path that holds it. *)
  type t = {
    listings : (string, (string, string) Hashtbl.t) Hashtbl.t;
        (* directory -> normalized cmi filename -> path *)
    crcs : (string, Digest.t option) Hashtbl.t;
        (* path -> the CRC the file stores for itself *)
    headers : (string, (string * Digest.t option) list) Hashtbl.t;
        (* path -> the file's crcs list, read for a missing import only *)
    signatures : (string, (Types.signature, string) result) Hashtbl.t;
        (* path -> signature, or the one-line reason it cannot be read *)
    load_paths : (string list, int) Hashtbl.t;
        (* load path -> its number in this store *)
    values : (int * string, Shape.Uid.t list walk) Hashtbl.t;
    types : (int * string, Shape.Uid.t list walk) Hashtbl.t;
    modules : (int * string, (string list * Shape.Uid.t list) walk) Hashtbl.t;
        (* (load path number, rendering) -> the name's walk *)
  }

  let v () =
    {
      listings = Hashtbl.create 64;
      crcs = Hashtbl.create 256;
      headers = Hashtbl.create 16;
      signatures = Hashtbl.create 64;
      load_paths = Hashtbl.create 16;
      values = Hashtbl.create 256;
      types = Hashtbl.create 64;
      modules = Hashtbl.create 16;
    }

  let memo tbl key f =
    match Hashtbl.find_opt tbl key with
    | Some v -> v
    | None ->
        let v = f key in
        Hashtbl.add tbl key v;
        v

  (* The compiler looks a unit's interface up by its normalized filename
     (the first letter lowercased, [Misc.normalized_unit_filename]) in a
     table built from each directory's listing; one listing per directory
     per process serves every unit whose load path names it. A directory
     that cannot be listed holds nothing. *)
  let listing s dir =
    memo s.listings dir (fun dir ->
        let files = Hashtbl.create 64 in
        (match Sys.readdir dir with
        | exception Sys_error _ -> ()
        | names ->
            Array.sort String.compare names;
            Array.iter
              (fun name ->
                if Filename.check_suffix name ".cmi" then
                  let key = String.uncapitalize_ascii name in
                  if not (Hashtbl.mem files key) then
                    Hashtbl.add files key
                      (if String.equal dir "." then name
                       else Filename.concat dir name))
              names);
        files)

  let find s ~load_path unit_name =
    let key = String.uncapitalize_ascii unit_name ^ ".cmi" in
    List.find_map (fun dir -> Hashtbl.find_opt (listing s dir) key) load_path

  (* The crcs list a cmi stores after the marshalled (name, signature)
     header ([Cmi_format.output_cmi]): its own CRC first, then each interface
     it was typed against. Skip the header by its marshal size and read the
     short list after it, never the signature. *)
  let stored_crcs path =
    let magic_len = String.length Config.cmi_magic_number in
    match
      In_channel.with_open_bin path (fun ic ->
          if
            not
              (String.equal
                 (really_input_string ic magic_len)
                 Config.cmi_magic_number)
          then []
          else
            let header = Bytes.make 64 '\000' in
            let n = In_channel.input ic header 0 (Bytes.length header) in
            if n < Marshal.header_size then []
            else begin
              In_channel.seek ic
                (Int64.of_int (magic_len + Marshal.total_size header 0));
              (input_value ic : (string * Digest.t option) list)
            end)
    with
    | crcs -> crcs
    | exception (Sys_error _ | End_of_file | Failure _ | Invalid_argument _) ->
        []

  let crc s path =
    memo s.crcs path (fun path ->
        match stored_crcs path with (_, crc) :: _ -> crc | [] -> None)

  (* Whether the cmi at [path] was typed against [name] at [crc]. *)
  let lists s path name crc =
    let crcs = memo s.headers path stored_crcs in
    List.exists
      (fun (n, c) ->
        String.equal n name && Option.equal Digest.equal c (Some crc))
      crcs

  (* The reasons are fixed one-line strings, so reports stay
     byte-deterministic. *)
  let signature s path =
    memo s.signatures path (fun path ->
        match Cmi_format.read_cmi path with
        | cmi -> Ok cmi.Cmi_format.cmi_sign
        | exception Cmi_format.Error (Cmi_format.Not_an_interface _) ->
            Error "not a compiled interface"
        | exception Cmi_format.Error (Cmi_format.Wrong_version_interface (_, v))
          ->
            Error ("compiled for " ^ v ^ " version of OCaml")
        | exception Cmi_format.Error (Cmi_format.Corrupted_interface _) ->
            Error "corrupted or truncated"
        | exception (Sys_error _ | End_of_file | Failure _) ->
            Error "cannot be read")

  let lookup s ~load_path unit_name =
    let file = find s ~load_path unit_name in
    { unit_name; file; crc = Option.bind file (crc s) }

  let same_read a b =
    String.equal a.unit_name b.unit_name
    && Option.equal String.equal a.file b.file
    && Option.equal Digest.equal a.crc b.crc

  let recheck s ~load_path reads =
    List.for_all (fun r -> same_read r (lookup s ~load_path r.unit_name)) reads
end

module Resolver = struct
  (* One unit's state. [lookups] is the record of every interface lookup —
     the import filter's and resolution's alike — and doubles as the per-unit
     lookup memo. *)
  type state = {
    store : Interfaces.t;
    load_path : string list;
    load_path_number : int; (* the store's key for [load_path] *)
    imports : (string, Digest.t option) Hashtbl.t;
    lookups : (string, Interfaces.read) Hashtbl.t;
    mutable failed_reads : (string * string) list;
        (* (cmi path, reason) per interface resolution needed and could not
           read, reversed discovery order *)
    mutable trail : (string * string option) list option;
        (* while a shared walk runs: the interfaces consulted, reversed *)
  }

  (* [spelled] selects which interfaces a walk may read. Matching
     ([false]): only those the unit imported with a CRC — a name whose unit
     the unit does not import cannot occur in it. Spelling ([true]): the
     first interface along the load path, imported or not — a fix is about
     to write the name, and the compiler will then read that file. *)
  type t = { st : state; spelled : bool }

  let state store ~load_path ~imports =
    let tbl = Hashtbl.create 16 in
    List.iter (fun (name, crc) -> Hashtbl.replace tbl name crc) imports;
    {
      store;
      load_path;
      load_path_number =
        Interfaces.memo store.Interfaces.load_paths load_path (fun _ ->
            Hashtbl.length store.Interfaces.load_paths);
      imports = tbl;
      lookups = Hashtbl.create 16;
      failed_reads = [];
      trail = None;
    }

  let v store ~load_path ~imports =
    { st = state store ~load_path ~imports; spelled = false }

  let spelling t = { t with spelled = true }
  let load_path t = t.st.load_path
  let read_failures t = List.rev t.st.failed_reads

  let lookup st unit_name =
    Interfaces.memo st.lookups unit_name
      (Interfaces.lookup st.store ~load_path:st.load_path)

  let reads t =
    List.sort
      (fun (a : Interfaces.read) b -> String.compare a.unit_name b.unit_name)
      (Hashtbl.fold (fun _ r acc -> r :: acc) t.st.lookups [])

  (* The import filter, in name order so the reported import is
     deterministic. *)
  let check_imports t ~own =
    let checked =
      List.sort compare
        (Hashtbl.fold
           (fun name crc acc ->
             match crc with
             | Some crc when not (String.equal name own) -> (name, crc) :: acc
             | _ -> acc)
           t.st.imports [])
    in
    (* The compiler records an import for every entry of the crcs list of
       each cmi it read, whether or not it ever looked that unit up: an
       installed library's private modules sit in [.private/], off every load
       path, and its public cmis list them. An import no directory holds is
       accounted for when an import found fresh on the path lists it at the
       same CRC; the compiler could not find it either, so resolution reads
       nothing for it, as the compiler did. *)
    let listed name want =
      List.exists
        (fun (other, crc) ->
          (not (String.equal other name))
          &&
          match lookup t.st other with
          | { file = Some path; crc = Some found; _ } ->
              Digest.equal found crc
              && Interfaces.lists t.st.store path name want
          | _ -> false)
        checked
    in
    let rec go = function
      | [] -> Ok ()
      | (name, want) :: rest -> (
          match lookup t.st name with
          | { file = None; _ } when listed name want -> go rest
          | { file = None; _ } -> Error (`Missing name)
          | { crc = Some crc; _ } when Digest.equal crc want -> go rest
          | _ -> Error (`Stale name))
    in
    go checked

  (* The interface a walk may read for [unit_name], or [None]: no file is
     read for a unit the walk may not consult. *)
  let interface_path t unit_name =
    let import = Hashtbl.find_opt t.st.imports unit_name in
    let allowed =
      t.spelled || match import with Some (Some _) -> true | _ -> false
    in
    if not allowed then None
    else
      match (lookup t.st unit_name, import) with
      | { Interfaces.file = Some path; crc = Some crc; _ }, Some (Some want) ->
          if Digest.equal crc want then Some path else None
      | { file = Some _; crc = None; _ }, Some (Some _) -> None
      | { file; _ }, _ -> file

  (* The one IO edge of the walk: the interface's signature, read at most
     once per process ([Interfaces]). A missing or unconsultable interface
     is a resolution failure and nothing else. An interface that exists and
     cannot be read is also a resolution failure, but it is additionally
     recorded in this unit's [failed_reads]: silently matching nothing
     because of an unreadable file would mute every canonical-name rule of
     the unit with a clean exit ("silence is enumerated"). *)
  let note_failure t path reason =
    if not (List.mem_assoc path t.st.failed_reads) then
      t.st.failed_reads <- (path, reason) :: t.st.failed_reads

  let signature_at t = function
    | None -> None
    | Some path -> (
        match Interfaces.signature t.st.store path with
        | Ok sg -> Some sg
        | Error reason ->
            note_failure t path reason;
            None)

  let signature_of_unit t unit_name =
    let path = interface_path t unit_name in
    (match t.st.trail with
    | Some trail -> t.st.trail <- Some ((unit_name, path) :: trail)
    | None -> ());
    signature_at t path

  (* [shared ?refused tbl t key walk] is [walk t]'s answer, from the
     store's walk of [key] along [t]'s load path when [t] may consult every
     interface that walk consulted — then [t]'s own walk would consult the
     same files in the same order and give the same answer. The
     consultations are replayed in order, so [t] records the reads and read
     failures its own walk would. At the first interface [t] may not
     consult, [t]'s own walk has consulted the same ones before it, and the
     answer is [refused] when given — for a walk that resolves to nothing
     once an interface it needs cannot be consulted — else [t] walks for
     itself. The store's walk runs on a scratch state, so it records
     nothing for [t]. *)
  let shared ?refused tbl t key walk =
    let w =
      Interfaces.memo tbl (t.st.load_path_number, key) (fun _ ->
          let scratch =
            {
              (state t.st.store ~load_path:t.st.load_path ~imports:[]) with
              trail = Some [];
            }
          in
          let answer = walk { st = scratch; spelled = true } in
          let failure = function
            | None -> None
            | Some path -> (
                match Interfaces.signature t.st.store path with
                | Ok _ -> None
                | Error reason -> Some reason)
          in
          {
            Interfaces.trail =
              List.rev_map
                (fun (unit_name, path) -> (unit_name, path, failure path))
                (Option.get scratch.trail);
            answer;
          })
    in
    let rec replay = function
      | [] -> true
      | (unit_name, path, failure) :: rest ->
          Option.equal String.equal (interface_path t unit_name) path
          &&
          ((match (path, failure) with
           | Some path, Some reason -> note_failure t path reason
           | _ -> ());
           replay rest)
    in
    if replay w.trail then w.answer
    else match refused with Some answer -> answer | None -> walk t

  let find_module name sg =
    List.find_map
      (function
        | Types.Sig_module (id, _, md, _, _)
          when String.equal (Ident.name id) name ->
            Some md.Types.md_type
        | _ -> None)
      sg

  (* Local ([Pident]) heads resolve by ident stamp, never by name.
     The linted unit's [str_type] can hold several same-named module
     bindings — [include] keeps both the included binding and a later
     explicit one — and a first-hit name lookup reads the shadowed
     binding's identity (a use typed through [module M = Set.Make (Int)]
     matched [Stdlib.Hashtbl.t] when an included [M = Hashtbl] preceded
     it). The use-site path carries the binding's exact ident, so the
     stamp resolves both shadowing directions correctly. *)
  let find_module_by_ident id sg =
    List.find_map
      (function
        | Types.Sig_module (mid, _, md, _, _) when Ident.same mid id ->
            Some md.Types.md_type
        | _ -> None)
      sg

  let find_modtype name sg =
    List.find_map
      (function
        | Types.Sig_modtype (id, mtd, _) when String.equal (Ident.name id) name
          ->
            Some mtd.Types.mtd_type
        | _ -> None)
      sg

  (* A [Local] signature can hold several same-named [Sig_modtype]
     items — [include] keeps both the included binding and a later
     explicit one — and the use site's
     [Mty_ident] carries the exact ident, so the stamp resolves both
     shadowing directions correctly, exactly as [find_module_by_ident]. *)
  let find_modtype_by_ident id sg =
    List.find_map
      (function
        | Types.Sig_modtype (mid, mtd, _) when Ident.same mid id ->
            Some mtd.Types.mtd_type
        | _ -> None)
      sg

  let find_value name sg =
    List.find_map
      (function
        | Types.Sig_value (id, vd, _) when String.equal (Ident.name id) name ->
            Some vd.Types.val_uid
        | _ -> None)
      sg

  let find_type name sg =
    List.find_map
      (function
        | Types.Sig_type (id, td, _, _) when String.equal (Ident.name id) name
          ->
            Some td.Types.type_uid
        | _ -> None)
      sg

  (* [ctx] is the scope a module type appeared in: the signature that
     holds it and every enclosing signature, innermost first, tagged with
     where it came from. [Local] — the linted unit's own [str_type], where
     the typechecker's ident stamps are live and [include] can leave
     several same-named bindings. [Loaded] — a signature read from a cmi.
     Signatures found inside a tagged signature inherit its tag and extend
     its chain; crossing into a persistent unit's cmi starts a fresh
     [Loaded] chain at that unit's signature.

     A [Pident] module or module-type reference resolves by ident stamp,
     innermost signature outward, and the target's own type is then read
     in the scope of the signature that binds it. Never by name: a
     signature may hold a same-named item that is not the referent —
     [module Sub = struct module S = S end] re-exports the outer [S] under
     its own name, and a by-name lookup in [Sub] finds [Sub.S] itself and
     goes round forever; with [module T = S] it finds nothing and the
     name silently matches nothing. Stamps are exact on both tags: in the
     linted unit they are the typechecker's own, and a cmi is written with
     binders and their references renamed together, so within one cmi a
     reference and its binder share a stamp (references never cross cmis
     through a non-persistent ident). A stamp miss — a functor parameter,
     a binder outside the chain — is an honest opaque step, never a
     name-lookup guess.

     [descend_functor] descends into functor results only when a
     canonical-name component continues into the body; path resolution
     never does. Opaque steps ([Papply], [Pextra_ty], an abstract module
     type, an undescended functor, an unbound local head) yield [None]: the
     name matches nothing, per the mli.

     A [Pident] head is a compilation unit only when the ident is
     persistent: a local alias ([module Alias = Base] with [Base] a sibling
     module) records a non-persistent head, and reading a same-named
     foreign unit's cmi for it would resolve to a foreign identity —
     different bytes than the typechecker read.

     Termination does not rest on the cmis being well formed: every
     [Mty_alias] / [Mty_ident] expansion is recorded on the current
     resolution stack ([seen], by physical identity of the node and of the
     signature it is read in), and re-expanding one already on the stack
     — a cycle, possible only across stale or inconsistent cmis once
     lookups are scoped — is an opaque step. The signatures are finite and
     read once, so every walk terminates. *)
  type ctx = Local of Types.signature list | Loaded of Types.signature list

  let chain = function Local c | Loaded c -> c
  let ctx_sig ctx = match chain ctx with sg :: _ -> sg | [] -> []

  let in_ctx ctx sg =
    match ctx with Local c -> Local (sg :: c) | Loaded c -> Loaded (sg :: c)

  let with_chain ctx c =
    match ctx with Local _ -> Local c | Loaded _ -> Loaded c

  (* The binder of [id], innermost enclosing signature outward, with the
     scope its own type is read in. *)
  let find_in_scope find id ctx =
    let rec go = function
      | [] -> None
      | sg :: outer as c -> (
          match find id sg with
          | Some x -> Some (x, with_chain ctx c)
          | None -> go outer)
    in
    go (chain ctx)

  (* Where a name lookup is forced by path shape ([Pdot] carries no
     ident), the search direction must still honor shadowing. Into a [Local] signature — an unascribed local
     module's inferred signature can hold include-duplicates — the
     compiler's shadowing semantics denote the {e last} same-named item, so
     the [Local] legs run last-match; [Loaded] signatures keep first-hit
     (cmi item names are unique by construction, so the two coincide and
     first-hit stops early). *)
  let last_match f sg =
    List.fold_left
      (fun acc item -> match f item with Some _ as hit -> hit | None -> acc)
      None sg

  let find_module_ctx name = function
    | Loaded _ as ctx -> find_module name (ctx_sig ctx)
    | Local _ as ctx ->
        last_match
          (function
            | Types.Sig_module (id, _, md, _, _)
              when String.equal (Ident.name id) name ->
                Some md.Types.md_type
            | _ -> None)
          (ctx_sig ctx)

  let find_modtype_ctx name = function
    | Loaded _ as ctx -> find_modtype name (ctx_sig ctx)
    | Local _ as ctx ->
        last_match
          (function
            | Types.Sig_modtype (id, mtd, _)
              when String.equal (Ident.name id) name ->
                Some mtd.Types.mtd_type
            | _ -> None)
          (ctx_sig ctx)

  let rec signature_of_path t ~seen ~ctx path =
    match (path : Path.t) with
    | Pident id ->
        if Ident.persistent id then
          Option.map
            (fun sg -> Loaded [ sg ])
            (signature_of_unit t (Ident.name id))
        else
          Option.bind (find_in_scope find_module_by_ident id ctx)
            (fun (mty, ctx) ->
              signature_of_mty t ~seen ~descend_functor:false ~ctx mty)
    | Pdot (prefix, name) -> (
        match signature_of_path t ~seen ~ctx prefix with
        | None -> None
        | Some tagged ->
            Option.bind
              (find_module_ctx name tagged)
              (signature_of_mty t ~seen ~descend_functor:false ~ctx:tagged))
    | Papply _ | Pextra_ty _ -> None

  and signature_of_mty t ~seen ~descend_functor ~ctx mty =
    match (mty : Types.module_type) with
    | Mty_signature sg -> Some (in_ctx ctx sg)
    | (Mty_alias _ | Mty_ident _)
      when List.exists (fun (m, sg) -> m == mty && sg == ctx_sig ctx) seen ->
        None
    | Mty_alias path ->
        let seen = (mty, ctx_sig ctx) :: seen in
        signature_of_path t ~seen ~ctx path
    | Mty_ident path -> (
        let seen = (mty, ctx_sig ctx) :: seen in
        let mtd =
          match (path : Path.t) with
          | Pident id -> find_in_scope find_modtype_by_ident id ctx
          | Pdot (prefix, name) ->
              Option.bind (signature_of_path t ~seen ~ctx prefix) (fun tagged ->
                  Option.map
                    (fun m -> (m, tagged))
                    (find_modtype_ctx name tagged))
          | Papply _ | Pextra_ty _ -> None
        in
        match mtd with
        | Some (Some mty, ctx) ->
            signature_of_mty t ~seen ~descend_functor:false ~ctx mty
        | Some (None, _) | None -> None)
    | Mty_functor (_, result) when descend_functor ->
        signature_of_mty t ~seen ~descend_functor ~ctx result
    | Mty_functor _ -> None

  (* [find_leaf] is the namespace: [find_value] for the value walk,
     [find_type] for the type walk. The module steps are shared. The walk
     is one chain of steps, and a step it cannot take — an interface it
     cannot consult included — ends it with [[]]: the [refused] answer
     {!shared} gives without walking. *)
  let resolve_uncached t (n : Name.t) ~find_leaf =
    match n.Name.modules with
    | [] -> assert false (* non-empty by construction *)
    | unit_name :: inner -> (
        match signature_of_unit t unit_name with
        | None -> []
        | Some root ->
            let leaf = Name.leaf_body n.Name.leaf in
            let rec walk ctx = function
              | [] -> (
                  match find_leaf leaf (ctx_sig ctx) with
                  | Some uid -> [ uid ]
                  | None -> [])
              | m :: rest -> (
                  match find_module m (ctx_sig ctx) with
                  | None -> []
                  | Some mty -> (
                      match
                        signature_of_mty t ~seen:[] ~descend_functor:true ~ctx
                          mty
                      with
                      | None -> []
                      | Some tagged -> walk tagged rest))
            in
            walk (Loaded [ root ]) inner)

  let resolve t n =
    shared ~refused:[] t.st.store.values t (Name.to_string n) (fun t ->
        resolve_uncached t n ~find_leaf:find_value)

  let resolve_type t n =
    shared ~refused:[] t.st.store.types t (Name.to_string n) (fun t ->
        resolve_uncached t n ~find_leaf:find_type)

  (* The audit classification ([Pat.Registry]'s consumer): a name
     resolving to nothing is a typo signal only when its defining unit's
     signature is in hand — a missing cmi says nothing about the name,
     per the match-nothing contract. Unreadable cmis classify as absent
     here; they are already surfaced through [read_failures]. *)
  let probe_with t (n : Name.t) = function
    | _ :: _ -> `Resolved
    | [] -> (
        match n.Name.modules with
        | [] -> `Unresolved
        | unit_name :: _ -> (
            match signature_of_unit t unit_name with
            | None -> `Absent_unit
            | Some _ -> `Unresolved))

  let probe t n =
    let t = spelling t in
    probe_with t n (resolve t n)

  let probe_type t n =
    let t = spelling t in
    if Option.is_some (predef_type_ident n) then `Resolved
    else probe_with t n (resolve_type t n)

  (* A module's identity boundary: every reference reaching through the
     module is either into a compilation unit the module denotes wholly
     (the [from_unit] relation — use-site UIDs carry the unit name) or to
     a value declaration collected from an in-signature submodule walk.
     Aliases hop to their targets — a persistent head is recorded as a
     unit, everything else keeps collecting through [signature_of_path] —
     and functor results are descended (functor-body interface UIDs match
     every instance, the documented {!Scope.matches} relation). The
     [seen] guard is physical identity on visited signatures, so an
     alias cycle across cmis terminates. Constructors and record labels
     are not collected: references, not types, are the boundary — the
     [outdated-str-module] precedent. *)
  let collect_module t ~ctx mty =
    let units = ref [] and uids = ref [] and seen = ref [] in
    let add_unit u = if not (List.mem u !units) then units := u :: !units in
    let rec of_mty ~ctx mty =
      match (mty : Types.module_type) with
      | Mty_alias (Pident id) when Ident.persistent id ->
          add_unit (Ident.name id)
      | Mty_alias p -> (
          match signature_of_path t ~seen:[] ~ctx p with
          | None -> ()
          | Some tagged -> of_sig tagged)
      | Mty_functor (_, result) -> of_mty ~ctx result
      | Mty_signature _ | Mty_ident _ -> (
          match signature_of_mty t ~seen:[] ~descend_functor:false ~ctx mty with
          | None -> ()
          | Some tagged -> of_sig tagged)
    and of_sig tagged =
      let sg = ctx_sig tagged in
      if not (List.memq sg !seen) then begin
        seen := sg :: !seen;
        List.iter
          (function
            | Types.Sig_value (_, vd, _) -> uids := vd.Types.val_uid :: !uids
            | Types.Sig_module (_, _, md, _, _) ->
                of_mty ~ctx:tagged md.Types.md_type
            | _ -> ())
          sg
      end
    in
    of_mty ~ctx mty;
    (List.rev !units, List.rev !uids)

  (* Module-path resolution: a single component is a compilation unit —
     the [from_unit] boundary, no cmi read, so a vendored unit with no
     cmi on the search path still matches — and a dotted path walks the
     head unit's cmi through [find_module] steps exactly as canonical
     names do, then collects the final module's boundary. Failure at any
     step is [([], [])]: match-nothing, the {!resolve} contract. *)
  let resolve_module_uncached t = function
    | [] -> ([], [])
    | [ unit_name ] -> ([ unit_name ], [])
    | unit_name :: inner -> (
        match signature_of_unit t unit_name with
        | None -> ([], [])
        | Some root ->
            let rec descend ctx = function
              | [] -> assert false (* [inner] is non-empty *)
              | [ last ] -> (
                  match find_module last (ctx_sig ctx) with
                  | None -> ([], [])
                  | Some mty -> collect_module t ~ctx mty)
              | m :: rest -> (
                  match find_module m (ctx_sig ctx) with
                  | None -> ([], [])
                  | Some mty -> (
                      match
                        signature_of_mty t ~seen:[] ~descend_functor:true ~ctx
                          mty
                      with
                      | None -> ([], [])
                      | Some tagged -> descend tagged rest))
            in
            descend (Loaded [ root ]) inner)

  let resolve_module t (p : Module_path.t) =
    shared t.st.store.modules t (Module_path.to_string p) (fun t ->
        resolve_module_uncached t (Module_path.components p))

  (* Use-site view: a type-constructor path to its declaration uid, by the
     same cmi walk canonical names use. A [Pdot] resolves when its head is
     a persistent unit, or — the local-alias hop — when [local] (the linted
     unit's own signature) binds the head module by a plain alias or a
     functor application, whose signatures keep the aliased/functor-body
     interface uids; the binding is located by ident stamp, so same-named
     shadowed bindings ([include]-provided vs. a later explicit one)
     resolve to the exact binding the use site names. A named
     module-type ascription carries the module type's interface uids and
     resolves through them; an inline-signature ascription carries freshly
     minted uids and resolves to an identity no canonical name owns. A
     bare [Pident] head is predefined or a local type —
     [Scope.matches_type] owns the predefined test, and local type
     declarations have no canonical identity. Unmemoized: the signature
     reads behind it are, and the callers reach here only after a cheap
     head test. *)
  let type_uid_of_path t ~local path =
    match (path : Path.t) with
    | Path.Pdot (prefix, leaf) ->
        Option.bind (signature_of_path t ~seen:[] ~ctx:(Local [ local ]) prefix)
          (fun tagged -> find_type leaf (ctx_sig tagged))
    | Path.Pident _ | Path.Papply _ | Path.Pextra_ty _ -> None

  (* Abstract types that bring their own equality. [path], a use-site
     [Tconstr] head, names a declaration read from a cmi ([Loaded]: the
     linted unit's own declarations and its inline-ascribed modules stay
     out) that is abstract there — no manifest, no constructors or labels,
     not immediate — in a signature that exports a value [equal] or
     [compare]. A variant or record declaration found the same way is
     looked into one level, for its own module's abstract type only: a
     field whose type's head, through the predefined list, array and
     option, is a sibling declaration ([Pident], found by stamp in the
     declaring signature) of that kind answers for it ([Sym of t] in a
     module whose [t] is abstract). A field typed in another module is
     not followed: [Path.t]'s [Pident of Ident.t] would make every path
     comparison report [Ident]. The answer is the abstract type's path,
     for the message (a sibling spelled under the use site's prefix), and
     the exported value's name, [equal] first. Unmemoized, as
     [type_uid_of_path]. *)
  let find_type_decl name sg =
    List.find_map
      (function
        | Types.Sig_type (id, td, _, _) when String.equal (Ident.name id) name
          ->
            Some td
        | _ -> None)
      sg

  let find_type_decl_by_ident id sg =
    List.find_map
      (function
        | Types.Sig_type (tid, td, _, _) when Ident.same tid id -> Some td
        | _ -> None)
      sg

  let loaded_type_decl t ~local path =
    match (path : Path.t) with
    | Pdot (prefix, leaf) -> (
        match signature_of_path t ~seen:[] ~ctx:(Local [ local ]) prefix with
        | Some (Loaded _ as tagged) ->
            Option.map
              (fun td -> (td, tagged))
              (find_type_decl leaf (ctx_sig tagged))
        | Some (Local _) | None -> None)
    | Pident _ | Papply _ | Pextra_ty _ -> None

  (* The export must answer as an equality or an order does — a final
     [bool] for [equal], [int] for [compare] — so an element-wise [equal]
     returning a container of booleans (a tensor library's) is not one. *)
  let own_equality (td : Types.type_declaration) tagged =
    let rec result ty =
      match Types.get_desc ty with
      | Types.Tarrow (_, _, r, _) -> result r
      | d -> d
    in
    let answers f predef =
      List.exists
        (function
          | Types.Sig_value (id, vd, _) when String.equal (Ident.name id) f -> (
              match result vd.Types.val_type with
              | Types.Tconstr (p, [], _) -> Path.same p predef
              | _ -> false)
          | _ -> false)
        (ctx_sig tagged)
    in
    match (td.type_kind, td.type_manifest, td.type_immediate) with
    | Types.Type_abstract _, None, Type_immediacy.Unknown ->
        List.find_opt
          (fun (f, predef) -> answers f predef)
          [ ("equal", Predef.path_bool); ("compare", Predef.path_int) ]
        |> Option.map fst
    | _ -> None

  let field_types (td : Types.type_declaration) =
    match td.type_kind with
    | Types.Type_variant (cs, _) ->
        List.concat_map
          (fun (cd : Types.constructor_declaration) ->
            match cd.cd_args with
            | Types.Cstr_tuple tys -> tys
            | Types.Cstr_record ls ->
                List.map (fun (l : Types.label_declaration) -> l.ld_type) ls)
          cs
    | Types.Type_record (ls, _) ->
        List.map (fun (l : Types.label_declaration) -> l.ld_type) ls
    | _ -> []

  let rec field_heads ty =
    match Types.get_desc ty with
    | Types.Tconstr (p, args, _)
      when List.exists (Path.same p)
             Predef.[ path_list; path_array; path_option ] ->
        List.concat_map field_heads args
    | Types.Tconstr (p, _, _) -> [ p ]
    | _ -> []

  let abstract_equality t ~local path =
    match loaded_type_decl t ~local path with
    | None -> None
    | Some (td, tagged) -> (
        match own_equality td tagged with
        | Some f -> Some (path, f)
        | None -> (
            match path with
            | Pdot (prefix, _) ->
                List.find_map
                  (fun (p : Path.t) ->
                    match p with
                    | Pident id -> (
                        match find_type_decl_by_ident id (ctx_sig tagged) with
                        | Some td ->
                            Option.map
                              (fun f -> (Path.Pdot (prefix, Ident.name id), f))
                              (own_equality td tagged)
                        | None -> None)
                    | _ -> None)
                  (List.concat_map field_heads (field_types td))
            | _ -> None))

  (* Spelling resolution at a use site: the compiler's own lookup order,
     replayed over the typing environment's summary — the one part of an
     [Env.t] a [.cmt] keeps ([Cmt_format] stores [keep_only_summary]
     environments). The summary is the environment's construction log,
     newest entry first: a binding entry shadows everything older, an
     [Env_open] contributes the opened module's whole signature at its
     position, and falling off the end means a persistent unit (modules)
     or nothing (values). Nothing is rebuilt: no [Envaux], no load path,
     only the summary's own declarations plus the cmi signatures the
     resolver already reads.

     Every step the walk cannot see through — an open of a module whose
     signature cannot be read, a functor or abstract module type, an
     unbound-name marker — answers [None]: "not proven", never a guess,
     so a caller that needs a proof (a Safe fix) refuses. *)
  let summary_parent (s : Env.summary) =
    match s with
    | Env_empty -> None
    | Env_value (s, _, _)
    | Env_type (s, _, _)
    | Env_extension (s, _, _)
    | Env_module (s, _, _, _)
    | Env_modtype (s, _, _)
    | Env_class (s, _, _)
    | Env_cltype (s, _, _)
    | Env_open (s, _)
    | Env_not_aliasable (s, _)
    | Env_constraints (s, _)
    | Env_copy_types s
    | Env_persistent (s, _)
    | Env_value_unbound (s, _, _)
    | Env_module_unbound (s, _, _) ->
        Some s

  let find_value_ctx name = function
    | Loaded _ as ctx -> find_value name (ctx_sig ctx)
    | Local _ as ctx ->
        last_match
          (function
            | Types.Sig_value (id, vd, _) when String.equal (Ident.name id) name
              ->
                Some vd.Types.val_uid
            | _ -> None)
          (ctx_sig ctx)

  let unit_ctx t name =
    Option.map (fun sg -> Loaded [ sg ]) (signature_of_unit t name)

  (* The signature of a module bound in the summary [s] (or older): by
     ident stamp, since a path stored in an [Env_open] or an alias carries
     the exact ident it was typed through. A local module's signature
     items keep the [Local] tag, so sibling aliases inside it resolve by
     stamp too; a named module type is looked up through persistent heads
     only (a [Local []] context: a local module type is opaque here). *)
  let rec summary_module t s id =
    match (s : Env.summary) with
    | Env_module (rest, mid, _, md) when Ident.same mid id ->
        summary_mty t rest md.Types.md_type
    | s -> (
        match summary_parent s with
        | None -> None
        | Some rest -> summary_module t rest id)

  and summary_mty t s mty =
    match (mty : Types.module_type) with
    | Mty_signature sg -> Some (Local [ sg ])
    | Mty_alias p -> summary_path t s p
    | Mty_ident _ ->
        signature_of_mty t ~seen:[] ~descend_functor:false ~ctx:(Local []) mty
    | Mty_functor _ -> None

  and summary_path t s (p : Path.t) =
    match p with
    | Pident id when Ident.persistent id -> unit_ctx t (Ident.name id)
    | Pident id -> summary_module t s id
    | Pdot (prefix, name) ->
        Option.bind (summary_path t s prefix) (fun tagged ->
            Option.bind
              (find_module_ctx name tagged)
              (signature_of_mty t ~seen:[] ~descend_functor:false ~ctx:tagged))
    | Papply _ | Pextra_ty _ -> None

  (* The compiler's initial environment ([Typemod.initial_env]) opens
     [Stdlib], then adds every unit of every other visible directory as a
     persistent module: a unit named [Option] beside the linted one shadows
     [Stdlib.Option]. The summary records that shadow ([Env_persistent])
     only when the unit's interface existed when the linted unit was
     compiled — and a sibling the unit did not yet depend on may have been
     compiled after it. A spelling is compiled after every unit it names, so
     it asks the load path as it is now: [`Unit] when the first interface of
     that name lies in a directory before [Stdlib]'s, [`Stdlib] when there
     is none or it is [Stdlib]'s own directory's, [`Unknown] otherwise (a
     directory after [Stdlib]'s, or no [Stdlib] along the path, where
     visible and hidden entries cannot be told apart). The lookup is
     recorded like every other, so a cached verdict rechecks it. *)
  let initial_shadow t name =
    match (lookup t.st name).Interfaces.file with
    | None -> `Stdlib
    | Some path ->
        let dir = Filename.dirname path in
        let is_std d =
          Hashtbl.mem (Interfaces.listing t.st.store d) "stdlib.cmi"
        in
        let rec go = function
          | [] -> `Unknown
          | d :: _ when is_std d ->
              if String.equal d dir then `Stdlib else `Unknown
          | d :: _ when String.equal d dir -> `Unit
          | _ :: rest -> go rest
        in
        go t.st.load_path

  (* The initial open: of the persistent [Stdlib], with no open or module
     binding older than it. *)
  let initial_open rest (p : Path.t) =
    let rec bare s =
      match (s : Env.summary) with
      | Env_open _ | Env_module _ -> false
      | s -> ( match summary_parent s with None -> true | Some r -> bare r)
    in
    match p with
    | Pident id ->
        Ident.persistent id
        && String.equal (Ident.name id) "Stdlib"
        && bare rest
    | _ -> false

  (* The head module of a qualified spelling, as the compiler finds it:
     the newest binding or open providing [name]; past the summary's end,
     the persistent unit of that name. A spelling consults the load path
     at the initial open ({!initial_shadow}). *)
  let rec summary_head t s name =
    match (s : Env.summary) with
    | Env_empty -> unit_ctx t name
    | Env_module (rest, id, _, md) when String.equal (Ident.name id) name ->
        summary_mty t rest md.Types.md_type
    | Env_module_unbound (_, n, _) when String.equal n name -> None
    | Env_persistent (_, id) when String.equal (Ident.name id) name ->
        unit_ctx t name
    | Env_open (rest, p) -> (
        let shadow =
          if t.spelled && initial_open rest p then initial_shadow t name
          else `Stdlib
        in
        match shadow with
        | `Unit -> unit_ctx t name
        | `Unknown -> None
        | `Stdlib -> (
            match summary_path t rest p with
            | None -> None
            | Some tagged -> (
                match find_module_ctx name tagged with
                | Some mty ->
                    signature_of_mty t ~seen:[] ~descend_functor:false
                      ~ctx:tagged mty
                | None -> summary_head t rest name)))
    | s -> (
        match summary_parent s with
        | None -> None
        | Some rest -> summary_head t rest name)

  (* [tagged] is the signature of the unit that declares [uid], reached
     through aliases alone: each unit's is read once. An [include] and a
     [module type of] copy a declaration with its UID into another signature,
     where any value may stand behind it. *)
  let owns t tagged (uid : Shape.Uid.t) =
    match (uid, List.rev (chain tagged)) with
    | Item { comp_unit; _ }, outermost :: _ -> (
        match signature_of_unit t comp_unit with
        | Some own -> own == outermost
        | None -> false)
    | _ -> false

  let own_value t name tagged =
    Option.bind (find_value_ctx name tagged) (fun uid ->
        if owns t tagged uid then Some uid else None)

  let declares t env (path : Path.t) uid =
    match path with
    | Pdot (prefix, _) -> (
        match summary_path t (Env.summary env) prefix with
        | Some tagged -> owns t tagged uid
        | None -> false)
    | _ -> false

  (* An unqualified value spelling: the newest value binding or open
     providing [name]. A value the unit binds is not a stdlib value, or is a
     copy of one ([include List]). *)
  let rec summary_value t s name =
    match (s : Env.summary) with
    | Env_empty -> None
    | Env_value (_, id, _) when String.equal (Ident.name id) name -> None
    | Env_value_unbound (_, n, _) when String.equal n name -> None
    | Env_open (rest, p) -> (
        match summary_path t rest p with
        | None -> None
        | Some tagged -> (
            match find_value_ctx name tagged with
            | Some _ -> own_value t name tagged
            | None -> summary_value t rest name))
    | s -> (
        match summary_parent s with
        | None -> None
        | Some rest -> summary_value t rest name)

  (* The signature of the module spelled [head] then [inner]. *)
  let module_at t s head inner =
    List.fold_left
      (fun found m ->
        Option.bind found (fun tagged ->
            Option.bind (find_module_ctx m tagged)
              (signature_of_mty t ~seen:[] ~descend_functor:false ~ctx:tagged)))
      (summary_head t s head) inner

  let value_at t env ~modules ~leaf =
    let s = Env.summary env in
    match modules with
    | [] -> summary_value t s leaf
    | head :: inner -> Option.bind (module_at t s head inner) (own_value t leaf)

  (* Constructors and labels: the UID of the newest one called [name], which
     is the one its name means where no type is expected. The predefined types
     are [Env_type] entries of the initial environment. An open whose signature
     cannot be read proves nothing. *)
  let member name (td : Types.type_declaration) =
    match td.type_kind with
    | Type_variant (cs, _) ->
        List.find_map
          (fun (c : Types.constructor_declaration) ->
            if Ident.name c.cd_id = name then Some c.cd_uid else None)
          cs
    | Type_record (ls, _) ->
        List.find_map
          (fun (l : Types.label_declaration) ->
            if Ident.name l.ld_id = name then Some l.ld_uid else None)
          ls
    | _ -> None

  let signature_member name sg =
    List.find_map
      (function
        | Types.Sig_type (_, td, _, _) -> member name td
        | Types.Sig_typext (id, ext, _, _) when Ident.name id = name ->
            Some ext.ext_uid
        | _ -> None)
      (List.rev sg)

  let rec summary_member t s name =
    let older rest = function
      | Some _ as hit -> hit
      | None -> summary_member t rest name
    in
    match (s : Env.summary) with
    | Env_empty -> None
    | Env_type (rest, _, td) -> older rest (member name td)
    | Env_extension (_, id, ext) when Ident.name id = name -> Some ext.ext_uid
    | Env_open (rest, p) ->
        Option.bind (summary_path t rest p) (fun tagged ->
            older rest (signature_member name (ctx_sig tagged)))
    | s ->
        Option.bind (summary_parent s) (fun rest -> summary_member t rest name)

  let member_at t env ~modules ~leaf =
    let s = Env.summary env in
    match modules with
    | [] -> summary_member t s leaf
    | head :: inner ->
        Option.bind (module_at t s head inner) (fun tagged ->
            signature_member leaf (ctx_sig tagged))
end

module Scope = struct
  type t = {
    resolver : Resolver.t;
    intra : Shape.Uid.t -> Shape.Uid.t list;
    local : Types.signature;
        (* the linted unit's own signature — [matches_type]'s local-alias
           context, fixed at construction so every node of a unit is
           matched under the same context *)
    mutable accepted : Shape.Uid.t list option array;
        (* by name id: resolver uids + intra-unit extensions *)
    mutable accepted_types : (Ident.t option * Shape.Uid.t list) option array;
        (* by name id: the predefined ident when [Stdlib.x] names a builtin
           type, plus the type-namespace uids *)
    accepted_modules : (string, string list * Shape.Uid.t list) Hashtbl.t;
        (* per module-path rendering: resolver boundary, uids extended
           with the intra-unit reverse image as [accepted] is *)
    declared : (Path.t, bool) Hashtbl.t; (* [declares]' answers *)
  }

  let v ~resolver ~intra ~local =
    {
      resolver;
      intra;
      local;
      accepted = Array.make (Name.count ()) None;
      accepted_types = Array.make (Name.count ()) None;
      accepted_modules = Hashtbl.create 16;
      declared = Hashtbl.create 16;
    }

  let read_failures sc = Resolver.read_failures sc.resolver

  (* [grown a id] is [a], or a copy long enough to hold [id] when a name was
     made after the scope (a configured reference). *)
  let grown a id =
    if id < Array.length a then a
    else
      let a' = Array.make (max (id + 1) (2 * Array.length a)) None in
      Array.blit a 0 a' 0 (Array.length a);
      a'

  let accepted_uids sc (n : Name.t) =
    let a = sc.accepted in
    match if n.id < Array.length a then a.(n.id) else None with
    | Some uids -> uids
    | None ->
        let canonical = Resolver.resolve sc.resolver n in
        let uids = canonical @ List.concat_map sc.intra canonical in
        let a = grown a n.id in
        a.(n.id) <- Some uids;
        sc.accepted <- a;
        uids

  let matches sc n uid = List.exists (Shape.Uid.equal uid) (accepted_uids sc n)

  (* Both sides in spelling mode: the identifier is not written yet, so the
     interfaces its resolution needs are the ones the compiler will read once
     it is — the first along the load path, imported or not. *)
  let resolves sc env ~modules ~leaf n =
    let r = Resolver.spelling sc.resolver in
    match Resolver.value_at r env ~modules ~leaf with
    | Some uid ->
        let canonical = Resolver.resolve r n in
        List.exists (Shape.Uid.equal uid)
          (canonical @ List.concat_map sc.intra canonical)
    | None -> false

  let denotes sc env lid uid =
    match List.rev (Longident.flatten lid) with
    | [] -> false
    | leaf :: modules ->
        Resolver.member_at
          (Resolver.spelling sc.resolver)
          env ~modules:(List.rev modules) ~leaf
        |> Option.equal Shape.Uid.equal (Some uid)

  let resolves_nil sc env =
    denotes sc env (Lident "[]") (Shape.Uid.of_predef_id Predef.ident_nil)

  (* A path names the same module everywhere in a unit: its identifiers are
     each bound once. *)
  let declares sc env path uid =
    match Hashtbl.find_opt sc.declared path with
    | Some answer -> answer
    | None ->
        let answer =
          Resolver.declares (Resolver.spelling sc.resolver) env path uid
        in
        Hashtbl.add sc.declared path answer;
        answer

  let accepted_module sc p =
    let key = Module_path.to_string p in
    match Hashtbl.find sc.accepted_modules key with
    | boundary -> boundary
    | exception Not_found ->
        let units, canonical = Resolver.resolve_module sc.resolver p in
        let boundary =
          (units, canonical @ List.concat_map sc.intra canonical)
        in
        Hashtbl.add sc.accepted_modules key boundary;
        boundary

  let matches_module sc p uid =
    let units, uids = accepted_module sc p in
    (match (uid : Shape.Uid.t) with
      | Shape.Uid.Item { comp_unit; _ } ->
          List.exists (String.equal comp_unit) units
      | Shape.Uid.Compilation_unit cu -> List.exists (String.equal cu) units
      | _ -> false)
    || List.exists (Shape.Uid.equal uid) uids

  let accepted_type_ids sc (n : Name.t) =
    let a = sc.accepted_types in
    match if n.id < Array.length a then a.(n.id) else None with
    | Some ids -> ids
    | None ->
        let ids = (predef_type_ident n, Resolver.resolve_type sc.resolver n) in
        let a = grown a n.id in
        a.(n.id) <- Some ids;
        sc.accepted_types <- a;
        ids

  (* The [local] hop rides the scope: the construction-time [local]
     signature resolves head modules the linted unit itself binds, so
     every node of a unit is matched under one local context. *)
  let matches_type sc n path =
    let predef, uids = accepted_type_ids sc n in
    match (path : Path.t) with
    | Path.Pident id -> (
        match predef with Some pid -> Ident.same pid id | None -> false)
    | Path.Pdot _ | Path.Papply _ | Path.Pextra_ty _ -> (
        uids <> []
        &&
        match Resolver.type_uid_of_path sc.resolver ~local:sc.local path with
        | Some uid -> List.exists (Shape.Uid.equal uid) uids
        | None -> false)

  let abstract_equality sc path =
    Resolver.abstract_equality sc.resolver ~local:sc.local path
end
