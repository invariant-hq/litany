# Build integration

Every lane feeds the same core, and the same digest admission gates every
join: a stale artifact makes its unit not judged in every lane — named,
and the run is not clean — never a stale finding.

Each lane also says whether the run is *vouched*: whether litany may rely
on the build that made the artifacts. A preprocessed unit is judged only
in a vouched run (nothing local can check that its `.pp.ml` was made from
the current source; otherwise it is not judged, cause `unvouched`),
whole-workspace rules run only in one, and a run that is not vouched is
never clean: exit 0 needs it, and the page says so in one line.

| Lane | Command | Needs dune | Vouched |
| --- | --- | --- | --- |
| dune (default) | `litany check` | yes, spawned | when the build exits 0 |
| dune, already built | `litany check --built` | no | yes — the caller's word that the build succeeded |
| in the build | `litany check` as a rule's action (one user-written stanza) | is a dune rule | yes — dune ran it after its deps built |
| one unit | `litany unit` | any build system's rule | yes |
| unit file | `litany check --units FILE` | no | only with `--built` |

Every lane reads the units the build left: the dune lanes walk the build
context's artifacts, each unit's library and kind named by its object
directory (`.NAME.objs` a library, `.NAME.eobjs` an executable or test);
a unit file names its own. Each artifact names the file its compiler read,
and litany pairs the unit with the source you edit from that path alone:
the same path in the source tree; else, for a preprocessed `x.pp.ml`, the
`x.ml` it was made from; else, for a `copy_files#` copy, the file its
`# 1 "PATH"` header names when that file has the copy's own name — an edit
to it since the build makes the unit stale, like any edited source.
Anything else — a plain `copy_files` copy, a rule's output — is
generated: its facts count, and no finding is reported at its `_build`
path.

## In the build: findings in your editor

Litany ships no generated build files. In-dune integration is one rule
you write yourself, under whatever alias you like (`lint` here):

```lisp
(rule
 (alias lint)
 (deps (alias_rec check))
 (action (run litany check)))
```

`dune build @lint` then runs the whole check inside the build:

```
$ dune build @lint
File "lib/inventory.ml", line 5, characters 17-40:
5 | let check t = if List.length t.stock = 0 then restock t else t
                     ^^^^^^^^^^^^^^^^^^^^^^^
Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
  fix (safe): t.stock = []

27 rules selected · 1 of 1 unit judged · 1 finding (1 fixable — run `litany check --fix`)
$ echo $?
1
```

The deps line is the whole contract. `(alias_rec check)` builds every
`.cmt` under the stanza's directory tree before the action runs and makes
the rule depend on them, so dune is both the build and the freshness
engine: the rule re-runs exactly when an artifact changed, and litany
never spawns dune from inside dune (the parent holds the project lock; a
child dune would deadlock against it). The report is scoped like the
deps: a rule at the workspace root lints the whole workspace; a rule in
a subdirectory's `dune` lints that subtree only, matching what its
`(alias_rec ...)` line keeps fresh — a wider report would depend on
whatever unrelated build history happens to sit in `_build`. Litany
detects the in-action vantage from its working directory — a dune action
runs inside the build context — walks that scope for artifacts, and
pairs them with
the real source tree the context mirrors, so findings anchor at editable
source paths. Per-unit digest witnesses gate every join exactly as in
every other lane; anything stale in the context is not judged, and named.

Sandboxing changes none of this. At `(lang dune 3.23)` every user rule
is sandboxed — the action runs in a staged mirror under
`_build/.sandbox` — but the sandbox is not a read boundary and stages no
artifacts for alias deps, so litany detects the sandboxed vantage and
walks the real build context against the real sources: the same report,
the same paths, on any dune language version, with no sandbox clause in
the stanza.

