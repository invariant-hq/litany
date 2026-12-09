# Unreleased

- **Behaviour change: `all` no longer includes `pedantic` rules.** `all`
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
- New nursery rule `suspicious-write-only-ref`: a local `let r = ref c`
  with a constant `c` whose every later occurrence is a write (`r := …`,
  `incr r`, `decr r`) — typically a test flag set in a callback and never
  asserted.
- Three nursery rules: `manual-list-take` (perf; index-only
  `List.filteri` is `List.take`/`List.drop`), `manual-input-all`
  (suspicious; `really_input_string ic (in_channel_length ic)` fails on
  non-regular files where `In_channel.input_all` does not), and
  `manual-string-prefix` (style; `String.sub s 0 n = p` is
  `String.starts_with`, and the suffix dual `String.ends_with`).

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
