(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(* [Litany.Adapter.Dune.roster ~build:false] over crafted build trees — the
   roster is read straight from the tree, so the tests spawn nothing. *)

open Windtrap
module Dune = Litany.Adapter.Dune
module Roster = Litany.Roster

(* A crafted workspace: writers for source files, dune files, and empty
   artifact placeholders (the roster reads no artifact bytes). *)
let craft () =
  let dir = temp_dir () in
  let rec mkdir_p d =
    if not (Sys.file_exists d) then begin
      mkdir_p (Filename.dirname d);
      Sys.mkdir d 0o700
    end
  in
  let write rel contents =
    let path = Filename.concat dir rel in
    mkdir_p (Filename.dirname path);
    Out_channel.with_open_bin path (fun oc ->
        Out_channel.output_string oc contents)
  in
  (dir, write)

let dune_roster dir =
  match
    require_ok ~msg:"dune roster"
      (Result.map_error
         (fun e -> `Msg (Format.asprintf "%a" Dune.pp_error e))
         (Dune.roster ~build:false ~root:dir ()))
  with
  | r, Dune.Not_run -> r
  | _, (Dune.Succeeded | Dune.Failed) -> fail "build:false ran a build"

let entry_for r source =
  match
    List.find_opt (fun e -> Roster.Entry.source e = source) (Roster.entries r)
  with
  | Some e -> e
  | None ->
      failf "no entry for %s (have: %s)" source
        (String.concat ", " (List.map Roster.Entry.source (Roster.entries r)))

let dune_tests =
  group "Dune"
    [
      test "an absent build tree refuses, never an empty roster" (fun () ->
          let dir, write = craft () in
          write "dune-project" "(lang dune 3.0)\n";
          match Dune.roster ~build:false ~root:dir () with
          | Error (Dune.No_build_tree context) ->
              equal string "_build/default" context
          | Error e ->
              failf "wrong refusal: %s" (Format.asprintf "%a" Dune.pp_error e)
          | Ok _ -> fail "reported a roster with no build tree");
      test "a library unit carries its stanza's name, kind, and visibility"
        (fun () ->
          let dir, write = craft () in
          write "lib/dune" "(library (name inv) (public_name inventory))\n";
          write "lib/store.ml" "let x = 1\n";
          write "_build/default/lib/.inv.objs/byte/inv__Store.cmt" "";
          write "_build/default/lib/.inv.objs/byte/inv.cmt" "";
          write "_build/default/lib/inv.ml-gen" "";
          let r = dune_roster dir in
          let store = entry_for r "lib/store.ml" in
          equal (option string) (Some "inv") (Roster.Entry.library store);
          is_true (Roster.Entry.kind store = Some Roster.Library);
          is_true (Roster.Entry.visibility store = Roster.Public);
          (* The wrapped library's alias module stays, sourced from its
             generated impl. *)
          let alias = entry_for r "_build/default/lib/inv.ml-gen" in
          is_true (Roster.Entry.kind alias = Some Roster.Library));
      test "the trailing-underscore alias unit pairs its generated source"
        (fun () ->
          (* A wrapped library holding a module of its own name gets the
             [lib__] alias unit; its leaf is empty under the [__] split, so
             a naive pairing minted [dir/.ml] and every such unit skipped
             missing-source (75 units on one real tree). *)
          let dir, write = craft () in
          write "lib/dune" "(library (name inv))\n";
          write "lib/inv.ml" "";
          write "_build/default/lib/.inv.objs/byte/inv__.cmt" "";
          write "_build/default/lib/.inv.objs/byte/inv__Inv.cmt" "";
          write "_build/default/lib/inv__.ml-gen" "";
          let r = dune_roster dir in
          let alias = entry_for r "_build/default/lib/inv__.ml-gen" in
          equal (option string) (Some "inv") (Roster.Entry.library alias);
          ignore (entry_for r "lib/inv.ml"));
      test "a private library reads Private; an unfound stanza stays Unknown"
        (fun () ->
          let dir, write = craft () in
          write "lib/dune" "(library (name inv))\n";
          write "lib/store.ml" "";
          write "_build/default/lib/.inv.objs/byte/inv__Store.cmt" "";
          write "other/store2.ml" "";
          write "_build/default/other/.mystery.objs/byte/mystery__Store2.cmt" "";
          let r = dune_roster dir in
          is_true
            (Roster.Entry.visibility (entry_for r "lib/store.ml")
            = Roster.Private);
          let unfound = entry_for r "other/store2.ml" in
          is_true (Roster.Entry.visibility unfound = Roster.Unknown);
          (* The objs directory still names the owning library. *)
          equal (option string) (Some "mystery") (Roster.Entry.library unfound));
      test "the dune-file scan splits tests from executables" (fun () ->
          let dir, write = craft () in
          write "bin/dune" "(executable (name main))\n";
          write "bin/main.ml" "";
          write "_build/default/bin/.main.eobjs/byte/dune__exe__Main.cmt" "";
          write "test/dune" "(test (name t))\n";
          write "test/t.ml" "";
          write "_build/default/test/.t.eobjs/byte/dune__exe__T.cmt" "";
          write "loose/dune" "; nothing relevant\n";
          write "loose/x.ml" "";
          write "_build/default/loose/.x.eobjs/byte/dune__exe__X.cmt" "";
          let r = dune_roster dir in
          is_true
            (Roster.Entry.kind (entry_for r "bin/main.ml")
            = Some Roster.Executable);
          is_true
            (Roster.Entry.kind (entry_for r "test/t.ml") = Some Roster.Test);
          (* An eobjs unit whose stanza the scan cannot find declares no
             kind — which stanza is not known — but exe-family is: the
             object directory says so, and kind-gated rules fold exe and
             test together. *)
          let loose = entry_for r "loose/x.ml" in
          is_true (Roster.Entry.declared_kind loose = None);
          is_true (Roster.Entry.kind loose = Some Roster.Executable);
          equal (option string) None (Roster.Entry.library loose));
      test "generated harness stanzas and the exe alias are excluded" (fun () ->
          (* The inline-tests runner mirrors a real stanza's sources under
             a generated dot-directory stanza; admitting it minted
             duplicate-source entries (and crashed the unit-file encoder on
             a real tree). The per-stanza [dune__exe] alias collides by
             construction. *)
          let dir, write = craft () in
          write "lib/dune" "(library (name inv) (inline_tests))\n";
          write "lib/store.ml" "";
          write "_build/default/lib/.inv.objs/byte/inv__Store.cmt" "";
          write
            "_build/default/lib/.inv.inline-tests/.t.eobjs/byte/dune__exe__Main.cmt"
            "";
          write "_build/default/bin/.main.eobjs/byte/dune__exe.cmt" "";
          let r = dune_roster dir in
          equal int 1 (List.length (Roster.entries r));
          equal string "lib/store.ml"
            (Roster.Entry.source (List.hd (Roster.entries r))));
      test "same-leaf qualified units cannot steal each other's sources"
        (fun () ->
          (* [inv__Fs__Types] and [inv__Other__Types] both look up
             [types.ml]; leaf proximity alone hands both the sorted-first
             candidate — one wrong pairing (witness-accepted when the
             bytes coincide) plus a duplicate-source roster. The component
             path carried by the mangled base scopes each to its own
             directory; the unit whose true source is missing skips
             honestly instead of stealing. *)
          let dir, write = craft () in
          write "lib/dune" "(library (name inv))\n";
          write "lib/fs/types.ml" "";
          write "_build/default/lib/.inv.objs/byte/inv__Fs__Types.cmt" "";
          write "_build/default/lib/.inv.objs/byte/inv__Other__Types.cmt" "";
          let r = dune_roster dir in
          ignore (entry_for r "lib/fs/types.ml");
          let sources = List.map Roster.Entry.source (Roster.entries r) in
          equal int ~msg:"no duplicate pairing" 1
            (List.length (List.filter (String.equal "lib/fs/types.ml") sources)));
      test "qualified subdir units pair through the source index" (fun () ->
          (* Under [(include_subdirs qualified)] the unit's source lives
             deeper than the stanza directory; the leaf convention alone
             guessed [lib/read_file.ml] and skipped missing-source (40
             units on one real tree). The proximity-scoped index pairs it;
             a same-basename source in a sibling stanza's subtree does not
             steal it. *)
          let dir, write = craft () in
          write "lib/dune" "(library (name inv))\n";
          write "lib/fs/read_file.ml" "";
          write "other/read_file.ml" "";
          write "_build/default/lib/.inv.objs/byte/inv__Fs__Read_file.cmt" "";
          let r = dune_roster dir in
          ignore (entry_for r "lib/fs/read_file.ml"));
      test "a built pp source rides its entry" (fun () ->
          let dir, write = craft () in
          write "lib/dune" "(library (name inv))\n";
          write "lib/store.ml" "";
          write "_build/default/lib/.inv.objs/byte/inv__Store.cmt" "";
          write "_build/default/lib/store.pp.ml" "";
          let r = dune_roster dir in
          equal (option string) (Some "_build/default/lib/store.pp.ml")
            (Roster.Entry.preprocessed_source (entry_for r "lib/store.ml")));
      test "the compile directory is the context root" (fun () ->
          let dir, write = craft () in
          write "lib/dune" "(library (name inv))\n";
          write "lib/store.ml" "";
          write "_build/default/lib/.inv.objs/byte/inv__Store.cmt" "";
          let r = dune_roster dir in
          equal string "_build/default" (Roster.compile_dir r));
      test "context_root is the innermost build context of a path" (fun () ->
          let cr = Dune.context_root in
          equal (option string) (Some "/w/_build/default")
            (cr "/w/_build/default/lib/.a.objs/byte/a.cmt");
          equal (option string) (Some "/w/_build/default/t/_build/default")
            (cr "/w/_build/default/t/_build/default/lib/a.cmt");
          equal (option string) (Some "/w/_build/.sandbox/0f1e/default")
            (cr "/w/_build/.sandbox/0f1e/default/lib/a.cmt");
          equal (option string) None (cr "/w/lib/a.cmt");
          equal (option string) None (cr "/w/_build/default");
          is_true ~msg:"a relative path is taken from the working directory"
            (cr "_build/default/a.cmt"
            = Some (Filename.concat (Sys.getcwd ()) "_build/default")));
      test "is deterministic across runs" (fun () ->
          let dir, write = craft () in
          write "lib/dune" "(library (name inv))\n";
          write "lib/a.ml" "";
          write "lib/b.ml" "";
          write "_build/default/lib/.inv.objs/byte/inv__A.cmt" "";
          write "_build/default/lib/.inv.objs/byte/inv__B.cmt" "";
          let s r = List.map Roster.Entry.source (Roster.entries r) in
          equal (list string) (s (dune_roster dir)) (s (dune_roster dir)));
    ]

let () = run "litany_adapter" [ dune_tests ] |> exit
