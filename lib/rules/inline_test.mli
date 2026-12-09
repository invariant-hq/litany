(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Inline tests: the [let%test]/[let%expect_test]/[module%test] items a library
    carries in its own source under [(inline_tests)].

    Their bodies are test code, run by the test runner, never by the library's
    consumers. Shared by the kind-gated rules that leave test code alone
    ([suspicious-print-debugging], [suspicious-failwith-in-library]): the roster
    kind of such a unit is [Library], so the kind gate alone cannot see the
    test. *)

val inside : Litany.Unit.t -> Location.t -> bool
(** [inside u loc] is [true] iff [loc] starts inside a structure item of [u]'s
    pre-PPX parse ({!Litany.Unit.parsetree}) that is an extension node named
    [test], [test_unit], [test_module] or [expect_test] — the spellings of
    ppx_inline_test, ppx_expect and ppx_windtrap — at any module depth. [false]
    when the source does not parse. Walks only the items enclosing [loc]. *)
