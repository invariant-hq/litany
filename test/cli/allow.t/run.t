Accepting a finding: [@litany.allow "RULE: REASON"] is the one attribute.
The reason is mandatory, an allow that matches no finding is itself a
finding whose deletion is an unsafe fix, [@litany.expect] reads exactly
as an allow, and [@@litany.root] is retired in favour of an allow for
dead-code. A real nested dune project, built by litany itself.

  $ unset GITHUB_ACTIONS

  $ mkdir proj && cd proj
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ cat > dune <<'EOP'
  > (library (name alib))
  > EOP
  $ cat > inv.ml <<'EOP'
  > let walked xs = (List.length xs = 0) [@litany.allow "needless-list-length: benchmark of the walk"]
  > let old xs = (List.length xs = 0) [@litany.expect "needless-list-length: the old spelling"]
  > let stale = 1 [@@litany.allow "needless-list-length: the walk was removed"]
  > let stale_old = 2 [@@litany.expect "needless-list-length: the old spelling, stale"]
  > let bare = 3 [@@litany.allow "needless-list-length"]
  > let rooted = 4 [@@litany.root "kept"]
  > EOP

Two findings are accepted, one by allow and one by expect, each with its
reason. The stale allow and the stale expect are both unused-allow
findings with the same unsafe deletion; the reason-less allow and the
retired root are findings at the attribute.

  $ env -u INSIDE_DUNE litany check; echo "exit=$?"
  File "inv.ml", line 3, characters 14-75:
  3 | let stale = 1 [@@litany.allow "needless-list-length: the walk was removed"]
                    ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Warning 0 [unused-allow]: allow "needless-list-length" matched no finding
    fix (unsafe): delete the unused allow
    
  File "inv.ml", line 4, characters 18-83:
  4 | let stale_old = 2 [@@litany.expect "needless-list-length: the old spelling, stale"]
                        ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Warning 0 [unused-allow]: allow "needless-list-length" matched no finding
    fix (unsafe): delete the unused allow
    
  File "inv.ml", line 5, characters 13-52:
  5 | let bare = 3 [@@litany.allow "needless-list-length"]
                   ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Warning 0 [unused-allow]: malformed allow payload — missing ":" (expected "rule-name: reason")
    
  File "inv.ml", line 6, characters 15-37:
  6 | let rooted = 4 [@@litany.root "kept"]
                     ^^^^^^^^^^^^^^^^^^^^^^
  Warning 0 [unused-allow]: litany.root is retired — write [@@litany.allow "dead-code: reason"] on the declaration
  
  28 rules selected · 2 of 2 units judged · 4 findings (2 fixable — run `litany check --fix`) · 1 facts-only · 2 accepted
  exit=1

The JSON trailer lists each accepted finding with its reason.

  $ env -u INSIDE_DUNE litany check --built --format json | tail -n 1 | sed 's/.*"accepted":\(\[[^]]*\]\).*/\1/'
  [{"rule":"needless-list-length","file":"inv.ml","line":1,"col":16,"end_line":1,"end_col":36,"message":"comparison through List.length is a needless emptiness test","reason":"benchmark of the walk"},{"rule":"needless-list-length","file":"inv.ml","line":2,"col":13,"end_line":2,"end_col":33,"message":"comparison through List.length is a needless emptiness test","reason":"the old spelling"}]

--fix alone leaves the stale allows in place; --fix --unsafe deletes them.

  $ env -u INSIDE_DUNE litany check --built --fix | head -n 1
  fix inv.ml: 0 applied, 2 more with --unsafe
  $ grep -c "litany" inv.ml
  6
  $ env -u INSIDE_DUNE litany check --built --fix --unsafe | head -n 1
  fix inv.ml: 2 applied
  $ cat inv.ml
  let walked xs = (List.length xs = 0) [@litany.allow "needless-list-length: benchmark of the walk"]
  let old xs = (List.length xs = 0) [@litany.expect "needless-list-length: the old spelling"]
  let stale = 1
  let stale_old = 2
  let bare = 3 [@@litany.allow "needless-list-length"]
  let rooted = 4 [@@litany.root "kept"]

