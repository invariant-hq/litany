Owned bytes: a typed finding is kept only where the user's source has a
node whose head the typed node's corresponds to. A rewriter that gives
the code it generates a user's location, without marking it ghost, does
not make that code the user's.

(Under a GitHub Actions job litany check auto-selects the github report
format; this cram pins the text page, so the selector is unset for the
whole session.)

  $ unset GITHUB_ACTIONS

The rewriter: [%is_empty e] becomes List.length e = 0 at the extension's
own location, and a type declaration marked [@@gen] gains a
derived_is_empty with every location the declaration's. Neither ghosts
what it writes.

  $ mkdir proj && cd proj
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ mkdir gen
  $ cat > gen/dune <<'EOP'
  > (library
  >  (name gen)
  >  (kind ppx_rewriter)
  >  (libraries ppxlib)
  >  (preprocess (pps ppxlib.metaquot)))
  > EOP
  $ cat > gen/gen.ml <<'EOP'
  > open Ppxlib
  > 
  > let is_empty =
  >   Extension.V3.declare "is_empty" Extension.Context.expression
  >     Ast_pattern.(single_expr_payload __)
  >     (fun ~ctxt e ->
  >       let loc = Expansion_context.Extension.extension_point_loc ctxt in
  >       [%expr List.length [%e e] = 0])
  > 
  > let marked td =
  >   List.exists (fun a -> String.equal a.attr_name.txt "gen") td.ptype_attributes
  > 
  > let derive str =
  >   List.concat_map
  >     (fun item ->
  >       match item.pstr_desc with
  >       | Pstr_type (_, [ td ]) when marked td ->
  >           let loc = td.ptype_loc in
  >           [ item; [%stri let derived_is_empty xs = List.length xs = 0] ]
  >       | _ -> [ item ])
  >     str
  > 
  > let () =
  >   Driver.register_transformation "gen" ~impl:derive
  >     ~rules:[ Context_free.Rule.extension is_empty ]
  > EOP
  $ mkdir lib
  $ cat > lib/dune <<'EOP'
  > (library (name lib) (preprocess (pps gen)))
  > EOP
  $ cat > lib/lib.ml <<'EOP'
  > type t = { name : string; size : int } [@@gen]
  > 
  > let none xs = [%is_empty xs]
  > let nested ys = [%is_empty (if List.length ys = 0 then [] else ys)]
  > EOP

The generated comparisons stand on the extensions' spans and on the type
declaration's: no node there is an application, so none is the user's,
and each is dropped. The comparison written inside the second payload is
the user's, at its own span, and is kept.

  $ env -u INSIDE_DUNE litany check --select needless-list-length; echo "exit=$?"
  File "lib/lib.ml", line 4, characters 31-49:
  4 | let nested ys = [%is_empty (if List.length ys = 0 then [] else ys)]
                                     ^^^^^^^^^^^^^^^^^^
  Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
  
  1 rule selected · 2 of 2 units judged · 1 finding · 3 dropped
  exit=1

The same code written by hand is the user's, and both comparisons are
found.

  $ cat > lib/hand.ml <<'EOP'
  > type t = { name : string; size : int }
  > 
  > let derived_is_empty xs = List.length xs = 0
  > let none xs = List.length xs = 0
  > EOP
  $ env -u INSIDE_DUNE litany check --select needless-list-length; echo "exit=$?"
  File "lib/hand.ml", line 3, characters 26-44:
  3 | let derived_is_empty xs = List.length xs = 0
                                ^^^^^^^^^^^^^^^^^^
  Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
    
  File "lib/hand.ml", line 4, characters 14-32:
  4 | let none xs = List.length xs = 0
                    ^^^^^^^^^^^^^^^^^^
  Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
    
  File "lib/lib.ml", line 4, characters 31-49:
  4 | let nested ys = [%is_empty (if List.length ys = 0 then [] else ys)]
                                     ^^^^^^^^^^^^^^^^^^
  Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
  
  1 rule selected · 4 of 4 units judged · 3 findings · 1 facts-only · 3 dropped
  exit=1
