(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"unsafe-unmarshal" ~group:Rule.Restriction ~since:"1.0"
    ~fix:Rule.Never ~summary:"use of an untyped unmarshaling function"
    ~doc:
      {|`Marshal.from_channel`, `from_string`, `from_bytes` and
`input_value` return `'a`: the bytes carry no type, so the result takes
whatever type the context asks for, and nothing checks it. `marshal.mli`:
"Anything can happen at run-time if the object in the file does not
belong to the given type." Reading data written by another version of
the program, or by anyone else, is a cast.

    (* bad *)  let cache = Marshal.from_channel ic
    (* good *) a typed codec, or a documented boundary that owns the writer
               and annotates the reader: (Marshal.from_channel ic : snapshot)

Why restrict this? Marshal is the stdlib's fastest serializer and the
right tool between processes of one binary, where writer and reader
share a type by construction. Whether untyped unmarshaling is allowed,
and where, is a house decision, so the rule is `restriction`-tier
policy beside `unsafe-obj-magic`: off even under `--select all`,
cherry-picked by exact name, with each reviewed boundary carrying its
`[@litany.allow]` justification.

Fires at every identifier expression whose resolved identity is
`Stdlib.Marshal.from_channel`, `Stdlib.Marshal.from_string`,
`Stdlib.Marshal.from_bytes`, or `Stdlib.input_value` (the same function
as `Marshal.from_channel`) — direct calls, opened uses, and first-class
references alike, at the identifier. A type annotation on the result
does not silence it: the annotation is the author's claim, not a check.
The writers (`Marshal.to_*`, `output_value`), the size queries
(`Marshal.header_size`, `data_size`, `total_size`), shadowed
same-spelling definitions, and unresolved identities deliberately do not
fire; `In_channel` has no unmarshaling function. There is no automatic
fix.

References: OCaml 5.5 stdlib, `marshal.mli:25`: "Warning: marshaling is
currently not type-safe."; `marshal.mli:35-36`, quoted above. CWE-502
(https://cwe.mitre.org/data/definitions/502.html): "The product
deserializes untrusted data without sufficiently ensuring that the
resulting data will be valid." Ruff S301 (`suspicious-pickle-usage`,
not on by default) is the Python counterpart.|}
    ()

let table =
  List.map
    (fun (name, shown) -> (Pat.ident name, shown))
    [
      ("Stdlib.Marshal.from_channel", "Marshal.from_channel");
      ("Stdlib.Marshal.from_string", "Marshal.from_string");
      ("Stdlib.Marshal.from_bytes", "Marshal.from_bytes");
      ("Stdlib.input_value", "input_value");
    ]

(* A path always ends in the declared value's name, so the last component
   is a sound, string-cheap prefilter before the identity test. *)
let spelled = [ "from_channel"; "from_string"; "from_bytes"; "input_value" ]

let rule =
  Rule.expr ~first:(List.map (fun (p, _) -> Pat.first p) table) meta
  @@ fun ctx e ->
  let u = Ctx.unit ctx in
  match e.exp_desc with
  | Typedtree.Texp_ident (p, _, _) when List.mem (Path.last p) spelled -> (
      match List.find_opt (fun (p, _) -> Pat.run p u e () <> None) table with
      | Some (_, shown) ->
          [
            Finding.v ~loc:e.exp_loc
              (shown ^ " returns whatever type the context asks for, unchecked");
          ]
      | None -> [])
  | _ -> []
