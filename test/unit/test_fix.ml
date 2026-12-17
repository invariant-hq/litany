(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Windtrap
module Fix = Litany.Fix
module Span = Litany.Span

let pos cnum =
  { Lexing.pos_fname = "a.ml"; pos_lnum = 1; pos_bol = 0; pos_cnum = cnum }

let loc start stop =
  { Location.loc_start = pos start; loc_end = pos stop; loc_ghost = false }

let edit ?(text = "x") start stop = { Fix.span = Span.v ~start ~stop; text }
let spans f = List.map (fun (e : Fix.edit) -> e.span) (Fix.edits f)
let span_t = Testable.make ~pp:Span.pp ~equal:Span.equal

let construction =
  group "construction"
    [
      test "v rejects an empty edit list" (fun () ->
          raises_match (Exn.invalid_arg ~sub:"no edits") (fun () ->
              Fix.v Fix.Unsafe ~title:"t" []));
      test "v rejects overlapping edits" (fun () ->
          raises_match (Exn.invalid_arg ~sub:"overlap") (fun () ->
              Fix.v Fix.Unsafe ~title:"t" [ edit 0 5; edit 3 8 ]));
      test "v rejects overlap hidden behind an interleaved empty edit"
        (fun () ->
          (* Sorted order puts [5;5) between [0;10) and [6;8); a naive
             adjacent-pair check would miss the outer overlap. *)
          raises_match (Exn.invalid_arg ~sub:"overlap") (fun () ->
              Fix.v Fix.Unsafe ~title:"t"
                [ edit 0 10; edit ~text:"" 5 5; edit 6 8 ]));
      test "v rejects an insertion strictly inside a replaced range" (fun () ->
          (* The conflict relation the applier's plan enforces — accepted
             here, the fix would die at apply time as a fixer bug instead
             of failing at construction where the programmer error is. *)
          raises_match (Exn.invalid_arg ~sub:"conflicting") (fun () ->
              Fix.v Fix.Unsafe ~title:"t" [ edit 0 10; edit ~text:"i" 5 5 ]));
      test "v accepts adjacent edits — half-open spans do not overlap"
        (fun () ->
          equal (list span_t)
            [ Span.v ~start:0 ~stop:3; Span.v ~start:3 ~stop:6 ]
            (spans (Fix.v Fix.Unsafe ~title:"t" [ edit 0 3; edit 3 6 ])));
      test "v accepts two insertions at the same point" (fun () ->
          equal int 2
            (List.length
               (Fix.edits
                  (Fix.v Fix.Unsafe ~title:"t"
                     [ edit ~text:"a" 4 4; edit ~text:"b" 4 4 ]))));
      test "v sorts edits by span" (fun () ->
          equal (list span_t)
            [ Span.v ~start:1 ~stop:2; Span.v ~start:5 ~stop:9 ]
            (spans (Fix.v Fix.Unsafe ~title:"t" [ edit 5 9; edit 1 2 ])));
      test "v records the title" (fun () ->
          equal string "compare with []"
            (Fix.title (Fix.v Fix.Unsafe ~title:"compare with []" [ edit 0 1 ])));
    ]

let pieces f =
  match Fix.pieces f with Some (_, ps) -> ps | None -> fail "not pieces"

let constructors =
  group "location constructors"
    [
      test "safe is Safe, pieces until the engine proves it" (fun () ->
          let f = Fix.safe (loc 3 9) [ Fix.tok "if " ] ~title:"t" in
          is_true (Fix.applicability f = Fix.Safe);
          equal int 1 (List.length (pieces f));
          raises_match (Exn.invalid_arg ~sub:"not proven") (fun () ->
              Fix.edits f);
          let p = Fix.proven f "if c" in
          equal (list span_t) [ Span.v ~start:3 ~stop:9 ] (spans p);
          equal (option string) (Some "if c") (Fix.replacement p);
          is_true (Fix.pieces p = None));
      test "delete is a Safe fix of no pieces" (fun () ->
          let f = Fix.delete (loc 3 9) ~title:"t" in
          is_true (Fix.applicability f = Fix.Safe);
          equal int 0 (List.length (pieces f)));
      test "unsafe is Unsafe text" (fun () ->
          let f = Fix.unsafe (loc 0 1) "x" ~title:"t" in
          is_true (Fix.applicability f = Fix.Unsafe);
          equal (option string) (Some "x") (Fix.replacement f));
      test "downgrade makes a piece fix Unsafe" (fun () ->
          let f = Fix.downgrade (Fix.delete (loc 0 1) ~title:"t") in
          is_true (Fix.applicability f = Fix.Unsafe);
          is_true (Fix.pieces f <> None));
      test "safe raises on dummy positions" (fun () ->
          (* [Location.none] carries pos_cnum = -1: a rule fix built on a
             PPX-synthesized node is a rule failure, not a wrong edit. *)
          raises_match (Exn.invalid_arg ~sub:"negative") (fun () ->
              Fix.safe Location.none [] ~title:"t"));
      test "a zero-width location is an insertion point" (fun () ->
          let f = Fix.proven (Fix.safe (loc 7 7) [] ~title:"t") "\n" in
          is_true (Span.is_empty (List.hd (spans f))));
      test "replacement is None for several edits" (fun () ->
          equal (option string) None
            (Fix.replacement
               (Fix.v Fix.Unsafe ~title:"t" [ edit 0 1; edit 2 3 ])));
    ]

let tokens =
  group "tok"
    (List.map
       (fun s ->
         test (Printf.sprintf "admits %S" s) (fun () -> ignore (Fix.tok s)))
       [
         " ";
         "(";
         ")";
         " (fun ";
         " -> ";
         "let ";
         " in ";
         "if ";
         " then ";
         " else ";
         " ~default:";
         " ~prefix:";
         " ~";
         "3";
         "(-3)";
         " 1)";
         "\"s\"";
         "'c'";
         "[ ";
         " ]";
         "begin ";
         ";";
         ", ";
         " | ";
       ]
    @ List.map
        (fun s ->
          test (Printf.sprintf "refuses %S" s) (fun () ->
              raises_match (Exn.invalid_arg ~sub:"rebind") (fun () -> Fix.tok s)))
        [
          " = ";
          "&&";
          " || ";
          "not";
          "[]";
          "[ ]";
          "()";
          "( )";
          "::";
          "true";
          "false";
          "x";
          "Option";
          " + ";
          "-3";
          " mod ";
          " or ";
          ".(";
          "!";
          ":=";
          "@";
          "^";
          "<>";
          "begin end";
          "~x";
          "|>";
          "(*";
        ])

let names =
  group "value"
    [
      test "value rejects a malformed name" (fun () ->
          raises_match (Exn.invalid_arg ~sub:"Fix.value") (fun () ->
              Fix.value "map"));
      test "value records the name for the audit" (fun () ->
          ignore (Fix.value "Stdlib.Option.map");
          is_true
            (List.exists
               (fun n -> Litany.Naming.Name.to_string n = "Stdlib.Option.map")
               (Fix.names ())));
    ]

let () =
  Windtrap.run "litany_fix" [ construction; constructors; tokens; names ]
  |> exit
