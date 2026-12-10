(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"redundant-if-bool" ~group:Rule.Style ~since:"1.0"
    ~fix:Rule.Sometimes
    ~summary:
      "if whose both branches are boolean literals restates the condition"
    ~doc:
      {|An `if` whose branches are the two boolean literals restates its own
condition: `if c then true else false` is `c`, and `then false else
true` is `not c`. Both rewrites preserve evaluation order and effects.

    (* bad *)  if p x then true else false
    (* good *) p x

Fires when the condition is not itself a boolean literal (that is
suspicious-literal-condition's finding) and both branches are boolean
literals — differing ones, by predefined-constructor identity. Equal
literals (`then true else true`) are suspicious-if-same-branches'
finding, and integer 0/1 branches and user-defined `True`/`False`
constructors deliberately do not fire. The one-literal family
(`then true else e` ≡ `c || e`, and kin) is `manual-boolean-operator`
— Style, opt-in: in real code 296 of 342 sightings of it were
scanning-loop ladders where the operator rewrite is a side-grade. The
fix performs the rewrite from the condition's source slice,
parenthesizing a non-atomic slice; preprocessed units ship without
one, and so does an `if` with a comment outside its condition, which
the rewrite would delete. The negation cell writes `not`: its fix is
safe where `not` at the `if` resolves to `Stdlib.not`, and unsafe —
applied only under `--fix --unsafe` — where a local `not` shadows it.

References: Clippy `needless_bool`; staticcheck `S1008`; Ruff `SIM103`,
`SIM210`, `SIM211`; zanuda `if_bool`; camelot `IfReturnsLit`.|}
    ()

let with_else = Pat.(if_ __ __ (some __))
let literal u e = Pat.run Pat.(ebool __) u e Fun.id

let rule =
  Rule.expr ~first:[ Pat.first with_else ] meta @@ fun ctx e ->
  let u = Ctx.unit ctx in
  match Pat.run with_else u e (fun c t els -> (c, t, els)) with
  | None -> []
  | Some (c, t, els) -> (
      if literal u c <> None then []
      else
        (* Per shape: message, title, rewrite from the condition's slice —
           and whether the rewrite splices only proven spellings. The
           bare `c` cell splices nothing; the negation cell writes
           `not`, Safe only where that spelling resolves to
           [Stdlib.not] at the [if] ([Unit.resolves]) and Unsafe under a
           rebinding. One-literal shapes are manual-boolean-operator's. *)
        let found =
          match (literal u t, literal u els) with
          | Some true, Some false ->
              Some
                ( "if c then true else false is longhand for c",
                  "use the condition",
                  true,
                  fun c -> c )
          | Some false, Some true ->
              Some
                ( "if c then false else true is longhand for not c",
                  "negate the condition",
                  Unit.resolves u ~at:e "not" "Stdlib.not",
                  fun c -> "not " ^ c )
          | Some _, Some _ (* equal literals: degenerate *)
          | Some _, None
          | None, Some _
          | None, None ->
              None
        in
        match found with
        | None -> []
        | Some (m, title, safe, rewrite) ->
            let replace =
              if safe then Fix.safe_replace else Fix.unsafe_replace
            in
            (* The rewrite keeps only the condition's slice: a comment
               anywhere else in the [if] would be deleted, so it
               withholds the fix, not the finding. *)
            let fix =
              Option.bind (Unit.splice u c) (fun c ->
                  let text = Unit.delimited u e (rewrite c) in
                  if Unit.keeps_comments u e.exp_loc text then
                    Some (replace e.exp_loc text ~title)
                  else None)
            in
            [ Finding.v ?fix ~loc:e.exp_loc m ])