The page is the same one a terminal shows — there is no separate in-build
format. Its finding blocks are the exact grammar dune's diagnostic parser
accepts from a failing action, so findings land as ordinary dune
diagnostics and reach editors over dune RPC: add `@lint` to your watch
invocation (`dune build @default @lint -w`) and litany findings appear in
VS Code, Emacs, and Vim as compiler warnings, with no litany-side editor
code and no plugin. Dune shows the whole page in its console, summary
and roster lines included; its parser attaches whatever follows the last
block to that finding's message, so the last diagnostic an editor shows
carries the summary with it. A run that is not clean — findings, or
anything not judged — exits 1 and the rule fails: that is the design — the
alias is a gate. The page is `text` unless the action passes `--format`:
no environment variable selects another, so a CI machine that sets
`GITHUB_ACTIONS` still gets the page dune parses.

The workspace `litany` config file is read as usual, from the workspace
root the context mirrors, so the rule means what your checkout's config
says.

### `--fix` in the build

The writing variant is the corrections stanza — `--fix` in the action,
`(corrections produce)` on the rule; it requires `(lang dune 3.23)`:

```lisp
(rule
 (alias lint)
 (deps (alias_rec check))
 (corrections produce)
 (action (run litany check --fix)))
```

Inside a dune action litany never writes a source. Under this stanza
each file's fixes run the same pipeline as everywhere else — the editable source's
digest is re-checked against the admission-time witness, the fixes are
applied in memory, and the result must reparse ([fixing.md](fixing.md))
— and the fixed bytes are written as `<path>.corrected` files inside the
action's sandbox. Dune pairs each with the source it corrects, shows the
change as a diff anchored at that source, fails the build, and registers
a promotion; `dune promote` is what actually writes your tree:

```
$ dune build @lint
fix lib/inventory.ml: 1 proposed
1 fix proposed — review the diffs below; apply with: dune promote
File "lib/inventory.ml", line 5, characters 17-40:
5 | let check t = if List.length t.stock = 0 then restock t else t
                     ^^^^^^^^^^^^^^^^^^^^^^^
Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
  fix (safe): t.stock = []

27 rules selected · 1 of 1 unit judged · 1 finding (1 fixable) · 1 fix proposed
File "lib/inventory.ml", line 1, characters 0-0:
--- lib/inventory.ml
+++ _build/default/lib/inventory.ml.corrected
@@ -2,4 +2,4 @@
 
 let restock t = t
 
-let check t = if List.length t.stock = 0 then restock t else t
+let check t = if t.stock = [] then restock t else t
$ dune promote
Promoting _build/default/lib/inventory.ml.corrected to lib/inventory.ml.
```

The exit contract shifts with the transport: when at least one
correction was written the action exits 0, because dune processes
corrections only from actions that exit 0 — a nonzero exit would
silently drop them — and the diffs themselves fail the build, so
findings still gate. The promoted sources stale their artifacts; the
next `dune build @lint` rebuilds, re-runs the rule, and the loop settles
when the tree is clean. In watch mode that happens unprompted.

**The version story is one sentence:** in-dune fixing requires
`(lang dune 3.23)` and `(corrections produce)` on the rule; on older
dune, run `litany check --fix` from the terminal. Litany never writes a
source from inside dune, at any version — the single-writer principle
holds universally in-dune, with dune's own promotion as the writer — so
at an unsandboxed action vantage (which is what an older dune language
means; 3.23 sandboxes every user rule) `--fix` refuses and names both
lanes:

```
litany: refusing --fix: in-dune fixing requires (lang dune 3.23) and (corrections produce) on the rule — dune then shows fixes as diffs and dune promote applies them; on older dune, run litany check --fix from the terminal instead
```

Read-only reporting is untouched by the gate: the report rule works on
every dune language version.

**The one silent-drop hazard.** Litany cannot see the invoking stanza,
so it cannot tell whether the rule carries `(corrections produce)`. A
sandboxed `--fix` action without the field still writes its corrected
files — and dune discards them at teardown without a word: the build
goes green with the fixes dropped and the sources untouched. The
symptom is exactly that: a fix rule that builds green while `1 fix
proposed` keeps printing. If you see it, the rule is missing
`(corrections produce)`.

