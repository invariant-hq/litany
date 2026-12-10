The verdict: exit 0 says every selected rule judged every unit litany was
asked about and no finding is open; exit 1 says not clean — a finding, or
something not judged; exit 2 says litany could not run. A real nested dune
project, built by litany itself (the default lane).

(Under a GitHub Actions job litany check auto-selects the github report
format; this cram pins the text page, so the selector is unset for the
whole session.)

  $ unset GITHUB_ACTIONS

  $ mkdir proj && cd proj
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ cat > dune <<'EOP'
  > (library (name vlib) (flags (:standard -w +32 -warn-error -a)))
  > EOP
  $ cat > good.ml <<'EOP'
  > let is_empty xs = List.length xs = 0
  > EOP
  $ cat > other.ml <<'EOP'
  > let ok = 1
  > let unused_thing = 2
  > EOP
  $ cat > other.mli <<'EOP'
  > val ok : int
  > EOP

The build's own output is captured: a build that succeeds prints nothing,
not even its warnings — the page is litany's alone.

  $ env -u INSIDE_DUNE litany check 2> err > page; echo "exit=$?"
  exit=1
  $ cat err
  $ grep "rules selected" page
  28 rules selected · 3 of 3 units judged · 1 finding (1 fixable — run `litany check --fix`) · 1 facts-only

Mid-edit, one file does not compile. litany does not refuse: dune's output
is shown on standard error, every unit that still admits is judged, the
unit that did not compile is named as not judged, the page says the build
failed, and the exit is 1.

  $ cat > other.ml <<'EOP'
  > let ok = undefined_value
  > EOP
  $ env -u INSIDE_DUNE litany check 2> err > page; echo "exit=$?"
  exit=1
  $ cat err
  File "other.ml", line 1, characters 9-24:
  1 | let ok = undefined_value
               ^^^^^^^^^^^^^^^
  Error: Unbound value undefined_value
  $ cat page
  File "good.ml", line 1, characters 18-36:
  1 | let is_empty xs = List.length xs = 0
                        ^^^^^^^^^^^^^^^^^^
  Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
    fix (safe): xs = []
    
  File "other.ml", line 1:
  Warning 0 [not-judged]: partial or packed artifact — no whole implementation to lint [partial-or-packed]
    Hint: make the unit compile, or point litany at the unpacked units
    
  Warning 0 [not-judged]: the build failed — its output is on standard error; units it did not compile are not judged and project rules did not run [build-failed]
    Hint: fix the build, then check again
  
  28 rules selected · 2 of 3 units judged · build failed · 1 finding (1 fixable — run `litany check --fix`) · 1 not judged (partial-or-packed 1) · 1 facts-only

The admission listing says the same: the build failed, the roster is not
complete, exit 1.

  $ env -u INSIDE_DUNE litany check --list-units 2>/dev/null; echo "exit=$?"
  unit _build/default/vlib.ml-gen (direct, generated: path ends in .ml-gen)
  unit good.ml (direct)
  skip other.ml (partial or packed artifact — no whole implementation to lint)
  summary: 3 entries, 2 admitted, 1 skipped (partial-or-packed 1)
  build: failed
  roster: not vouched (project rules unavailable)
  exit=1

--built reads the tree as it stands and takes the caller's word for the
build: no build ran, so none failed, but the unit that did not compile is
still not judged — exit 1.

  $ env -u INSIDE_DUNE litany check --built; echo "exit=$?"
  File "good.ml", line 1, characters 18-36:
  1 | let is_empty xs = List.length xs = 0
                        ^^^^^^^^^^^^^^^^^^
  Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
    fix (safe): xs = []
    
  File "other.ml", line 1:
  Warning 0 [not-judged]: partial or packed artifact — no whole implementation to lint [partial-or-packed]
    Hint: make the unit compile, or point litany at the unpacked units
  
  28 rules selected · 2 of 3 units judged · 1 finding (1 fixable — run `litany check --fix`) · 1 not judged (partial-or-packed 1) · 1 facts-only
  exit=1

A unit under a path the configuration ignores is not asked about: its skip
is counted apart and does not make the run unclean. (Narrowing the rule
set with --ignore is the caller's choice and does not either.)

  $ cat > litany <<'EOP'
  > (per-path
  >  (paths other.ml)
  >  (ignore all)
  >  (reason "work in progress"))
  > EOP
  $ env -u INSIDE_DUNE litany check --built --ignore needless-list-length; echo "exit=$?"
  27 rules selected · 2 of 2 units judged · 0 findings · 1 skipped in ignored paths · 1 facts-only
  exit=0
