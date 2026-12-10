# Litany

Litany is a deterministic, compiler-backed linter for OCaml. It examines
OCaml sources and reports style and correctness issues, so they can be
faced and fixed rather than silenced.

Litany does not re-implement the front end. It lints the compiler's own
typed view of your code: each compilation unit's source file is paired
with the `.cmt` the compiler produced for it, and the pair is admitted
only when the compiler's recorded source digest matches the bytes on
disk. A stale artifact makes its unit not judged — named on the page,
and the run is not clean — never a finding: litany does not report on
code you already changed.

Two properties follow from that design:

- **Identity, not spelling.** Rules match resolved declarations in the
  typedtree, never name strings. `needless-list-length` fires on
  `module L = List` and opened uses alike, and never on a local
  `let length` or a shadowing `module List` — there is no "unless you
  aliased it" fine print anywhere in the catalog.
- **Determinism.** Output is sorted by (path, byte offset, rule name)
  and byte-identical across runs, worker counts, and cache states.

## Requirements

- OCaml 5.5 (this release's bound is `>= 5.5.0 & < 5.6.0`). Litany
  reads the artifacts of the compiler it was built with, so install it
  in the same switch as the project it lints; a unit whose artifact
  comes from another compiler is not judged, and the page names both
  versions.
- A project that compiles, for a clean verdict. When the build fails,
  litany judges every unit that compiled, names the rest, and exits 1.
- dune, for the zero-configuration path. Any other build system works
  through a unit file (see below).

## Install

Litany is not on opam yet. Build from source; the lock directory is
committed:

```sh
git clone https://github.com/invariant-hq/litany.git
cd litany
dune build @install
```

The binary is `_build/install/default/bin/litany`. Put it on your `PATH`.

## Quickstart

Run `litany check` at the root of a dune project. No configuration is
needed. Given:

```ocaml
(* lib/inventory.ml *)
type t = { stock : (string * int) list }

let restock t = t

let check t = if List.length t.stock = 0 then restock t else t

let mem t name count = List.exists (fun item -> item == (name, count)) t.stock
```

```
$ litany check
File "lib/inventory.ml", line 5, characters 17-40:
5 | let check t = if List.length t.stock = 0 then restock t else t
                     ^^^^^^^^^^^^^^^^^^^^^^^
Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
  fix (safe): t.stock = []
File "lib/inventory.ml", line 7, characters 48-69:
7 | let mem t name count = List.exists (fun item -> item == (name, count)) t.stock
                                                    ^^^^^^^^^^^^^^^^^^^^^
Warning 0 [suspicious-physical-equality]: physical comparison with a value built in place is always false; compare with =

28 rules selected · 1 of 1 unit judged · 2 findings (1 fixable — run `litany check --fix`)
```

What happened: litany ran `dune build @check` (which compiles every
`.cmt` without linking, incrementally), asked dune for the workspace
layout once, admitted every unit whose artifact matches its source, and
ran the default rule set. `litany check --list-units` prints the
admission listing — which units joined, which skipped and why — without
running rules.

Exit codes are part of the contract:

| Exit | Meaning |
| --- | --- |
| 0 | every selected rule judged every unit litany was asked about, and no finding is open |
| 1 | not clean: an open finding, or something not judged (a skipped unit, a withheld rule, a rule that raised on a unit, a failed build) |
| 2 | litany could not run: bad arguments, a configuration that does not parse, an adapter refusal (no dune, no build tree), an internal error outside a rule |

A `--fix` run inside dune that wrote corrections exits 0, because dune
processes corrections only from actions that exit 0 — the one exception.
Units under paths the configuration ignores are not asked about, and
narrowing the rule set with `--select`/`--ignore` does not by itself make
a run unclean.

## Fixing

`litany check --fix` applies every fix marked safe. Fixing a file makes
its compiled artifact stale, so litany rebuilds, re-joins, and re-lints
until clean, capped at 3 passes:

```
$ litany check --fix
fix lib/inventory.ml: 1 applied
pass 1: 1 fix applied (1 file)
pass 2 (rebuild + re-lint): findings remain
File "lib/inventory.ml", line 7, characters 48-69:
7 | let mem t name count = List.exists (fun item -> item == (name, count)) t.stock
                                                    ^^^^^^^^^^^^^^^^^^^^^
Warning 0 [suspicious-physical-equality]: physical comparison with a value built in place is always false; compare with =

28 rules selected · 1 of 1 unit judged · 1 finding · 1 fix applied
```

The `List.length` comparison is now `t.stock = []`; the physical
equality stays, because `suspicious-physical-equality` promises no fix —
that judgment is yours. A fix is **safe** when the edit preserves
behavior, a promise proven in the rule's test suite where every fixed
golden must compile. Fixes that may change behavior apply only under
`--fix --unsafe`, and each rule's documentation says how. Every write is
guarded: the source digest is re-checked at the instant of write, writes
are atomic, and the result must reparse. See
[doc/manual/fixing.md](doc/manual/fixing.md).

The fixable count is what `--fix` applies; unsafe fixes are counted
apart in the same parenthesis, as how many more `--fix --unsafe` would
apply.

## In an agent's loop

A coding agent's harness runs litany after each edit with one line:

```sh
litany check >&2 || exit 2
```

The page goes to the agent, and any exit but 0 blocks it: 1 is a finding
or something not judged, 2 is litany unable to run. In a workspace that
already has findings, give the paths the agent touched:

```
$ litany check lib/inventory.ml lib/store.ml
```

The page, the summary's counts, the exit code, and `--fix` then cover
the findings in those files alone (a path may be a directory, relative to
the workspace root). Every unit is still judged, and what was not judged
is reported wherever it is: a unit that does not compile anywhere still
makes the run exit 1. A path that names nothing is refused, so a typo
never reads as clean.

## The rule catalog

`litany rules` lists the catalog — name, group, stability, fix promise,
default state, summary:

```
$ litany rules
dead-code                                   suspicious   nursery  never      off  value declaration no root reaches
deep-nesting                                style        nursery  never      off  function nesting branches deeper than the configured limit
disable-all-warnings                        suspicious   stable   never      on   a warning attribute disables every warning
eta-reducible-forwarding                    style        nursery  never      off  binding that only forwards its arguments
...
suspicious-lost-backtrace                   suspicious   stable   never      on   work between catching and re-raising can overwrite the backtrace
suspicious-physical-equality                correctness  stable   never      on   physical comparison with a value built in place
...
89 rules · 28 on by default (stable correctness, suspicious, perf) · 4 pedantic (outside all) · 17 restriction (cherry-picked; outside all) · 18 nursery
```

The table derives from the same declarations the engine runs, so it
cannot drift from behavior; `litany rules --format json` prints the same
catalog as JSON Lines, with the option keys each rule accepts. The group
is the semantic category of what a rule detects, and the default set
follows from it. Every finding prints in one form, `Warning 0 [RULE]:`,
whatever its group:

| Group | Detects | Default |
| --- | --- | --- |
| `correctness` | code that is wrong as written | on |
| `suspicious` | code that is probably not what you meant | on |
| `perf` | needless work | on |
| `style` | a simpler exact spelling, with a fix | off |
| `pedantic` | true, but rarely acted on, or an opinion | off — and outside `all` |
| `restriction` | legitimate code, restricted by house policy | off — and outside `all` |

New rules start in the `nursery` tier and graduate to `stable` on
reviewed corpus evidence; a nursery rule is off under every selection
token except `nursery` or its exact name. `restriction` rules are
different in kind: they flag code that is fine in general — partiality,
`Obj.magic`, printing from libraries — and is a finding only because
your workspace adopted the policy. They are cherry-picked by exact name
and sit outside `all`, as do `pedantic` rules; the full-catalog audit
spelling is `--select all,pedantic,restriction,nursery`. Each group's
full definition is in [doc/manual/rules.md](doc/manual/rules.md).

`litany explain <rule>` prints one rule's full documentation — what it
fires on and what it deliberately does not fire on; both halves are
contract, and each named negative has a fixture in the rule's tests:

```
$ litany explain needless-list-length
needless-list-length — List.length compared with 0 or 1 to test emptiness
perf · stable · since 1.0 · fix: sometimes · on by default

Comparing `List.length` with a constant zero or one to ask "is this
list empty?" walks the whole list to answer a constant-time question.

    (* bad *)  if List.length xs = 0 then …
    (* good *) if xs = [] then …
...
```

`litany explain` answers for every other name the page prints in
brackets too — `not-judged` and each of its causes (`stale`,
`build-failed`, `unvouched`, …), `withheld`, `unused-allow` — with what
it means and what to do.

Two cross-module project rules, `unused-export` and `dead-code`, run
over the whole workspace at once and withhold rather than guess when any
unit failed to join. See [doc/manual/rules.md](doc/manual/rules.md).

## Configuration

Litany runs without configuration. When you want some, it is one file
named `litany` at the workspace root — dune-style s-expressions, closed
schema. An unknown key or malformed value is a positioned error with a
suggestion and exit 2, never a silent fallback:

```lisp
(lint
 (select default)               ; rule names, groups, nursery, all, default
 (extend style)                 ; add without replacing
 (ignore needless-list-length))
```

Per-path blocks select reports away by path:

```lisp
(per-path
 (paths vendor/** third-party/*.ml)
 (ignore all)
 (reason "vendored code"))
```

`--select` and `--ignore` override the file per invocation, and an
unselected rule is not run at all. See
[doc/manual/configuration.md](doc/manual/configuration.md).

## Silencing one finding

To silence one finding while its rule keeps running, annotate the code
with a reason:

```ocaml
let check t =
  (if List.length t.stock = 0 then restock t else t)
  [@litany.allow "needless-list-length: benchmarking the walk itself"]
```

```
$ litany check
28 rules selected · 1 of 1 unit judged · 0 findings · 1 accepted
```

An `allow` that no longer hides anything is itself a finding
(`unused-allow`, with an unsafe deletion fix), so acceptances cannot rot.
On a declaration, an `allow` for `dead-code` keeps it and what it uses
alive. See [doc/manual/suppression.md](doc/manual/suppression.md).

## Build integration

Every lane feeds the same core, and the same digest admission gates
every join:

- **dune** (the default): `litany check` runs the build and reads the
  artifacts it left; `--built` skips the build, on your word that it
  succeeded. Litany can also be wired into the build itself through a
  dune alias, so findings land in your editor as ordinary compiler
  diagnostics.
- **Any build system**: `litany check --units FILE --built` consumes a
  unit file — a small csexp roster of artifacts that Bazel, Make, or nix
  rules emit themselves. No dune is spawned and no build runs.
  `litany units --save` emits one from a dune workspace.

See [doc/manual/build-integration.md](doc/manual/build-integration.md)
for all the lanes, the in-build integration, and the unit-file format.

## Caching and parallelism

`litany check` caches per-unit results (content-addressed over the
artifact, source, configuration, selected rules, and the litany binary
itself, so a hit is byte-identical to recomputation by construction) and
analyzes units with parallel workers (`-j N`, default the machine's core
count). Neither is observable in the output: pages are byte-identical
warm or cold, at any worker count. `--no-cache` runs uncached;
`--cache-stats` prints one summary line.

## Output formats and CI

`litany check --format FMT`:

| Format | Channel | Shape |
| --- | --- | --- |
| `text` (default) | stdout | the report page: compiler-shaped `File`/`Warning` blocks with excerpts, carets, and fix lines, then one summary line — the grammar dune's diagnostic parser accepts, so the same page humans read is the one editors receive from a dune rule |
| `json` | stdout | JSON Lines: one finding object per line, one summary trailer |
| `github` | stdout | workflow annotations |

The format is `text` unless `--format` says otherwise; the environment
never selects one. `litany check` exits 1 on findings, so it works
directly as a CI gate.
CI never applies fixes: applying requires typing an applying command,
and CI types none.

## Documentation

The manual, in reading order:

- [getting-started.md](doc/manual/getting-started.md)
- [rules.md](doc/manual/rules.md) — the catalog, groups, tiers, project
  rules
- [configuration.md](doc/manual/configuration.md) — the `litany` file,
  selection semantics
- [suppression.md](doc/manual/suppression.md) — `allow`, `expect`, the
  audits
- [fixing.md](doc/manual/fixing.md) — the fix model
- [build-integration.md](doc/manual/build-integration.md) — in-build
  integration, non-dune builds, cache, workers, CI
- [adding-rules.md](doc/manual/adding-rules.md) — your own rules in your
  own binary, without a fork

For contributors: [doc/dev/design.md](doc/dev/design.md) is the
project's constitution — the laws, the unit contract, the adapters;
[doc/dev/rule-authoring.md](doc/dev/rule-authoring.md) is the rule
SDK guide, and the catalog extends by recompilation — a rule pack is an
ordinary library and a custom binary is one line
([doc/manual/adding-rules.md](doc/manual/adding-rules.md)).

## Development

```sh
dune build            # everything, including the litany binary
dune runtest test     # the test suites
```

## License

ISC — see [LICENSE](LICENSE).
