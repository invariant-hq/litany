(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Uses of [Obj]'s representation primitives.

    Reports every identifier expression resolving to [Stdlib.Obj.repr],
    [Obj.obj], [Obj.field], [Obj.set_field], [Obj.tag], [Obj.size] or one of
    their representation peers, at the identifier. [Obj.magic] belongs to
    [unsafe-obj-magic]. House policy ([Restriction]: off even under [all],
    cherry-picked). No fix. *)

val rule : Litany.Rule.t
(** [rule] is [unsafe-obj-repr]. *)
