Dead code (RFC 0002, section 8): one finding per dead value declaration,
by forward reachability from the roots, with uses read from the typed
tree. Each case below is a real nested dune project, built by litany.

  $ unset GITHUB_ACTIONS

A functor instance's members are not the unit's declarations: their
locations are the functor's, in the standard library, so they are never
candidates. Only size, which nothing uses, is dead.

  $ mkdir functor && cd functor
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ cat > dune <<'EOP'
  > (library (name flib) (wrapped false) (modules sets))
  > (executable (name fmain) (modules fmain) (libraries flib))
  > EOP
  $ cat > sets.ml <<'EOP'
  > module SM = Map.Make (String)
  > let size m = SM.cardinal m
  > EOP
  $ cat > fmain.ml <<'EOP'
  > let () = print_int 0
  > EOP
  $ cat > litany <<'EOP'
  > (lint
  >  (closed-world true))
  > EOP
  $ env -u INSIDE_DUNE litany check --select unused-export,dead-code > page
  [1]
  $ grep -c '^File "map.mli"' page
  0
  [1]
  $ grep -A4 '^File "sets.ml"' page
  File "sets.ml", line 2, characters 4-8:
  2 | let size m = SM.cardinal m
          ^^^^
  Warning 0 [dead-code]: size is unused
  
  $ tail -1 page
  2 rules selected · 2 of 2 units judged · 1 finding
  $ cd ..

One qualified use of a unit names one declaration, not the whole unit:
spare is dead although Alpha.used is used.

  $ mkdir qualified && cd qualified
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ cat > dune <<'EOP'
  > (library (name qlib) (wrapped false) (modules alpha))
  > (executable (name qmain) (modules qmain) (libraries qlib))
  > EOP
  $ cat > alpha.ml <<'EOP'
  > let used x = x + 1
  > let spare = 5
  > EOP
  $ cat > qmain.ml <<'EOP'
  > let () = print_int (Alpha.used 3)
  > EOP
  $ cat > litany <<'EOP'
  > (lint
  >  (closed-world true))
  > EOP
  $ env -u INSIDE_DUNE litany check --select unused-export,dead-code
  File "alpha.ml", line 2, characters 4-9:
  2 | let spare = 5
          ^^^^^
  Warning 0 [dead-code]: spare is unused
  
  2 rules selected · 2 of 2 units judged · 1 finding
  [1]
  $ cd ..

A use written by a rewriter is a use: the rewriter below expands
[%call f] to f () with every location ghost, so the compiler's
occurrence table omits it, and the typed tree does not. Every value is
used, local only inside its own unit.

  $ mkdir ghost && cd ghost
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ mkdir ppx
  $ cat > ppx/dune <<'EOP'
  > (executable (name call) (libraries compiler-libs.common))
  > EOP
  $ cat > ppx/call.ml <<'EOP'
  > let ghost (l : Location.t) = { l with loc_ghost = true }
  > let expr mapper (e : Parsetree.expression) =
  >   match e.pexp_desc with
  >   | Pexp_extension ({ txt = "call"; _ }, PStr [ { pstr_desc = Pstr_eval (f, _); _ } ]) ->
  >       let loc = ghost e.pexp_loc in
  >       let f =
  >         match f.pexp_desc with
  >         | Pexp_ident lid -> Ast_helper.Exp.ident ~loc { lid with loc = ghost lid.loc }
  >         | _ -> f
  >       in
  >       let unit = Ast_helper.Exp.construct ~loc { txt = Longident.Lident "()"; loc } None in
  >       Ast_helper.Exp.apply ~loc f [ (Asttypes.Nolabel, unit) ]
  >   | _ -> Ast_mapper.default_mapper.expr mapper e
  > let () =
  >   let file = Sys.argv.(1) in
  >   let lexbuf = Lexing.from_channel (open_in_bin file) in
  >   Location.init lexbuf file;
  >   let mapper = { Ast_mapper.default_mapper with expr } in
  >   let str = mapper.structure mapper (Parse.implementation lexbuf) in
  >   set_binary_mode_out stdout true;
  >   output_string stdout Config.ast_impl_magic_number;
  >   output_value stdout file;
  >   output_value stdout str
  > EOP
  $ cat > dune <<'EOP'
  > (library (name glib) (wrapped false) (modules hidden)
  >  (preprocess (action (run %{exe:ppx/call.exe} %{input-file}))))
  > (executable (name gmain) (modules gmain) (libraries glib)
  >  (preprocess (action (run %{exe:ppx/call.exe} %{input-file}))))
  > EOP
  $ cat > hidden.ml <<'EOP'
  > let reached () = 1
  > let local () = 2
  > let caller () = [%call local]
  > EOP
  $ cat > gmain.ml <<'EOP'
  > let () = print_int ([%call Hidden.reached] + [%call Hidden.caller])
  > EOP
  $ cat > litany <<'EOP'
  > (lint
  >  (closed-world true))
  > EOP
  $ env -u INSIDE_DUNE litany check --select unused-export,dead-code
  File "hidden.ml", line 2, characters 4-9:
  2 | let local () = 2
          ^^^^^
  Warning 0 [unused-export]: local is exported but never used by another unit in this workspace
  
  2 rules selected · 3 of 3 units judged · 1 finding
  [1]
  $ cd ..

