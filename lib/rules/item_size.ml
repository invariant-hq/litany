(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let measured ctx (vb : Typedtree.value_binding) =
  (not vb.vb_loc.loc_ghost)
  && match Ctx.item ctx with Some item -> item == vb | None -> false

let name (vb : Typedtree.value_binding) =
  match vb.vb_pat.pat_desc with
  | Typedtree.Tpat_var (_, n, _) | Typedtree.Tpat_alias (_, _, n, _, _) ->
      (n.txt, n.loc)
  | _ -> ("this binding", vb.vb_pat.pat_loc)

(* The schema: exactly one (limit <n>). Without it the form is refused at
   the rule's name: an unconfigured size rule has no default to fall back
   on. *)
let rec with_limit ~name rule limit =
  Rule.with_options ~keys:[ "limit" ] (schema ~name rule) (rule limit)

and schema ~name rule ~at payload =
  let err at fmt =
    Printf.ksprintf (fun m -> Error (Rule.Options.v ~at m)) fmt
  in
  let rec go limit = function
    | [] -> (
        match limit with
        | Some _ -> Ok (with_limit ~name rule limit)
        | None ->
            err at "rule %S needs the option (limit <n>); it has no default"
              name)
    | form :: rest -> (
        match form.Rule.Sexp.desc with
        | Rule.Sexp.List [ { Rule.Sexp.desc = Atom "limit"; _ }; arg ] -> (
            match arg.Rule.Sexp.desc with
            | Rule.Sexp.Atom s -> (
                match int_of_string_opt s with
                | Some n when n >= 0 ->
                    if Option.is_some limit then err form "limit is set twice"
                    else go (Some n) rest
                | Some _ | None ->
                    err arg "limit wants a non-negative integer, not %S" s)
            | Rule.Sexp.List _ ->
                err arg "limit wants one integer atom: (limit <n>)")
        | Rule.Sexp.List ({ Rule.Sexp.desc = Atom "limit"; _ } :: _) ->
            err form "limit wants exactly one argument: (limit <n>)"
        | Rule.Sexp.List ({ Rule.Sexp.desc = Atom other; _ } :: _) ->
            err form "unknown option %S%s" other
              (match Rule.suggest ~candidates:[ "limit" ] other with
              | Some c -> Printf.sprintf " (did you mean %S?)" c
              | None -> " (options: limit)")
        | Rule.Sexp.Atom _ | Rule.Sexp.List _ -> err form "expected (limit <n>)"
        )
  in
  go None payload
