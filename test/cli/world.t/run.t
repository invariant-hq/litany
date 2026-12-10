Each unit carries its world: it is admitted only while every interface it
was typed against is still the one its own recorded load path finds, and
its names resolve along that path, through those interfaces alone. The
pins below are the ways a run-wide, by-name search over a union of
directories went wrong. Every project is a real nested dune build in the
sandbox.

(Under a GitHub Actions job litany check auto-selects the github report
format; this cram pins the text page, so the selector is unset for the
whole session. The cache lives in the sandbox.)

  $ unset GITHUB_ACTIONS
  $ export LITANY_CACHE_DIR=$PWD/lcache

An interface that changed after its dependents were compiled. Rebuilding
the dependency alone leaves app/use and app/other typed against the old
dep.cmi, whose item numbering the new [a] now reuses: resolved in the new
file, [Dep.a] would name [Dep.b]'s old identity — two false findings on a
cold run, none on a warm one, since the cache key held no digest of the
interface. Both units are stale imports instead — not judged, exit 1 —
in every cache state and at any -j, and litany unit says the same of
either.

  $ mkdir stale && cd stale
  $ printf '(lang dune 3.20)\n' > dune-project
  $ mkdir dep app
  $ printf '(library (name dep) (wrapped false))\n' > dep/dune
  $ printf 'val b : int\n' > dep/dep.mli
  $ printf 'let b = 1\n' > dep/dep.ml
  $ printf '(library (name app) (libraries dep))\n' > app/dune
  $ printf 'let x = Dep.b\n' > app/use.ml
  $ printf 'let y = List.length [ Dep.b ] = 0\n' > app/other.ml
  $ cat > litany <<'EOP'
  > (rule restricted-dependency
  >  (forbid Dep.a (use "Dep.b")))
  > EOP
  $ env -u INSIDE_DUNE dune build --root . @check 2>/dev/null
  $ env -u INSIDE_DUNE litany check --built --select restricted-dependency
  1 rule selected · 4 of 4 units judged · 0 findings · 1 facts-only

The one-unit lane anchors the artifact's own load path at the build
context root that holds it, so it finds the interfaces the compiler
found, and judges what check judges.

  $ CMT=_build/default/app/.app.objs/byte/app__Other.cmt
  $ litany unit other --cmt $CMT --source app/other.ml | grep -E "^Warning|selected"
  Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
  28 rules selected · 1 of 1 unit judged · 1 finding (1 fixable — run `litany check --fix`)
  $ env -u INSIDE_DUNE litany check --built 2>&1 | grep -E "^Warning|selected"
  litany: rule "restricted-dependency" is configured but not selected
  Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
  28 rules selected · 4 of 4 units judged · 1 finding (1 fixable — run `litany check --fix`) · 1 facts-only

Now the interface changes, and only dep is rebuilt.

  $ printf 'val a : int\nval b : int\n' > dep/dep.mli
  $ printf 'let a = 0\nlet b = 1\n' > dep/dep.ml
  $ env -u INSIDE_DUNE dune build --root . @dep/check 2>/dev/null
  $ env -u INSIDE_DUNE litany check --built --select restricted-dependency > warm.page
  [1]
  $ env -u INSIDE_DUNE litany check --built --select restricted-dependency --no-cache > nocache.page
  [1]
  $ env -u INSIDE_DUNE litany check --built --select restricted-dependency -j 3 > j3.page
  [1]
  $ rm -r $LITANY_CACHE_DIR
  $ env -u INSIDE_DUNE litany check --built --select restricted-dependency -j 1 > cold.page
  [1]
  $ cat cold.page
  Warning 0 [not-judged]: 2 units: stale import — the interface of Dep is not the one this unit was typed against [stale-import]
    app/other.ml, app/use.ml
    Hint: build, then check again
  
  1 rule selected · 2 of 4 units judged · 0 findings · 2 not judged (stale-import 2) · 1 facts-only
  $ cmp cold.page warm.page && cmp cold.page nocache.page && cmp cold.page j3.page
  $ env -u INSIDE_DUNE litany check --built --list-units 2>/dev/null | grep import
  skip app/other.ml (stale import — the interface of Dep is not the one this unit was typed against)
  skip app/use.ml (stale import — the interface of Dep is not the one this unit was typed against)
  summary: 4 entries, 2 admitted, 2 skipped (stale-import 2)
  $ litany unit other --cmt $CMT --source app/other.ml
  File "app/other.ml", line 1:
  Warning 0 [not-judged]: stale import — the interface of Dep is not the one this unit was typed against [stale-import]
    Hint: build, then check again
  
  28 rules selected · 0 of 1 unit judged · 0 findings · 1 not judged (stale-import 1)
  [1]

