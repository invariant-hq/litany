(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Exported values only their own unit uses.

    A cross-module ([Litany.Rule.project]) rule over [dead-code]'s graph
    ([Project_facts]): under [closed-world], each live exported value every user
    of which lies in its own unit. Never on a declaration [dead-code] reports;
    an allow for [dead-code] does not exempt a declaration. In the open world it
    reports nothing: every export is a root. Withheld (with the blockers named)
    whenever any roster unit is a fact-skip. *)

val rule : Litany.Rule.t
(** [rule] is [unused-export], open-world. *)

val v : closed_world:bool -> Litany.Rule.t
(** [v ~closed_world] is the rule under the given world assumption — the driver
    substitutes the closed-world variant when the config file says
    [(closed-world true)]. *)
