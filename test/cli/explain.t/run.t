litany explain prints one rule's full story from its declaration: the
header line, the policy line (group, stability, introducing release, fix
promise, default state), then the complete markdown doc — the same source
odoc renders on the docs site.

  $ litany explain needless-list-length
  needless-list-length — List.length compared with 0 or 1 to test emptiness
  perf · stable · since 1.0 · fix: sometimes · on by default
  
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
  cleanly, no comment is deleted, and the operator and `[]` it writes
  resolve to their `Stdlib` and predefined declarations at this spot.
  Under a scope shadowing either, the rewrite would change the value, so
  the finding ships without a fix.
  
  References: semgrep-rules `ocamllint-length-list-zero`: "You probably
  want $X = [], which is faster."; zanuda `list_length_comparisons`;
  Clippy `len_zero`; Credo `ExpensiveEmptyEnumCheck`; Scapegoat
  `AvoidSizeEqualsZero`.

An unknown name is a refusal with a suggestion, never a silent nothing:

  $ litany explain needless-list-lenght
  litany: unknown name "needless-list-lenght" (did you mean "needless-list-length"?)
  [2]

Nothing within edit distance: the refusal stands alone.

  $ litany explain zzz
  litany: unknown name "zzz"
  [2]

Refusals live on stderr; stdout stays empty.

  $ litany explain zzz 2> /dev/null; echo "exit=$?"
  exit=2

explain answers for every name the report page prints in brackets, not
only the rules: a not-judged report's cause says what it means and what
to do.

  $ litany explain stale
  stale — a unit whose source changed since the compiler read it
  
  The artifact describes other bytes than the file holds now, so nothing
  in it can be checked against the file.
  
  What to do: build, then check again.
  $ litany explain build-failed
  build-failed — the build failed
  
  Its output is on standard error. The units it did not compile are not
  judged and project rules did not run; everything else was judged.
  
  What to do: fix the build, then check again.

The engine-owned unused-allow is a name the page prints too:

  $ litany explain unused-allow | head -n 1
  unused-allow — an allow that matched no finding

A near miss of a cause is suggested like a near miss of a rule:

  $ litany explain stael
  litany: unknown name "stael" (did you mean "stale"?)
  [2]
