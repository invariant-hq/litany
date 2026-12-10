litany check PATH… shows only the findings in the paths given: the page,
the summary's counts, the exit code, and --fix cover them alone. Every
unit is still judged, and what was not judged is reported wherever it
is. This is how an agent checks what it touched in a workspace with old
findings. A real nested dune project, built by litany itself: old/ holds
an old finding, new/ what the agent touched.

  $ mkdir -p proj/old proj/new && cd proj
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ cat > old/dune <<'EOP'
  > (library (name old))
  > EOP
  $ cat > new/dune <<'EOP'
  > (library (name fresh))
  > EOP
  $ cat > old/legacy.ml <<'EOP'
  > let has xs = List.length xs > 0
  > EOP
  $ cat > new/work.ml <<'EOP'
  > let is_empty xs = List.length xs = 0
  > let stale = 1 [@@litany.allow "needless-list-length: the walk was removed"]
  > EOP
  $ cat > new/clean.ml <<'EOP'
  > let double x = x + x
  > EOP

Without paths, every finding. The fixable count is what --fix applies;
the unused allow's deletion is unsafe, counted apart.

  $ env -u INSIDE_DUNE litany check; echo "exit=$?"
  File "new/work.ml", line 1, characters 18-36:
  1 | let is_empty xs = List.length xs = 0
                        ^^^^^^^^^^^^^^^^^^
  Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
    fix (safe): xs = []
    
  File "new/work.ml", line 2, characters 14-75:
  2 | let stale = 1 [@@litany.allow "needless-list-length: the walk was removed"]
                    ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Warning 0 [unused-allow]: allow "needless-list-length" matched no finding
    fix (unsafe): delete the unused allow
    
  File "old/legacy.ml", line 1, characters 13-31:
  1 | let has xs = List.length xs > 0
                   ^^^^^^^^^^^^^^^^^^
  Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
    fix (safe): xs <> []
  
  28 rules selected · 5 of 5 units judged · 3 findings (2 fixable — run `litany check --fix`; 1 more with `litany check --fix --unsafe`) · 2 facts-only
  exit=1

A file: the old finding is neither printed nor counted.

  $ env -u INSIDE_DUNE litany check new/work.ml; echo "exit=$?"
  File "new/work.ml", line 1, characters 18-36:
  1 | let is_empty xs = List.length xs = 0
                        ^^^^^^^^^^^^^^^^^^
  Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
    fix (safe): xs = []
    
  File "new/work.ml", line 2, characters 14-75:
  2 | let stale = 1 [@@litany.allow "needless-list-length: the walk was removed"]
                    ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Warning 0 [unused-allow]: allow "needless-list-length" matched no finding
    fix (unsafe): delete the unused allow
  
  28 rules selected · 5 of 5 units judged · 2 findings (1 fixable — run `litany check --fix`; 1 more with `litany check --fix --unsafe`) · 2 facts-only
  exit=1

A directory covers what is under it, and the JSON trailer counts the
same findings.

  $ env -u INSIDE_DUNE litany check --built new/ | tail -n 1
  28 rules selected · 5 of 5 units judged · 2 findings (1 fixable — run `litany check --fix`; 1 more with `litany check --fix --unsafe`) · 2 facts-only
  $ env -u INSIDE_DUNE litany check --built --format json ./new | tail -n 1 | sed 's/.*\("findings":[0-9]*,"fixable":[0-9]*,"fixable_unsafe":[0-9]*\).*\("exit":[0-9]*\).*/\1 \2/'
  "findings":2,"fixable":1,"fixable_unsafe":1 "exit":1

Paths that hold no finding, every unit judged: clean, exit 0, though
the workspace has findings elsewhere.

  $ env -u INSIDE_DUNE litany check new/clean.ml; echo "exit=$?"
  28 rules selected · 5 of 5 units judged · 0 findings · 2 facts-only
  exit=0

A path that names nothing is a refusal, never a clean run.

  $ env -u INSIDE_DUNE litany check new/wrok.ml; echo "exit=$?"
  litany: new/wrok.ml names no file or directory under the workspace root (give paths relative to it)
  exit=2

--fix applies the fixes in the paths alone: the old finding's safe fix
is left for another day.

  $ env -u INSIDE_DUNE litany check --fix new/work.ml; echo "exit=$?"
  fix new/work.ml: 1 applied, 1 more with --unsafe
  pass 1: 1 fix applied (1 file)
  fix new/work.ml: 0 applied, 1 more with --unsafe
  pass 2 (rebuild + re-lint): findings remain
  File "new/work.ml", line 2, characters 14-75:
  2 | let stale = 1 [@@litany.allow "needless-list-length: the walk was removed"]
                    ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Warning 0 [unused-allow]: allow "needless-list-length" matched no finding
    fix (unsafe): delete the unused allow
  
  28 rules selected · 5 of 5 units judged · 1 finding (1 fixable with --unsafe) · 1 fix applied · 2 facts-only
  exit=1
  $ cat new/work.ml old/legacy.ml
  let is_empty xs = xs = []
  let stale = 1 [@@litany.allow "needless-list-length: the walk was removed"]
  let has xs = List.length xs > 0

What was not judged is never restricted: a unit outside the paths that
changed since the build still makes the run not clean.

  $ echo "let later = 1" >> old/legacy.ml
  $ env -u INSIDE_DUNE litany check --built new/clean.ml; echo "exit=$?"
  File "old/legacy.ml", line 1:
  Warning 0 [not-judged]: stale — the source changed since the compiler read it [stale]
    Hint: build, then check again
  
  28 rules selected · 4 of 5 units judged · 0 findings · 1 not judged (stale 1) · 2 facts-only
  exit=1
