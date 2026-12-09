The in-build lane: litany unit lints exactly one unit — its argv is the
roster, no subprocess, no lock. The report page goes to stdout — the
same page as litany check, whose finding blocks are the grammar dune's
diagnostic parser accepts from a failing action; exit 1 is the gate. The
fixture is a real dune project built in the sandbox.

  $ PARSE=$PWD/../../vendor_ocamlc_loc/parse.exe
  $ mkdir proj && cd proj
  $ cat > dune-project <<'EOP'
  > (lang dune 3.21)
  > EOP
  $ cat > dune <<'EOP'
  > (library (name unitlib))
  > EOP
  $ cat > inv.ml <<'EOP'
  > let is_empty xs = List.length xs = 0
  > let rest xs = List.tl xs
  > EOP
  $ env -u INSIDE_DUNE dune build --root . @check 2>/dev/null
  $ CMT=_build/default/.unitlib.objs/byte/unitlib__Inv.cmt

The gate: stdout carries the page, stderr nothing, exit 1 on findings.

  $ litany unit inv --cmt $CMT --source inv.ml > gate.stdout 2> gate.stderr; echo "exit=$?"
  exit=1
  $ cat gate.stderr
  $ cat gate.stdout
  File "inv.ml", line 1, characters 18-36:
  1 | let is_empty xs = List.length xs = 0
                        ^^^^^^^^^^^^^^^^^^
  Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
    fix (safe): compare with []
  
  26 rules selected · 1 of 1 unit judged · 1 finding (1 fixable — run `litany check --fix`) · 1 rule withheld
  roster: suspicious-str-formatter withheld (kind-gated; no unit in this lane carries a stanza kind)

The page parses in dune's own vendored ocamlc-loc parser — what litany
emits is what the editor pipeline receives. The excerpt is skipped as
ocamlc's own; the lines after the last block fold into its message, as
the parser folds everything up to the next header.

  $ $PARSE < gate.stdout
  inv.ml:1:18-36 warning 0 [needless-list-length] "comparison through List.length is a needless emptiness test\n  fix (safe): compare with []\n\n26 rules selected \194\183 1 of 1 unit judged \194\183 1 finding (1 fixable \226\128\148 run `litany check --fix`) \194\183 1 rule withheld\nroster: suspicious-str-formatter withheld (kind-gated; no unit in this lane carries a stanza kind)"

A unit that cannot be admitted is named on the page as not judged, with
its cause and remedy, and the exit is 1 — never a silent clean gate, and
not a refusal either: litany ran, and says what it could not judge.

  $ printf '(* edited after the build *)\n' >> inv.ml
  $ litany unit inv --cmt $CMT --source inv.ml
  File "inv.ml", line 1:
  Warning 0 [not-judged]: stale — the source changed since the compiler read it [stale]
    Hint: build, then check again
  
  26 rules selected · 0 of 1 unit judged · 0 findings · 1 not judged (stale 1) · 1 rule withheld
  roster: suspicious-str-formatter withheld (kind-gated; no unit in this lane carries a stanza kind)
  [1]
  $ env -u INSIDE_DUNE dune build --root . @check 2>/dev/null

A suppressed finding never reaches the gate: with the allow attribute the
page is the summary alone. The exit is still 1: no unit in this lane
carries a stanza kind, so the kind-gated rule of the default set is
withheld, and a withheld rule is not clean. (litany unit has no selection
flags, so with the default set it cannot exit 0.)

  $ cat > inv.ml <<'EOP'
  > let is_empty xs = (List.length xs = 0) [@litany.allow "needless-list-length: teaching example"]
  > EOP
  $ env -u INSIDE_DUNE dune build --root . @check 2>/dev/null
  $ litany unit inv --cmt $CMT --source inv.ml 2>&1; echo "exit=$?"
  26 rules selected · 1 of 1 unit judged · 0 findings · 1 rule withheld · 1 suppressed
  roster: suspicious-str-formatter withheld (kind-gated; no unit in this lane carries a stanza kind)
  exit=1
