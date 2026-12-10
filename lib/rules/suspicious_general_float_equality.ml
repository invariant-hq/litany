(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"suspicious-general-float-equality" ~group:Rule.Pedantic
    ~since:"1.0" ~fix:Rule.Never ~summary:"bit-exact equality on floats"
    ~doc:
      {|`=` and `<>` on floats ask for bit-exact equality of values that
arithmetic rarely reproduces bit-exactly: `0.1 +. 0.2 <> 0.3`.

    (* bad *)  weight = 0.1
    (* good *) Float.abs (weight -. 0.1) < epsilon

Fires when `=` or `<>` resolves to its `Stdlib` declaration and at
least one operand's type head is the predefined `float`. Comparisons
against exactly representable anchors are excluded: a float literal
whose text denotes a double exactly — a dyadic value such as `0.`,
`-0.0`, `1.`, `-2.`, `0.5`, `0.25`, `1e3` or `0x1p-3` — and the
`infinity` and `neg_infinity` constants. A literal such as `0.1` has no
exact double and still fires; so does an exact literal the check does
not prove — more than 18 significant decimal or 13 hexadecimal digits,
or an integer above 2^53 (`1e20`) — erring toward firing. A `nan`
constant operand is
invalid-nan-comparison's finding, never this rule's — the two rules
partition float `=`/`<>` exactly. Orderings are meaningful on floats
and out of scope; type abbreviations over `float` are conservatively
clean (no expansion); shadowed operators do not fire. Code that means
exact equality carries `[@litany.allow
"suspicious-general-float-equality: exact comparison intended"]`.
`Float.equal x y` is a distinct declaration this rule never matches, but
it is not the same function: it compares with `Float.compare`
(`float.mli:448`), so `Float.equal nan nan` is `true` where `nan = nan`
is `false`; write it only where a NaN should equal itself. No fix: a
margin-of-error rewrite is domain-specific.

References: Clippy `float_cmp`, moved from correctness to pedantic in
1.57: "It is not actually clearly wrong, as there are many
instances where direct float comparison is actually desirable."|}
    ()

let message =
  "float equality is bit-exact — compare within a margin, or annotate if exact \
   comparison is intended (Float.equal differs: it holds for nan = nan)"

let comparison =
  Pat.(apply (idents [ "Stdlib.(=)"; "Stdlib.(<>)" ]) (__ ^:: __ ^:: nil))

(* The carve-outs, each an exactly-representable anchor or another
   rule's operand: the nan refusal makes invalid-nan-comparison and this
   rule an exact partition of float `=`/`<>`. *)
let nan_constant = Pat.idents [ "Stdlib.nan"; "Stdlib.Float.nan" ]

let infinity_constant =
  Pat.idents
    [
      "Stdlib.infinity";
      "Stdlib.neg_infinity";
      "Stdlib.Float.infinity";
      "Stdlib.Float.neg_infinity";
    ]

(* [exact_text s] is [true] when the float literal [s] denotes a double
   exactly. Decimal: [s] is [m * 10^e] for an integer [m] without
   trailing zeros; for [e >= 0] the value is an integer, exact below
   [2^53] inclusive; for [e < 0] it is [m / 5^-e / 2^-e], exact when [5^-e]
   divides [m] and the quotient is below [2^53]. Hexadecimal: exact with
   at most 13 significant digits (52 bits). Integer arithmetic over at
   most 18 decimal digits; a longer literal answers [false], so the rule
   keeps firing on it. *)
let exact_text s =
  let s = String.concat "" (String.split_on_char '_' s) in
  let s =
    if s <> "" && (s.[0] = '-' || s.[0] = '+') then
      String.sub s 1 (String.length s - 1)
    else s
  in
  (* [cut p s] splits [s] at its first character satisfying [p]. *)
  let cut p s =
    let n = String.length s in
    let rec find i =
      if i = n then (s, "")
      else if p s.[i] then (String.sub s 0 i, String.sub s (i + 1) (n - i - 1))
      else find (i + 1)
    in
    find 0
  in
  (* The mantissa's significant digits, and the power of the base they
     are scaled by: fraction digits count down, trailing zeros up. *)
  let significant mantissa =
    let int_part, frac = cut (Char.equal '.') mantissa in
    let digits = int_part ^ frac in
    let n = String.length digits in
    let i = ref 0 and j = ref n in
    while !i < n && digits.[!i] = '0' do
      incr i
    done;
    while !j > !i && digits.[!j - 1] = '0' do
      decr j
    done;
    (String.sub digits !i (!j - !i), n - !j - String.length frac)
  in
  let limit = 1 lsl 53 in
  if String.length s > 2 && s.[0] = '0' && (s.[1] = 'x' || s.[1] = 'X') then
    let mantissa, _ =
      cut (fun c -> c = 'p' || c = 'P') (String.sub s 2 (String.length s - 2))
    in
    String.length (fst (significant mantissa)) <= 13
  else
    let mantissa, e = cut (fun c -> c = 'e' || c = 'E') s in
    let e = if e = "" then Some 0 else int_of_string_opt e in
    let digits, scale = significant mantissa in
    match e with
    | None -> false
    | Some _ when digits = "" -> true (* a zero *)
    | Some _ when String.length digits > 18 -> false
    | Some e ->
        let rec times_ten m k =
          k = 0 || (m <= limit / 10 && times_ten (m * 10) (k - 1))
        in
        let rec over_five m k =
          if k = 0 then m <= limit else m mod 5 = 0 && over_five (m / 5) (k - 1)
        in
        let m = int_of_string digits and k = e + scale in
        if k >= 0 then m <= limit && times_ten m k else over_five m (-k)

let exact_literal (e : Typedtree.expression) =
  match e.exp_desc with
  | Typedtree.Texp_constant (Asttypes.Const_float s) -> exact_text s
  | _ -> false

let excluded u e =
  Pat.run nan_constant u e () <> None
  || Pat.run infinity_constant u e () <> None
  || exact_literal e

(* Head-of-type test without abbreviation expansion — the
   suspicious-physical-equality conservatism: a `type celsius = float`
   operand stays clean, a recorded false negative. *)
let float_head (e : Typedtree.expression) =
  match Types.get_desc e.exp_type with
  | Types.Tconstr (p, _, _) -> Path.same p Predef.path_float
  | _ -> false

let rule =
  Rule.expr ~first:[ Pat.first comparison ] meta @@ fun ctx e ->
  let u = Ctx.unit ctx in
  match Pat.run comparison u e (fun l r -> (l, r)) with
  | None -> []
  | Some (l, r) ->
      if
        (float_head l || float_head r)
        && (not (excluded u l))
        && not (excluded u r)
      then [ Finding.v ~loc:e.exp_loc message ]
      else []