**Honest limits.** A rule in a subdirectory's `dune` file reports that
subtree only; the cross-module rules — `unused-export`, `dead-code` — make
a claim about the whole workspace, so there they are withheld, not run
over the part (`roster: project rules withheld (the roster is lib/, not
the whole workspace)`, exit 1). Run them from a rule at the workspace
root, or from the terminal or CI.

## `litany unit`: one unit, inside the build

The per-module gate, usable from any build system's rules (under dune the
whole-workspace rule above is the lane; this command is for build systems
that wire one rule per compilation unit):

```
$ litany unit inventory --cmt _build/default/lib/.inventory.objs/byte/inventory.cmt --source lib/inventory.ml
File "lib/inventory.ml", line 5, characters 17-40:
5 | let check t = if List.length t.stock = 0 then restock t else t
                     ^^^^^^^^^^^^^^^^^^^^^^^
Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
  fix (safe): t.stock = []

27 rules selected · 1 of 1 unit judged · 1 finding (1 fixable — run `litany check --fix`)
$ echo $?
1
```

Its argv is the roster: no subprocess, no lock, no workspace query. The
report is the same page as `litany check`, on stdout — finding blocks in
the shape dune's diagnostic parser requires, then the summary — and the
exit is the gate: 1 when not clean. The default rule set runs
and the workspace `litany` file is deliberately **not** read: a
per-module build rule must mean the same thing on every checkout.
Attribute suppression works as everywhere. A unit that cannot be admitted
is named on the page as not judged, with its cause, and the exit is 1,
because a one-unit gate that silently skipped would read as clean.

The argv names no stanza kind, but kind is a fact of every lane: an
artifact under dune's `.NAME.objs` directory belongs to a library, one
under `.NAME.eobjs` to an executable or test stanza, and the kind-gated
rules gate on that — as they do in an in-dune `litany check` rule. A clean
unit exits 0 with the default set.

The unit is checked against the interfaces it was compiled against, found
the way its compiler found them: along the load path the artifact records,
anchored at the directory the compiler ran in. For an artifact under a
dune build context (`_build/<ctx>/...`) that is the context root, where
dune runs every compile; anywhere else it is the directory `litany unit`
runs in, so run it from where your build ran the compiler. An interface
that moved or changed since the compile leaves the unit not judged
(`missing import`, `stale import`; exit 1), never a guess. A rule that wires one unit per action must
therefore make the unit's imported `.cmi` files visible to the action —
under a sandbox, declare them as dependencies.

## Unit files: any build system

The unit file is the one interface a foreign build system targets. Litany
can emit its own roster as one:

```
$ litany units --save litany.units
$ litany check --units litany.units --built
File "lib/inventory.ml", line 5, characters 17-40:
5 | let check t = if List.length t.stock = 0 then restock t else t
                     ^^^^^^^^^^^^^^^^^^^^^^^
Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
  fix (safe): t.stock = []

27 rules selected · 1 of 1 unit judged · 1 finding (1 fixable — run `litany check --fix`)
```

`litany units --dump` (the default action) prints the same document as
human-readable sexps; reading a dump is a working introduction to the
format:

```
$ litany units
(litany-units 1)
(compile-dir _build/default)
(unit (cmt _build/default/lib/.inventory.objs/byte/inventory.cmt) (library inventory) (kind lib))
```

`litany check --units FILE` consumes one from any producer — Bazel, Make,
or nix rules emit it themselves. No dune is spawned and no build runs:
this is the lane for foreign build systems (the default dune lane already
works beside a running watch server on its own). Per-unit witnesses still
gate every join; a stale or wrong file costs skips, never findings. The
file says nothing of the build that made its artifacts, so the run is
vouched only when you pass `--built` — your word that the build
succeeded. Without it preprocessed units are not judged, whole-workspace
rules do not run, and the run is not clean:

```
$ litany check --units litany.units
Warning 0 [not-judged]: nothing vouches for the build that made these artifacts — preprocessed units and project rules need it, and the run cannot be clean without it [unvouched]
  Hint: let litany check build, or pass --built after a build that succeeded

27 rules selected · 1 of 1 unit judged · not vouched · 0 findings
$ echo $?
1
```

