# Rules

`litany rules` lists the catalog, one rule per line — name, group,
stability, fix promise, default state, summary:

```
$ litany rules
dead-code                                   suspicious   nursery  never      off  value declaration no root reaches
deep-nesting                                style        nursery  never      off  function nesting branches deeper than the configured limit
disable-all-warnings                        suspicious   stable   never      on   a warning attribute disables every warning
eta-reducible-forwarding                    style        nursery  never      off  binding that only forwards its arguments
ignored-result                              restriction  stable   never      off  result or option value is discarded by a wildcard binding
invalid-function-comparison                 correctness  stable   never      on   structural comparison with a function operand
invalid-hashtable-key                       suspicious   stable   never      on   polymorphic Hashtbl lookup on a key proved functional
...
89 rules · 28 on by default (stable correctness, suspicious, perf) · 4 pedantic (outside all) · 17 restriction (cherry-picked; outside all) · 18 nursery
```

The table derives from the same declarations the engine runs, so it cannot
drift from behavior. `--format json` prints the same catalog as JSON
Lines, one object per rule, for tools and agents:

```
$ litany rules --format json | grep restricted-dependency
{"name":"restricted-dependency","group":"restriction","stability":"stable","fix":"never","options":["forbid"],"on_by_default":false,"summary":"reference to a dependency forbidden by workspace policy"}
```

`options` lists the option keys a rule accepts in its config form
([Per-rule options](#per-rule-options)), empty for a rule that takes none.

## Groups are policy

The group is the semantic category of what a rule detects, and the
default set follows from it:

| Group | Detects | Default |
| --- | --- | --- |
| `correctness` | code that is wrong as written | on |
| `suspicious` | code that is probably not what you meant | on |
| `perf` | needless work | on |
| `style` | a simpler exact spelling, with a fix | off |
| `pedantic` | true, but rarely acted on, or an opinion | off — and outside `all` |
| `restriction` | legitimate code, restricted by house policy | off — and outside `all` |

Each group has one definition, the test a reviewer applies when a rule
is added or regrouped (the same text is in `lib/rule.mli`):

- `correctness` — code that is wrong as written: it raises, answers a
  constant, or computes something other than what it spells, whatever
  the program around it intends.
- `suspicious` — code that is probably not what was meant: legal,
  sometimes intended, but misleading enough that a maintainer reading
  the finding usually changes it.
- `perf` — needless work: an equivalent spelling allocates, traverses,
  or copies less.
- `style` — a simpler exact spelling exists: the rewrite is exact
  (shipped as a fix where it can be), and maintainers take it when
  offered.
- `pedantic` — true by contract, but maintainers rarely act on the
  finding (would-act near zero in the
  [graduation record](../dev/graduation-record.md)) or the rule encodes
  an opinion. Selected by `pedantic` or by name only.
- `restriction` — legitimate code, restricted by house policy.

There is no severity: every finding, whatever its group, prints in the
one form `Warning 0 [RULE]: MESSAGE`, the form whose rule name dune keeps,
and any finding makes the run exit 1.

`restriction` is different in kind from the tiers above it: a pedantic
finding is true of the code but seldom worth the change, while a
restriction finding flags code that is fine in general — partiality, `Obj.magic`,
printing — and is a finding only because the workspace adopted the
policy. Each rule's doc answers *Why restrict this?* rather than *Why is
this bad?*. Restriction rules are cherry-picked by exact name; a bare
whole-group `restriction` in select/extend works but warns once
([configuration.md](configuration.md)).

## Stability

- `stable` — graduated; eligible for the default set per its group.
- `nursery` — where new rules start. Off regardless of group under every
  selection token except `nursery` or the exact name. A nursery rule
  graduates on corpus evidence — a reviewed run over real code — without
  changing its name or group.

The default set is exactly the stable `correctness`, `suspicious`, and
`perf` rules; `all` is every stable rule outside `pedantic` and
`restriction`. The full catalog is
`--select all,pedantic,restriction,nursery`:

```
$ litany check --select all,pedantic,restriction,nursery 2>&1 | tail -1
89 rules selected · 1 of 1 unit judged · 5 findings (1 fixable — run `litany check --fix`)
```

## Fix promise

The `fix` column is a promise enforced in the rule's tests: `never` (no
fix, ever), `sometimes` (a fix when it can be constructed safely — for
example, when the operand's source text slices cleanly), `always`. Whether
a given fix is safe or unsafe is per-finding; see [fixing.md](fixing.md).

## `litany explain`

One rule's documentation — header, policy line, then the full rule doc:

```
$ litany explain needless-list-length
needless-list-length — List.length compared with 0 or 1 to test emptiness
perf · stable · since 1.0 · fix: sometimes · on by default

Comparing `List.length` with a constant zero or one to ask "is this
list empty?" walks the whole list to answer a constant-time question.

    (* bad *)  if List.length xs = 0 then …
    (* good *) if xs = [] then …

Fires only when `List.length` and the comparison operator both resolve to
their `Stdlib` declarations and the relation is logically equivalent to
emptiness or non-emptiness ...
```

Every rule page states what it fires on and what it deliberately does not
fire on. Both halves are contract: each named negative has a fixture line
in the rule's test suite.

`litany explain` answers for every other name the page prints in
brackets: `not-judged`, each cause of something not judged (`stale`,
`stale-import`, `missing-import`, `wrong-magic`, `missing-source`,
`missing-artifact`, `unvouched`, `unreadable`, `partial-or-packed`,
`modified-during-run`, `build-failed`, `rule-raised`), `withheld` from
the `roster:` lines, and the engine-owned `unused-allow`:

```
$ litany explain stale
stale — a unit whose source changed since the compiler read it

The artifact describes other bytes than the file holds now, so nothing
in it can be checked against the file.

What to do: build, then check again.
```

Unknown names get a suggestion, never a guess:

```
$ litany explain needless-list-lenght
litany: unknown name "needless-list-lenght" (did you mean "needless-list-length"?)
```

## Judging what you touched

`litany check PATH…` shows only the findings in the paths given — files
or directories, relative to the workspace root. The page, the summary's
counts, the exit code, and `--fix` cover those findings alone; every
unit is still judged, and what was not judged is reported wherever it
is, so the run is clean only when the paths hold no finding and nothing
anywhere went unjudged. A coding agent's hook is one line,
`litany check >&2 || exit 2`, given the paths the agent touched when the
workspace has old findings. See [getting-started.md](getting-started.md)
and [build-integration.md](build-integration.md).

## Identity, not spelling

Rules match resolved declarations, not names. `Pat.ident
"Stdlib.List.length"` fires on `module L = List` and opened uses alike,
and never on a local `let length` or a shadowing `module List`: the
typedtree records which declaration each identifier denotes, and litany
compares that. There is consequently no "unless you aliased it" fine print
anywhere in the catalog.

## Project rules

`unused-export` and `dead-code` are cross-module rules: every admitted
unit contributes its value declarations and their uses, read from the
typed tree, and one report runs over the whole workspace. Both are
nursery, so ordinary selection gates them — there is no dedicated flag.
On a workspace whose `lib/legacy.ml` no other unit references, in a
closed world:

```
$ litany check --select unused-export,dead-code
File "lib/legacy.mli", line 1, characters 0-56:
1 | val migrate : (string * int) list -> (string * int) list
    ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
Warning 0 [dead-code]: migrate is unused

2 rules selected · 3 of 3 units judged · 1 finding
```

- **`dead-code`** reports every value declaration that no root reaches —
  forward closure from the roots — once, as "unused" or as "used only by
  unused code" naming one dead user. Dead islands (mutual recursion
  included) are reported whole.
- **`unused-export`**, under `(closed-world true)`, reports a live
  exported value every user of which is in its own unit. It never fires
  on a declaration `dead-code` reports.

A unit is its object directory and its compilation unit name, so two
executables each with a `main.ml` are two units. Candidates are value
declarations in the unit's own files: module-level bindings (through
submodules) of the `.ml`, and the `.mli` line for an export, where the
finding anchors when the unit has one. A functor instance's members,
values in a functor's body, and generated declarations are never
reported; constructors, fields, types and modules are out of scope. An
inclusion check — a module ascription, a functor application, packing a
first-class module — uses the definitions it requires. `litany explain
unused-export` and `litany explain dead-code` state each rule's claim.

