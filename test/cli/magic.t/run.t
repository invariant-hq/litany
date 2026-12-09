A roster of which nothing was judged is never a quiet exit 0: every
unit litany was asked about and could not judge is named on the page,
grouped by cause — one report per cause, located at the file when the
cause is one file, else a count and the first three paths — and the exit
is 1, the same verdict as one skipped unit among many. Exit 2 is kept
for runs litany could not make at all.

The live case behind the wrong-compiler cause, seen on a real store: a
whole store built by OCaml 5.5 checked by a 5.4 litany must not read as
quietly green in CI. The fixture equivalent: a store holding only
artifacts of one foreign generation. The magic here is outside the
support window on every CI leg, so it renders verbatim; known magics
render as compiler versions instead ("built by OCaml 5.5; this litany
reads 5.4" — pinned in test/unit). The version this litany reads varies
with the toolchain, so it is masked.

  $ unset GITHUB_ACTIONS
  $ mkdir store
  $ printf 'Caml1999T031-not-a-real-artifact' > store/a.cmt
  $ printf 'Caml1999T031-same-foreign-magic!' > store/b.cmt
  $ litany check --cmt-root store > page; echo "exit=$?"
  exit=1
  $ sed 's/reads OCaml [0-9.]*/reads OCaml X.Y/' page
  Warning 0 [not-judged]: 2 units: built with magic "Caml1999T031"; this litany reads OCaml X.Y [wrong-magic]
    a.ml, b.ml
    Hint: install litany in the switch that built these artifacts
  
  28 rules selected · 0 of 2 units judged · 0 findings · 2 not judged (wrong-magic 2) · 1 rule withheld
  roster: suspicious-str-formatter withheld (kind-gated; no unit in this lane carries a stanza kind)

--list-units lists the same state entry by entry, and does not call the
roster complete: it exits 1 too.

  $ litany check --cmt-root store --list-units > listing; echo "exit=$?"
  exit=1
  $ sed 's/reads OCaml [0-9.]*/reads OCaml X.Y/' listing
  skip a.ml (built with magic "Caml1999T031"; this litany reads OCaml X.Y)
  skip b.ml (built with magic "Caml1999T031"; this litany reads OCaml X.Y)
  summary: 2 entries, 0 admitted, 2 skipped (wrong-magic 2)
  roster: none (project rules unavailable)

One foreign generation writes two magic strings: a cmt whose module has no
mli leads with its embedded cmi block's magic (Caml1999Innn), its siblings
with the cmt magic (Caml1999Tnnn) — a real mixed store splits 176/488.
Each report names the magic its units carry, so the pair is two causes:
a report never names a magic that is not every one of its units'.

  $ mkdir gen
  $ printf 'Caml1999T031-implementation-side' > gen/a.cmt
  $ printf 'Caml1999I031-cmi-block-leading!!' > gen/b.cmt
  $ litany check --cmt-root gen > page; echo "exit=$?"
  exit=1
  $ sed 's/reads OCaml [0-9.]*/reads OCaml X.Y/' page
  File "b.ml", line 1:
  Warning 0 [not-judged]: built with magic "Caml1999I031"; this litany reads OCaml X.Y [wrong-magic]
    Hint: install litany in the switch that built these artifacts
    
  File "a.ml", line 1:
  Warning 0 [not-judged]: built with magic "Caml1999T031"; this litany reads OCaml X.Y [wrong-magic]
    Hint: install litany in the switch that built these artifacts
  
  28 rules selected · 0 of 2 units judged · 0 findings · 2 not judged (wrong-magic 2) · 1 rule withheld
  roster: suspicious-str-formatter withheld (kind-gated; no unit in this lane carries a stanza kind)

A second foreign generation in the store is a second cause: the lone
unit is located at its file, the pair is counted and listed.

  $ printf 'Caml1999T032-other-generation!!!' > store/c.cmt
  $ litany check --cmt-root store > page; echo "exit=$?"
  exit=1
  $ sed 's/reads OCaml [0-9.]*/reads OCaml X.Y/' page
  File "c.ml", line 1:
  Warning 0 [not-judged]: built with magic "Caml1999T032"; this litany reads OCaml X.Y [wrong-magic]
    Hint: install litany in the switch that built these artifacts
    
  Warning 0 [not-judged]: 2 units: built with magic "Caml1999T031"; this litany reads OCaml X.Y [wrong-magic]
    a.ml, b.ml
    Hint: install litany in the switch that built these artifacts
  
  28 rules selected · 0 of 3 units judged · 0 findings · 3 not judged (wrong-magic 3) · 1 rule withheld
  roster: suspicious-str-formatter withheld (kind-gated; no unit in this lane carries a stanza kind)

So is a mixed-skip-kind store — here wrong magics beside a truncated
artifact: one report and one remedy per cause, located reports first
(dune's parser stops at an unlocated line where a report should start,
so a located report after one would be lost).

  $ rm store/c.cmt
  $ printf 'short' > store/d.cmt
  $ litany check --cmt-root store > page; echo "exit=$?"
  exit=1
  $ sed 's/reads OCaml [0-9.]*/reads OCaml X.Y/' page
  File "d.ml", line 1:
  Warning 0 [not-judged]: unreadable artifact — truncated artifact [unreadable]
    Hint: rebuild to regenerate the artifacts
    
  Warning 0 [not-judged]: 2 units: built with magic "Caml1999T031"; this litany reads OCaml X.Y [wrong-magic]
    a.ml, b.ml
    Hint: install litany in the switch that built these artifacts
  
  28 rules selected · 0 of 3 units judged · 0 findings · 3 not judged (wrong-magic 2, unreadable 1) · 1 rule withheld
  roster: suspicious-str-formatter withheld (kind-gated; no unit in this lane carries a stanza kind)

The general arm is magic-independent. The fixture library was compiled by
dune before this test ran (its artifacts are cram deps); the copy is
dereferenced so dep files are never written through. Editing sources after
the build makes their units stale.

  $ cp -RL ../fixture proj && chmod -R u+w proj && cd proj
  $ printf '(* edited after the build *)\n' >> alpha.ml
  $ printf '(* edited after the build *)\n' >> beta.ml

One analyzed unit changes nothing in the verdict — the generated module
is still current and its facts-only outcome is analysis, but the stale
units are named and the exit is 1 (the measured 67%-foreign shared-store
case; the admitted-units mix is pinned in check.t).

  $ litany check --cmt-root .
  File "gamma.mli", line 1:
  Warning 0 [not-judged]: missing artifact — no cmt to admit for this unit [missing-artifact]
    Hint: build the project, then check again
    
  Warning 0 [not-judged]: 2 units: stale — the source changed since the compiler read it [stale]
    alpha.ml, beta.ml
    Hint: build, then check again
  
  26 rules selected · 1 of 4 units judged · 0 findings · 3 not judged (stale 2, missing-artifact 1) · 1 rule withheld · 1 facts-only
  roster: suspicious-str-formatter withheld (kind-gated; no unit in this lane carries a stanza kind)
  [1]

Edit it too and nothing is analyzed: a mixed-skip-kind roster — stale
implementations beside the interface-only unit's missing cmt — is two
causes, each with its remedy.

  $ printf '(* edited after the build *)\n' >> fix_cli.ml-gen
  $ litany check --cmt-root . > page; echo "exit=$?"
  exit=1
  $ sed 's/reads OCaml [0-9.]*/reads OCaml X.Y/' page
  File "gamma.mli", line 1:
  Warning 0 [not-judged]: missing artifact — no cmt to admit for this unit [missing-artifact]
    Hint: build the project, then check again
    
  Warning 0 [not-judged]: 3 units: stale — the source changed since the compiler read it [stale]
    fix_cli.ml-gen, alpha.ml, beta.ml
    Hint: build, then check again
  
  26 rules selected · 0 of 4 units judged · 0 findings · 4 not judged (stale 3, missing-artifact 1) · 1 rule withheld
  roster: suspicious-str-formatter withheld (kind-gated; no unit in this lane carries a stanza kind)

Drop the interface-only unit and the store is all-stale: one kind, one
remedy.

  $ rm gamma.mli .fix_cli.objs/byte/fix_cli__Gamma.cmti
  $ litany check --cmt-root . > page; echo "exit=$?"
  exit=1
  $ sed 's/reads OCaml [0-9.]*/reads OCaml X.Y/' page
  Warning 0 [not-judged]: 3 units: stale — the source changed since the compiler read it [stale]
    fix_cli.ml-gen, alpha.ml, beta.ml
    Hint: build, then check again
  
  26 rules selected · 0 of 3 units judged · 0 findings · 3 not judged (stale 3) · 1 rule withheld
  roster: suspicious-str-formatter withheld (kind-gated; no unit in this lane carries a stanza kind)

--list-units says the same, and exits 1.

  $ litany check --cmt-root . --list-units
  skip alpha.ml (stale — the source changed since the compiler read it)
  skip beta.ml (stale — the source changed since the compiler read it)
  skip fix_cli.ml-gen (stale — the source changed since the compiler read it)
  summary: 3 entries, 0 admitted, 3 skipped (stale 3)
  roster: none (project rules unavailable)
  [1]

An empty roster analyzed nothing because there was nothing to ask about:
the honest empty report, exit 0.

  $ cd .. && mkdir empty
  $ litany check --cmt-root empty; echo "exit=$?"
  28 rules selected · 0 of 0 units judged · 0 findings
  exit=0
