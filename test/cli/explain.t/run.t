litany explain prints one rule's full story from its declaration: the
header line, the policy line (group, derived severity, stability,
introducing release, fix promise, default state), then the complete
markdown doc — the same source odoc renders on the docs site.

  $ litany explain needless-list-length
  needless-list-length — List.length compared with 0 or 1 to test emptiness
  perf · warning · stable · since 1.0 · fix: sometimes · on by default
  
  Comparing `List.length` with a constant zero or one to ask "is this
  list empty?" walks the whole list to answer a constant-time question.
  
      (* bad *)  if List.length xs = 0 then …
      (* good *) if xs = [] then …
  
  Fires only when `List.length` and the comparison operator both resolve to
  their `Stdlib` declarations and the relation is logically equivalent to
  emptiness or non-emptiness: `length = 0`, `length <> 0`, `length > 0`,
  `length <= 0`, `length >= 1`, `length < 1`, in either operand order.
  Shadowed or rebound names, other constants (`= 1` is a singleton test, not
  an emptiness test), relations that are always or never true (`< 0`,
  `>= 0`), and non-literal operands deliberately do not fire. The fix
  (`compare with []`) rewrites to `xs = []` or `xs <> []`, preserving the
  relation's polarity; it ships only when the operand's source slices
  cleanly and deletes no comment. It is safe where the operator it writes
  resolves to its `Stdlib` declaration at this spot: always in the cells
  whose matched operator is the written one (`= 0` and `<> 0`, either
  operand order), and in the other cells when `=` or `<>` there resolves
  to `Stdlib`. Under a fix-site scope shadowing the written operator the
  rewrite would change the value, so that fix is unsafe, applied only
  under `--fix --unsafe`.
  
  References: semgrep-rules `ocamllint-length-list-zero`: "You probably
  want $X = [], which is faster."; zanuda `list_length_comparisons`;
  Clippy `len_zero`; Credo `ExpensiveEmptyEnumCheck`; Scapegoat
  `AvoidSizeEqualsZero`.

An unknown name is a refusal with a suggestion, never a silent nothing:

  $ litany explain needless-list-lenght
  litany: unknown rule "needless-list-lenght" (did you mean "needless-list-length"?)
  [2]

Nothing within edit distance: the refusal stands alone.

  $ litany explain zzz
  litany: unknown rule "zzz"
  [2]

Refusals live on stderr; stdout stays empty.

  $ litany explain zzz 2> /dev/null; echo "exit=$?"
  exit=2
