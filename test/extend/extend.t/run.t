A third party adds a rule without forking: its binary is the stock
catalog plus one rule, handed to litany.cli (test/extend/custom.ml), and
every command runs over that catalog.

  $ CUSTOM=$PWD/../custom.exe
  $ CLASH_NAME=$PWD/../clash_name.exe
  $ CLASH_ALIAS=$PWD/../clash_alias.exe
  $ mkdir proj && cd proj
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ cat > dune <<'EOP'
  > (library (name app))
  > EOP
  $ cat > app.ml <<'EOP'
  > let stop () = exit 3
  > EOP

check runs the extra rule beside the stock ones.

  $ env -u INSIDE_DUNE $CUSTOM check
  File "app.ml", line 1, characters 14-18:
  1 | let stop () = exit 3
                    ^^^^
  Warning 0 [house-exit]: a library ends its caller's process
  
  29 rules selected · 1 of 1 unit judged · 1 finding
  [1]

rules lists it in the catalog.

  $ $CUSTOM rules | grep house-exit
  house-exit                                  suspicious   stable   never      on   a library calls exit
  $ $CUSTOM rules | tail -n 1
  90 rules · 29 on by default (stable correctness, suspicious, perf) · 4 pedantic (outside all) · 17 restriction (cherry-picked; outside all) · 18 nursery

explain prints its declaration.

  $ $CUSTOM explain house-exit
  house-exit — a library calls exit
  suspicious · stable · since 0.1 · fix: never · on by default
  
  A library that calls `exit` ends its caller's process; the house
  returns an error instead.
  
  Fires at every identifier expression whose resolved identity is
  `Stdlib.exit`.

The program name is the binary's own in help and command-line errors.
(NO_COLOR: cmdliner quotes a name only where it can't style it, so its
text would follow the caller's TERM.)

  $ NO_COLOR=1 $CUSTOM nosuch
  Usage: house-litany [--help] [COMMAND] …
  house-litany: unknown command 'nosuch'. Must be one of 'check', 'explain',
                'rules', 'unit' or 'units'
  [2]

A catalog that claims a name twice is refused before any command runs,
naming both claimants — a stock rule's name:

  $ $CLASH_NAME rules
  litany: the catalog claims "dead-code" twice: the name of rule "dead-code" (catalog entry 1) and the name of rule "dead-code" (catalog entry 90)
  [2]

and a stock rule's former name:

  $ $CLASH_ALIAS rules
  litany: the catalog claims "needless-identity-function" twice: a former name of rule "manual-eta-lambda" (catalog entry 12) and the name of rule "needless-identity-function" (catalog entry 90)
  [2]
