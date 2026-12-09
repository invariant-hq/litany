(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

type t = { root : Path.t; fields : string list }

let field = Pat.(efield __)

let of_expr ?(immutable = false) u (e : Typedtree.expression) =
  let rec go (e : Typedtree.expression) fields =
    match e.exp_desc with
    | Typedtree.Texp_ident (p, _, _) -> Some { root = p; fields }
    | _ -> (
        match Pat.run field u e (fun l sub -> (l, sub)) with
        | Some (l, _) when immutable && Pat.Lbl.is_mutable l -> None
        | Some (l, sub) -> go sub (Pat.Lbl.name l :: fields)
        | None -> None)
  in
  go e []

let same a b =
  Path.same a.root b.root && List.equal String.equal a.fields b.fields

let matches u p e = match of_expr u e with Some q -> same p q | None -> false
let dot p f = { p with fields = p.fields @ [ f ] }