Two executables each made of a main.ml and a util.ml share the
compilation unit names Dune__exe__Main and Dune__exe__Util; a unit is its
object directory and its name, so all four are judged, each on its own:
each util's unused value is dead, and neither main's use keeps the other
util's value of the same name alive.

  $ mkdir dup && cd dup
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ mkdir bin tools
  $ cat > bin/dune <<'EOP'
  > (executable (name main))
  > EOP
  $ cat > bin/util.ml <<'EOP'
  > let first () = "a"
  > let second () = "b"
  > EOP
  $ cat > bin/main.ml <<'EOP'
  > let () = print_string (Util.first ())
  > EOP
  $ cat > tools/dune <<'EOP'
  > (executable (name main))
  > EOP
  $ cat > tools/util.ml <<'EOP'
  > let first () = "c"
  > let second () = "d"
  > EOP
  $ cat > tools/main.ml <<'EOP'
  > let () = print_string (Util.second ())
  > EOP
  $ env -u INSIDE_DUNE litany check --select unused-export,dead-code --explain-withheld
  File "bin/util.ml", line 2, characters 4-10:
  2 | let second () = "b"
          ^^^^^^
  Warning 0 [dead-code]: second is unused
    
  File "tools/util.ml", line 1, characters 4-9:
  1 | let first () = "c"
          ^^^^^
  Warning 0 [dead-code]: first is unused
  
  2 rules selected · 4 of 4 units judged · 2 findings
  withheld: nothing — dead-code, unused-export ran over the complete universe
  [1]
  $ cd ..

An allow for dead-code roots its declaration in either file: on the .ml
binding of a unit with an interface, and on the .mli value description.
What a rooted declaration uses stays alive. The allow names dead-code
alone, so it does not exempt the declaration from unused-export.

  $ mkdir allow && cd allow
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ cat > dune <<'EOP'
  > (library (name alib) (wrapped false))
  > EOP
  $ cat > util.ml <<'EOP'
  > let twice x = x * 2
  > let thrice x = x * 3
  > EOP
  $ cat > hooks.mli <<'EOP'
  > val in_ml : int -> int
  > val in_mli : int -> int [@@litany.allow "dead-code: called by a debugger"]
  > EOP
  $ cat > hooks.ml <<'EOP'
  > let in_ml x = Util.twice x [@@litany.allow "dead-code: called by a debugger"]
  > let in_mli x = Util.thrice x
  > EOP
  $ cat > litany <<'EOP'
  > (lint
  >  (closed-world true))
  > EOP
  $ env -u INSIDE_DUNE litany check --select unused-export,dead-code
  File "hooks.mli", line 1, characters 0-22:
  1 | val in_ml : int -> int
      ^^^^^^^^^^^^^^^^^^^^^^
  Warning 0 [unused-export]: in_ml is exported but never used by another unit in this workspace
    
  File "hooks.mli", line 2, characters 0-74:
  2 | val in_mli : int -> int [@@litany.allow "dead-code: called by a debugger"]
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Warning 0 [unused-export]: in_mli is exported but never used by another unit in this workspace
  
  2 rules selected · 2 of 2 units judged · 2 findings
  [1]
  $ cd ..

An inclusion check uses the definitions it requires, by the declaration
that holds it: packing M as S in packed keeps M.f alive exactly as long
as packed, and packing N at module level keeps N.f alive. M.g and N.g
are required by nothing.

  $ mkdir require && cd require
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ cat > dune <<'EOP'
  > (library (name rlib) (wrapped false))
  > EOP
  $ cat > sigs.ml <<'EOP'
  > module type S = sig val f : int -> int end
  > EOP
  $ cat > impl.ml <<'EOP'
  > module M = struct let f x = x + 1 let g x = x end
  > let packed () = (module M : Sigs.S)
  > module N = struct let f x = x + 2 let g x = x end
  > let () = ignore (module N : Sigs.S)
  > EOP
  $ cat > litany <<'EOP'
  > (lint
  >  (closed-world true))
  > EOP
  $ env -u INSIDE_DUNE litany check --select unused-export,dead-code
  File "impl.ml", line 1, characters 22-23:
  1 | module M = struct let f x = x + 1 let g x = x end
                            ^
  Warning 0 [dead-code]: M.f is used only by unused code (packed)
    
  File "impl.ml", line 1, characters 38-39:
  1 | module M = struct let f x = x + 1 let g x = x end
                                            ^
  Warning 0 [dead-code]: M.g is unused
    
  File "impl.ml", line 2, characters 4-10:
  2 | let packed () = (module M : Sigs.S)
          ^^^^^^
  Warning 0 [dead-code]: packed is unused
    
  File "impl.ml", line 3, characters 22-23:
  3 | module N = struct let f x = x + 2 let g x = x end
                            ^
  Warning 0 [unused-export]: N.f is exported but never used by another unit in this workspace
    
  File "impl.ml", line 3, characters 38-39:
  3 | module N = struct let f x = x + 2 let g x = x end
                                            ^
  Warning 0 [dead-code]: N.g is unused
  
  2 rules selected · 2 of 2 units judged · 5 findings
  [1]
  $ cd ..
