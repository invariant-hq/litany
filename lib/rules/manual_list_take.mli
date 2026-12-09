(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Index-only [List.filteri] that re-implements [List.take] or [List.drop].

    Reports [List.filteri (fun i _ -> i < n) l] and its three sibling relations:
    the closure ignores the element and bounds the index once, so the call is
    [List.take n l] or [List.drop n l], which stop after [n] elements instead of
    walking the whole list. The fix writes [List.take]/[List.drop] only where
    they resolve to [Stdlib]. *)

val rule : Litany.Rule.t
(** [rule] is [manual-list-take]. *)
