(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Windtrap
module Roster = Litany.Roster

let entry = Testable.make ~pp:Roster.Entry.pp ~equal:( = )

let full ?(library = "lib") ?(kind = Roster.Library) source =
  Roster.Entry.v ~source ~cmt:(source ^ ".cmt") ~library ~kind ()

let entries =
  group "Entry"
    [
      test "an entry naming no artifact constructs; admission skips it"
        (fun () ->
          (* The skip taxonomy already owns this state —
             [Litany.Unit.load] returns [Missing_artifact] for it. *)
          let e = Roster.Entry.v ~source:"a.ml" () in
          equal (option string) None (Roster.Entry.cmt e);
          equal (option string) None (Roster.Entry.cmti e));
      test "cmt alone is enough" (fun () ->
          let e = Roster.Entry.v ~source:"a.ml" ~cmt:"a.cmt" () in
          equal (option string) (Some "a.cmt") (Roster.Entry.cmt e);
          equal (option string) None (Roster.Entry.cmti e));
      test "cmti alone is enough" (fun () ->
          let e = Roster.Entry.v ~source:"a.ml" ~cmti:"a.cmti" () in
          equal (option string) None (Roster.Entry.cmt e);
          equal (option string) (Some "a.cmti") (Roster.Entry.cmti e));
      test "paths are kept verbatim" (fun () ->
          let e = Roster.Entry.v ~source:"lib/a.ml" ~cmt:"_build/x/a.cmt" () in
          equal (option string) (Some "lib/a.ml") (Roster.Entry.source e);
          equal (option string) (Some "_build/x/a.cmt") (Roster.Entry.cmt e));
      test "an entry is named by its source, else its artifact" (fun () ->
          equal string "lib/a.ml"
            (Roster.Entry.name
               (Roster.Entry.v ~source:"lib/a.ml" ~cmt:"a.cmt" ()));
          equal string "a.cmt"
            (Roster.Entry.name (Roster.Entry.v ~cmt:"a.cmt" ()));
          equal string "a.cmti"
            (Roster.Entry.name (Roster.Entry.v ~cmti:"a.cmti" ())));
      test "a cmti without a cmt is an interface-only module" (fun () ->
          is_true
            (Roster.Entry.interface_only (Roster.Entry.v ~cmti:"a.cmti" ()));
          is_true
            (Roster.Entry.interface_only
               (Roster.Entry.v ~source:"a.mli" ~cmti:"a.cmti" ()));
          is_false
            (Roster.Entry.interface_only
               (Roster.Entry.v ~source:"a.ml" ~cmti:"a.cmti" ()));
          is_false
            (Roster.Entry.interface_only
               (Roster.Entry.v ~cmt:"a.cmt" ~cmti:"a.cmti" ())));
      test "metadata defaults to absent" (fun () ->
          let e = Roster.Entry.v ~source:"a.ml" ~cmt:"a.cmt" () in
          equal (option string) None (Roster.Entry.library e);
          is_true (Roster.Entry.kind e = None));
      test "metadata is recorded when given" (fun () ->
          let e =
            Roster.Entry.v ~source:"a.ml" ~cmt:"a.cmt" ~library:"mylib"
              ~kind:Roster.Executable ()
          in
          equal (option string) (Some "mylib") (Roster.Entry.library e);
          is_true (Roster.Entry.kind e = Some Roster.Executable));
      test "an absent kind is read from dune's object directory" (fun () ->
          let kind ?cmt ?cmti () =
            Roster.Entry.kind (Roster.Entry.v ~source:"a.ml" ?cmt ?cmti ())
          in
          is_true ~msg:".objs is a library"
            (kind ~cmt:"_build/default/lib/.mylib.objs/byte/mylib__A.cmt" ()
            = Some Roster.Library);
          is_true ~msg:".eobjs is the executable family"
            (kind ~cmt:"_build/default/bin/.main.eobjs/byte/dune__exe__A.cmt" ()
            = Some Roster.Executable);
          is_true ~msg:"the cmti answers when there is no cmt"
            (kind ~cmti:"_build/default/lib/.mylib.objs/byte/mylib__A.cmti" ()
            = Some Roster.Library);
          is_true ~msg:"no object directory, no kind"
            (kind ~cmt:"store/a.cmt" () = None));
      test "a declared kind wins and is what the entry records" (fun () ->
          let e =
            Roster.Entry.v ~source:"a.ml"
              ~cmt:"_build/default/lib/.mylib.objs/byte/mylib__A.cmt"
              ~kind:Roster.Test ()
          in
          is_true (Roster.Entry.kind e = Some Roster.Test);
          is_true (Roster.Entry.declared_kind e = Some Roster.Test);
          let bare =
            Roster.Entry.v ~source:"a.ml"
              ~cmt:"_build/default/lib/.mylib.objs/byte/mylib__A.cmt" ()
          in
          is_true (Roster.Entry.declared_kind bare = None));
    ]

let rosters =
  group "roster"
    [
      test "defaults: not vouched; the lane vouches" (fun () ->
          let r = Roster.v ~compile_dir:"." [ full "a.ml" ] in
          is_false (Roster.vouched r);
          is_true (Roster.vouched (Roster.with_vouched true r)));
      test "entries keep the adapter's order" (fun () ->
          let e1 = full "a.ml" and e2 = full "b.ml" and e3 = full "c.ml" in
          equal (list entry) [ e1; e2; e3 ]
            (Roster.entries (Roster.v ~compile_dir:"." [ e1; e2; e3 ])));
      test "the compile directory is kept verbatim" (fun () ->
          let r = Roster.v ~compile_dir:"_build/default" [ full "a.ml" ] in
          equal string "_build/default" (Roster.compile_dir r));
    ]

let capability =
  group "project_capable"
    [
      test "vouched with full metadata is capable" (fun () ->
          is_true
            (Roster.project_capable
               (Roster.v ~vouched:true ~compile_dir:"."
                  [ full "a.ml"; full "b.ml" ])));
      test "a roster nothing vouches for is never capable" (fun () ->
          is_false
            (Roster.project_capable
               (Roster.v ~vouched:false ~compile_dir:"." [ full "a.ml" ])));
      test "a subtree's roster is never capable" (fun () ->
          is_false
            (Roster.project_capable
               (Roster.v ~vouched:true ~scope:"lib" ~compile_dir:"."
                  [ full "a.ml" ])));
      test "one entry without a library breaks capability" (fun () ->
          let bare =
            Roster.Entry.v ~source:"b.ml" ~cmt:"b.cmt" ~kind:Roster.Test ()
          in
          is_false
            (Roster.project_capable
               (Roster.v ~vouched:true ~compile_dir:"." [ full "a.ml"; bare ])));
      test "one entry without a kind breaks capability" (fun () ->
          let bare =
            Roster.Entry.v ~source:"b.ml" ~cmt:"b.cmt" ~library:"lib" ()
          in
          is_false
            (Roster.project_capable
               (Roster.v ~vouched:true ~compile_dir:"." [ full "a.ml"; bare ])));
      test "an entry with no stated source is capable" (fun () ->
          (* The dune roster states none: the artifact names its input. *)
          let e =
            Roster.Entry.v ~cmt:"_build/default/.l.objs/byte/l__A.cmt"
              ~library:"l" ~kind:Roster.Library ()
          in
          is_true
            (Roster.project_capable
               (Roster.v ~vouched:true ~compile_dir:"." [ e ])));
    ]

let () = run "litany_roster" [ entries; rosters; capability ] |> exit
