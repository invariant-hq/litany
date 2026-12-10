(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"suspicious-write-only-ref" ~group:Rule.Suspicious
    ~since:"1.0" ~fix:Rule.Never
    ~summary:"local ref that is assigned but never read"
    ~doc:
      {|A local reference that is assigned but never read does no work: every
update is lost. The usual cause is a test that sets a flag in a callback
and forgets to assert on it, so the test cannot fail on the behaviour it
was written for. The compiler stays silent, because
`r := v` counts as a use of `r` for warning 26.

    (* bad *)  let fired = ref false in
               on_click root (fun _ -> fired := true);
               click root
    (* good *) let fired = ref false in
               on_click root (fun _ -> fired := true);
               click root;
               is_true ~msg:"handler ran" !fired

Fires at the variable of a local `let r = ref c in body`, where `c` is a
constant — a literal, a constant constructor (`None`, `[]`, `false`,
`()`), or a constant polymorphic variant — and every occurrence of `r` in
`body` is a write: the first argument of `Stdlib.(:=)`, `Stdlib.incr`, or
`Stdlib.decr`, with at least one such write. A `!r` inside the
right-hand side of an assignment to `r` itself (`r := !r * e`) only feeds
the reference, so it counts as part of that write. Refs that are read
anywhere else (`!r`, `r.contents`, `r` passed to a function, captured
and returned, or stored), refs with a non-constant initial value
(`let i = ref (Some x) in … i := None` drops the only reference to `x`
before a collection, a deliberate GC idiom), toplevel and module-level
refs (another unit or a later item may read them), `let rec` and
pattern bindings, and refs never mentioned again (warning 26's case)
deliberately do not fire. Writes through `r.contents <- v` and partial
applications such as `( := ) r` count as reads, so the rule stays
silent there. There is no automatic fix: the missing read is the
author's to write.

References: Clippy `collection_is_never_read` (nursery): "Putting effort
into constructing a collection but then never querying it might indicate
that the author forgot to do whatever they intended to do with the
collection." rustc's warn-by-default `unused_assignments`: "Unused
assignments may signal a mistake or unfinished code."
(https://doc.rust-lang.org/rustc/lints/listing/warn-by-default.html).|}
    ()

let message name =
  Printf.sprintf "%s is assigned but never read; its updates are lost" name

let ref_of = Pat.(apply (ident "Stdlib.ref") (__ ^:: nil))
let assign = Pat.(apply (ident "Stdlib.(:=)") (__ ^:: __ ^:: nil))
let step = Pat.(apply (idents [ "Stdlib.incr"; "Stdlib.decr" ]) (__ ^:: nil))
let deref = Pat.(apply (ident "Stdlib.(!)") (__ ^:: nil))

let constant (e : Typedtree.expression) =
  match e.exp_desc with
  | Typedtree.Texp_constant _
  | Typedtree.Texp_construct (_, _, [])
  | Typedtree.Texp_variant (_, None) ->
      true
  | _ -> false

let is_var id (e : Typedtree.expression) =
  match e.exp_desc with
  | Typedtree.Texp_ident (Path.Pident id', _, _) -> Ident.same id id'
  | _ -> false

(* Whether [body] writes [id] at least once and reads it nowhere. Inside
   the right-hand side of an assignment to [id], a [!id] is a self-read
   and is skipped; any other occurrence there is still a read. *)
let write_only u id body =
  let writes = ref 0 and reads = ref 0 and in_rhs = ref 0 in
  let default = Tast_iterator.default_iterator in
  let expr sub (e : Typedtree.expression) =
    match Pat.run assign u e (fun t v -> (t, v)) with
    | Some (t, v) when is_var id t ->
        incr writes;
        incr in_rhs;
        sub.Tast_iterator.expr sub v;
        decr in_rhs
    | _ -> (
        match Pat.run step u e Fun.id with
        | Some t when is_var id t -> incr writes
        | _ -> (
            match Pat.run deref u e Fun.id with
            | Some t when !in_rhs > 0 && is_var id t -> ()
            | _ ->
                if is_var id e then incr reads else default.expr sub e))
  in
  let it = { default with Tast_iterator.expr } in
  it.expr it body;
  !writes > 0 && !reads = 0

let rule =
  Rule.expr ~first:[ Pat.first (Pat.let_body Pat.drop) ] meta @@ fun ctx e ->
  let u = Ctx.unit ctx in
  match e.exp_desc with
  | Typedtree.Texp_let (Asttypes.Nonrecursive, vbs, body) ->
      List.concat_map
        (fun (vb : Typedtree.value_binding) ->
          match
            ( Pat.run Pat.pvar u vb.vb_pat Fun.id,
              Pat.run ref_of u vb.vb_expr Fun.id )
          with
          | Some id, Some init when constant init && write_only u id body ->
              [ Finding.v ~loc:vb.vb_pat.pat_loc (message (Ident.name id)) ]
          | _ -> [])
        vbs
  | _ -> []
