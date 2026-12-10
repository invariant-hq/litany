(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Value declarations no root reaches.

    A cross-module ([Litany.Rule.project]) rule: per unit it collects the
    declarations and their uses ([Project_facts]); once, over the whole
    workspace, it reports every candidate declaration outside the forward
    closure of the roots — dead islands, mutually recursive ones included,
    whole — as "unused", or as "used only by unused code" naming one dead
    user. Roots: every unit's module level, library exports unless
    [closed-world], declarations carrying an allow for [dead-code] in either
    file. Values only. Withheld (with the blockers named) whenever any
    roster unit is a fact-skip. *)

val rule : Litany.Rule.t
(** [rule] is [dead-code], open-world. *)

val v : closed_world:bool -> Litany.Rule.t
(** [v ~closed_world] is the rule under the given world assumption — the driver
    substitutes the closed-world variant when the config file says
    [(closed-world true)]. *)