An allow is audited only where its rule judged the unit. With the rule
not selected, nothing is said of the stale allow.

  $ cat > inv.ml <<'EOP'
  > let stale = 1 [@@litany.allow "needless-list-length: the walk was removed"]
  > EOP
  $ env -u INSIDE_DUNE litany check; echo "exit=$?"
  File "inv.ml", line 1, characters 14-75:
  1 | let stale = 1 [@@litany.allow "needless-list-length: the walk was removed"]
                    ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Warning 0 [unused-allow]: allow "needless-list-length" matched no finding
    fix (unsafe): delete the unused allow
  
  28 rules selected · 2 of 2 units judged · 1 finding (1 fixable — run `litany check --fix`) · 1 facts-only
  exit=1
  $ env -u INSIDE_DUNE litany check --built --ignore needless-list-length; echo "exit=$?"
  27 rules selected · 2 of 2 units judged · 0 findings · 1 facts-only
  exit=0

With the unit not judged (its source changed after the build), nothing is
said of the stale allow either: the unit is reported as not judged.

  $ echo "let later = 5" >> inv.ml
  $ env -u INSIDE_DUNE litany check --built; echo "exit=$?"
  File "inv.ml", line 1:
  Warning 0 [not-judged]: stale — the source changed since the compiler read it [stale]
    Hint: build, then check again
  
  28 rules selected · 1 of 2 units judged · 0 findings · 1 not judged (stale 1) · 1 facts-only
  exit=1

A per-path form names its reason: without one the configuration does not
parse.

  $ cat > litany <<'EOP'
  > (per-path
  >  (paths **)
  >  (ignore all))
  > EOP
  $ env -u INSIDE_DUNE litany check --built; echo "exit=$?"
  litany: litany:1:2: (per-path ...) requires (reason ...)
  exit=2
  $ rm litany

On a declaration, an allow for dead-code makes the declaration a root of
the dead-code collector: it, and what it uses, stay alive.

  $ cd .. && mkdir dead && cd dead
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ cat > dune <<'EOP'
  > (library (name dlib) (wrapped false))
  > EOP
  $ cat > helper.ml <<'EOP'
  > let value = 41
  > EOP
  $ cat > lone.mli <<'EOP'
  > val kept : int [@@litany.allow "dead-code: read by an external tool"]
  > val alone : int
  > EOP
  $ cat > lone.ml <<'EOP'
  > let kept = Helper.value + 1
  > let alone = 2
  > EOP
  $ cat > litany <<'EOP'
  > (lint
  >  (closed-world true))
  > EOP
  $ env -u INSIDE_DUNE litany check --select dead-code; echo "exit=$?"
  File "lone.mli", line 2, characters 0-15:
  2 | val alone : int
      ^^^^^^^^^^^^^^^
  Warning 0 [dead-code]: alone is never used in this workspace
  
  1 rule selected · 2 of 2 units judged · 1 finding
  exit=1

Without the allow, kept is dead, and so is the value only it uses.

  $ cat > lone.mli <<'EOP'
  > val kept : int
  > val alone : int
  > EOP
  $ env -u INSIDE_DUNE litany check --select dead-code; echo "exit=$?"
  File "helper.ml", line 1, characters 4-9:
  1 | let value = 41
          ^^^^^
  Warning 0 [dead-code]: value is never used in this workspace
    
  File "lone.mli", line 1, characters 0-14:
  1 | val kept : int
      ^^^^^^^^^^^^^^
  Warning 0 [dead-code]: kept is never used in this workspace
    
  File "lone.mli", line 2, characters 0-15:
  2 | val alone : int
      ^^^^^^^^^^^^^^^
  Warning 0 [dead-code]: alone is never used in this workspace
  
  1 rule selected · 2 of 2 units judged · 3 findings
  exit=1

The retired attribute in an interface is reported too, with its
replacement.

  $ cat > lone.mli <<'EOP'
  > val kept : int [@@litany.root "read by an external tool"]
  > val alone : int
  > EOP
  $ env -u INSIDE_DUNE litany check --select dead-code; echo "exit=$?"
  File "helper.ml", line 1, characters 4-9:
  1 | let value = 41
          ^^^^^
  Warning 0 [dead-code]: value is never used in this workspace
    
  File "lone.mli", line 1, characters 0-57:
  1 | val kept : int [@@litany.root "read by an external tool"]
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Warning 0 [dead-code]: kept is never used in this workspace
    
  File "lone.mli", line 1, characters 15-57:
  1 | val kept : int [@@litany.root "read by an external tool"]
                     ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Warning 0 [unused-allow]: litany.root is retired — write [@@litany.allow "dead-code: reason"] on the declaration
    
  File "lone.mli", line 2, characters 0-15:
  2 | val alone : int
      ^^^^^^^^^^^^^^^
  Warning 0 [dead-code]: alone is never used in this workspace
  
  1 rule selected · 2 of 2 units judged · 4 findings
  exit=1
