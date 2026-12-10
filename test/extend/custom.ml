(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

let () =
  Litany_cli.main ~name:"house-litany"
    (Litany_rules.all @ [ House_exit.rule ])
