# Getting started

Litany lints OCaml through the compiler's own artifacts. It pairs each
compilation unit's source file with the `.cmt` the compiler produced for
it and runs typed rules over the real typedtree. A unit is analyzed only
when the compiler's recorded source digest matches the bytes on disk, so a
stale artifact makes the unit not judged — named on the page — never a
stale finding.

## Requirements

| Requirement | Details |
| --- | --- |
| OCaml | 5.5. Litany reads the artifacts of the compiler minor it was built with, so install it in the same switch as the project it lints. A unit whose artifact comes from another minor is not judged, and the page names both versions. |
| A project that compiles, for a clean verdict | When the build fails, litany still judges every unit that compiled, names the rest as not judged, and exits 1. |
| dune | Required for the zero-configuration path. Other build systems work through a unit file; see [build-integration.md](build-integration.md). |

## Install

Litany is not on opam yet. Build from source; the lock directory is
committed:

```sh
git clone https://github.com/invariant-hq/litany.git
cd litany
dune build @install
```

The binary is `_build/install/default/bin/litany`. Put it on your `PATH`.

## First run

Run `litany check` at the root of a dune project. No configuration is
needed:

```
$ litany check
File "lib/inventory.ml", line 5, characters 17-40:
5 | let check t = if List.length t.stock = 0 then restock t else t
                     ^^^^^^^^^^^^^^^^^^^^^^^
Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
  fix (safe): t.stock = []

27 rules selected · 1 of 1 unit judged · 1 finding (1 fixable — run `litany check --fix`)
$ echo $?
1
```

What happened: litany ran `dune build @check` (which compiles every
`.cmt`/`.cmti` without linking, incrementally), read the artifacts it
left in `_build`, admitted every unit whose artifact matches its source,
and ran the default rule set. The build exited 0, so the run is
*vouched*: litany may rely on the build that made the artifacts, which
preprocessed units and the whole-workspace rules need, and without which
no run is clean.

`--built` skips the build step: it is your word that the build you just
ran succeeded, and it vouches in its place. A source edited since that
build is not judged, and the page says so, by cause, with the remedy; the
exit is 1:

```
$ litany check --built
File "lib/inventory.ml", line 1:
Warning 0 [not-judged]: stale — the source changed since the compiler read it [stale]
  Hint: build, then check again

27 rules selected · 0 of 1 unit judged · 0 findings · 1 not judged (stale 1)
```

One report per cause: a cause that holds one file is located at it; a
cause that holds several prints their count and the first three paths.
When `dune build @check` fails — a file mid-edit, or another dune holding
the build lock — litany shows dune's output on standard error, judges
every unit that compiled, names the rest, adds a `[build-failed]` report,
and exits 1. A build that succeeds prints nothing.

`litany check --list-units` prints the admission listing — which units
joined, which skipped and why — without running rules.

In a terminal, a single line at the bottom of the screen says what the run
is doing while it does it — the build, the describe, then the units as they
are analyzed:

```
Done: 36% (154/426, 272 left) (jobs: 8) | [11.4s] [13.5/s]
```

It is rewritten in place, lives on standard error, and is erased before
anything else prints, so the report page is untouched. It appears only when
standard error is a terminal — a pipe, a CI log, or a redirect sees exactly
the bytes it saw before — and `--no-progress` (or `LITANY_NO_PROGRESS=1`)
turns it off in a terminal that wants none.

## Reading a finding

```
File "lib/inventory.ml", line 5, characters 17-40:
5 | let check t = if List.length t.stock = 0 then restock t else t
                     ^^^^^^^^^^^^^^^^^^^^^^^
Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
  fix (safe): t.stock = []
```

A finding is shaped like a compiler diagnostic, on purpose: it is the
grammar dune's diagnostic parser accepts, so the same page you read in a
terminal lands in your editor when litany runs as a dune rule
([build-integration.md](build-integration.md)).

- `File "lib/inventory.ml", line 5, characters 17-40:` — file, 1-based
  line, and the construct's byte columns in the compiler's convention
  (0-based, end-exclusive); editors jump straight to it.
- `5 | …` and the carets — the quoted line and the span under it.
- `Warning` — the severity, derived from the rule's group: `correctness`
  findings print `Error:`, everything else warns. See
  [rules.md](rules.md).
- `[needless-list-length]` — the rule name, in the compiler's warning-code
  slot (an error carries it at the end of its message instead). `litany
  explain needless-list-length` prints its full documentation; `litany
  rules` lists the catalog.
- `fix (safe): t.stock = []` — the finding carries a fix, this is what it
  writes, and applying it preserves behavior.

Exit codes: `0` clean — every selected rule judged every unit litany was
asked about, and no finding is open; `1` not clean — a finding, or
something not judged (a skipped unit, a withheld rule, a rule that raised
on a unit, a failed build), each named on the page by cause; `2` litany
could not run (bad arguments, a configuration that does not parse, an
adapter refusal such as no dune on `PATH`, an internal error outside a
rule — the message says why and what to do).

## Fixing

`litany check --fix` applies every fix marked safe. Fixing a file makes
its artifact stale, so litany rebuilds, re-joins, and re-lints until clean,
capped at 3 passes:

```
$ litany check --fix
fix lib/inventory.ml: 1 applied
pass 1: 1 fix applied (1 file)
pass 2 (rebuild + re-lint): clean
27 rules selected · 1 of 1 unit judged · 0 findings · 1 fix applied
$ echo $?
0
```

Fixes marked unsafe may change behavior — each rule's documentation says
how — and apply only under `--fix --unsafe`. The full model, including
what litany verifies before writing a byte and why `--fix` refuses to run
inside dune, is in [fixing.md](fixing.md).

## Silencing a finding

Selection (`--select`/`--ignore`, or the config file) chooses which rules
run at all. To silence one finding while the rule keeps running, annotate
the code with a reason:

```ocaml
let check t =
  (if List.length t.stock = 0 then restock t else t)
  [@litany.allow "needless-list-length: benchmarking the walk itself"]
```

An `allow` that no longer hides anything is itself a finding
(`unused-allow`, with a safe deletion fix), so suppressions cannot rot.
See [suppression.md](suppression.md).

## Next

- [configuration.md](configuration.md) — the `litany` file, selection
  semantics.
- [rules.md](rules.md) — the catalog, groups, stability tiers, project
  rules.
- [fixing.md](fixing.md) — the fix model.
- [build-integration.md](build-integration.md) — findings in your editor
  via one in-build rule, non-dune builds, the result cache, parallel
  workers, CI, output formats.
