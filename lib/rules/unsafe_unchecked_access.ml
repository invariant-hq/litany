(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"unsafe-unchecked-access" ~group:Rule.Restriction
    ~stability:Rule.Stability.Nursery ~since:"1.0" ~fix:Rule.Never
    ~summary:"use of a stdlib access that skips the bounds check"
    ~doc:
      {|`Array.unsafe_get`, `Bytes.unsafe_set`, `String.unsafe_blit`,
`Bytes.unsafe_fill` and their peers are the checked accessors without
the check: `Bytes.fill` tests its offset and length, then calls
`Bytes.unsafe_fill`. An index outside the value reads or writes memory
that is not part of it, which is memory corruption at run time, not an
`Invalid_argument`.

    (* bad *)  for i = 0 to n do sum := !sum +. Array.unsafe_get a i done
    (* good *) Array.get, or a documented unsafe module boundary whose
               index arithmetic is reviewed on its own

Why restrict this? A hot loop whose bounds are proved by its own
arithmetic is a legitimate reason to drop the check, so "no unchecked
access" is a house ban a workspace adopts, not a universal improvement.
It is `restriction`-tier policy beside `unsafe-obj-magic`: off even
under `--select all`, cherry-picked by exact name, with each reviewed
site carrying its `[@litany.allow]` justification.

Fires at every identifier expression whose resolved identity is one of
`unsafe_get` and `unsafe_set` of `Array`, `ArrayLabels`,
`Array.Floatarray`, `ArrayLabels.Floatarray`, `Float.Array`,
`Float.ArrayLabels`, `Bytes`, `BytesLabels` and
`Bigarray.Array1`/`Array2`/`Array3`; `unsafe_blit` and `unsafe_fill` of
`Bytes` and `BytesLabels`; `Bytes.unsafe_blit_string` and
`BytesLabels.unsafe_blit_string`; `unsafe_get` and `unsafe_blit` of
`String` and `StringLabels`; and `Iarray.unsafe_get` — direct calls,
opened uses, and first-class references alike, at the identifier.
`Dynarray` has no unchecked accessor. The other `unsafe_*` values break
an invariant other than memory bounds and do not fire:
`Bytes.unsafe_to_string`, `unsafe_of_string` and `unsafe_escape`, and
`Dynarray.unsafe_to_iarray` (the result may share the argument's
memory); `Char.unsafe_chr`, `Uchar.unsafe_of_int` and
`Uchar.unsafe_to_char` (the result may be out of its type's range).
`Stdlib.unsafe_really_input`, `really_input` without its range check, is
a channel function, not a container's, and does not fire either; nor do
shadowed same-spelling definitions and unresolved identities. Not
decided: a unit compiled with `-unsafe`, where `a.(i)`, `s.[i]` and
`b.{i}` skip the check and are not reported. There is no automatic fix.

References: OCaml 5.5 stdlib, `bigarray.mli:682-684`: "Like
{!Bigarray.Array1.get}, but bounds checking is not always performed.
Use with caution and only when the program logic guarantees that the
access is within bounds."; the other values sit after `(**/**)` under
"The following is for system use only. Do not call directly."
(`array.mli:481`, `bytes.mli:811`, `string.mli:884`, `iarray.mli:296`,
and their `Labels` twins; `float.mli:893` and `1293`). `bytes.ml:91-106`:
`fill`, `blit` and `blit_string` test the range, then call the
`unsafe_` value. CWE-125 (Out-of-bounds Read) and CWE-787
(Out-of-bounds Write).|}
    ()

(* Bytes has all five spellings, so its list is every spelling. *)
let bytes =
  [
    "unsafe_get";
    "unsafe_set";
    "unsafe_blit";
    "unsafe_blit_string";
    "unsafe_fill";
  ]

(* Canonical names, each a value whose checked twin tests the index or
   range and then calls it. *)
let names =
  let in_ m vs = List.map (fun v -> m ^ "." ^ v) vs in
  let get_set = [ "unsafe_get"; "unsafe_set" ] in
  let string = [ "unsafe_get"; "unsafe_blit" ] in
  List.concat
    [
      in_ "Array" get_set;
      in_ "Array.Floatarray" get_set;
      in_ "ArrayLabels" get_set;
      in_ "ArrayLabels.Floatarray" get_set;
      in_ "Float.Array" get_set;
      in_ "Float.ArrayLabels" get_set;
      in_ "Bytes" bytes;
      in_ "BytesLabels" bytes;
      in_ "String" string;
      in_ "StringLabels" string;
      in_ "Bigarray.Array1" get_set;
      in_ "Bigarray.Array2" get_set;
      in_ "Bigarray.Array3" get_set;
      in_ "Iarray" [ "unsafe_get" ];
    ]

(* One pattern per value, so the message names the value resolved, even
   through an alias or an [open]. *)
let table = List.map (fun n -> (Pat.ident ("Stdlib." ^ n), n)) names

(* A path always ends in the declared value's name, so the last component
   is a sound, string-cheap prefilter before the identity test. *)
let rule =
  Rule.expr ~first:(List.map (fun (p, _) -> Pat.first p) table) meta
  @@ fun ctx e ->
  let u = Ctx.unit ctx in
  match e.exp_desc with
  | Typedtree.Texp_ident (p, _, _) when List.mem (Path.last p) bytes -> (
      match List.find_opt (fun (p, _) -> Pat.run p u e () <> None) table with
      | Some (_, n) ->
          [ Finding.v ~loc:e.exp_loc (n ^ " skips the bounds check") ]
      | None -> [])
  | _ -> []
