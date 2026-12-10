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

let entry_for r cmt =
  match
    List.find_opt (fun e -> Roster.Entry.cmt e = Some cmt) (Roster.entries r)
  with
  | Some e -> e
  | None ->
      failf "no entry for %s (have: %s)" cmt
        (String.concat ", " (List.map Roster.Entry.name (Roster.entries r)))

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
      test "the object directory names the unit's library and kind" (fun () ->
          let dir, write = craft () in
          write "_build/default/lib/.inv.objs/byte/inv__Store.cmt" "";
          write "_build/default/lib/.inv.objs/byte/inv__Store.cmti" "";
          write "_build/default/lib/.inv.objs/byte/inv.cmt" "";
          write "_build/default/bin/.main.eobjs/byte/dune__exe__Main.cmt" "";
          write "_build/default/test/.t.eobjs/byte/dune__exe__T.cmt" "";
          let r = dune_roster dir in
          let store =
            entry_for r "_build/default/lib/.inv.objs/byte/inv__Store.cmt"
          in
          equal (option string) (Some "inv") (Roster.Entry.library store);
          is_true (Roster.Entry.kind store = Some Roster.Library);
          equal (option string)
            (Some "_build/default/lib/.inv.objs/byte/inv__Store.cmti")
            (Roster.Entry.cmti store);
          (* The wrapped library's alias module stays. *)
          ignore (entry_for r "_build/default/lib/.inv.objs/byte/inv.cmt");
          (* Tests are programs: every executable-family stanza has an
             [.eobjs] directory. *)
          List.iter
            (fun (cmt, name) ->
              let e = entry_for r cmt in
              equal (option string) (Some name) (Roster.Entry.library e);
              is_true (Roster.Entry.kind e = Some Roster.Executable))
            [
              ("_build/default/bin/.main.eobjs/byte/dune__exe__Main.cmt", "main");
              ("_build/default/test/.t.eobjs/byte/dune__exe__T.cmt", "t");
            ]);
      test "no entry states a source: the artifact names its input" (fun () ->
          (* The [dune] file is never read and no source is looked up: a
             stanza file that does not parse changes nothing. *)
          let dir, write = craft () in
          write "lib/dune" "(library (name inv\n";
          write "lib/store.ml" "";
          write "_build/default/lib/.inv.objs/byte/inv__Store.cmt" "";
          write "_build/default/lib/store.pp.ml" "";
          let r = dune_roster dir in
          let e =
            entry_for r "_build/default/lib/.inv.objs/byte/inv__Store.cmt"
          in
          equal (option string) None (Roster.Entry.source e);
          equal (option string) None (Roster.Entry.interface_source e);
          equal (option string) (Some "inv") (Roster.Entry.library e));
      test "generated harness stanzas and the exe alias are excluded" (fun () ->
          (* The inline-tests runner mirrors a real stanza's sources under
             a generated dot-directory stanza. The per-stanza [dune__exe]
             alias collides by construction. *)
          let dir, write = craft () in
          write "_build/default/lib/.inv.objs/byte/inv__Store.cmt" "";
          write
            "_build/default/lib/.inv.inline-tests/.t.eobjs/byte/dune__exe__Main.cmt"
            "";
          write "_build/default/bin/.main.eobjs/byte/dune__exe.cmt" "";
          let r = dune_roster dir in
          equal (list string)
            [ "_build/default/lib/.inv.objs/byte/inv__Store.cmt" ]
            (List.filter_map Roster.Entry.cmt (Roster.entries r)));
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
          let s r = List.map Roster.Entry.name (Roster.entries r) in
          equal (list string) (s (dune_roster dir)) (s (dune_roster dir)));
    ]

let () = run "litany_adapter" [ dune_tests ] |> exit
