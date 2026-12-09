The dune lane pins dune's root to the directory litany was pointed at
(--root . with the child's cwd there): without it, dune root-walks upward
and a workspace nested under another dune project resolves to the outer
one, dying on "Don't know about directory" — litany's --root promise
silently broken. A shim dune on PATH records the argv litany
spawns; the build — the one dune subprocess — must carry --root.

  $ mkdir shim proj
  $ cat > shim/dune <<'SH'
  > #!/bin/sh
  > echo "$@" >> "$ARGLOG"
  > echo shim-refused >&2
  > exit 1
  > SH
  $ chmod +x shim/dune

The build spawn (the shim's failure is an ordinary failed build: its
captured output is shown, nothing was built so nothing is judged, and
the page says why — exit 1, never a refusal):

  $ ARGLOG=$PWD/args.log PATH=$PWD/shim:$PATH env -u INSIDE_DUNE litany check --root proj
  shim-refused
  Warning 0 [not-judged]: the build failed — its output is on standard error; units it did not compile are not judged and project rules did not run [build-failed]
    Hint: fix the build, then check again
  
  28 rules selected · 0 of 0 units judged · build failed · 0 findings
  [1]

--no-build spawns nothing at all: the roster is read straight from the
build tree, so a never-built project is an honest refusal — silence must
not read as cleanliness — and the shim records no second argv:

  $ ARGLOG=$PWD/args.log PATH=$PWD/shim:$PATH env -u INSIDE_DUNE litany check --root proj --no-build
  litany: no build tree at _build/default: litany reads the default context's artifacts. Build first (or drop --no-build); a workspace that renames its default context is not supported.
  [2]

The one argv carried --root:

  $ cat args.log
  build --root . @check

--root admits the same units from any working directory: the run from
the parent and the run from inside the project read the same tree and
print the same page (paths stay relative to the project root).

  $ mkdir real && cd real
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ cat > dune <<'EOP'
  > (library (name rootlib))
  > EOP
  $ cat > length.ml <<'EOP'
  > let is_empty xs = List.length xs = 0
  > EOP
  $ env -u INSIDE_DUNE litany check > ../inside.out; echo "exit=$?"
  exit=1
  $ cd ..
  $ env -u INSIDE_DUNE litany check --root real > outside.out; echo "exit=$?"
  exit=1
  $ env -u INSIDE_DUNE litany check --root real --no-build > nobuild.out; echo "exit=$?"
  exit=1
  $ cmp inside.out outside.out && cmp inside.out nobuild.out && grep "rules selected" outside.out
  28 rules selected · 2 of 2 units judged · 1 finding (1 fixable — run `litany check --fix`) · 1 facts-only
