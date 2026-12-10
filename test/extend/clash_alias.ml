(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

let () =
  Litany_cli.main
    (Litany_rules.all @ [ House_exit.v ~name:"needless-identity-function" ])
