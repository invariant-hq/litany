# Unreleased

### Behaviour changes

- **Breaking: each run is vouched for, or not.** A run is vouched when
  litany may rely on the build that made its artifacts: `litany check`
  whose build exited 0, the new `--built` flag (your word that the build
  you ran succeeded; it skips the build), an in-dune `litany check` rule,
  and `litany unit`. A unit file is vouched only with `--built`. A unit
  compiled from a preprocessed input is judged only in a vouched run
  (otherwise not judged, cause `unvouched`); project rules run only in a
  vouched run with every unit judged; and a run that is not vouched never
  exits 0 — the page says why in one `[unvouched]` line. The listing says
  `roster: not vouched`, and the JSON trailer gains `"vouched"`. A rule in
  a subdirectory's `dune` file withholds project rules: its roster is that
  subtree, not the whole workspace.
- **Breaking: removed flags and forms**, each with its replacement:
  - `--no-build`: `--built`, after a build that succeeded.
  - `--trust-build`: `--built`.
  - `--cmt-root DIR` and the artifact walk (`Litany.Adapter.Walk`): build
    in place and run `litany check --built`, or write a unit file
    (`--units FILE --built`).
  - The unit file's `(complete false)` form: a decode error naming it; the
    file names artifacts, and `--built` says whether to rely on them.
    `Roster.complete` and `?complete` are gone with it.
  - The unit file's `pp-source` field: a decode error naming it; the
    artifact names its compiler input.
  - The unit file's `public` field and roster visibility
    (`Roster.visibility`, `Unit.visibility`): a decode error naming it.
    Every library is public, with or without a `public_name`;
    `(closed-world true)` makes library exports candidates for
    `unused-export` and `dead-code`, and `restricted-public-exception` now
    reports every library.
