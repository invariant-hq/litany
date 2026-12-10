(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** A third party's rule, written against the SDK alone: [Stdlib.exit] in
    linted code. *)

val v : name:string -> Litany.Rule.t
(** [v ~name] is the rule under [name] — the clash binaries reuse it under a
    name the stock catalog already claims. *)

val rule : Litany.Rule.t
(** [rule] is [v ~name:"house-exit"]. *)
