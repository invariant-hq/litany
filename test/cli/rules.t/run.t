The catalog table: litany rules lists every built-in rule from the same
Rule.meta declarations the engine runs — there is nothing else to read, so
the table cannot drift from behavior.

One row per rule: name, group, stability tier, fix promise, default state,
one-line summary. Three rows prove the default-state law — on requires
stable AND a default group (correctness, suspicious, perf):

  $ litany rules | grep -E "^needless-list-length "
  needless-list-length                        perf         stable   sometimes  on   List.length compared with 0 or 1 to test emptiness

A stable rule outside the default groups is off:

  $ litany rules | grep -E "^redundant-not-not "
  redundant-not-not                           style        stable   sometimes  off  double boolean negation

And a nursery rule is off even inside a default group:

  $ litany rules | grep -E "^used-underscore-binding "
  used-underscore-binding                     suspicious   nursery  never      off  underscore-prefixed binding is used

A restriction rule is house policy over legitimate code — off, outside
all, cherry-picked by exact name:

  $ litany rules | grep -E "^ignored-result "
  ignored-result                              restriction  stable   never      off  result or option value is discarded by a wildcard binding

The summary counts the whole catalog, names the default-set law, and
names the two shelves outside all (pedantic, and the cherry-picked
restriction tier):

  $ litany rules | tail -1
  87 rules · 28 on by default (stable correctness, suspicious, perf) · 4 pedantic (outside all) · 17 restriction (cherry-picked; outside all) · 16 nursery

One line per rule plus the summary — the table and the count cannot
disagree:

  $ litany rules | wc -l | tr -d ' '
  88
  $ litany rules > /dev/null 2> rules.err; echo "exit=$?"; wc -c < rules.err | tr -d ' '
  exit=0
  0

--format json is JSON Lines: one object per rule, the catalog and
nothing else. Every line parses, and each carries the name, group,
stability, fix promise, the option keys the rule accepts, whether it is
on by default, and the summary:

  $ JSON=$PWD/../../json_lines/json_lines.exe
  $ litany rules --format json | $JSON name group stability fix options on_by_default summary > rules.json; echo "exit=$?"
  exit=0
  $ wc -l < rules.json | tr -d ' '
  87
  $ grep -E '^"(needless-list-length|used-underscore-binding|restricted-dependency|restricted-export-name)" ' rules.json
  "needless-list-length" "perf" "stable" "sometimes" [] true "List.length compared with 0 or 1 to test emptiness"
  "restricted-dependency" "restriction" "stable" "never" ["forbid"] false "reference to a dependency forbidden by workspace policy"
  "restricted-export-name" "restriction" "stable" "never" ["forbid-suffix","max-underscores"] false "exported name breaking the configured naming policy"
  "used-underscore-binding" "suspicious" "nursery" "never" [] false "underscore-prefixed binding is used"

The text table's census agrees with the JSON:

  $ grep -c ' true "' rules.json
  28
