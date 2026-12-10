M8 workers: litany check -j N shards the roster over N forked worker
processes and replays their per-unit results through one parent assembly
pass. The law under test: worker count is unobservable — the page is
byte-identical across every -j value. A real nested dune project with
findings, so the compared pages carry excerpts, notes, and a non-trivial
summary.

(Under a GitHub Actions job litany check auto-selects the github report
format; this cram pins the text page, so the selector is unset for the
whole session.)

  $ unset GITHUB_ACTIONS

  $ mkdir proj && cd proj
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ cat > dune <<'EOP'
  > (library (name jlib))
  > EOP
  $ cat > alpha.ml <<'EOP'
  > let is_empty xs = List.length xs = 0
  > EOP
  $ cat > beta.ml <<'EOP'
  > let path = "a" ^ "b" ^ "c" ^ "d"
  > EOP
  $ cat > gamma.ml <<'EOP'
  > let also_empty xs = List.length xs = 0
  > EOP
  $ cat > delta.ml <<'EOP'
  > let clean x = x + 1
  > EOP

Byte-identity, pinned twice: -j 1 (the serial lane, no fork) against -j 4
(forked workers), on a freshly built roster and again with --built.
cmp prints nothing and exits 0 iff the pages are identical bytes.

  $ env -u INSIDE_DUNE litany check -j 1 > page.j1
  [1]
  $ env -u INSIDE_DUNE litany check -j 4 > page.j4
  [1]
  $ cmp page.j1 page.j4

  $ env -u INSIDE_DUNE litany check --built -j 1 > page2.j1
  [1]
  $ env -u INSIDE_DUNE litany check --built -j 4 > page2.j4
  [1]
  $ cmp page2.j1 page2.j4
  $ cmp page.j1 page2.j1

The page is the ordinary report — findings in the total order, one summary
line.

  $ grep -c "needless-list-length" page.j1
  2
  $ grep "rules selected" page.j1
  28 rules selected · 5 of 5 units judged · 2 findings (2 fixable — run `litany check --fix`) · 1 facts-only

An invalid worker count is a refusal.

  $ env -u INSIDE_DUNE litany check -j 0
  litany: --jobs must be at least 1
  [2]

--fix stays single-process this release: an explicit -j above 1 is noted
on standard error and ignored; the run proceeds serially.

  $ env -u INSIDE_DUNE litany check --built -j 4 --fix 2>&1 >/dev/null | head -1
  litany: --fix runs single-process this release; ignoring -j 4

A crashed worker loses exactly its shard: its units become counted skips
with the loss named, every other shard's results land, and the exit code
follows the normal law. (LITANY_TEST_LOSE_SHARD is the deterministic
test-only crash knob; two single-module executables make the entry-to-shard
assignment exact at -j 2.)

  $ cd .. && mkdir crash && cd crash
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ cat > dune <<'EOP'
  > (executable (name one) (modules one))
  > (executable (name two) (modules two))
  > EOP
  $ cat > one.ml <<'EOP'
  > let () = print_int (if List.length [] = 0 then 0 else 1)
  > EOP
  $ cat > two.ml <<'EOP'
  > let () = print_string ("a" ^ "b" ^ "c" ^ "d")
  > EOP
  $ env -u INSIDE_DUNE litany check >/dev/null 2>&1
  [1]
  $ env -u INSIDE_DUNE LITANY_TEST_LOSE_SHARD=1 litany check --built -j 2
  litany: worker lost (exited 66); 1 unit of its shard skipped
  File "one.ml", line 1, characters 23-41:
  1 | let () = print_int (if List.length [] = 0 then 0 else 1)
                             ^^^^^^^^^^^^^^^^^^
  Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
    fix (safe): [] = []
    
  File "_build/default/.two.eobjs/byte/dune__exe__Two.cmt", line 1:
  Warning 0 [not-judged]: unreadable artifact — worker lost (exited 66) [unreadable]
    Hint: rebuild to regenerate the artifacts
  
  28 rules selected · 1 of 2 units judged · 1 finding (1 fixable — run `litany check --fix`) · 1 not judged (unreadable 1)
  [1]

The signal arm of the same lane names the signal: waitpid reports OCaml's
own Sys.sig* numbering, so printing the raw constant would read "signal
-7" for a real SIGKILL. (The :kill knob variant makes the child kill
itself.)

  $ env -u INSIDE_DUNE LITANY_TEST_LOSE_SHARD=1:kill litany check --built -j 2 2>&1 >/dev/null | head -1
  litany: worker lost (killed by SIGKILL); 1 unit of its shard skipped

Worker count and cache state are unobservable over a unit that names a
keyword operator. Path.name escapes a keyword (Stdlib.\#mod) only once
the lexer's keyword table is filled, which used to happen at the
process's first parse, so a -j 1 run and a -j 2 run could print
different bytes, and a cache filled by one replayed its bytes to the
other. litany fills the table once at start: four runs, cold and warm at
-j 1 and -j 2, one page.

  $ cd .. && mkdir kw && cd kw
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ cat > dune <<'EOP'
  > (library (name kwlib))
  > EOP
  $ cat > a.ml <<'EOP'
  > let is_empty xs = List.length xs = 0
  > EOP
  $ cat > b.ml <<'EOP'
  > let rem a b = ( mod ) a b
  > EOP
  $ env -u INSIDE_DUNE dune build --root . @check 2>/dev/null
  $ R=eta-reducible-forwarding,needless-list-length
  $ rm -rf .litany-cache
  $ env -u INSIDE_DUNE litany check --built --select $R -j 1 > cold.j1
  [1]
  $ env -u INSIDE_DUNE litany check --built --select $R -j 2 > warm.j2
  [1]
  $ rm -rf .litany-cache
  $ env -u INSIDE_DUNE litany check --built --select $R -j 2 > cold.j2
  [1]
  $ env -u INSIDE_DUNE litany check --built --select $R -j 1 > warm.j1
  [1]
  $ cmp cold.j1 cold.j2 && cmp cold.j1 warm.j1 && cmp cold.j1 warm.j2
  $ grep -c "eta-reducible to" cold.j1
  1
