The litany config file: discovered at the workspace root, parsed by
litany_config, every mistake a positioned refusal (exit 2, nothing runs).
The fixture is a real nested dune project so the dune adapter builds and
describes it; cram commands run inside dune, so the shell unsets
INSIDE_DUNE exactly as a user's shell has it.

  $ mkdir -p proj/vendor && cd proj
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ cat > dune <<'EOP'
  > (library (name cfglib))
  > EOP
  $ cat > vendor/dune <<'EOP'
  > (library (name cfgvendor))
  > EOP
  $ cat > length.ml <<'EOP'
  > let is_empty xs = List.length xs = 0
  > EOP
  $ cat > deny.ml <<'EOP'
  > let refuse () = invalid_arg "refused"
  > EOP
  $ cat > vendor/vlen.ml <<'EOP'
  > let vendored xs = List.length xs = 0
  > EOP

No config file: the default set runs, and both List.length findings —
workspace and vendored — report.

  $ env -u INSIDE_DUNE litany check 2>&1 | grep -cE "needless-list-length"
  2

Per-path ignore is selection of reports, never of analysis: the vendored
finding disappears, the workspace one stays, and the unit count does not
move — vendor/vlen.ml was analyzed, its report deselected.

  $ cat > litany <<'EOP'
  > (per-path
  >  (paths vendor/**)
  >  (ignore all)
  >  (reason "vendored code"))
  > EOP
  $ env -u INSIDE_DUNE litany check
  File "length.ml", line 1, characters 18-36:
  1 | let is_empty xs = List.length xs = 0
                        ^^^^^^^^^^^^^^^^^^
  Warning 0 [needless-list-length]: comparison through List.length is a needless emptiness test
    fix (safe): xs = []
  
  28 rules selected · 5 of 5 units judged · 1 finding (1 fixable — run `litany check --fix`) · 2 facts-only
  [1]
  $ env -u INSIDE_DUNE litany check --list-units | grep vendor/vlen.ml
  unit vendor/vlen.ml (direct)

The file's lint block feeds the same selection as the flags. select
replaces the default set; extend adds to it.

  $ cat > litany <<'EOP'
  > (lint (select restricted-dependency))
  > (rule restricted-dependency
  >  (forbid Stdlib.invalid_arg
  >   (use "Import.invalid_arg'")))
  > EOP
  $ env -u INSIDE_DUNE litany check
  File "deny.ml", line 1, characters 16-27:
  1 | let refuse () = invalid_arg "refused"
                      ^^^^^^^^^^^
  Warning 0 [restricted-dependency]: Stdlib.invalid_arg is a restricted value; use Import.invalid_arg'
  
  1 rule selected · 5 of 5 units judged · 1 finding · 2 facts-only
  [1]

The per-rule option is live: the forbid above fires on deny.ml; forbidding
another value instead leaves the run clean.

  $ cat > litany <<'EOP'
  > (lint (select restricted-dependency))
  > (rule restricted-dependency
  >  (forbid Stdlib.failwith
  >   (use "Import.failwith'")))
  > EOP
  $ env -u INSIDE_DUNE litany check 2>&1 | head -1
  1 rule selected · 5 of 5 units judged · 0 findings · 2 facts-only
  $ env -u INSIDE_DUNE litany check > /dev/null 2>&1; echo "exit=$?"
  exit=0

Flags override the file — a given --select replaces the file's select and
extend together (the file still validates first; the flag does not turn
errors off), and a given --ignore replaces the file's ignore.

  $ env -u INSIDE_DUNE litany check --select default 2>&1 | grep -E "rules selected|restricted"
  litany: rule "restricted-dependency" is configured but not selected
  28 rules selected · 5 of 5 units judged · 2 findings (2 fixable — run `litany check --fix`) · 2 facts-only
  $ cat > litany <<'EOP'
  > (lint (ignore needless-list-length))
  > EOP
  $ env -u INSIDE_DUNE litany check 2>&1 | grep -c needless-list-length
  0
  [1]
  $ env -u INSIDE_DUNE litany check --ignore manual-list-map 2>&1 | grep -c needless-list-length
  2

A typo is an error with a position and a suggestion, never a silent
fallback — unknown key, unknown rule, an audit name (engine hygiene, not
selection vocabulary), a malformed rule option, and a form missing an
option its rule requires all refuse with exit 2.

  $ printf '(lint (selct default))\n' > litany
  $ env -u INSIDE_DUNE litany check
  litany: litany:1:8: unknown key "selct" in (lint ...) (did you mean "select"?)
  [2]
  $ printf '(lint (ignore needless-list-lenght))\n' > litany
  $ env -u INSIDE_DUNE litany check
  litany: litany:1:15: unknown rule or group "needless-list-lenght" (did you mean "needless-list-length"?)
  [2]
  $ printf '(lint (ignore unused-allow))\n' > litany
  $ env -u INSIDE_DUNE litany check
  litany: litany:1:15: "unused-allow" is engine-owned hygiene, not a selectable rule
  [2]
  $ printf '(rule restricted-dependency (forbid Legacy))\n' > litany
  $ env -u INSIDE_DUNE litany check
  litany: litany:1:29: forbid Legacy wants a (use "<replacement>") remedy — every ban names its replacement
  [2]
  $ printf '(rule needless-list-length (max 3))\n' > litany
  $ env -u INSIDE_DUNE litany check
  litany: litany:1:28: rule "needless-list-length" takes no options
  [2]
  $ printf '(rule long-function)\n' > litany
  $ env -u INSIDE_DUNE litany check
  litany: litany:1:7: rule "long-function" needs the option (limit <n>); it has no default
  [2]

Restriction rules are house policies over legitimate code, meant to be
cherry-picked by exact name. The group token works uniformly — file and
flag alike — but a bare whole-group mention on the enabling side warns
once; exact-name selection warns nothing.

  $ printf '(lint (extend restriction))\n' > litany
  $ env -u INSIDE_DUNE litany check > /dev/null 2> warn; echo "exit=$?"; cat warn
  exit=1
  litany: restriction rules are independent house policies, and some contradict each other — adopt each by exact name; the group token enables 15 of 17 restriction rules (group tokens cover stable rules only; nursery members need "nursery" or their exact name)
  litany: rule "restricted-dependency" is selected but not configured; it reports nothing without a (rule restricted-dependency ...) form
  litany: rule "restricted-export-name" is selected but not configured; it reports nothing without a (rule restricted-export-name ...) form
  $ printf '(lint (extend unsafe-obj-magic))\n' > litany
  $ env -u INSIDE_DUNE litany check > /dev/null 2> warn; echo "exit=$?"; wc -c < warn | tr -d ' '
  exit=1
  0

all excludes the pedantic and restriction tiers, so the full-catalog
audit spells all,pedantic,restriction,nursery. It still carries the one
cherry-picking note, plus the selected-but-unconfigured note for each
configured policy the audit runs with no (rule ...) form:

  $ rm litany
  $ env -u INSIDE_DUNE litany check --select all,pedantic,restriction,nursery > page 2> warn; echo "exit=$?"
  exit=1
  $ cat warn
  litany: restriction rules are independent house policies, and some contradict each other — adopt each by exact name; the group token enables 15 of 17 restriction rules (group tokens cover stable rules only; nursery members need "nursery" or their exact name)
  litany: rule "deep-nesting" is selected but not configured; it reports nothing without a (rule deep-nesting ...) form
  litany: rule "long-function" is selected but not configured; it reports nothing without a (rule long-function ...) form
  litany: rule "restricted-dependency" is selected but not configured; it reports nothing without a (rule restricted-dependency ...) form
  litany: rule "restricted-export-name" is selected but not configured; it reports nothing without a (rule restricted-export-name ...) form
  $ grep -oE "[0-9]+ rules selected" page
  89 rules selected

A retired rule's name is an unknown name like any other: the config
refuses with the usual error, and the entry should be deleted.

  $ printf '(lint (ignore trailing-whitespace))\n' > litany
  $ env -u INSIDE_DUNE litany check
  litany: litany:1:15: unknown rule or group "trailing-whitespace"
  [2]