### Format, for producers

Canonical s-expressions (csexp: atoms are length-prefixed raw bytes, so
any path round-trips; `--save` writes csexp, one form per line). In order:

1. `(litany-units 1)` — required header.
2. `(compile-dir <dir>)` — optional; the directory the compiler ran in,
   relative to where litany runs, like every path in the file. Each unit's
   recorded load path is anchored there to find the interfaces it was
   compiled against (a unit whose interfaces cannot be found, or have
   changed, is skipped as `missing import` or `stale import`). Defaults to
   `.`, the compile-in-place case; dune's is `_build/default`.
3. One `(unit ...)` form per unit. Fields, all `(key value)` atom pairs,
   in canonical order `source cmt cmti intf-source library kind`: at least
   one of `cmt`/`cmti` is required. `source` states the file findings
   anchor in; without it the artifact decides, by the pairing above. A
   stated source whose name differs from the file the compiler read (`x.ml`
   for `x.pp.ml`) is the one that file was made from, so the unit is judged
   only under `--built`. `intf-source` names the unit's `.mli`; `kind` is
   `lib`/`exe`/`test`.
   A unit without `kind` whose `cmt` (else `cmti`) path runs through a dune
   object directory takes the kind that directory names (`.NAME.objs` a
   library, `.NAME.eobjs` an executable). One whose path names no object
   directory has no kind: kind-gated rules are silent on it, and when no
   unit of the file has a kind they are withheld — the `roster:` line —
   which makes the run not clean (exit 1). Supply `kind` to have them run.

The schema is closed: unknown forms or fields, duplicates, and duplicate
`source` values are errors, refused with a byte offset. Forms of earlier
releases are refused naming them: `(complete ...)` (say `--built`
instead), `pp-source` (the artifact names the preprocessed file) and
`public` (every library is public; see `closed-world` in
[configuration.md](configuration.md)). A unit file that supplies
`library` and `kind` for every unit, read under `--built`, is a full
roster.

A file none of whose units has a kind withholds the kind-gated rules: the
summary enumerates them, one line each, so their zero findings never read
as a clean corpus, and the run is not clean:

```
roster: restricted-global-mutable-state withheld (kind-gated; no unit in this lane carries a stanza kind)
```

A unit whose artifact carries another compiler generation's magic number
is not judged, and the page names both versions; a store whose artifacts
*all* do is the same cause for every unit — one report, exit 1, never
read as clean in CI:

```
$ litany check --units store.units --built
Warning 0 [not-judged]: 2 units: built by OCaml 5.4; this litany reads 5.5 [wrong-magic]
  store/a.cmt, store/b.cmt
  Hint: install litany in the switch that built these artifacts

27 rules selected · 0 of 2 units judged · 0 findings · 2 not judged (wrong-magic 2)
```

A mixed store is several causes, one report each; `--list-units` lists
the per-unit reasons either way.

## The result cache

`litany check` caches per-unit results by default, so an unchanged unit
replays instead of re-analyzing. The key covers everything that can
change a unit's result: the artifact digests, the directory its compiler
ran in, the unit's roster entry, the `litany` file, the voucher, the
selected rules, and the litany binary itself. The files the unit was
paired with — its compiler input, its source and interface — and the
compiled interfaces it was resolved against are recorded with the result
and re-checked before it replays. A changed component is
a miss and a recompute — never a stale replay — and a corrupt entry
counts as a miss and heals on the next store. Output never varies with
cache state: pages are byte-identical warm or cold.

| Control | Effect |
| --- | --- |
| `--cache-dir DIR` | store under `DIR` |
| `LITANY_CACHE_DIR` | store under it when no flag is given |
| neither | `$XDG_CACHE_HOME/litany`, else `~/.cache/litany` |
| `--no-cache` | run uncached |
| `--cache-stats` | one diagnostic line on stderr after the run |

