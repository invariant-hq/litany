# Adding your own rules

A house rule needs no fork of litany. Write the rule as an ordinary
library against `litany`, then build your own binary: the stock catalog
plus your rules, handed to the same command line the `litany` binary
runs. Every command (`check`, `rules`, `explain`, `unit`, `units`), the
`litany` file, suppression, and the exit contract then know your rules
exactly as they know the built-in ones.

The `litany` package installs three libraries:

| Library | Module | What it is |
| --- | --- | --- |
| `litany` | `Litany` | The rule-author SDK, and the driver machinery behind it. |
| `litany.rules` | `Litany_rules` | The built-in catalog: one module per rule, plus `Litany_rules.all`. |
| `litany.cli` | `Litany_cli` | The command line, as one function over a catalog. |

They are found the usual way: with the `litany` package installed in the
switch your project builds with, or with the litany sources vendored in
your dune workspace.

## The binary

```
; rules/dune: the rule pack; litany is its only dependency
(library
 (name my_rules)
 (libraries litany))

; bin/dune: your linter
(executable
 (name main)
 (public_name my-litany)
 (libraries litany litany.rules litany.cli my_rules))
```

```ocaml
(* bin/main.ml *)
let () = Litany_cli.main (Litany_rules.all @ My_rules.all)
```

`My_rules.all` is your list of `Litany.Rule.t` values. `Litany_cli.main`
takes an optional `~name`, the program name in help and in command-line
errors (default `litany`). The stock binary is the same line with
`Litany_rules.all` alone.

Leave out the stock catalog and the binary runs your rules alone; take
part of it (`List.filter` on `Litany_rules.all`) and it runs that part.

## Names

Every rule name and every former name (`renamed_from`) in the catalog
must belong to one rule. A clash is refused before any command runs,
naming both rules:

```
$ my-litany rules
litany: the catalog claims "dead-code" twice: the name of rule "dead-code" (catalog entry 1) and the name of rule "dead-code" (catalog entry 90)
```

So a rule of yours cannot shadow a built-in one by accident. Prefix your
rules' names with something of your own (`house-exit`), since later
litany releases add names to the stock catalog.

## Writing the rules

[rule-authoring](../dev/rule-authoring.md) is the guide: the rule file,
its metadata, the match, the fix, and the test discipline. A rule opens
`Litany` and uses only the SDK, the eight modules in the first section
of `lib/litany.mli` (`Span`, `Fix`, `Finding`, `Source`, `Unit`, `Pat`,
`Rule`, `Ctx`) and the compiler modules it re-exports. That list is the
compatibility promise. `open Litany` also puts the driver machinery in
scope (`Engine`, `Driver`, `Render`, ...); it is not part of the SDK and
may change in any release.

The result cache is keyed by the binary's digest, so your binary's
results never mix with another litany's.
