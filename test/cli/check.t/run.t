litany check --built reads a workspace built in place without building it,
and vouches for that build in the caller's name. The fixture library's
sources are copied (dereferencing the sandbox's links — the stale scenario
below edits a file in place, and dep copies must never be written through)
and built in place by a nested dune project, so every implementation unit
joins under the Direct witness; the interface-only gamma has no cmt to
admit, and the generated alias module's only source is its build-tree copy.
The compile directory is dune's context root, so each unit's recorded load
path resolves against it.

(Under a GitHub Actions job litany check auto-selects the github report
format; this cram pins the text page, so the selector is unset for the
whole session. The cram itself runs under dune; INSIDE_DUNE is unset so
litany sees the terminal vantage of the nested project.)

  $ unset GITHUB_ACTIONS INSIDE_DUNE

Version metadata is available without running a check (the version is
pinned at the first release — dev until then).

  $ litany --version
  dev

  $ cp -RL ../fixture proj && chmod -R u+w proj && cd proj
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ dune build --root . @check 2>/dev/null
  $ cp -R . ../proj-before

The default check runs the launch catalog over every admitted unit and
prints the report — findings first (this fixture has none), then what was
not judged, by cause, then one summary line. A clean run exits 0: every
selected rule judged every unit. The interface-only gamma.mli is no unit
yet — no cmt to lint — and with its cmti fresh it is neither judged nor
skipped, like any other interface. (The walk names no stanza kinds, but
every artifact sits in dune's object directory, which names them: no
kind-gated rule is withheld.) Rule findings are exercised by
test/rules/check.t.

  $ litany check --built
  28 rules selected · 3 of 3 units judged · 0 findings · 1 facts-only

A plain check is read-only (pinned by bytes): the workspace
after it is identical to the copy taken before. The result cache under
.litany-cache is litany's own store, not workspace bytes.

  $ diff -r --exclude=.litany-cache ../proj-before .

The M2 admission listing lives behind --list-units.

  $ litany check --built --list-units
  unit _build/default/fix_cli.ml-gen (direct, generated: path ends in .ml-gen)
  unit alpha.ml (direct)
  unit beta.ml (direct)
  intf gamma.mli (interface only, not linted as a unit)
  summary: 4 entries, 3 admitted, 1 interface-only, 0 skipped
  roster: complete