```
$ litany check --cache-stats 2>&1 | tail -1
litany: cache: 0 hits, 1 misses, 1 stored, 0 evicted
$ litany check --cache-stats 2>&1 | tail -1
litany: cache: 1 hits, 0 misses, 0 stored, 0 evicted
```

Every run ends with a sweep —
entries unread for 30 days are evicted, and cache directories of deleted
workspaces are collected. There is no clean command; the sweep is the
maintenance, and `rm -r` on the cache directory is always safe.

## Parallel workers

`litany check -j N` (`--jobs N`) analyzes units with `N` worker
processes; the default is the machine's core estimate. Workers shard
units, never traversal, and the page is byte-identical for every `-j` —
worker count is unobservable in the output. A worker that dies mid-run
costs its shard as not-judged units naming the signal, never a silent
hole (exit 1):

```
litany: worker lost (killed by SIGKILL); 1 unit of its shard skipped
File "lib/b.ml", line 1:
Warning 0 [not-judged]: unreadable artifact — worker lost (killed by SIGKILL) [unreadable]
  Hint: rebuild to regenerate the artifacts

27 rules selected · 1 of 2 units judged · 0 findings · 1 not judged (unreadable 1)
```

`--fix` runs single-process this release — the write lane and
build-spanning convergence are serial by design — and says so when given
a larger `-j`.

## In an agent's loop

A coding agent's harness runs litany after each edit. The hook is one
line:

```sh
litany check >&2 || exit 2
```

The page goes to standard error, where the harness shows it to the
agent, and any exit but 0 blocks it: 1 is a finding or something not
judged, 2 is litany unable to run. A workspace that already has findings
would make every edit block on findings the agent did not cause, so give
the paths the agent touched, relative to the workspace root:

```
$ litany check lib/inventory.ml lib/store.ml
```

The findings printed and counted — the page, the summary, the exit code,
the `json` trailer — are those whose file is one of the paths or under
one of them (a path may be a directory), and `--fix` applies only the
fixes in them. Every unit is still judged as without paths, so the result
cache is shared between the two invocations. What was not judged is never
restricted: a unit not judged anywhere — a file elsewhere that does not
compile, a stale artifact — is reported and still makes the run exit 1. A
path that names no file or directory is refused (exit 2), so a typo never
reads as clean. `litany explain` says what any bracketed name on the page
means and what to do.

## CI

`litany check` exits 1 when the run is not clean — an open finding, or
anything not judged — so it works directly as a CI gate. On GitHub
Actions, `--format github` turns findings into workflow annotations (the
format is never chosen from the environment):

```
::warning file=lib/inventory.ml,line=5,col=18,endColumn=41,title=needless-list-length::comparison through List.length is a needless emptiness test fix (safe): t.stock = []
```

CI never applies fixes: applying requires typing `--fix` — into a shell
or into a rule's action — and CI types neither. Bots that post suggested
changes consume the `json` format, which carries each finding's fix.

## Output formats

`litany check --format FMT`:

| Format | Channel | Shape |
| --- | --- | --- |
| `text` (default) | stdout | the report page: per finding a compiler-shaped block — `File "…", line L, characters A-B:`, the quoted line with carets, `Warning 0 [rule]: message`, the fix line — then one summary line; the exact grammar dune's diagnostic parser accepts, so it is also the in-build format |
| `json` | stdout | JSON Lines: one finding object per line, then one summary trailer object |
| `github` | stdout | workflow annotations |

```
$ litany check --format json
{"rule":"needless-list-length","severity":"warning","file":"lib/inventory.ml","line":5,"col":17,"end_line":5,"end_col":40,"message":"comparison through List.length is a needless emptiness test","fix":{"title":"compare with []","replacement":"t.stock = []","applicability":"safe","edits":[{"start":78,"stop":101,"text":"t.stock = []"}]}}
{"summary":{"schema":1,"rules_selected":27,"findings":1,"fixable":1,"fixable_unsafe":0,"units":1,"linted":1,"facts_only":0,"suppressed":0,"not_judged":0,"ignored":0,"rules_withheld":0,"build_failed":false,"vouched":true,"skipped":[],"failures":[],"degraded":[],"notes":[],"accepted":[],"dropped":0,"roster":[],"withheld":[],"exit":1}}
```

