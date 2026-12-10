(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(* {1 Path and filesystem helpers}

   All artifact walking below is tolerant by design: dangling symlinks and
   unreadable entries are normal in artifact directories (one real
   [_build/install] held 212 dangling symlinks); a wrong pairing costs a skip
   at join time, never a finding. *)

let ( // ) a b =
  if b = "" then a else if a = "" || a = "." then b else Filename.concat a b

let is_real_dir path =
  match Sys.is_directory path with
  | is_dir -> is_dir
  | exception Sys_error _ -> false (* dangling symlink or unreadable *)

let is_artifact name =
  Filename.check_suffix name ".cmt" || Filename.check_suffix name ".cmti"

(* Directory-walk skeleton of [walk_artifacts].
   [Unix.stat] follows symlinks — a stat failure drops the entry (dangling
   symlink, unreadable) — and the visited [(st_dev, st_ino)] set makes
   symlink cycles terminate: a directory is descended into at most once.
   Depth-first with per-directory sorted names — deterministic for a given
   tree. *)
let walk_tree root ~prune ~file =
  let visited = Hashtbl.create 16 in
  let rec go rel_dir =
    match Sys.readdir (root // rel_dir) with
    | exception Sys_error _ -> ()
    | names ->
        Array.sort String.compare names;
        Array.iter
          (fun name ->
            if not (prune name) then
              let rel = rel_dir // name in
              match Unix.stat (root // rel) with
              | exception Unix.Unix_error _ -> ()
              | { Unix.st_kind = Unix.S_DIR; st_dev; st_ino; _ } ->
                  if not (Hashtbl.mem visited (st_dev, st_ino)) then begin
                    Hashtbl.add visited (st_dev, st_ino) ();
                    go rel
                  end
              | { Unix.st_kind = Unix.S_REG; _ } -> file ~rel ~name
              (* A FIFO or device wearing an artifact name would block the
                 loader on open; only regular files are files here. *)
              | _ -> ())
          names
  in
  go ""

(* [walk_artifacts dir] is the relative paths of every [.cmt]/[.cmti] under
   [dir]. *)
let walk_artifacts dir =
  let acc = ref [] in
  walk_tree dir
    ~prune:(fun _ -> false)
    ~file:(fun ~rel ~name -> if is_artifact name then acc := rel :: !acc);
  List.rev !acc

type unit_group = {
  rel_dir : string;
  base : string;  (** Artifact basename without extension. *)
  mutable cmt : string option;  (** Relative path within the walked root. *)
  mutable cmti : string option;
}

(* Artifacts grouped into candidate units by (directory, basename), in
   first-seen (deterministic) order. *)
let group_units rels =
  let tbl = Hashtbl.create 64 and order = ref [] in
  List.iter
    (fun rel ->
      let rel_dir = match Filename.dirname rel with "." -> "" | d -> d in
      let base = Filename.remove_extension (Filename.basename rel) in
      let key = rel_dir // base in
      let group =
        match Hashtbl.find_opt tbl key with
        | Some g -> g
        | None ->
            let g = { rel_dir; base; cmt = None; cmti = None } in
            Hashtbl.add tbl key g;
            order := g :: !order;
            g
      in
      if Filename.check_suffix rel ".cmt" then group.cmt <- Some rel
      else group.cmti <- Some rel)
    rels;
  List.rev !order

(* Dune names every stanza's object directory after the stanza:
   [.NAME.objs] for a [(library NAME)], [.NAME.eobjs] for an
   executable-family stanza ([executable]/[executables]/[test]/[tests])
   with NAME the stanza's (first) name. [stanza_of_rel_dir rel_dir]
   recovers the stanza's source directory, its name, and which family owns
   it from an artifact directory beneath it — the directory name is dune's
   own statement of ownership, not a guess; [None] when [rel_dir] descends
   through neither. [.eobjs] is tested first so the arms read in claim
   order; the suffixes cannot actually shadow each other. *)
type stanza_family = Library_stanza | Executable_family

let stanza_of_rel_dir rel_dir =
  let rec go acc = function
    | [] -> None
    | seg :: rest ->
        let n = String.length seg in
        if n > 7 && seg.[0] = '.' && Filename.check_suffix seg ".eobjs" then
          Some
            ( String.concat "/" (List.rev acc),
              String.sub seg 1 (n - 7),
              Executable_family )
        else if n > 6 && seg.[0] = '.' && Filename.check_suffix seg ".objs" then
          Some
            ( String.concat "/" (List.rev acc),
              String.sub seg 1 (n - 6),
              Library_stanza )
        else go (seg :: acc) rest
  in
  go [] (String.split_on_char '/' rel_dir)

(* A stanza directory inside a dot directory is dune-generated harness
   scaffolding — [.NAME.inline-tests] runners and kin. Their units mirror a
   real stanza's sources under a generated stanza, so admitting them mints
   duplicate-source entries (one walked mentat tree held 21 of them, enough
   to trip the unit-file codec's duplicate-source invariant); excluded from
   the roster wholesale. *)
let generated_stanza_dir stanza_dir =
  List.exists
    (fun seg -> String.length seg > 0 && seg.[0] = '.')
    (String.split_on_char '/' stanza_dir)

let contains_substring ~sub s =
  let n = String.length sub and len = String.length s in
  n = 0
  ||
  let rec matches_at i j =
    j = n || (Char.equal s.[i + j] sub.[j] && matches_at i (j + 1))
  in
  let rec at i = i + n <= len && (matches_at i 0 || at (i + 1)) in
  at 0

(* {1 Subprocesses}

   The IO shore proper: only [Dune] spawns. The child runs with [root] as
   cwd (inherited across [create_process] by a chdir bracket — the process
   is single-threaded at adapter time). *)

let with_cwd dir f =
  let old = Sys.getcwd () in
  Sys.chdir dir;
  Fun.protect ~finally:(fun () -> Sys.chdir old) f

let path_has prog =
  match Sys.getenv_opt "PATH" with
  | None -> false
  | Some path ->
      List.exists
        (fun dir ->
          dir <> ""
          &&
          let candidate = Filename.concat dir prog in
          Sys.file_exists candidate && not (is_real_dir candidate))
        (String.split_on_char ':' path)

(* Bounded retention: the one spawn bounds what it retains in memory. It
   deliberately has no timeout: a legitimate dune build may be arbitrarily
   long, and the user can interrupt it. *)

(* The retained-transcript bound for the captured build: the copy printed
   when the build fails stops growing here. *)
let capture_limit = 8 * 1024 * 1024

(* Runs [argv] with stdout and stderr merged into one captured stream —
   nothing reaches the user while it runs: a build's output is noise on
   every run but the one where it failed, and that one prints it (the
   caller's decision). The retained copy stops growing at [capture_limit];
   [truncated] says it did. The meter keeps its clock moving while the
   child runs. *)
let run_captured ~progress ~root argv =
  let r, w = Unix.pipe ~cloexec:true () in
  let pid =
    with_cwd root (fun () -> Unix.create_process argv.(0) argv Unix.stdin w w)
  in
  Unix.close w;
  let buf = Buffer.create 1024 in
  let truncated = ref false in
  let chunk = Bytes.create 8192 in
  let rec drain () =
    match Unix.select [ r ] [] [] 0.1 with
    | exception Unix.Unix_error (Unix.EINTR, _, _) -> drain ()
    | [], _, _ ->
        Progress.refresh progress;
        drain ()
    | _ -> (
        match Unix.read r chunk 0 (Bytes.length chunk) with
        | 0 -> ()
        | n ->
            let room = capture_limit - Buffer.length buf in
            if n > room then truncated := true;
            Buffer.add_subbytes buf chunk 0 (min n room);
            Progress.refresh progress;
            drain ()
        | exception Unix.Unix_error (Unix.EINTR, _, _) -> drain ())
  in
  drain ();
  Unix.close r;
  let _, status = Unix.waitpid [] pid in
  (status, Buffer.contents buf, !truncated)

(* {1 The unit file} *)

module Unit_file = struct
  type error = { offset : int; reason : string }

  let pp_error ppf e =
    Format.fprintf ppf "unit file: byte %d: %s" e.offset e.reason

  (* {2 Csexp with offsets}

     A unit file is a *sequence* of top-level forms, not one document, and
     every error must carry the byte offset of the offending form or atom,
     so values are position-annotated.
     Whitespace is tolerated between top-level forms only (encode ends each
     form with a newline, one greppable line per unit); inside a form the
     grammar is strict csexp. *)

  type sexp = Atom of int * string | List of int * sexp list

  let offset_of = function Atom (o, _) | List (o, _) -> o

  exception Err of int * string

  let err at fmt = Format.kasprintf (fun s -> raise_notrace (Err (at, s))) fmt
  let is_ws = function ' ' | '\t' | '\n' | '\r' -> true | _ -> false

  let parse_forms bytes =
    let len = String.length bytes in
    let rec value i =
      if i >= len then err i "unexpected end of input"
      else if bytes.[i] = '(' then items (i + 1) i []
      else if bytes.[i] = ')' then err i "unmatched ')'"
      else atom i
    and items i start acc =
      if i >= len then err start "unclosed list"
      else if bytes.[i] = ')' then (List (start, List.rev acc), i + 1)
      else
        let v, i = value i in
        items i start (v :: acc)
    and atom i =
      let j = ref i in
      while !j < len && '0' <= bytes.[!j] && bytes.[!j] <= '9' do
        incr j
      done;
      if !j = i then err i "expected a length prefix"
      else if !j >= len || bytes.[!j] <> ':' then err !j "expected ':'"
      else
        match int_of_string_opt (String.sub bytes i (!j - i)) with
        | None -> err i "unreadable length prefix"
        | Some n ->
            let start = !j + 1 in
            if n < 0 || n > len - start then
              err start "atom extends past end of input"
            else (Atom (i, String.sub bytes start n), start + n)
    in
    let rec forms i acc =
      if i >= len then List.rev acc
      else if is_ws bytes.[i] then forms (i + 1) acc
      else
        let v, i = value i in
        forms i (v :: acc)
    in
    forms 0 []

  (* {2 Decode} *)

  let check_header = function
    | [] -> err 0 "empty file: expected a (litany-units 1) header"
    | List (_, [ Atom (_, "litany-units"); Atom (vo, v) ]) :: rest ->
        if String.equal v "1" then rest
        else err vo "unsupported version %s: this Litany reads version 1" v
    | form :: _ -> err (offset_of form) "expected a (litany-units 1) header"

  (* A [(key value)] field where both halves are atoms; anything else in a
     unit form is malformed. *)
  let unit_field = function
    | List (o, [ Atom (_, key); Atom (vo, value) ]) -> (o, key, vo, value)
    | form ->
        err (offset_of form)
          "expected a two-atom (field value) pair in unit form"

  let decode_unit ~offset ~seen_sources fields =
    let found = Hashtbl.create 7 in
    let store key vo value =
      if Hashtbl.mem found key then err vo "duplicate %S field in unit form" key
      else Hashtbl.replace found key value
    in
    List.iter
      (fun field ->
        let o, key, vo, value = unit_field field in
        match key with
        | "source" | "cmt" | "cmti" | "intf-source" | "library" ->
            store key o value
        | "pp-source" ->
            err o
              "the pp-source field was removed: the artifact names the \
               compiler's input"
        | "public" ->
            err o
              "the public field was removed: every library is public unless \
               the configuration says (closed-world true)"
        | "kind" ->
            if Roster.kind_of_string value <> None then store key o value
            else err vo "expected lib, exe, or test for kind"
        | _ -> err o "unknown field %S in unit form" key)
      fields;
    let get key = Hashtbl.find_opt found key in
    let source = get "source" in
    let cmt = get "cmt" and cmti = get "cmti" in
    if cmt = None && cmti = None then
      match source with
      | Some source ->
          err offset "unit form for %S names neither cmt nor cmti" source
      | None -> err offset "unit form names neither cmt nor cmti"
    else begin
      Option.iter
        (fun source ->
          if Hashtbl.mem seen_sources source then
            err offset "duplicate unit for source %S" source;
          Hashtbl.replace seen_sources source ())
        source;
      let kind = Option.bind (get "kind") Roster.kind_of_string in
      Roster.Entry.v ?source ?cmt ?cmti ?interface_source:(get "intf-source")
        ?library:(get "library") ?kind ()
    end

  let decode bytes =
    match
      let forms = check_header (parse_forms bytes) in
      let compile_dir = ref None in
      let seen_sources = Hashtbl.create 16 in
      let entries = ref [] in
      let preamble_only what o =
        if !entries <> [] then err o "(%s ...) must precede unit forms" what
      in
      List.iter
        (fun form ->
          match form with
          | Atom (o, _) -> err o "expected a form (a list), not an atom"
          | List (o, Atom (_, "complete") :: _) ->
              err o
                "the (complete ...) form was removed: a unit file names \
                 artifacts, and whether the run may rely on the build is \
                 litany check --built"
          | List (o, Atom (_, "compile-dir") :: payload) -> (
              preamble_only "compile-dir" o;
              if !compile_dir <> None then
                err o "duplicate (compile-dir ...) form";
              match payload with
              | [ Atom (_, dir) ] -> compile_dir := Some dir
              | _ -> err o "expected (compile-dir <dir>)")
          | List (o, Atom (_, "unit") :: fields) ->
              entries := decode_unit ~offset:o ~seen_sources fields :: !entries
          | List (o, Atom (_, "litany-units") :: _) ->
              err o "duplicate (litany-units ...) header"
          | List (o, Atom (_, key) :: _) ->
              err o "unknown form %S: expected (unit ...) or (compile-dir ...)"
                key
          | List (o, _) -> err o "form must begin with a keyword atom")
        forms;
      Roster.v
        ~compile_dir:(Option.value !compile_dir ~default:".")
        (List.rev !entries)
    with
    | roster -> Ok roster
    | exception Err (offset, reason) -> Error { offset; reason }

  (* {2 Encode}

     Canonical bytes: fields in the documented order, [(compile-dir ...)] only
     when not [.], one newline after each top-level form. [decode (encode r) = r] and encode is a fixpoint of
     the codec: [encode (decode bytes)] of a canonical file is those bytes. *)

  let add_atom b s =
    Buffer.add_string b (string_of_int (String.length s));
    Buffer.add_char b ':';
    Buffer.add_string b s

  let add_field b key value =
    Buffer.add_char b '(';
    add_atom b key;
    add_atom b value;
    Buffer.add_char b ')'

  let encode r =
    let b = Buffer.create 1024 in
    Buffer.add_string b "(12:litany-units1:1)\n";
    (match Roster.compile_dir r with
    | "." -> ()
    | dir ->
        Buffer.add_char b '(';
        add_atom b "compile-dir";
        add_atom b dir;
        Buffer.add_string b ")\n");
    let seen = Hashtbl.create 16 in
    List.iter
      (fun e ->
        let module E = Roster.Entry in
        Option.iter
          (fun source ->
            if Hashtbl.mem seen source then
              invalid_arg
                (Printf.sprintf "Adapter.Unit_file.encode: duplicate source %S"
                   source);
            Hashtbl.replace seen source ())
          (E.source e);
        Buffer.add_char b '(';
        add_atom b "unit";
        Option.iter (add_field b "source") (E.source e);
        Option.iter (add_field b "cmt") (E.cmt e);
        Option.iter (add_field b "cmti") (E.cmti e);
        Option.iter (add_field b "intf-source") (E.interface_source e);
        Option.iter (add_field b "library") (E.library e);
        Option.iter
          (fun k -> add_field b "kind" (Roster.kind_to_string k))
          (E.declared_kind e);
        Buffer.add_string b ")\n")
      (Roster.entries r);
    Buffer.contents b
end

(* {1 The dune adapter} *)

module Dune = struct
  type error =
    | Dune_missing
    | No_check_alias of string
    | No_build_tree of string

  type build = Not_run | Succeeded | Failed

  (* Both the build spawn and dune's root resolution pin dune's root to the
     directory litany was pointed at ([--root .] with the child's cwd
     already there): without it, dune root-walks upward and a workspace
     nested under another dune project (a git worktree, a vendored subtree)
     resolves to the outer project — the run then dies on "Don't know about
     directory", silently breaking litany's own --root promise. The build
     is the one dune subprocess left in this adapter, and it composes with
     a live watch: a secondary [dune build] forwards its request to the
     watch server holding the lock instead of fighting it.

     The build's output is captured and printed only when the build fails,
     whatever the reason — a unit that does not compile, another dune
     holding the lock: the failure is the build's to explain, in its own
     words, and a failed build is not a refusal. The one exception is a
     context without the [@check] alias: no build of this workspace can
     ever succeed there, so litany cannot run. *)
  let build_check ~progress ~root =
    let status, out, truncated =
      run_captured ~progress ~root
        [| "dune"; "build"; "--root"; "."; "@check" |]
    in
    match status with
    | Unix.WEXITED 0 -> Ok Succeeded
    | _ ->
        if
          contains_substring ~sub:"Alias \"check\"" out
          && contains_substring ~sub:"not defined" out
        then Error (No_check_alias "default")
        else begin
          Progress.clear progress;
          prerr_string out;
          if truncated then
            Printf.eprintf "litany: dune's output was cut at %d MiB\n"
              (capture_limit / (1024 * 1024));
          flush stderr;
          Ok Failed
        end

  (* The roster read straight from the build tree: the artifact walk is the
     enumeration, and the object directory's name is dune's own statement of
     which stanza owns each unit — its name and family. Nothing here asks dune
     anything, and nothing pairs a unit with a source: the artifact names its
     compiler input, and the loader pairs it with its origin ([Unit.load]).
     After a green [@check] every stanza module's artifact is materialized.
     A roster is an enumeration, never a proof: a walk racing a rebuild
     costs witness-gated skips at join time, never findings. *)
  let build_tree_roster ~root ~context =
    let units = group_units (walk_artifacts (root // context)) in
    (* Generated harness stanzas (dot-directory stanza dirs) and the
       per-stanza executable alias module ([dune__exe.ml-gen], compilation
       unit [Dune__exe] for every executable-family stanza with two or more
       modules): both dune-generated, both name-colliding by construction.
       The alias is sound to drop — generated (facts-only), exports no
       values, references only its own stanza's modules, each already a
       root via its kind — rather than asking the check for a path-keyed
       exemption: the check guards name-keyed joins that would stay
       ambiguous under readmitted duplicate names. A real duplicate — two
       executables both named [main.ml] — still withholds. Library alias
       modules stay: library names are unique per workspace. Name
       resolution is untouched by the exclusion: each unit resolves along
       its own recorded load path, where its own stanza's alias module is. *)
    let excluded (u : unit_group) =
      (match stanza_of_rel_dir u.rel_dir with
        | Some (stanza_dir, _, _) -> generated_stanza_dir stanza_dir
        | None -> false)
      || String.equal u.base "dune__exe"
    in
    let entries =
      List.filter_map
        (fun (u : unit_group) ->
          if excluded u then None
          else
            let cmt = Option.map (fun rel -> context // rel) u.cmt in
            let cmti = Option.map (fun rel -> context // rel) u.cmti in
            (* Tests are programs: dune gives every executable-family stanza
               an [.eobjs] directory, so a test stanza's units are
               [Executable], which is what kind-gated rules mean by "not a
               library". *)
            let library, kind =
              match stanza_of_rel_dir u.rel_dir with
              | None -> (None, None)
              | Some (_, name, Library_stanza) ->
                  (Some name, Some Roster.Library)
              | Some (_, name, Executable_family) ->
                  (Some name, Some Roster.Executable)
            in
            Some (Roster.Entry.v ?cmt ?cmti ?library ?kind ()))
        units
    in
    Roster.v ~compile_dir:context entries

  (* A missing context is a refusal, never an empty roster: a workspace that
     renamed its default context (or was never built) builds nothing here,
     and silence would read as cleanliness. *)
  let read ~root ~context =
    if not (is_real_dir (root // context)) then Error (No_build_tree context)
    else Ok (build_tree_roster ~root ~context)

  let roster ?(progress = Progress.v ~enabled:false ~jobs:1) ?(build = true)
      ~root () =
    if build && not (path_has "dune") then Error Dune_missing
    else
      Fun.protect
        ~finally:(fun () -> Progress.clear progress)
        (fun () ->
          match
            if build then begin
              Progress.phase progress "building";
              build_check ~progress ~root
            end
            else Ok Not_run
          with
          | Error _ as e -> e
          | Ok build -> (
              Progress.phase progress "reading the build tree";
              let context = "_build/default" in
              (* After a failed build the roster is not vouched — the unit set
                 is not established — so project rules do not run, and a
                 failed build that left no tree is an empty roster: the run
                 says the build failed and judged nothing. Only a build that
                 exited 0 vouches. *)
              match build with
              | Failed -> (
                  match read ~root ~context with
                  | Ok roster -> Ok (roster, Failed)
                  | Error _ -> Ok (Roster.v ~compile_dir:context [], Failed))
              | Not_run | Succeeded ->
                  Result.map
                    (fun roster ->
                      (Roster.with_vouched (build = Succeeded) roster, build))
                    (read ~root ~context)))

  let pp_error ppf = function
    | Dune_missing ->
        Format.fprintf ppf
          "dune is not on PATH. Pass --built to read a build tree that was \
           built, or --units FILE for artifacts built elsewhere."
    | No_check_alias context ->
        Format.fprintf ppf
          "the %s context is not merlin-enabled, so its @@check alias does not \
           exist. Lint the default context."
          context
    | No_build_tree context ->
        Format.fprintf ppf
          "no build tree at %s: litany reads the default context's artifacts. \
           Build first (or drop --built); a workspace that renames its default \
           context is not supported."
          context

  (* The innermost [_build] of the absolute path decides — a workspace can
     sit under an outer build tree (litany's own cram sandboxes do) — and a
     sandboxed action's mirror is [_build/.sandbox/<hash>/<ctx>]. *)
  let context_root artifact =
    let abs =
      if Filename.is_relative artifact then
        Filename.concat (Sys.getcwd ()) artifact
      else artifact
    in
    let segs = String.split_on_char '/' abs in
    let rec last_build i best = function
      | [] -> best
      | seg :: rest ->
          last_build (i + 1)
            (if String.equal seg "_build" then Some i else best)
            rest
    in
    match last_build 0 None segs with
    | None -> None
    | Some at -> (
        let upto n =
          String.concat "/" (List.filteri (fun i _ -> i <= n) segs)
        in
        match List.filteri (fun i _ -> i > at) segs with
        | ".sandbox" :: _ :: ctx :: _ :: _ when ctx <> "" ->
            Some (upto (at + 3))
        | ctx :: _ :: _ when ctx <> "" && ctx <> ".sandbox" ->
            Some (upto (at + 1))
        | _ -> None)
end