A rebuild brings them back, judged against the new interface.

  $ env -u INSIDE_DUNE dune build --root . @check 2>/dev/null
  $ env -u INSIDE_DUNE litany check --built --select restricted-dependency
  1 rule selected · 4 of 4 units judged · 0 findings · 1 facts-only

An interface whose bytes are damaged. Its stored CRC no longer reads, so
every unit importing it is a stale import — the same verdict whichever
unit reads the file first, at -j 1 and in every cache state; before, the
first demander degraded and later ones were silently muted, and a muted
row could be cached.

  $ chmod u+w _build/default/dep/.dep.objs/byte/dep.cmi
  $ printf 'garbage' > _build/default/dep/.dep.objs/byte/dep.cmi
  $ env -u INSIDE_DUNE litany check --built -j 1 > warm.page
  litany: rule "restricted-dependency" is configured but not selected
  [1]
  $ rm -r $LITANY_CACHE_DIR
  $ env -u INSIDE_DUNE litany check --built -j 1 > cold.page
  litany: rule "restricted-dependency" is configured but not selected
  [1]
  $ env -u INSIDE_DUNE litany check --built -j 1 > rewarm.page
  litany: rule "restricted-dependency" is configured but not selected
  [1]
  $ cat cold.page
  Warning 0 [not-judged]: 2 units: stale import — the interface of Dep is not the one this unit was typed against [stale-import]
    app/other.ml, app/use.ml
    Hint: build, then check again
  
  28 rules selected · 2 of 4 units judged · 0 findings · 2 not judged (stale-import 2) · 1 facts-only
  $ cmp cold.page warm.page && cmp cold.page rewarm.page
  $ cd ..

Same-named units. Every multi-module dune executable compiles its modules
as Dune__exe__<M>, so two executables each holding a util.ml both have a
unit named Dune__exe__Util — with the declarations in another order here.
Searched by name over the union of their directories, one executable's
util.cmi answered for both, and main.ml in e2 was reported for a use of
Util.good. Each main now resolves through its own executable's interfaces.

  $ mkdir exes && cd exes
  $ printf '(lang dune 3.20)\n' > dune-project
  $ mkdir e1 e2
  $ printf '(executable (name main))\n' > e1/dune
  $ printf '(executable (name main))\n' > e2/dune
  $ printf 'let bad = 1\nlet good = 2\n' > e1/util.ml
  $ printf 'let () = print_int Util.bad\n' > e1/main.ml
  $ printf 'let good = 2\nlet bad = 1\n' > e2/util.ml
  $ printf 'let () = print_int Util.good\n' > e2/main.ml
  $ cat > litany <<'EOP'
  > (rule restricted-dependency
  >  (forbid Dune__exe.Util.bad (use "Util.good")))
  > EOP
  $ env -u INSIDE_DUNE dune build --root . @check 2>/dev/null
  $ env -u INSIDE_DUNE litany check --built --select restricted-dependency
  File "e1/main.ml", line 1, characters 19-27:
  1 | let () = print_int Util.bad
                         ^^^^^^^^
  Warning 0 [restricted-dependency]: Dune__exe.Util.bad is a restricted value; use Util.good
  
  1 rule selected · 4 of 4 units judged · 1 finding
  [1]

The page is the same whatever order the units come in: the saved roster,
its unit forms reversed, checks to the same bytes.

  $ env -u INSIDE_DUNE litany units --save fwd.units
  $ head -2 fwd.units > rev.units && tail -n +3 fwd.units | sort -r >> rev.units
  $ cmp -s fwd.units rev.units || echo reordered
  reordered
  $ env -u INSIDE_DUNE litany check --built --no-cache --select restricted-dependency --units fwd.units > fwd.page
  [1]
  $ env -u INSIDE_DUNE litany check --built --no-cache --select restricted-dependency --units rev.units -j 2 > rev.page
  [1]
  $ cmp fwd.page rev.page
  $ cd ..