The trailer's `fixable` counts the findings whose fix `--fix` applies,
and `fixable_unsafe` those whose fix only `--fix --unsafe` applies. Every
finding's `severity` is `warning`. The trailer's `withheld` array names
each selected rule that could not run in this lane, with the reason (today: kind-gated rules, when no unit of
the lane carries a stanza kind, declared or named by a dune object
directory) — the `roster:`
withheld rows of the text page. A rule listed there reported nothing because it did not run.

Positions: `text` and `json` use the compiler's own convention (0-based,
end-exclusive byte columns); `github` uses 1-based columns. `json` edits
are byte offsets into the source. Paths whose bytes are not valid UTF-8
get a reversible `path_bytes` hex twin beside the lossy `file`.

The two machine formats render the report page only: they refuse `--fix`
and `--list-units`, and anything else the run prints (a failed build's
output, rename warnings) keeps its own channel — as does the text page's fix
narration under `--fix`. A dune rule parses only output that starts with
`File `, so a rule whose action prints anything before the first finding
(a rename warning, the fix narration) still fails the build but serves no
diagnostics for that run. Output order is total and byte-deterministic
across runs: sorted by path, byte offset, rule name.

## A custom binary: extending the catalog

Litany extends by recompilation — no dynlink, which keeps the result
cache's binary-digest key honest. A rule pack is an ordinary library
written against `open Litany` (see
[rule-authoring](../dev/rule-authoring.md)); a custom binary passes the
extended catalog where the stock composition root passes the built-in one.
The whole binary is this file (compiles as written against the `litany` +
`litany_rules` pair):

```ocaml
(* main.ml — the whole custom binary: the stock catalog plus your rules. *)
let () =
  let root = "." in
  let rules = Litany_rules.all @ My_rules.all in
  let progress = Litany.Progress.v ~enabled:true ~jobs:1 in
  let code =
    match Litany.Adapter.Dune.roster ~progress ~root () with
    | Error e -> Litany.Driver.refuse "%a" Litany.Adapter.Dune.pp_error e
    | Ok (roster, build) ->
        let cache =
          Litany.Driver.Result_cache.setup ~cache_dir:None ~no_cache:false
            ~root ~rules
        in
        let rebuild () = Litany.Adapter.Dune.roster ~progress ~root () in
        let code =
          Litany.Driver.run_check ~progress ~rebuild:(Some rebuild)
            ~format:Litany.Driver.Text ~jobs:None ~cache roster
            ~build_failed:(build = Litany.Adapter.Dune.Failed)
            ~rules ~catalog:rules ~keep:None ~paths:[] ~fix:None
            ~explain_withheld:false
        in
        Option.iter
          (fun c -> Litany.Driver.Result_cache.finish c ~stats:false)
          cache;
        code
  in
  exit code
```

with the two-stanza build:

```
(executable
 (name main)
 (libraries litany litany_rules my_rules))

; the rule pack, in its own directory: [litany] is its only dependency
(library
 (name my_rules)
 (libraries litany))
```

Flags, selection, the config file, and the other subcommands are the stock
`bin/`'s value-add; none of them is required. `Litany.Driver.run_check` is
the whole run — the engine pass, the admission listing's skips, the report
page, the exit code under the 0/1/2 contract — and each argument shown is
the stock binary's default. To lint artifacts without dune, swap the
roster call for a unit file's (`Litany.Adapter.Unit_file.decode`, then
`Litany.Roster.with_vouched true` if the build that made them succeeded)
and pass `~rebuild:None ~build_failed:false` — that lane runs one pass
over existing artifacts. For the
full CLI instead, copy `bin/` from the litany tree: the catalog is spelled
at exactly one site (`Cli_common.catalog`), so the copy's whole delta is
that line.
