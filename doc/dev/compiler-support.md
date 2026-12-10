# Compiler support

This page records what is defined about compiler versions: the one
supported minor, how litany moves to the next, and the corpus
discipline. Litany has not cut a release — `litany --version` prints
`dev` — and no release process is defined.

## One minor

Litany builds with OCaml 5.5 only: the opam bound is
`>= 5.5.0 & < 5.6.0`, and the CI workflow (`.github/workflows/ci.yml`)
runs a 5.5 leg. An installed litany links one compiler-libs and reads
that compiler's artifacts only; an artifact from another minor is
refused (`wrong-magic`), naming both versions when the magic is one
litany knows.

Litany's sources read the 5.5 compiler trees directly. No module is
selected by compiler version, and admission compares
`cmt_source_digest` as BLAKE128, the algorithm 5.5 records
(`lib/digest0.ml`).

## A new minor

Litany moves to a new minor in one commit: it raises the opam bound and
the CI leg, and updates everything the compiler moved (the trees `lib/`
destructures, the stdlib names rules match, the source digest). The
release after it supports that minor alone; there is no branch per
minor. Corpus runs are nightly and on release, never per-PR.

A maintenance ledger records changed lines and elapsed engineer-days per
absorbed minor. If two consecutive minors each cost more than four
weeks, the design is re-opened to evaluate vendoring a frozen reading
frontend.

`doc/env-55-leg.md` (in git history since the doc restructure) records
the macOS 5.5 toolchain recipe and its pitfalls.

## Corpus discipline

The standing corpus lanes: litany's own tree (the dogfood lane); the
`.pkg` dependency store (~180 packages — litany's own dependency closure
as dune builds it); and a large application codebase.

The practiced run shape: `litany check --root DIR --built --select
all,pedantic,restriction,nursery` after the corpus is built in place (a
corpus dune does not build is a unit file: `--units FILE --built`) — the
full-catalog audit spelling, not `all`, because nursery, pedantic, and
restriction rules are the ones needing evidence — read-only over the
corpus's existing artifacts, run twice to confirm byte-identical output. Every
finding batch is triaged; the records travel in git history, and a
nursery rule graduates only on a reviewed corpus record (see
[rule-authoring.md](rule-authoring.md), The lifecycle). Changes to the
default set re-measure the engine-overhead budget (the house performance
rule: overhead below 30% of runtime); the margin is thin — the most
recent measurement was 29.0–29.7%.