Preprocessed units are cached like any other: keyed on the built .pp.ml
the compiler read as well as the editable source, so a warm run hits them
(before, they had no key, were never stored, and counted neither as hits
nor as misses).

  $ mkdir pp && cd pp
  $ printf '(lang dune 3.20)\n' > dune-project
  $ printf '(library (name pplib) (preprocess (action (system "cat %%{input-file}"))))\n' > dune
  $ printf 'let is_empty xs = List.length xs = 0\n' > a.ml
  $ printf 'let b = 1\n' > b.ml
  $ env -u INSIDE_DUNE litany check --cache-stats > cold.page 2> cold.err
  [1]
  $ grep '^litany: cache:' cold.err
  litany: cache: 0 hits, 3 misses, 3 stored, 0 evicted
  $ env -u INSIDE_DUNE litany check --cache-stats > warm.page 2> warm.err
  [1]
  $ grep '^litany: cache:' warm.err
  litany: cache: 3 hits, 0 misses, 0 stored, 0 evicted
  $ cmp cold.page warm.page
  $ tail -1 cold.page
  28 rules selected · 3 of 3 units judged · 1 finding · 1 facts-only

Editing the source changes both the editable bytes and the built .pp.ml:
that unit misses, the rest hit.

  $ printf 'let b = 2\n' > b.ml
  $ env -u INSIDE_DUNE litany check --cache-stats > edit.page 2> edit.err
  [1]
  $ grep '^litany: cache:' edit.err
  litany: cache: 2 hits, 1 misses, 1 stored, 0 evicted

An installed library's private module. Dune installs its cmi in the
library's .private directory, which no consumer's load path names; the
library's public interface exposes its type, so pub.cmi lists Pub__Hid
at a CRC, and the compiler records every interface a cmi it read lists as
an import of its own, whether or not it ever looked that unit up. The
compiler could not find pub__Hid.cmi when it typed main.ml, and neither
does litany: the import is accounted for by pub.cmi, found fresh on the
path, listing it at the same CRC. The unit is judged.

  $ cd .. && mkdir private && cd private
  $ mkdir pub use
  $ printf '(lang dune 3.20)\n(package (name pub))\n' > pub/dune-project
  $ printf '(library (name pub) (public_name pub) (private_modules hid))\n' > pub/dune
  $ printf 'type t = int\nlet make n : t = n\n' > pub/hid.ml
  $ printf 'type t = Hid.t\nval make : int -> t\n' > pub/pub.mli
  $ printf 'type t = Hid.t\nlet make = Hid.make\n' > pub/pub.ml
  $ (cd pub && env -u INSIDE_DUNE dune build --root . @install 2>&1 && env -u INSIDE_DUNE dune install --root . --prefix "$PWD/../inst" 2> /dev/null)
  $ find inst/lib/pub -name '*Hid.cmi' | sort
  inst/lib/pub/.private/pub__Hid.cmi
  $ export OCAMLPATH=$PWD/inst/lib:$OCAMLPATH
  $ cd use
  $ printf '(lang dune 3.20)\n' > dune-project
  $ printf '(executable (name main) (libraries pub))\n' > dune
  $ printf 'let () = ignore (Pub.make 1)\n' > main.ml
  $ env -u INSIDE_DUNE litany check
  28 rules selected · 1 of 1 unit judged · 0 findings

The check is no looser. A pub__Hid.cmi on the path is the one the
compiler would read now, and it must carry the CRC main.ml was typed
against: another one is a stale import.

  $ (cd ../pub && printf 'type t = int\nlet make n : t = n + 1\nlet other = 0\n' > hid.ml && env -u INSIDE_DUNE dune build --root . @install 2>&1)
  $ chmod u+w ../inst/lib/pub && cp ../pub/_build/default/.pub.objs/byte/pub__Hid.cmi ../inst/lib/pub/
  $ env -u INSIDE_DUNE litany check --built --list-units
  skip main.ml (stale import — the interface of Pub__Hid is not the one this unit was typed against)
  summary: 1 entries, 0 admitted, 1 skipped (stale-import 1)
  roster: incomplete (1 entry skipped; project rules would be withheld)
  [1]

And an import no interface found fresh on the path accounts for is still
missing: without pub.cmi, neither Pub nor its private module is.

  $ rm -f ../inst/lib/pub/pub__Hid.cmi ../inst/lib/pub/pub.cmi
  $ env -u INSIDE_DUNE litany check --built --list-units
  skip main.ml (missing import — no interface of Pub on this unit's load path)
  summary: 1 entries, 0 admitted, 1 skipped (missing-import 1)
  roster: incomplete (1 entry skipped; project rules would be withheld)
  [1]
