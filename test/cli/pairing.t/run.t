Pairing from the artifact: a unit's compiler input is the path its
artifact records, and its origin — where findings anchor and fixes
write — follows from that path alone. A copy_files# copy pairs with the
file of its own name its header names; a plain copy
and a rule's output name no origin: they are generated, facts only, and
no finding lands at a _build path.

(Under a GitHub Actions job litany check auto-selects the github report
format; this cram pins the text page, so the selector is unset for the
whole session.)

  $ unset GITHUB_ACTIONS

  $ mkdir -p proj/src proj/lib proj/psrc proj/plain proj/gen && cd proj
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ cat > src/helper.ml <<'EOP'
  > let ok = 1
  > let is_empty xs = List.length xs = 0
  > EOP
  $ cat > lib/dune <<'EOP'
  > (library (name copied))
  > (copy_files# (files ../src/*.ml))
  > EOP
  $ cat > psrc/other.ml <<'EOP'
  > let drained xs = List.length xs = 0
  > EOP
  $ cat > plain/dune <<'EOP'
  > (library (name plaincopy))
  > (copy_files (files ../psrc/*.ml))
  > EOP
  $ cat > gen/dune <<'EOP'
  > (library (name genlib))
  > (rule
  >  (targets made.ml)
  >  (action (with-stdout-to made.ml (echo "let empty xs = List.length xs = 0\n"))))
  > EOP

The listing: the copy_files# unit is src/helper.ml, copied; the plain
copy of psrc/other.ml and the rule's made.ml are generated, under their
build-tree paths — nothing about their bytes says where they came from.

  $ env -u INSIDE_DUNE litany check --list-units
  unit _build/default/gen/genlib.ml-gen (direct, generated: path ends in .ml-gen)
  unit _build/default/gen/made.ml (direct, generated: no source file pairs with it)
  unit _build/default/lib/copied.ml-gen (direct, generated: path ends in .ml-gen)
  unit _build/default/plain/other.ml (direct, generated: no source file pairs with it)
  unit _build/default/plain/plaincopy.ml-gen (direct, generated: path ends in .ml-gen)
  unit src/helper.ml (copied)
  summary: 6 entries, 6 admitted, 0 skipped
  roster: complete

dune's copy starts with the directive line that names its origin; the
rest is the origin's bytes.

  $ head -1 _build/default/lib/helper.ml
  # 1 "src/helper.ml"

The copied unit is judged and its finding anchors in the origin, at the
origin's own line and columns (the directive line is not counted). The
same mistake in the plain copy and in the rule's output is not reported:
generated units are facts only.

  $ env -u INSIDE_DUNE litany check
  File "src/helper.ml", line 2, characters 18-36:
  2 | let is_empty xs = List.length xs = 0
                        ^^^^^^^^^^^^^^^^^^
  Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
    fix (safe): xs = []
  
  28 rules selected · 6 of 6 units judged · 1 finding (1 fixable — run `litany check --fix`) · 5 facts-only
  [1]

The fix writes to the origin, and the rebuild copies it again.

  $ env -u INSIDE_DUNE litany check --fix
  fix src/helper.ml: 1 applied
  pass 1: 1 fix applied (1 file)
  pass 2 (rebuild + re-lint): clean
  28 rules selected · 6 of 6 units judged · 0 findings · 1 fix applied · 5 facts-only
  $ cat src/helper.ml
  let ok = 1
  let is_empty xs = xs = []

An export of the copied unit anchors in the origin too: the type-level
locations the export rows read are shifted with the tree. In a closed
world an unwrapped library's unit that nothing references has unused
exports, reported at their origin lines.

  $ cat > lib/dune <<'EOP'
  > (library (name copied) (wrapped false))
  > (copy_files# (files ../src/*.ml))
  > EOP
  $ cat > litany <<'EOP'
  > (lint
  >  (closed-world true))
  > EOP
  $ env -u INSIDE_DUNE litany check --select unused-export
  File "src/helper.ml", line 1, characters 4-6:
  1 | let ok = 1
          ^^
  Warning 0 [unused-export]: ok is exported but never used by another unit in this workspace
    
  File "src/helper.ml", line 2, characters 4-12:
  2 | let is_empty xs = xs = []
          ^^^^^^^^
  Warning 0 [unused-export]: is_empty is exported but never used by another unit in this workspace
  
  1 rule selected · 5 of 5 units judged · 2 findings · 4 facts-only
  [1]
  $ rm litany
  $ cat > lib/dune <<'EOP'
  > (library (name copied))
  > (copy_files# (files ../src/*.ml))
  > EOP

An ocamllex output carries line directives too, but they name
lexer.mll, not a file of the output's own name: the unit is generated,
not a copy.

  $ mkdir lex
  $ cat > lex/dune <<'EOP'
  > (library (name lexlib))
  > (ocamllex lexer)
  > EOP
  $ cat > lex/lexer.mll <<'EOP'
  > rule token = parse
  >   | eof { 0 }
  >   | _ { token lexbuf }
  > EOP
  $ env -u INSIDE_DUNE litany check --list-units
  unit _build/default/gen/genlib.ml-gen (direct, generated: path ends in .ml-gen)
  unit _build/default/gen/made.ml (direct, generated: no source file pairs with it)
  unit _build/default/lex/lexer.ml (direct, generated: line directive names lexer.mll)
  unit _build/default/lex/lexlib.ml-gen (direct, generated: path ends in .ml-gen)
  unit _build/default/lib/copied.ml-gen (direct, generated: path ends in .ml-gen)
  unit _build/default/plain/other.ml (direct, generated: no source file pairs with it)
  unit _build/default/plain/plaincopy.ml-gen (direct, generated: path ends in .ml-gen)
  unit src/helper.ml (copied)
  summary: 8 entries, 8 admitted, 0 skipped
  roster: complete
  $ grep -m1 '^# ' _build/default/lex/lexer.ml
  # 2 "lex/lexer.mll"

An origin edited after the build: the copy no longer holds its bytes,
so the unit is stale — not judged, and the run is not clean.

  $ echo 'let more = 2' >> src/helper.ml
  $ env -u INSIDE_DUNE litany check --built
  File "src/helper.ml", line 1:
  Warning 0 [not-judged]: stale — the source changed since the compiler read it [stale]
    Hint: build, then check again
  
  28 rules selected · 7 of 8 units judged · 0 findings · 1 not judged (stale 1) · 7 facts-only
  [1]
