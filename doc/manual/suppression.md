# Suppression

One attribute, with a mandatory reason, in the payload form
`"rule-name: reason"`:

- `[@litany.allow "rule: reason"]` — accepts the matching findings in its
  scope.

Attach it to any expression or item. The floating form scopes to the
rest of the file:

```ocaml
[@@@litany.allow "suspicious-catch-all-handler: best-effort cleanup, every failure ignored"]
```

An accepted finding still counts, and the summary says so:

```ocaml
let check t =
  (if List.length t.stock = 0 then restock t else t)
  [@litany.allow "needless-list-length: benchmarking the walk itself"]
```

```
$ litany check
27 rules selected · 1 of 1 unit judged · 0 findings · 1 accepted
```

`--format json` lists each accepted finding, with its reason, in the
trailer's `accepted` array.

## The audit

An `allow` that accepts nothing is itself a finding, `unused-allow`, so
acceptances cannot rot. Its deletion is offered as an *unsafe* fix: a rule
that regresses and stops reporting must not have its acceptances erased by
`--fix` alone. `litany check --fix --unsafe` deletes it.

```
$ litany check
File "lib/inventory.ml", line 7, characters 2-70:
7 |   [@litany.allow "needless-list-length: benchmarking the walk itself"]
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
Warning 0 [unused-allow]: allow "needless-list-length" matched no finding
  fix (unsafe): delete the unused allow
```

The audit is gated on the named rule having *judged* that unit —
selected, run, not failed, and the unit judged — because the absence of a
finding is only evidence when the rule looked. A directive naming a known
rule that did not run this invocation, or sitting in a unit that was not
judged, is inert, not audited. Syntactic facts are audited
unconditionally: an unknown rule name (with a did-you-mean hint), an
engine-owned audit name, a text rule (attributes never cover those; see
below), a malformed payload (a missing `:` or an empty reason — the reason
is not optional), and the retired `[@@litany.root]`, in an implementation
or an interface.

The auditor answers to no directive: nothing suppresses `unused-allow`,
and no rule may take its name.

## Dead code

On a declaration, an `allow` for `dead-code` makes the declaration a root
of the dead-code collector: it and everything it uses stay alive (an
output filter could not keep the callees alive). Write it on the `.ml`
binding or on the `.mli` value description; on a module, it roots every
value inside. It names `dead-code` alone: under `(closed-world true)`, a
rooted export that no other unit uses is still an `unused-export`
finding.

```ocaml
val migrate : (string * int) list -> (string * int) list
[@@litany.allow "dead-code: run by the ops console"]
```

## Semantics

- **Matching is byte-span containment** against litany's own pre-PPX parse
  of the source. A directive covers the findings whose location its scope
  contains, so suppression works even when a PPX rewrites the node away.
  The innermost covering directive wins.
- **Scope** is the attributed expression or item; floating `[@@@...]`
  covers from its position to the end of the file.
- **Former rule names** (tombstone aliases) match, with a rename note in
  the summary.
- **Retired rule names** are unknown names: the attribute audits as
  `unknown rule` and should be deleted
  ([rules.md](rules.md#renames-and-retirements)).
- **Text rules** (`Rule.source`, for custom catalogs; the built-in
  catalog has none since `trailing-whitespace` and `missing-final-newline`
  retired) are never attribute-suppressed; their findings are not tied to a parse node.
  Configuration's `per-path` selects their reports away instead
  ([configuration.md](configuration.md)).
- **In a unit whose source does not parse** (cppo and kin), attribute
  suppression is unavailable; typed rules still run and the summary notes
  the degradation.

## Retired and deprecated attributes

- `[@litany.expect "rule: reason"]` is deprecated: it reads exactly as
  `allow` — same matching, same audit (`unused-allow`, with the same
  unsafe deletion). Rename it to `allow`.
- `[@@litany.root "reason"]` is retired: it is an `unused-allow` finding at
  the attribute, naming its replacement, `[@@litany.allow "dead-code:
  reason"]`.

## Interaction with `--fix`

Findings hidden by `allow` are excluded from fix application everywhere —
`--fix` at the shell and inside the build alike. If you do not want a
safe fix, you do not want the finding: write the `allow` and the edit
disappears with it. The one exception is litany's own rule test suites,
where an accepted finding's fix produces the `.fixed` golden.

## Suppression vs. selection

| Instrument | Granularity | Audited | Rule still runs |
| --- | --- | --- | --- |
| `--ignore` / config `ignore` | rule, whole run | no | no |
| config `per-path` (reason mandatory) | rules × paths | no | yes (reports dropped) |
| `[@litany.allow]` | one construct | yes (`unused-allow`) | yes |
