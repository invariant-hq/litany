A roster of which nothing was judged is never a quiet exit 0: every
unit litany was asked about and could not judge is named on the page,
grouped by cause — one report per cause, located at the file when the
cause is one file, else a count and the first three paths — and the exit
is 1, the same verdict as one skipped unit among many. Exit 2 is kept
for runs litany could not make at all.

The live case behind the wrong-compiler cause, seen on a real store: a
whole store built by OCaml 5.5 checked by a 5.4 litany must not read as
quietly green in CI. The fixture equivalent: a store holding only
artifacts of one foreign generation. The magic here is not one litany
knows, so it renders verbatim; known magics render as compiler versions
instead ("built by OCaml 5.3; this litany reads 5.5" — pinned in
test/unit). The version this litany reads is masked.

A store of bare artifacts is handed to litany as a unit file naming each
artifact and its source; units DIR writes one for every DIR/*.cmt. --built
vouches for the build, so what is not judged here is only what the
artifacts themselves say.

  $ units () { printf '(12:litany-units1:1)\n'; for c in "$1"/*.cmt; do s=$(basename "$c" .cmt).ml; printf '(4:unit(6:source%d:%s)(3:cmt%d:%s))\n' ${#s} "$s" ${#c} "$c"; done; }
  $ mkdir store
  $ printf 'Caml1999T031-not-a-real-artifact' > store/a.cmt
  $ printf 'Caml1999T031-same-foreign-magic!' > store/b.cmt
  $ units store > store.units
  $ litany check --units store.units --built > page; echo "exit=$?"
  exit=1
  $ sed 's/reads OCaml [0-9.]*/reads OCaml X.Y/' page
  Warning 0 [not-judged]: 2 units: built with magic "Caml1999T031"; this litany reads OCaml X.Y [wrong-magic]
    a.ml, b.ml
    Hint: install litany in the switch that built these artifacts
  
  28 rules selected · 0 of 2 units judged · 0 findings · 2 not judged (wrong-magic 2) · 1 rule withheld
  roster: suspicious-str-formatter withheld (kind-gated; no unit in this lane carries a stanza kind)

--list-units lists the same state entry by entry, and does not call the
roster complete: it exits 1 too.

  $ litany check --units store.units --built --list-units > listing; echo "exit=$?"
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
  $ units gen > gen.units
  $ litany check --units gen.units --built > page; echo "exit=$?"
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
  $ units store > store.units
  $ litany check --units store.units --built > page; echo "exit=$?"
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
  $ units store > store.units
  $ litany check --units store.units --built > page; echo "exit=$?"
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

The general arm is magic-independent. The fixture library's sources are
copied (dereferenced, so dep files are never written through) and built in
place by a nested dune project. Editing sources after the build makes their
units stale.

  $ cp -RL ../fixture proj && chmod -R u+w proj && cd proj
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ env -u INSIDE_DUNE dune build --root . @check 2>/dev/null
  $ printf '(* edited after the build *)\n' >> alpha.ml
  $ printf '(* edited after the build *)\n' >> beta.ml

One analyzed unit changes nothing in the verdict — the generated module
is still current and its facts-only outcome is analysis, but the stale
units are named and the exit is 1 (the measured 67%-foreign shared-store
case; the admitted-units mix is pinned in check.t).

  $ env -u INSIDE_DUNE litany check --built
  Warning 0 [not-judged]: 2 units: stale — the source changed since the compiler read it [stale]
    alpha.ml, beta.ml
    Hint: build, then check again
  
  28 rules selected · 1 of 3 units judged · 0 findings · 2 not judged (stale 2) · 1 facts-only
  [1]

Edit it too and nothing is analyzed: three stale implementations, one
cause. (The interface-only gamma.mli is no unit; its cmti is fresh. The
edit replaces the built file: dune may share it with its cache through a
hard link, and writing through one damages every build that reads it.)

  $ { cat _build/default/fix_cli.ml-gen; echo '(* edited after the build *)'; } > edited
  $ mv -f edited _build/default/fix_cli.ml-gen
  $ env -u INSIDE_DUNE litany check --built > page; echo "exit=$?"
  exit=1
  $ sed 's/reads OCaml [0-9.]*/reads OCaml X.Y/' page
  Warning 0 [not-judged]: 3 units: stale — the source changed since the compiler read it [stale]
    _build/default/fix_cli.ml-gen, alpha.ml, beta.ml
    Hint: build, then check again
  
  28 rules selected · 0 of 3 units judged · 0 findings · 3 not judged (stale 3)

Drop the interface-only module and --list-units lists the three stale
implementations, and exits 1.

  $ rm gamma.mli _build/default/.fix_cli.objs/byte/fix_cli__Gamma.cmti

  $ env -u INSIDE_DUNE litany check --built --list-units
  skip _build/default/fix_cli.ml-gen (stale — the source changed since the compiler read it)
  skip alpha.ml (stale — the source changed since the compiler read it)
  skip beta.ml (stale — the source changed since the compiler read it)
  summary: 3 entries, 0 admitted, 3 skipped (stale 3)
  roster: incomplete (3 entries skipped; project rules would be withheld)
  [1]

An empty roster analyzed nothing because there was nothing to ask about:
the honest empty report, exit 0.

  $ cd .. && printf '(12:litany-units1:1)\n' > empty.units
  $ litany check --units empty.units --built; echo "exit=$?"
  28 rules selected · 0 of 0 units judged · 0 findings
  exit=0