- **Breaking: a unit is paired with its source from its artifact.** The
  compiler's input is the path the artifact records; the source findings
  anchor in is that path under the source tree, else `x.ml` for an
  `x.pp.ml`, else the file a `copy_files#` copy's `# 1 "PATH"` header
  names when it has the input's basename — its findings and fixes now
  land there, and an edit to that file since the build makes the unit
  stale. Anything else (a plain copy, a rule's output) is generated:
  facts only, no finding at a `_build` path. The dune lane no longer reads
  `dune` files: a unit's library and kind come from its object directory,
  so a `(test)` stanza's units are executables. The unit file's `source`
  field is optional, `litany units` saves none, and a unit whose artifact
  could not be decoded is named by its artifact path.
- **Breaking: one suppression attribute, with a reason.**
  `[@litany.allow "RULE: REASON"]` is the one attribute; an allow without
  a reason is an `unused-allow` finding at the attribute. Each change and
  what replaces it:
  - `[@litany.expect "RULE: REASON"]` is deprecated: it reads exactly as
    an allow (same matching, same audit). `unfulfilled-expect` is gone: a
    stale expect is an `unused-allow` finding, and a config or flag naming
    `unfulfilled-expect` gets the unknown-rule error. Rename `expect` to
    `allow`.
  - `[@@litany.root "REASON"]` is retired: it is an `unused-allow` finding
    at the attribute, in an implementation or an interface. On the
    declaration, write `[@@litany.allow "dead-code: REASON"]`: it makes
    the declaration a root of the dead-code collector, so it and what it
    uses stay alive.
  - The `unused-allow` deletion fix is unsafe: `--fix` alone keeps a
    stale allow, `--fix --unsafe` deletes it, so a rule that regresses
    does not silently erase its acceptances.
  - A `(per-path ...)` form without `(reason ...)` does not parse (exit 2,
    `(per-path ...) requires (reason ...)` at the form's line), whatever
    it ignores; add the reason.
  - The text summary counts accepted findings as `· N accepted` (was
    `· N suppressed`); the JSON trailer lists each in a new `accepted`
    array with its rule, location, message and reason (the `suppressed`
    count keeps its name).
  - `Litany.Engine.Report.expected` and `Suppress.Directive.kind` are
    gone; `Config_file.Per_path.reason` is a `string`.
- **Breaking: dead code read from the typed tree, by declaration.**
  `dead-code` and `unused-export` build one graph: a node per value
  declaration of a unit's own files, an edge per use, read from the typed
  tree. Each change:
  - `dead-code` reports every value declaration no root reaches — a
    module-level definition as well as an export — once, as `NAME is
    unused` or `NAME is used only by unused code (USER)` (was `NAME is
    never used in this workspace`). The roots are every module-level
    effect of every unit, tests included; library exports unless
    `(closed-world true)`; and declarations carrying an allow for
    `dead-code`, in the `.ml` or the `.mli`.
  - `unused-export`, under `(closed-world true)`, reports a live export
    every user of which is in its own unit. It never fires with
    `dead-code` on one declaration, and an allow for `dead-code` no
    longer exempts a declaration from it (the allow names `dead-code`
    alone). In the open world it reports nothing.
  - A qualified use (`Alpha.used`) names that declaration, not its whole
    unit; a use a rewriter wrote counts; a functor instance's members
    (`SM.add_to_list`, at the standard library's `map.mli`) are never
    candidates; an inclusion check (an ascription, a functor
    application, packing a first-class module) uses the definitions it
    requires.
  - A unit is its object directory and its name: two executables each
    with a `main.ml` no longer withhold the project rules.
    `Engine.Report.Ambiguous`, its roster line and the JSON roster's
    `ambiguous` state are gone.
  - `Unit.deps`, `Unit.Dep`, `Unit.unit_refs` and `Unit.implementations`
    are gone; `Unit.declaration_dependencies`, `Unit.object_dir` and
    `Unit.import_dir` are new. The compiler's occurrence table is no
    longer read. The unit payload is v7.
- The default set is 28 rules, down from 30.
  `suspicious-write-only-ref` and `manual-input-all` graduate into it,
  and `suspicious-physical-equality`, narrowed, joins it as a
  correctness rule. `suspicious-wall-clock-elapsed`,
  `suspicious-exit-in-library` and `suspicious-catch-all-handler` move
  to `restriction`, `redundant-boolean-comparison` to `style`.
  `suspicious-variant-arity-tuple` moves to `perf` and stays on.
- `suspicious-physical-equality` reports only `==`/`!=` against a value
  the operand builds in place (a tuple, record or constructor with a
  non-constant part, a closure, a `^`), which is always false (`!=`:
  always true), and moves to `correctness`. Its other findings were
  deliberate sentinels, caches and fast paths.
  `invalid-function-comparison` moves to `correctness`.
- **Breaking: one form for every finding.** Every finding prints
  `Warning 0 [RULE]: MESSAGE`. The three `correctness` rules
  (`invalid-function-comparison`, `invalid-nan-comparison`,
  `suspicious-physical-equality`) printed `Error: MESSAGE [RULE]`, the
  form whose rule name dune drops; the severity changed no exit code.
  The JSON `"severity"` is always `"warning"`, `--format github` prints
  `::warning` for every finding, and `litany explain` no longer names a
  severity on a rule's policy line. `Litany.Rule.Severity` is gone, and
  `Engine.Report.iter_findings` no longer passes one. Groups stay.
- **Breaking: `--format` is `text` unless given.** `GITHUB_ACTIONS` no
  longer selects the `github` format: the variable also reaches litany
  inside dune on a CI machine, where the page is dune's to parse. Pass
  `--format github` for annotations.
- `litany check PATH…` shows only the findings in the paths given: a
  file or a directory, relative to the workspace root. The page, the
  summary's counts, the exit code, the JSON trailer and `--fix` cover the
  findings in those paths alone; every unit is still judged, and what was
  not judged is reported and keeps the run unclean wherever it is. A path
  that names no file or directory is refused (exit 2). An agent checks
  what it touched this way in a workspace with old findings; a hook is
  `litany check >&2 || exit 2`.
- The summary's fixable count is the fixes `--fix` applies. It counted
  unsafe fixes too, and advised `--fix` for them: an unused allow read
  ``(1 fixable — run `litany check --fix`)``, and `--fix` applied
  nothing. Unsafe fixes are now counted in the same parenthesis, as how
  many more `--fix --unsafe` would apply
  (``(1 fixable — run `litany check --fix`; 1 more with `litany check --fix --unsafe`)``).
  The JSON trailer's
  `"fixable"` counts safe fixes, and `"fixable_unsafe"` is new.
- `litany rules --format json` prints the catalog as JSON Lines: one
  object per rule with its `name`, `group`, `stability`, `fix` promise,
  the `options` keys it accepts, `on_by_default`, and `summary`. The text
  table is unchanged. `Rule.with_options` takes the option keys
  (`~keys`), and `Rule.options` reads them.
- `litany explain NAME` answers for every name the page prints in
  brackets, not only rules: `not-judged`, each cause of something not
  judged (`stale`, `stale-import`, `missing-import`, `wrong-magic`,
  `missing-source`, `missing-artifact`, `unvouched`, `unreadable`,
  `partial-or-packed`, `modified-during-run`, `build-failed`,
  `rule-raised`), `withheld`, and `unused-allow` — what it means and what
  to do. An unknown name is refused as `unknown name` (was
  `unknown rule`), with a did-you-mean over all of them.
- **`all` no longer includes `pedantic` rules.** `all`
  is now every stable rule outside `pedantic` and `restriction`; select
  pedantic rules with `pedantic` or by name, and spell the full catalog
  `all,pedantic,restriction,nursery`. `litany rules` counts the pedantic
  shelf in its summary line.
- Each group has one written definition, a test a reviewer can apply
  (`lib/rule.mli`, `doc/manual/rules.md`); pages that filed
  `manual-boolean-operator` and `eta-reducible-forwarding` as pedantic now
  say `style`, as the source always did.
- Five rules retired: `quadratic-string-concat-chain`, `manual-case-guard`,
  `manual-format-quoting`, `trailing-whitespace`, `missing-final-newline`
  (grounds in `doc/dev/graduation-record.md`, "Retirements"). A config
  file, `--select`/`--ignore`, or
  `[@litany.allow]`/`[@litany.expect]` attribute naming one of them now
  gets the existing unknown-rule error (`unknown rule or group "..."`,
  or an `unused-allow` audit `unknown rule "..."`); delete the entry.
- `needless-identity-function`, folded into `manual-eta-lambda`, is now a
  tombstone alias of it instead of an unknown name.
- A Safe fix now proves that every name it writes (`Option.map`, `&&`,
  `List.take`, …) resolves to the intended stdlib declaration at the fix
  site, and that it deletes no comment. The engine, not the rule, spells
  each name: the shortest qualification that resolves there, so under a
  local `module Option` or an unwrapped library's own `option.ml` the fix
  writes `Stdlib.Option.map`; a shadowed operator or `[]` withholds the
  fix. Four rules wrote `Option.`/`Result.` calls by spelling and changed
  behaviour under a shadowing module.
- `needless-list-map-before-concat` has a Safe fix: `List.concat
  (List.map f xs)` becomes `List.concat_map f xs`.
- The fix line prints what the fix writes (`fix (safe): xs = []`), not
  its title, when the fix is one single-line edit. The `json` format adds
  the fix's `"replacement"` in that case, and a finding's `"hint"` when it
  has one. The `display` applicability is gone: a fix the engine cannot
  stand behind is not shown.
- `suspicious-polymorphic-compare-on-opaque` looks into tuples, and no
  longer reports a comparison with a closed literal (`xs = []`,
  `o = None`).
- `unsafe-obj-repr` is stable (a `restriction` rule, still adopted by
  exact name). It no longer reports `Obj.repr` as an operand of `==` or
  `!=`, or as the argument of `Obj.reachable_words`.
- `unsafe-partial-stdlib` no longer reports in test units.
- **The exit contract has three statuses.** `0`: every selected rule
  judged every unit litany was asked about, and no finding is open. `1`:
  not clean — an open finding, or something not judged (a skipped unit, a
  withheld rule, a rule that raised on a unit, a failed build). `2`:
  litany could not run (bad arguments, a configuration that does not
  parse, an adapter refusal, an internal error outside a rule). Exit `3`
  is gone: a rule that raises is reported, naming the rule as a bug, and
  the run exits 1. A stale unit, a unit that does not compile under
  `--built`, and withheld project or kind-gated rules used to exit 0;
  they exit 1. Units under paths the configuration ignores are not asked
  about and never make a run unclean; `--select`/`--ignore` narrowing
  does not either. The corrections lane keeps its exception: an in-dune
  `--fix` run that wrote corrections exits 0.
- Stanza kind is a fact of every lane: where the adapter supplies none,
  it is read from the artifact's dune object directory (`.NAME.objs` a
  library, `.NAME.eobjs` an executable or test). Kind-gated rules now run
  in an in-dune `litany check` rule and under `litany unit`, which
  withheld them before. A `--units` file whose units
  carry no `kind` and name no object directory still withholds them, and
  such a run is not clean.
- **A failed build no longer stops the run.** litany shows dune's output,
  judges every unit that still admits, names the rest as not judged,
  reports `[build-failed]`, and exits 1; project rules do not run. This
  covers another dune holding the build lock. The message "Lint
  presupposes a building project" is gone. After `--fix`, a rebuild that
  fails stops the loop and judges once more (exit 1, was 2).
- The build's own output is captured and printed only when the build
  fails.
- An interface-only module (an `.mli` without an `.ml`) whose `.cmti` is
  fresh is no longer skipped as a missing artifact: it is not a unit yet,
  so it is neither judged nor counted, and it does not make the run
  unclean. `--list-units` lists it as `intf`. A stale or missing `.cmti`
  is still not judged.
- What was not judged is printed after the findings, one
  `Warning 0 [not-judged]` report per cause — located at the file when the
  cause is one file, else a count and the first three paths — each with a
  hint. The summary line says `J of N units judged` and counts what was
  not judged by cause (`1 not judged (stale 1)`, `2 rules withheld`,
  `1 rule failure`, `build failed`, `3 skipped in ignored paths`) instead
  of `N units · K skipped`. The JSON trailer gains `not_judged`,
  `ignored`, `rules_withheld` and `build_failed`, and a skipped entry under
  an ignored path carries `"ignored":true`.
- A store of foreign or unreadable artifacts, an all-skipped roster, and
  an unadmittable `litany unit` are no longer refusals (exit 2): they are
  reported by cause and exit 1.
- `--list-units` and `litany units` print `build: failed` after a failed
  build, say `roster: incomplete (N entries skipped; …)` instead of
  `complete` when entries were skipped, and exit 1 in both cases.
- **A unit is checked against the interfaces it was compiled against.**
  Each unit's load path is the one its compiler recorded, anchored at the
  directory the compiler ran in, and every imported interface must still be
  the first on that path with the CRC the unit was typed against; otherwise
  the unit is not judged, with the new cause `stale import` or
  `missing import` naming the import. Names resolve per unit, through those
  interfaces only. On a tree where a partial or failed build left
  dependents typed against since-changed interfaces, those units are now
  not judged instead of linted.
- The unit file's `(cmi-dirs ...)` form is replaced by `(compile-dir DIR)`,
  the directory the producer's compiler ran in (default `.`); files carrying
  `(cmi-dirs ...)` are refused as an unknown form.
- The result cache records the interfaces each unit read, and the files it
  was paired with, and re-checks them before replaying; preprocessed units
  are cached. Existing cache entries are invalidated.
- Litany now builds only with OCaml 5.5 and reads only 5.5 artifacts, as
  the package's `>= 5.5.0 & < 5.6.0` bound already stated; the sources
  for 5.3 and 5.4 are gone.

### Libraries

- The `litany` package installs three libraries: `litany` (the rule
  SDK and the driver machinery), `litany.rules` (the built-in catalog,
  `Litany_rules`) and `litany.cli` (the command line). Only the SDK —
  `Span`, `Fix`, `Finding`, `Source`, `Unit`, `Pat`, `Rule`, `Ctx` and
  the compiler modules `Litany` re-exports — carries a compatibility
  promise.
- `Litany_cli.main : ?name:string -> Litany.Rule.t list -> unit` runs the
  whole command line over the catalog it is given, so a binary with rules
  of its own is `let () = Litany_cli.main (Litany_rules.all @ My_rules.all)`
  and needs no fork (`doc/manual/adding-rules.md`). A catalog in which two
  rules claim one name, former names included, is refused before any
  command runs (exit 2), naming both.

### New rules (stable)

- `suspicious-write-only-ref` and `manual-input-all` (suspicious, on by
  default, the second with a fix), `manual-string-prefix` (style, with a
  fix), and the restriction rule `unsafe-unmarshal`; graduated on the
  corpus record in `doc/dev/graduation-record.md`, "Graduations".

### New rules (nursery)

- `long-function` and `deep-nesting` (style), inert until a
  `(rule long-function (limit N))` or `(rule deep-nesting (limit N))` form
  sets their limit; a form without `limit` is a configuration error. The
  first counts the lines of an item that hold code, the second its nested
  branching. There is no default limit: `doc/manual/rules.md`, "Size
  limits", describes how a workspace picks one.
- `manual-list-take` (perf), with a fix.
- `suspicious-iteration-mutation`, `guarded-partial-access` (style), and
  the restriction rule `unsafe-obj-repr`.
- `quadratic-list-append` and `quadratic-string-concat-fold` report
  accumulation by append inside loops; `unsafe-partial-stdlib` reports the
  raising string conversions; `suspicious-literal-condition` takes over
  `e || true` and `e && false` from `redundant-boolean-operator`;
  `restricted-global-mutable-state` reports toplevel `lazy` values.
- `suspicious-float-min-max` reports `min`/`max` passed as a function at
  type `float` (`Array.fold_left max 0. a` drops a `nan` unless it comes
  last), with an Unsafe fix to `Float.max`/`Float.min`.
- `unsafe-identity-external` (restriction) reports uses of an `external`
  declared `"%identity"` outside the stdlib, `Obj.magic` under another
  name, once per declaration per unit.
- `suspicious-polymorphic-compare-on-abstract` reports polymorphic
  comparison of another module's abstract type that exports its own
  `equal` or `compare`, and names the function to use.
- `unsafe-unchecked-access` (restriction) reports every reference to a
  stdlib value that skips the bounds check: the `unsafe_get`,
  `unsafe_set`, `unsafe_blit`, `unsafe_blit_string` and `unsafe_fill` of
  arrays, float arrays, bytes, strings, bigarrays and immutable arrays,
  `Labels` variants included.

### Fixes

- `manual-option-map`, `manual-result-map`, `manual-option-value` and
  `redundant-match-bool` mark a fix unsafe where the rewritten code would be
  typed without a type it needed, such as `x.a` in `Option.map (fun x -> x.a) o`.
- A safe fix that would delete a type annotation or an attribute is
  withheld, as is one that deletes a name a module bound to its own
  value: under `module F (L : module type of List)`, `L.concat (L.map f
  xs)` is reported and not rewritten.
- `manual-string-prefix` keeps the length guard when the rewrite would
  leave a let-bound `String.length s` unused, which did not compile under
  dune's default warnings.
- `redundant-guard-true` has no fix for a guard under an attribute, which
  deleting the guard gave to the pattern.
- A fix keeps the parentheses of an operand that holds one in a character
  literal: `(g '(') @@ (h ')')` was written bare as an argument.
- `manual-eta-lambda` and `manual-option-map` no longer write an operator
  in place of a function: their Safe fixes turned `fun a b -> a mod b`
  into `mod`, which does not parse, and `Some x -> Some (-x)` into
  `Option.map (-) o`, which subtracts. `eta-reducible-forwarding` names
  an operator spelled in letters or a binding operator in parentheses
  (`( mod )`, `( let* )`), as it does `( + )`, and a raw identifier with
  its prefix (`\#method`).
- A PPX that gives the code it generates a user's location without marking
  it ghost no longer draws a finding there: a typed finding is kept only
  when the source has, at its span, a node of the kind the type checker
  makes the flagged node from (`List.length xs = 0` written by an
  `[%ext]` rewriter at the extension's span, or by a deriver at its type
  declaration's, was reported as the user's). Code written inside an
  extension's payload is still the user's. A typed finding must stand on
  a node of what its callback was given or of the nodes enclosing it;
  one placed anywhere else is dropped and counted.
- Report bytes no longer depend on `-j` or the cache: a message naming a
  keyword-named value prints `Stdlib.\#mod` at every worker count, warm
  or cold (the compiler's lexer tables are initialised at start; they
  were filled by the first parse in each process).
- A unit typed against an installed library whose public interface
  exposes a private module's type is judged; it was not judged as a
  `missing import` of that module. Dune installs the private module's cmi
  in the library's `.private/` directory, on no load path, and the
  compiler records it as an import because the public cmi lists it. Such
  an import is now accounted for by the fresh public cmi that lists it at
  the same CRC; a cmi of that name on the load path must still carry that
  CRC.
- A fix to an `.mli` is verified with the interface parser; it was parsed
  as an implementation and refused.
- `litany check --root DIR` admits the same units from any working
  directory; run from elsewhere it admitted none.
- A unit could be matched against an interface it was not compiled
  against — a same-named unit elsewhere in the workspace (two executables'
  `Util`), or a stale cmi in a search directory — and the cache key did not
  cover that interface, so a cold run reported a finding a warm run did
  not.
- An unreadable interface muted canonical-name rules on every unit after the
  first to need it, and at `-j 1` that muted result could be cached; each
  unit needing it now reports its own degradation, never cached.
- `litany unit` searched only the artifact's directory and the toolchain's,
  not the load path its compiler used, so it could judge a unit typed
  against interfaces that have since changed.
- A module alias re-exported under the same name inside a submodule
  (`module Sub = struct module S = S end`) sent name resolution into an
  infinite loop, hanging every type-head rule and emptying the report;
  with a different name it was a silent miss.
- `Unix`, `Str`, `Threads` and `Dynlink` names resolve in every lane, not
  only a dune-pkg rooted one (their cmis live in subdirectories of the stdlib
  directory since OCaml 5).
- The JSON summary lists withheld rules (`"withheld"`).
- `suspicious-swallowed-cancellation` recognizes the real Eio library;
  `suspicious-if-same-branches` and `suspicious-duplicate-condition` no
  longer treat string literals that differ in whitespace as equal;
  `suspicious-catch-all-handler`, `suspicious-lost-backtrace`,
  `invalid-hashtable-key`, `manual-boolean-operator`,
  `eta-reducible-forwarding` and others drop their false positives (see
  each rule's page).
- `suspicious-general-float-equality` exempts every float literal that
  denotes its double exactly (`1.`, `0.5`, `-2.`), not only zero, and no
  longer recommends `Float.equal`, which holds for `nan = nan`.
  `needless-fun-match` skips an annotated final parameter, whose
  `function` rewrite does not compile; `needless-mutually-recursive-types`
  skips members on a forward reference (a top-down declaration);
  `manual-record-update` fires only when copied fields outnumber the
  others; `ignored-result` skips `let (_ : t) = …`;
  `used-underscore-binding` skips `_UPPER` names.
- `manual-boolean-operator`'s fix writes `c` for `not (not c)` and
  `a = b` for `not (a <> b)`, and the rule no longer folds a diverging
  arm (`failwith`, `invalid_arg`, `exit`, `assert false`) into `||`/`&&`.
  `manual-option-bind` says `Option.map` when every tail of the `Some`
  arm is a `Some _`; `eta-reducible-forwarding` names the callee as
  written, not its resolved path (`Litany__.Span.compare`).
- `suspicious-variant-arity-tuple` skips re-exports with a manifest
  (`type t = M.t = …`) and labelled-tuple payloads;
  `suspicious-lost-backtrace` treats `external` calls, allocations of
  plain operands (`r := Failed e`) and `ignore` of those as inert;
  `suspicious-unused-module-binding` skips a toplevel
  `module M = struct end` shadow.
- No rule reports inside ppx output committed to the source, between
  `[@@deriving_inline ...]` and `[@@@end]`; such findings are counted as
  dropped (366 of 4,193 findings in a store of third-party packages, most
  in base).
- `suspicious-print-debugging` and `suspicious-failwith-in-library` no
  longer report inside inline tests (`let%test`, `let%expect_test`,
  `module%test`): an expect test's prints are its output.
- `unsafe-partial-stdlib` no longer reports three calls the code around
  them proves cannot raise: `List.nth l (List.length l - 1)` after a `[]`
  case, `Option.get s` under a test that `s` is `Some`, and a conversion
  called inside a `try` that catches `Failure`.

# 1.0.0 (2026-08-21)

First release.

Litany lints OCaml through the compiler's own artifacts: each
compilation unit's editable source is paired with the `.cmt` the
compiler produced for it, admitted only when the compiler's recorded
digest matches the bytes on disk — a stale artifact is a counted skip,
never a stale finding. Rules run over the real typedtree and match
resolved declarations, not spellings, and output is byte-identical
across runs, worker counts, and cache states.

The surface at 1.0:

- `litany check` runs the selected rules over every admitted unit. The
  catalog holds 80 rules in six groups (`correctness`, `suspicious`,
  `perf`, `style`, `pedantic`, `restriction`) across stable and nursery
  tiers, 30 on by default; `litany rules` lists it and `litany explain`
  prints one rule's contract, both derived from the declarations the
  engine runs.
- `--fix` applies safe fixes with digest-guarded atomic writes and
  rebuild-and-relint convergence; behavior-changing fixes apply only
  under `--fix --unsafe`.
- Suppression is annotated and audited: `[@litany.allow]` and
  `[@litany.expect]` carry a mandatory reason, and a directive that
  hides nothing is itself a finding.
- Configuration is one closed-schema `litany` file at the workspace
  root: selection, per-path report dropping, per-rule options —
  overridable per invocation with `--select`/`--ignore`.
- Build systems reach the core through one interface: the dune adapter
  (default), a unit file any build system can emit (`--units`), a
  prebuilt-artifact walk (`--cmt-root`), and an in-build lane
  wired through a dune alias.
- Per-unit result caching and `-j` parallel workers; `text` (the report
  page, in the grammar dune's diagnostic parser accepts), `json`, and
  `github` output formats; exit codes 0 clean, 1 findings, 2 refusal, 3
  internal error.
- Supports OCaml 5.5.
