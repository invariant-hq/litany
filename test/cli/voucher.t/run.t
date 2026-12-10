The voucher: whether a run may rely on the build that made its artifacts.
A check that runs the build has it when the build exits 0; --built is the
caller's word; a unit file has it only with --built. Without it a
preprocessed unit is not judged (nothing local can check that its input
was made from the current source), project rules do not run, and the run
cannot be clean.

  $ mkdir proj && cd proj
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ cat > dune <<'EOP'
  > (library
  >  (name vlib)
  >  (modules plain pped)
  >  (preprocess (action (progn (echo "(* expanded *)\n") (run cat %{input-file})))))
  > (executable (name main) (modules main) (libraries vlib))
  > EOP
  $ cat > plain.ml <<'EOP'
  > let used x = x + 1
  > EOP
  $ cat > pped.ml <<'EOP'
  > let twice x = Plain.used (Plain.used x)
  > EOP
  $ cat > main.ml <<'EOP'
  > let () = print_int (Vlib.Pped.twice 1)
  > EOP

The default lane builds, the build exits 0, and that vouches: both
preprocessed units are judged, the project rules among the selection run,
and a run with nothing open is clean.

  $ env -u INSIDE_DUNE litany check --select all,nursery; echo "exit=$?"
  litany: rule "deep-nesting" is selected but not configured; it reports nothing without a (rule deep-nesting ...) form
  litany: rule "long-function" is selected but not configured; it reports nothing without a (rule long-function ...) form
  71 rules selected · 4 of 4 units judged · 0 findings · 1 facts-only
  exit=0

A unit file names artifacts and says nothing of the build. Read alone, it
is not vouched: the preprocessed units are not judged, with cause
unvouched, and the roster says why project rules cannot run.

  $ env -u INSIDE_DUNE litany units --save vlib.units
  $ env -u INSIDE_DUNE litany check --units vlib.units --list-units; echo "exit=$?"
  unit _build/default/vlib.ml-gen (direct, generated: path ends in .ml-gen)
  unit main.ml (direct)
  skip plain.ml (unvouched — compiled from a preprocessed input, and nothing vouches that the build made it from the current source)
  skip pped.ml (unvouched — compiled from a preprocessed input, and nothing vouches that the build made it from the current source)
  summary: 4 entries, 2 admitted, 2 skipped (unvouched 2)
  roster: not vouched (project rules unavailable)
  exit=1

The same run with rules: no finding is open, and still the exit is 1 —
the page says, in one line, that nothing vouches for the build, and the
project rules are withheld.

  $ env -u INSIDE_DUNE litany check --units vlib.units --select all,nursery --explain-withheld; echo "exit=$?"
  litany: rule "deep-nesting" is selected but not configured; it reports nothing without a (rule deep-nesting ...) form
  litany: rule "long-function" is selected but not configured; it reports nothing without a (rule long-function ...) form
  Warning 0 [not-judged]: 2 units: unvouched — compiled from a preprocessed input, and nothing vouches that the build made it from the current source [unvouched]
    plain.ml, pped.ml
    Hint: let litany check build, or pass --built after a build that succeeded
    
  Warning 0 [not-judged]: nothing vouches for the build that made these artifacts — preprocessed units and project rules need it, and the run cannot be clean without it [unvouched]
    Hint: let litany check build, or pass --built after a build that succeeded
  
  71 rules selected · 2 of 4 units judged · not vouched · 0 findings · 2 not judged (unvouched 2) · 2 rules withheld · 1 facts-only
  roster: not vouched (project rules unavailable)
  note _build/default/vlib.ml-gen: generated (path ends in .ml-gen) — facts-only
  withheld: project rules unavailable — the roster is not project-capable: the run is not vouched — nothing says the build succeeded
  exit=1

--built is the caller's word that the build succeeded: the same file, the
preprocessed units judged, the project rules run, exit 0.

  $ env -u INSIDE_DUNE litany check --units vlib.units --built --list-units; echo "exit=$?"
  unit _build/default/vlib.ml-gen (direct, generated: path ends in .ml-gen)
  unit main.ml (direct)
  unit plain.ml (derived)
  unit pped.ml (derived)
  summary: 4 entries, 4 admitted, 0 skipped
  roster: complete
  exit=0
  $ env -u INSIDE_DUNE litany check --units vlib.units --built --select all,nursery --explain-withheld; echo "exit=$?"
  litany: rule "deep-nesting" is selected but not configured; it reports nothing without a (rule deep-nesting ...) form
  litany: rule "long-function" is selected but not configured; it reports nothing without a (rule long-function ...) form
  71 rules selected · 4 of 4 units judged · 0 findings · 1 facts-only
  note _build/default/vlib.ml-gen: generated (path ends in .ml-gen) — facts-only
  withheld: nothing — dead-code, unused-export ran over the complete universe
  exit=0
