litany check with the default rule set over a workspace holding one positive
per rule. Group is policy: redundant-not-not (Style) is off by default, so
negneg.ml stays quiet here — the rule is exercised engine-side by its own
suite and becomes CLI-reachable with selection (select.t). The fixture is copied out
(dereferencing the sandbox's links) so nothing writes through dep copies.

(Under a GitHub Actions job litany check auto-selects the github report
format; this cram pins the text page, so the selector is unset for the
whole session.)

  $ unset GITHUB_ACTIONS

  $ cp -RL ../fixture proj && chmod -R u+w proj && cd proj

The report: findings in the total order (path, offset, rule), each with its
caret excerpt, then the summary line. Exit 1 — findings, no failures.

  $ litany check --cmt-root .
  File "funcmp.ml", line 3, characters 13-24:
  3 | let broken = compare f g
                   ^^^^^^^^^^^
  Error: structural comparison has a function operand [invalid-function-comparison]
    
  File "length.ml", line 1, characters 18-36:
  1 | let is_empty xs = List.length xs = 0
                        ^^^^^^^^^^^^^^^^^^
  Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
    fix (safe): compare with []
    
  File "warnattr.ml", line 1, characters 0-17:
  1 | [@@@warning "-a"]
      ^^^^^^^^^^^^^^^^^
  Warning 0 [disable-all-warnings]: attribute disables all compiler warnings
  
  26 rules selected · 6 of 6 units judged · 3 findings (1 fixable — run `litany check --fix`) · 1 rule withheld · 1 facts-only
  roster: suspicious-str-formatter withheld (kind-gated; no unit in this lane carries a stanza kind)
  [1]

Byte-determinism: the same run twice is the same page.

  $ litany check --cmt-root . > first.out 2>&1; litany check --cmt-root . > second.out 2>&1; cmp first.out second.out && echo deterministic
  deterministic
