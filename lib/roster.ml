(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

type visibility = Public | Private | Unknown
type kind = Library | Executable | Test

let kind_to_string = function
  | Library -> "lib"
  | Executable -> "exe"
  | Test -> "test"

let kind_of_string = function
  | "lib" -> Some Library
  | "exe" -> Some Executable
  | "test" -> Some Test
  | _ -> None

let pp_visibility ppf v =
  Format.pp_print_string ppf
    (match v with
    | Public -> "public"
    | Private -> "private"
    | Unknown -> "unknown")

let pp_kind ppf k =
  Format.pp_print_string ppf
    (match k with
    | Library -> "library"
    | Executable -> "executable"
    | Test -> "test")

(* Dune names every stanza's object directory after the stanza: a
   [.NAME.objs] segment is a library's, a [.NAME.eobjs] segment an
   executable-family stanza's ([executable]/[test] and their plurals). *)
let kind_of_object_dir path =
  let objs seg suffix =
    let n = String.length seg and k = String.length suffix in
    n > k + 1 && seg.[0] = '.' && Filename.check_suffix seg suffix
  in
  List.fold_left
    (fun acc seg ->
      if objs seg ".eobjs" then Some Executable
      else if objs seg ".objs" then Some Library
      else acc)
    None
    (String.split_on_char '/' path)

module Entry = struct
  type t = {
    source : string;
    cmt : string option;
    cmti : string option;
    preprocessed_source : string option;
    interface_source : string option;
    library : string option;
    visibility : visibility;
    kind : kind option;
  }

  let v ~source ?cmt ?cmti ?preprocessed_source ?interface_source ?library
      ?(visibility = Unknown) ?kind () =
    {
      source;
      cmt;
      cmti;
      preprocessed_source;
      interface_source;
      library;
      visibility;
      kind;
    }

  let source e = e.source
  let cmt e = e.cmt
  let cmti e = e.cmti
  let preprocessed_source e = e.preprocessed_source
  let interface_source e = e.interface_source
  let library e = e.library
  let visibility e = e.visibility
  let declared_kind e = e.kind
  let interface_only e = e.cmt = None && Filename.check_suffix e.source ".mli"

  (* Kind is a fact of every lane: an adapter that names none still names
     an artifact, and dune's object directory says who owns it. Derived on
     read, so the entry keeps what its adapter declared (the unit-file
     codec writes back exactly that). *)
  let kind e =
    match e.kind with
    | Some _ as k -> k
    | None -> (
        match Option.bind e.cmt kind_of_object_dir with
        | Some _ as k -> k
        | None -> Option.bind e.cmti kind_of_object_dir)

  let pp ppf e =
    let opt pp_v ppf = function
      | None -> Format.pp_print_string ppf "-"
      | Some v -> pp_v ppf v
    in
    let str = Format.pp_print_string in
    Format.fprintf ppf
      "@[<hv 2>entry %s@ cmt %a@ cmti %a@ preprocessed %a@ interface %a@ \
       library %a@ visibility %a@ kind %a@]"
      e.source (opt str) e.cmt (opt str) e.cmti (opt str) e.preprocessed_source
      (opt str) e.interface_source (opt str) e.library pp_visibility
      e.visibility (opt pp_kind) (kind e)

  (* Both metadata fields project rules need; see [project_capable]. *)
  let has_project_metadata e =
    Option.is_some e.library && Option.is_some (kind e)
end

type t = {
  entries : Entry.t list;
  vouched : bool;
  compile_dir : string;
  scope : string option;
}

let v ?(vouched = false) ?scope ~compile_dir entries =
  { entries; vouched; compile_dir; scope }

let entries r = r.entries
let vouched r = r.vouched
let with_vouched vouched r = { r with vouched }
let compile_dir r = r.compile_dir
let scope r = r.scope

let project_capable r =
  r.vouched && r.scope = None
  && List.for_all Entry.has_project_metadata r.entries

let pp ppf r =
  let total = List.length r.entries in
  let with_metadata =
    List.length (List.filter Entry.has_project_metadata r.entries)
  in
  Format.fprintf ppf
    "@[roster: %d entries, %s, %d/%d with library+kind, compiled in %s@]" total
    (if r.vouched then "vouched" else "not vouched")
    with_metadata total r.compile_dir
