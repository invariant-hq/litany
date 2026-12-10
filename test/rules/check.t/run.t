litany check with the default rule set over a workspace holding one positive
per rule. Group is policy: redundant-not-not (Style) is off by default, so
negneg.ml stays quiet here — the rule is exercised engine-side by its own
suite and becomes CLI-reachable with selection (select.t). The fixture's
sources are copied out (dereferencing the sandbox's links, so nothing writes
through dep copies) and built in place by a nested dune project, and litany check --built reads
it without building.

(Under a GitHub Actions job litany check auto-selects the github report
format; this cram pins the text page, so the selector is unset for the
whole session. The cram itself runs under dune; INSIDE_DUNE is unset so
litany sees the terminal vantage of the nested project.)

  $ unset GITHUB_ACTIONS INSIDE_DUNE

  $ cp -RL ../fixture proj && chmod -R u+w proj && cd proj
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ env -u INSIDE_DUNE dune build --root . @check 2>/dev/null

The report: findings in the total order (path, offset, rule), each with its
caret excerpt, then the summary line. Exit 1 — findings, no failures.

  $ litany check --built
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
  
  28 rules selected · 6 of 6 units judged · 3 findings (1 fixable — run `litany check --fix`) · 1 facts-only
  [1]

Byte-determinism: the same run twice is the same page.

  $ litany check --built > first.out 2>&1; litany check --built > second.out 2>&1; cmp first.out second.out && echo deterministic
  deterministic