Artifacts read against a directory other than the one their compiler ran
in find none of the interfaces their load path names: each unit is a
missing import — never resolved against whatever interfaces happen to sit
nearby — named as not judged with the remedy, exit 1. A unit file states
the compile directory; this one names a directory holding the sources and
none of the compiled interfaces. The wrapper's generated alias module has
no source but its input, which lives in the compile directory and is not
in this one: missing source.

  $ mkdir moved && cp alpha.ml beta.ml beta.mli gamma.mli moved/
  $ litany units --save all.units
  $ { head -1 all.units; printf '(11:compile-dir5:moved)\n'; tail -n +3 all.units; } > moved.units
  $ litany check --units moved.units --built --list-units
  skip alpha.ml (missing import — no interface of Fix_cli on this unit's load path)
  skip beta.ml (missing import — no interface of Fix_cli on this unit's load path)
  intf gamma.mli (interface only, not linted as a unit)
  skip moved/fix_cli.ml-gen (missing source — the source file cannot be read)
  summary: 4 entries, 0 admitted, 1 interface-only, 3 skipped (missing-import 2, missing-source 1)
  roster: incomplete (3 entries skipped; project rules would be withheld)
  [1]
  $ litany check --units moved.units --built
  File "moved/fix_cli.ml-gen", line 1:
  Warning 0 [not-judged]: missing source — the source file cannot be read [missing-source]
    Hint: restore the missing sources
    
  Warning 0 [not-judged]: 2 units: missing import — no interface of Fix_cli on this unit's load path [missing-import]
    alpha.ml, beta.ml
    Hint: build in place, or name the directory the compiler ran in
  
  28 rules selected · 0 of 3 units judged · 0 findings · 3 not judged (missing-import 2, missing-source 1)
  [1]
  $ rm -r moved all.units moved.units

Editing a source after the build makes its digest disagree with the one the
compiler recorded: the unit is stale, named as not judged, and never
linted — in the run and in the listing alike, both exiting 1.

  $ printf '(* edited after the build *)\n' >> beta.ml
  $ litany check --built
  File "beta.ml", line 1:
  Warning 0 [not-judged]: stale — the source changed since the compiler read it [stale]
    Hint: build, then check again
  
  28 rules selected · 2 of 3 units judged · 0 findings · 1 not judged (stale 1) · 1 facts-only
  [1]
  $ litany check --built --list-units
  unit _build/default/fix_cli.ml-gen (direct, generated: path ends in .ml-gen)
  unit alpha.ml (direct)
  skip beta.ml (stale — the source changed since the compiler read it)
  intf gamma.mli (interface only, not linted as a unit)
  summary: 4 entries, 2 admitted, 1 interface-only, 1 skipped (stale 1)
  roster: incomplete (1 entry skipped; project rules would be withheld)
  [1]

An artifact written by another compiler generation is refused at its magic
number, before any decode — so it is named by its own path, since nothing
decoded says which source it was compiled from. The version this litany
reads varies with the toolchain, so it is masked here.

  $ printf 'Caml1999T099-not-a-real-artifact' > _build/default/junk.cmt
  $ litany check --built --list-units | sed 's/this litany reads OCaml [0-9.]*/this litany reads OCaml X.Y/'
  unit _build/default/fix_cli.ml-gen (direct, generated: path ends in .ml-gen)
  skip _build/default/junk.cmt (built with magic "Caml1999T099"; this litany reads OCaml X.Y)
  unit alpha.ml (direct)
  skip beta.ml (stale — the source changed since the compiler read it)
  intf gamma.mli (interface only, not linted as a unit)
  summary: 5 entries, 2 admitted, 1 interface-only, 2 skipped (stale 1, wrong-magic 1)
  roster: none (project rules unavailable)
  $ litany check --built
  File "beta.ml", line 1:
  Warning 0 [not-judged]: stale — the source changed since the compiler read it [stale]
    Hint: build, then check again
    
  File "_build/default/junk.cmt", line 1:
  Warning 0 [not-judged]: built with magic "Caml1999T099"; this litany reads OCaml 5.5 [wrong-magic]
    Hint: install litany in the switch that built these artifacts
  
  28 rules selected · 2 of 4 units judged · 0 findings · 2 not judged (stale 1, wrong-magic 1) · 1 facts-only
  [1]

An uncaught renderer failure is an internal error outside any rule: with
stdout closed the report write raises, and the CLI exits 2 — litany could
not run, never a silent 0.

  $ litany check --built 1>&- 2>/dev/null
  [2]

An interface-only module whose source changed since its cmti was written
is not judged: its cmti is stale, and the page says so. (Without a cmti
the build tree holds no artifact and so no entry; a unit file naming the module
without one gets a missing-artifact skip.)

  $ printf '(* edited after the build *)\n' >> gamma.mli
  $ litany check --built --list-units | grep gamma
  skip gamma.mli (stale — the source changed since the compiler read it)
  $ litany check --built > page; echo "exit=$?"
  exit=1
  $ grep -B1 gamma page
  Warning 0 [not-judged]: 2 units: stale — the source changed since the compiler read it [stale]
    beta.ml, gamma.mli

A workspace never built is a refusal, not a listing: --built names a build
that did not happen.

  $ mkdir ../unbuilt
  $ litany check --built --root ../unbuilt
  litany: no build tree at _build/default: litany reads the default context's artifacts. Build first (or drop --built); a workspace that renames its default context is not supported.
  [2]

The exit contract, as cmdliner documents it. --help=plain: the default help
format is terminal-dependent, plain is not.

  $ litany check --help=plain | sed -n '/^EXIT STATUS/,/^SEE ALSO/p'
  EXIT STATUS
         litany check exits with:
  
         0   the run is vouched, every selected rule judged every unit the run
             was asked about, and no finding is open.
  
         1   not clean: at least one open finding, something was not judged (a
             skipped unit, a withheld rule, a rule that raised on a unit, a
             failed build), or nothing vouches for the build. A --fix run
             inside dune that wrote corrections exits 0: dune processes
             corrections only from actions that exit 0.
  
         2   litany could not run: bad arguments, a configuration that does not
             parse, an adapter refusal, or an internal error outside a rule.
  
  SEE ALSO
