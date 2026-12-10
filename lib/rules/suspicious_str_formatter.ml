(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"suspicious-str-formatter" ~group:Rule.Suspicious ~since:"1.0"
    ~fix:Rule.Never
    ~summary:"reference to Format.str_formatter, the initial domain's buffer"
    ~doc:
      {|`Format.str_formatter` is the initial domain's buffer formatter,
shared by every caller in the program, while
`Format.flush_str_formatter` flushes the string formatter of the
*current* domain (`format.mli`). Two interleaved users corrupt each
other's output — in a multi-fiber program interleaving is the normal
case — and partial output survives in the buffer across exceptions, so
the next `flush_str_formatter` answers with another computation's bytes
prepended. On any domain but the initial one the print-then-flush pair
is wrong outright: the print lands in the initial domain's buffer (an
unsynchronized write from another domain), the flush reads the current
domain's empty one and returns `""`, and the text surfaces at the front
of the initial domain's next result. Run on OCaml 5.5: a spawned
domain's `value=2` comes back `""`, and the initial domain's next call
returns `"value=2value=3"`. A library cannot know which domain calls
it. fmt guards its own API against the value by raising on it;
`Format.asprintf` is the total replacement.

    (* bad *)  Format.fprintf Format.str_formatter "%a" pp v;
               Format.flush_str_formatter ()
    (* good *) Format.asprintf "%a" pp v

Fires once per reference resolving to `Stdlib.Format.str_formatter` or
`Stdlib.Format.flush_str_formatter` in a Library-kind unit — spelled
directly, through an alias, or via `open`; a shadowing local
`Format` never fires. Units without kind metadata, and executables
(where a single-threaded scratch buffer can be correct in practice),
stay silent — the library boundary is where the shared buffer meets
unknown callers on unknown domains. No body-shape analysis. The
`ifprintf` sink shape (`Format.ifprintf Format.str_formatter fmt`) is
the known benign case and still fires: suppress it with
`[@litany.allow]` where a sink formatter is deliberate. No fix: the
print-then-flush pair spans two findings' nodes, and the rewrite to
`Format.asprintf` is the author's.

References: OCaml 5.5 stdlib, `format.mli:1070` on `str_formatter`:
"The initial domain's formatter to output to the {!stdbuf} string
buffer."; `format.mli:1082-1083` on `flush_str_formatter`: "Returns the
material printed with [str_formatter] of the current domain, flushes the
formatter and resets the corresponding buffer."|}
    ~kind_gated:true ()

let message =
  "Format.str_formatter is the initial domain's shared buffer; use \
   Format.asprintf"

let global =
  Pat.(
    idents
      [ "Stdlib.Format.str_formatter"; "Stdlib.Format.flush_str_formatter" ])

let rule =
  Rule.expr ~first:[ Pat.first global ] meta @@ fun ctx e ->
  let u = Ctx.unit ctx in
  if Unit.kind u <> Some Unit.Library then []
  else
    match Pat.run global u e () with
    | None -> []
    | Some () -> [ Finding.v ~loc:e.exp_loc message ]
