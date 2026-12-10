litany check --fix applies the kept findings' safe fixes after the report —
one pass, digest-verified against the admission-time witness, atomic write.
The summary drops the "run litany check --fix" remedy while --fix runs.

Cram commands run as a sandboxed dune action (INSIDE_DUNE set, cwd
inside _build/.sandbox). With an explicit roster (--units) --fix refuses
at this vantage: a direct write would land in the staged
copy and be discarded with the sandbox, and an explicit roster's paths
cannot ride dune's corrections flow (that pairing is the auto roster's
context mirror — the build-integration manual's lane). Pin the refusal
first: message, exit 2, file untouched.

(Under a GitHub Actions job litany check auto-selects the github report
format; this cram pins the text page, so the selector is unset for the
whole session.)

  $ unset GITHUB_ACTIONS

  $ cp -RL ../fixture proj && chmod -R u+w proj && cd proj
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ env -u INSIDE_DUNE dune build --root . @check 2>/dev/null

  $ litany units --save proj.units
  $ litany check --units proj.units --built --fix
  litany: refusing --fix: this action is sandboxed and the roster is explicit (--units), so fixes cannot ride dune's corrections — litany mirrors only the context it reads itself; drop the roster flag (with (corrections produce) in the rule, dune shows fixes as diffs and dune promote applies), or run litany check --fix outside dune
  [2]
  $ cat length.ml
  let is_empty xs = List.length xs = 0

The applying runs below simulate the user's shell with env -u INSIDE_DUNE
(litany treats any value as set, so INSIDE_DUNE= would not be an unset).

  $ env -u INSIDE_DUNE litany check --built --fix
  fix length.ml: 1 applied
  pass 1: 1 fix applied (1 file)
  1 fix applied — artifacts are now stale; rebuild and re-run to converge
  File "funcmp.ml", line 3, characters 13-24:
  3 | let broken = compare f g
                   ^^^^^^^^^^^
  Warning 0 [invalid-function-comparison]: structural comparison has a function operand
    
  File "length.ml", line 1, characters 18-36:
  1 | let is_empty xs = List.length xs = 0
                        ^^^^^^^^^^^^^^^^^^
  Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
    fix (safe): xs = []
    
  File "warnattr.ml", line 1, characters 0-17:
  1 | [@@@warning "-a"]
      ^^^^^^^^^^^^^^^^^
  Warning 0 [disable-all-warnings]: attribute disables all compiler warnings
  
  28 rules selected · 6 of 6 units judged · 3 findings (1 fixable) · 1 fix applied · 1 facts-only
  [1]
  $ cat length.ml
  let is_empty xs = xs = []

The artifact is now stale by construction — convergence spans builds (M6);
a plain re-run skips the fixed unit rather than lint bytes the compiler
never saw.

  $ env -u INSIDE_DUNE litany check --built 2>&1 | grep "rules selected"
  28 rules selected · 5 of 6 units judged · 2 findings · 1 not judged (stale 1) · 1 facts-only

Byte-determinism: two fresh copies fix to identical bytes with identical
pages.

  $ cd .. && cp -RL ../fixture proj2 && chmod -R u+w proj2 && cp -RL ../fixture proj3 && chmod -R u+w proj3
  $ for p in proj2 proj3; do printf '(lang dune 3.20)\n' > $p/dune-project && (cd $p && env -u INSIDE_DUNE dune build --root . @check 2>/dev/null); done
  $ (cd proj2 && env -u INSIDE_DUNE litany check --built --fix) > fix2.out 2>&1; (cd proj3 && env -u INSIDE_DUNE litany check --built --fix) > fix3.out 2>&1; cmp fix2.out fix3.out && cmp proj2/length.ml proj3/length.ml && echo deterministic
  deterministic

Suppression and fixes: an allow'd finding is never fixed — its line keeps
its bytes — while the stale allow's own unused-allow audit carries an
unsafe deletion fix, so --fix alone keeps the attribute (a rule that
regressed must not erase its acceptances).

  $ cp -RL ../fixture_allow proja && chmod -R u+w proja && cd proja
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ env -u INSIDE_DUNE dune build --root . @check 2>/dev/null
  $ env -u INSIDE_DUNE litany check --built --fix
  fix allowed.ml: 1 applied, 1 more with --unsafe
  pass 1: 1 fix applied (1 file)
  1 fix applied — artifacts are now stale; rebuild and re-run to converge
  File "allowed.ml", line 2, characters 20-38:
  2 | let also_empty xs = List.length xs = 0
                          ^^^^^^^^^^^^^^^^^^
  Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
    fix (safe): xs = []
    
  File "allowed.ml", line 3, characters 13-59:
  3 | let fine = 1 [@@litany.allow "needless-list-length: stale"]
                   ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Warning 0 [unused-allow]: allow "needless-list-length" matched no finding
    fix (unsafe): delete the unused allow
  
  28 rules selected · 2 of 2 units judged · 2 findings (2 fixable) · 1 fix applied · 1 facts-only · 1 accepted
  [1]
  $ cat allowed.ml
  let is_empty xs = (List.length xs = 0) [@litany.allow "needless-list-length: benchmark helper"]
  let also_empty xs = xs = []
  let fine = 1 [@@litany.allow "needless-list-length: stale"]

--fix never writes into a build tree: findings can anchor there when a
unit file names a build-tree source, and fixing them would mutate dune's
cache at best and corrupt it at worst. The write is refused, loudly, and
the file keeps its bytes. Here the compiler ran in the project directory
itself, the unit file's default compile directory.

  $ cd .. && mkdir -p projb/_build/default && cp ../fixture/length.ml projb/_build/default/ && chmod -R u+w projb && cd projb
  $ ocamlc -bin-annot -c _build/default/length.ml
  $ printf '(12:litany-units1:1)\n(4:unit(6:source24:_build/default/length.ml)(3:cmt25:_build/default/length.cmt))\n' > b.units
  $ env -u INSIDE_DUNE litany check --units b.units --built --fix 2>&1 | grep -E "^fix |rules selected"
  fix _build/default/length.ml: refused — build-tree path (litany never writes into _build)
  28 rules selected · 1 of 1 unit judged · 1 finding (1 fixable) · 0 fixes applied · 1 rule withheld
  $ cat _build/default/length.ml
  let is_empty xs = List.length xs = 0
