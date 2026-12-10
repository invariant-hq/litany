(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let v ~name =
  let meta =
    Rule.meta ~name ~group:Rule.Suspicious ~since:"0.1" ~fix:Rule.Never
      ~summary:"a library calls exit"
      ~doc:
        {|A library that calls `exit` ends its caller's process; the house
returns an error instead.

Fires at every identifier expression whose resolved identity is
`Stdlib.exit`.|}
      ()
  in
  let exit = Pat.ident "Stdlib.exit" in
  Rule.expr meta @@ fun ctx e ->
  match Pat.run exit (Ctx.unit ctx) e () with
  | Some () ->
      [ Finding.v ~loc:e.exp_loc "a library ends its caller's process" ]
  | None -> []

let rule = v ~name:"house-exit"
