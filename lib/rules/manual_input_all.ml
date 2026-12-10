(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"manual-input-all" ~group:Rule.Suspicious ~since:"1.0"
    ~fix:Rule.Sometimes
    ~summary:
      "file read sized by in_channel_length instead of In_channel.input_all"
    ~doc:
      {|Reading a whole channel as `really_input_string ic (in_channel_length ic)`
trusts the channel's length, which is meaningful only for a regular file that
does not change while it is read. On a pipe it raises
`Sys_error "Illegal seek"`, on a `/proc` file `Sys_error`, and on a sysfs
file `End_of_file`; `In_channel.input_all` reads to end of file on all of
them.

    (* bad *)  really_input_string ic (in_channel_length ic)
    (* good *) In_channel.input_all ic

Fires on `really_input_string ic (in_channel_length ic)` with the same
channel variable in both positions (both resolved to `Stdlib`), and on
`let n = in_channel_length ic in … really_input_string ic n` where the
call is the only use of `n`; the finding is at the `really_input_string`
call. A length with any other use (a `seek_in` offset, arithmetic, a size
that is reported), a different channel, `In_channel.really_input_string`
(its `None` result is the short read, often reported on purpose), and
shadowed names deliberately do not fire.

The fix rewrites the call to `In_channel.input_all ic` (and deletes the
`let n = …` binding in the second form), spelled as it resolves to
`Stdlib` at the call; it ships where it resolves and no comment is
deleted. It is always unsafe: the two forms differ exactly on the inputs
where the old one failed (a non-regular file, a file that grows or shrinks
while read, a text-mode translation), so applying it changes behavior there.

References: OCaml 5.5 stdlib, `stdlib.mli:1147-1151`, on
`in_channel_length`: "If the channel is opened on a file that is not a
regular file, the result is meaningless. The returned size does not take
into account the end-of-line translations that can be performed when
reading from a channel opened in text mode." (`in_channel.mli:195-199`
says the same of `In_channel.length`); `in_channel.mli:112`:
"[input_all ic] reads all remaining data from [ic]."|}
    ()

let length_of = Pat.(apply (ident "Stdlib.in_channel_length") (var ^:: nil))

(* Captures the channel argument, its path, and the length argument. *)
let read =
  Pat.(apply (ident "Stdlib.really_input_string") (as__ var ^:: __ ^:: nil))

let title = "use In_channel.input_all"

let input_all = Fix.value "Stdlib.In_channel.input_all"

(* The rewrite of [call]: [In_channel.input_all ic], and, when [binding]
   is the [let n = … in] head before it, that head deleted — one
   replacement from the head to the call, the bytes between kept. *)
let replace u (call : Typedtree.expression) channel binding =
  let rewritten =
    Unit.delimit u call
      (Fix.name input_all :: Fix.tok " " :: Unit.operand u channel)
  in
  let fix =
    match binding with
    | None -> Some (Fix.safe call.exp_loc rewritten ~title)
    | Some (head : Location.t) ->
        let kept = { call.exp_loc with Location.loc_start = head.loc_end } in
        let kept = { kept with Location.loc_end = call.exp_loc.loc_start } in
        let whole = { call.exp_loc with Location.loc_start = head.loc_start } in
        Some (Fix.safe whole (Fix.src kept :: rewritten) ~title)
  in
  Option.map Fix.downgrade fix

let message = "whole-file read sized by in_channel_length"

(* The direct form: [really_input_string ic (in_channel_length ic)]. *)
let direct u (e : Typedtree.expression) =
  match Pat.run read u e (fun ic p arg -> (ic, p, arg)) with
  | Some (ic, p, arg) -> (
      match Pat.run length_of u arg Fun.id with
      | Some p' when Path.same p p' ->
          [ Finding.v ?fix:(replace u e ic None) ~loc:e.exp_loc message ]
      | Some _ | None -> [])
  | None -> []

(* The let form: [let n = in_channel_length ic in body], where [body]'s only
   use of [n] is the length argument of [really_input_string ic n]. *)
let bound u (e : Typedtree.expression) =
  match e.exp_desc with
  | Typedtree.Texp_let (Asttypes.Nonrecursive, [ vb ], body) -> (
      match (vb.vb_pat.pat_desc, Pat.run length_of u vb.vb_expr Fun.id) with
      | Typedtree.Tpat_var (n, _, _), Some channel -> (
          let uses = ref 0 and call = ref None in
          let default = Tast_iterator.default_iterator in
          let iterator =
            {
              default with
              Tast_iterator.expr =
                (fun sub (x : Typedtree.expression) ->
                  (match x.exp_desc with
                  | Typedtree.Texp_ident (Path.Pident n', _, _)
                    when Ident.same n n' ->
                      incr uses
                  | _ -> ());
                  (match Pat.run read u x (fun ic p arg -> (ic, p, arg)) with
                  | Some
                      ( ic,
                        p,
                        { exp_desc = Texp_ident (Path.Pident n', _, _); _ } )
                    when Ident.same n n' && Path.same p channel ->
                      call := Some (x, ic)
                  | Some _ | None -> ());
                  default.expr sub x);
            }
          in
          iterator.expr iterator body;
          match !call with
          | Some (x, ic) when !uses = 1 ->
              (* The deleted binding runs from [let] to the body; a
                 delimited [let] starts at its parenthesis, which stays. *)
              let fix =
                if Unit.parenthesized u e then None
                else
                  replace u x ic
                    (Some
                       {
                         e.exp_loc with
                         Location.loc_end = body.exp_loc.Location.loc_start;
                       })
              in
              [ Finding.v ?fix ~loc:x.exp_loc message ]
          | Some _ | None -> [])
      | _ -> [])
  | _ -> []

let rule =
  Rule.expr ~first:[ Pat.first read; Pat.first (Pat.let_body Pat.drop) ] meta
  @@ fun ctx e ->
  let u = Ctx.unit ctx in
  match e.exp_desc with
  | Typedtree.Texp_apply _ -> direct u e
  | Typedtree.Texp_let _ -> bound u e
  | _ -> []