### Roots

The roots are:

- every module-level effect of every unit (`let () = ...`, a bare
  expression, a functor application), tests included;
- exports of libraries — every library is public, with or without a
  `public_name`: external consumers exist outside any universe litany can
  enumerate. `(closed-world true)` in the config file removes this
  default; see
  [configuration.md](configuration.md);
- declarations carrying an `allow` for `dead-code`, with its reason, in
  the `.ml` or the `.mli` (what they use stays alive too; see
  [suppression.md](suppression.md#dead-code)):

```ocaml
val migrate : (string * int) list -> (string * int) list
[@@litany.allow "dead-code: run by the ops console"]
```

### The withhold gate

A project rule's claim is universally quantified — "no other unit uses
this" — so it runs only over the complete universe. One skipped roster
unit withholds every project report for the run; findings are never
emitted over a partial universe. The summary names the blockers, and
`--explain-withheld` spells out which skip blocked which rule. Withheld
rules were not judged, so the run is not clean (exit 1):

```
$ litany check --built --select unused-export,dead-code --explain-withheld
File "lib/legacy.ml", line 1:
Warning 0 [not-judged]: stale — the source changed since the compiler read it [stale]
  Hint: build, then check again

2 rules selected · 2 of 3 units judged · 0 findings · 1 not judged (stale 1) · 2 rules withheld
roster: project rules withheld (lib/legacy.ml: stale — the source changed since the compiler read it)
withheld dead-code: blocked by lib/legacy.ml (stale — the source changed since the compiler read it)
withheld unused-export: blocked by lib/legacy.ml (stale — the source changed since the compiler read it)
```

A rebuild restores the universe, and the flag also answers when nothing
was withheld:

```
$ litany check --select unused-export,dead-code --explain-withheld | tail -1
withheld: nothing — dead-code, unused-export ran over the complete universe
```

A run that is not vouched — a unit file read without `--built`, a build
that failed — never runs project rules, and neither does a unit file
without ownership metadata; the admission listing says
`roster: not vouched (project rules unavailable)` or
`roster: none (project rules unavailable)`. See
[build-integration.md](build-integration.md).

## Renames and retirements

A renamed rule keeps its former names as tombstone aliases. The old name
still works in selection, configuration, and `allow`/`expect` attributes,
with a rename warning naming the new spelling.

A retired rule has left the catalog. Its name is then unknown like any
other: a configuration or flag naming it is refused with the usual
`unknown rule or group` error, and an `allow`/`expect` attribute naming
it is an `unused-allow` audit finding (`unknown rule`). Delete the entry.
Retired so far:

| Rule | Reason |
| --- | --- |
| `manual-case-guard` | no reviewed finding was acted on, and its advice contradicted `manual-boolean-operator` on the same code |
| `manual-format-quoting` | its `%S` rewrite applied OCaml escaping to text in another syntax |
| `missing-final-newline` | layout is the formatter's job; use ocamlformat |
| `quadratic-string-concat-chain` | a fixed chain of `^` is not quadratic, and no reviewed finding was acted on |
| `trailing-whitespace` | layout is the formatter's job; use ocamlformat |

The evidence for each is in the
[graduation record](../dev/graduation-record.md#retirements).

## Per-rule options

A rule may declare options, set in the config file's `(rule <name> ...)`
form and documented on its `explain` page. Four rules take options:

- `restricted-dependency (forbid <path> (use "<replacement>")) ...` — the
  configured deny-list; each ban names its replacement, and the remedy
  appears verbatim in the finding;
- `restricted-export-name (forbid-suffix <s>) (max-underscores <n>)` —
  the export naming policy;
- `long-function (limit <n>)` and `deep-nesting (limit <n>)` — the size
  limits ([below](#size-limits)); `limit` is required.

See [configuration.md](configuration.md).

## Size limits

Two `style` rules measure each item — a structure-level `let` binding,
reached through modules, functors, `include` and constraints, each member
of a `let rec … and …` apart — and report the items over a limit:

```
(rule long-function (limit <n>))
(rule deep-nesting (limit <n>))
```

`long-function` counts the lines of the item that hold code: neither blank
nor inside a comment, read from the source you edit. An item with no
parameter, no function literal and no `if`, `match`, `try` or loop is data
and is not measured. `deep-nesting` counts nested branching: one level for
each branch of an `if` (an `else if` chain is flat), for each case of a
`match`, `function` or `try` with two or more cases, and for the body of a
loop; function literals, `let`, sequences, `&&` and `||` add nothing.
Neither is a complexity score. `litany explain` gives each rule's full
definition.

Both are in the nursery, so they run only when `nursery` or their name
selects them, and are inert until a form sets `limit`. There is no
default: a form without `limit` is a configuration error. The limit is the
workspace's to choose, from its own code. One way, after Alves, Ypma and Visser
("Deriving metric thresholds from benchmark data", ICSM 2010): weigh each
item by its lines of code, and read the limit off the weighted
distribution — the value below which 70%, 80% or 90% of the code lies. A
limit at the 90% point reports the items that hold the last tenth of the
code, wherever it sits in the item count.

To measure, set the limit to 0 and select the rule; each measured item
then reports its count (`deep-nesting` reports every item at depth 1 or
more):

```
(rule long-function (limit 0))
(rule deep-nesting (limit 0))
```

```
$ litany check --select long-function,deep-nesting
```

As an example, the measured items of two snapshots of one 1,200-unit
workspace (295 and 541 units judged; data items excluded):

| | snapshot A | snapshot B |
|---|---|---|
| measured items | 2,852 | 11,079 |
| `long-function`: p50, p90, p99, max | 5, 23, 75, 695 | 5, 25, 87, 695 |
| items over 70 lines, and the code they hold | 1.23%, 23.7% | 1.53%, 19.5% |
| `long-function` at 70%, 80%, 90% of the code | 51, 94, 695 | 46, 68, 156 |
| `deep-nesting`: p50, p90, p99, max | 1, 2, 3, 5 | 1, 2, 4, 7 |
| `deep-nesting` at 70%, 80%, 90% of the code | 1, 2, 2 | 2, 3, 3 |

Snapshot A's 90% point is five lookup functions of 695 one-line cases
each: a few long items move the weighted points, so read more than one,
and let such a table carry an `allow` with its reason rather than set the
limit.
