(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"manual-string-prefix" ~group:Rule.Style
    ~stability:Rule.Stability.Nursery ~since:"1.0" ~fix:Rule.Sometimes
    ~summary:"prefix or suffix test spelled with String.sub"
    ~doc:
      {|Testing a prefix as `String.sub s 0 n = p` writes the prefix's length
twice (as `n` and as `p`), allocates a substring per test, and raises
`Invalid_argument` when `s` is shorter than `n` — so the line needs a length
guard, and breaks when the guard is missing or drifts. `String.starts_with`
says the same thing in one call that cannot raise; `String.ends_with` is the
suffix dual.

    (* bad *)  String.length s >= 7 && String.sub s 0 7 = "litany."
    (* good *) String.starts_with ~prefix:"litany." s

Fires on `String.sub s 0 n` compared with `p` by `=`, `<>`, or
`String.equal` (either operand order), where `s` is a variable, and `p` is a
string literal of length `n`, or `n` is `String.length p` (written in place,
or a variable bound to it); and on the suffix dual
`String.sub s (String.length s - n) n`. Other offsets, lengths from
anywhere else (a `String.index_opt` position: a key/value split), operands
under `String.trim` or `String.lowercase_ascii` or any other expression,
and shadowed names deliberately do not fire.

When the comparison is the right operand of its length guard —
`String.length s >= n && String.sub s 0 n = p`, or
`String.length s < n || String.sub s 0 n <> p`, the length written in
place or let-bound — the finding covers the pair, and the safe fix replaces both with `String.starts_with ~prefix:p s`
(or its negation): `starts_with` is false exactly when the guard is.
A strict guard (`String.length s > n`) says more than `starts_with` does,
so it is kept and the safe fix replaces only the comparison; so is a
standard guard whose let-bound length has no use outside the pair, which
the rewrite would otherwise leave unused. Without a
guard the fix is unsafe: the old form raised `Invalid_argument` on a short
`s` where `starts_with` returns `false` (and there is none when the
comparison holds the last use of a let-bound length). The fix writes `String.starts_with`
or `String.ends_with` (and `not` for `<>`); it ships only where those
resolve to `Stdlib` at the replaced expression and no comment is deleted.

References: OCaml 5.5 stdlib, `string.mli:169-170`: "[starts_with
][~prefix s] is [true] if and only if [s] starts with [prefix]." (since
4.13; `ends_with` at `string.mli:176`); `string.mli:213-214`, on
`String.sub`: "@raise Invalid_argument if [pos] and [len] do not
designate a valid substring of [s]." Clippy `manual_strip`: "Using
`str:strip_{prefix,suffix}` is safer and may have better performance as
there is no slicing which may panic and the compiler does not need to
insert this panic code."|}
    ()

type kind = Prefix | Suffix

type cmp = {
  node : Typedtree.expression;  (** the comparison *)
  positive : bool;  (** [=]/[String.equal] rather than [<>] *)
  kind : kind;
  s : Typedtree.expression;
  len : Typedtree.expression;
  p : Typedtree.expression;
}

let path (e : Typedtree.expression) =
  match e.exp_desc with Typedtree.Texp_ident (p, _, _) -> Some p | _ -> None

let string_length = Pat.(apply (ident "Stdlib.String.length") (__ ^:: nil))

(* Syntactic equality of the operand shapes the rule accepts: a variable,
   an integer or string literal, or [String.length] of one. *)
let rec same u (a : Typedtree.expression) (b : Typedtree.expression) =
  match (path a, path b) with
  | Some p, Some q -> Path.same p q
  | Some _, None | None, Some _ -> false
  | None, None -> (
      match
        ( Pat.run Pat.(eint __) u a Fun.id,
          Pat.run Pat.(eint __) u b Fun.id,
          Pat.run Pat.(estring __) u a Fun.id,
          Pat.run Pat.(estring __) u b Fun.id )
      with
      | Some i, Some j, _, _ -> Int.equal i j
      | _, _, Some s, Some t -> String.equal s t
      | _ -> (
          match
            (Pat.run string_length u a Fun.id, Pat.run string_length u b Fun.id)
          with
          | Some x, Some y -> same u x y
          | _ -> false))

(* [definition u id] is the expression [id] is let-bound to in [u], if it
   is a plain variable binding. Run only at a hit. *)
let definition u id =
  let found = ref None in
  let default = Tast_iterator.default_iterator in
  let iterator =
    {
      default with
      Tast_iterator.value_binding =
        (fun sub (vb : Typedtree.value_binding) ->
          (match vb.vb_pat.pat_desc with
          | Typedtree.Tpat_var (x, _, _) when Ident.same x id ->
              found := Some vb.vb_expr
          | _ -> ());
          if Option.is_none !found then default.value_binding sub vb);
    }
  in
  iterator.structure iterator (Unit.implementation u);
  !found

(* [n] is the length of [p]: a literal of that length, [String.length p],
   or a variable bound to [String.length p]. *)
let length_of u (n : Typedtree.expression) (p : Typedtree.expression) =
  let is_length_of_p e =
    match Pat.run string_length u e Fun.id with
    | Some x -> same u x p
    | None -> false
  in
  match
    (Pat.run Pat.(eint __) u n Fun.id, Pat.run Pat.(estring __) u p Fun.id)
  with
  | Some k, Some lit -> String.length lit = k
  | Some _, None -> false
  | None, _ -> (
      is_length_of_p n
      ||
      match n.exp_desc with
      | Typedtree.Texp_ident (Path.Pident id, _, _) -> (
          match definition u id with
          | Some d -> is_length_of_p d
          | None -> false)
      | _ -> false)

let sub = Pat.(apply (ident "Stdlib.String.sub") (__ ^:: __ ^:: __ ^:: nil))
let minus = Pat.(apply (ident "Stdlib.(-)") (__ ^:: __ ^:: nil))

(* [slice u x] views [x] as [String.sub s off len] with [s] a variable and
   [off] the prefix or the suffix offset. *)
let slice u x =
  match Pat.run sub u x (fun s off len -> (s, off, len)) with
  | Some (s, off, len) when path s <> None -> (
      if Pat.run Pat.(eint (cst 0)) u off () <> None then Some (Prefix, s, len)
      else
        match Pat.run minus u off (fun a b -> (a, b)) with
        | Some (a, b) -> (
            match Pat.run string_length u a Fun.id with
            | Some s' when same u s s' && same u b len -> Some (Suffix, s, len)
            | Some _ | None -> None)
        | None -> None)
  | Some _ | None -> None

let equal = Pat.idents [ "Stdlib.(=)"; "Stdlib.String.equal" ]
let comparison = Pat.(apply __ (__ ^:: __ ^:: nil))

let cmp u (node : Typedtree.expression) =
  match Pat.run comparison u node (fun op a b -> (op, a, b)) with
  | None -> None
  | Some (op, a, b) -> (
      let positive =
        if Pat.run equal u op () <> None then Some true
        else if Pat.run (Pat.ident "Stdlib.(<>)") u op () <> None then
          Some false
        else None
      in
      match positive with
      | None -> None
      | Some positive -> (
          let oriented =
            match slice u a with
            | Some (kind, s, len) -> Some (kind, s, len, b)
            | None -> (
                match slice u b with
                | Some (kind, s, len) -> Some (kind, s, len, a)
                | None -> None)
          in
          match oriented with
          | Some (kind, s, len, p) when length_of u len p ->
              Some { node; positive; kind; s; len; p }
          | Some _ | None -> None))

(* Guards. [String.length s REL n], either operand order, normalized to
   [`Ge | `Gt | `Lt | `Le] with the length on the left. *)
let relation u (g : Typedtree.expression) c =
  match Pat.run comparison u g (fun op a b -> (op, a, b)) with
  | None -> None
  | Some (op, a, b) ->
      let is name = Pat.run (Pat.ident name) u op () <> None in
      let rel ~flip =
        if is "Stdlib.(>=)" then Some (if flip then `Le else `Ge)
        else if is "Stdlib.(>)" then Some (if flip then `Lt else `Gt)
        else if is "Stdlib.(<)" then Some (if flip then `Gt else `Lt)
        else if is "Stdlib.(<=)" then Some (if flip then `Ge else `Le)
        else None
      in
      (* [String.length s], written in place or let-bound. *)
      let length_s e =
        let direct e =
          match Pat.run string_length u e Fun.id with
          | Some s -> same u s c.s
          | None -> false
        in
        direct e
        ||
        match e.exp_desc with
        | Typedtree.Texp_ident (Path.Pident id, _, _) -> (
            match definition u id with Some d -> direct d | None -> false)
        | _ -> false
      in
      if length_s a && same u b c.len then rel ~flip:false
      else if length_s b && same u a c.len then rel ~flip:true
      else None

let and_ = Pat.(apply (ident "Stdlib.(&&)") (__ ^:: __ ^:: nil))
let or_ = Pat.(apply (ident "Stdlib.(||)") (__ ^:: __ ^:: nil))
let not_ = Pat.(apply (ident "Stdlib.not") (__ ^:: nil))

type guard = {
  whole : Typedtree.expression;  (** the [&&]/[||] node *)
  standard : bool;  (** the guard is exactly [not (starts_with)]'s domain *)
  negated : bool;  (** the right operand is the comparison under [not] *)
  conj : bool;  (** [&&] rather than [||] *)
}

(* [guarded u c] is the [&&]/[||] node whose left operand is [c]'s length
   guard and whose right operand is [c] (or [not c]) — the parent context
   the callback does not carry, recovered by a walk pruned to spans
   enclosing [c], run only at a hit. *)
let guarded u c =
  let target = c.node in
  let found = ref None in
  let encloses (outer : Location.t) =
    outer.loc_ghost
    || outer.loc_start.pos_cnum <= target.exp_loc.loc_start.pos_cnum
       && target.exp_loc.loc_end.pos_cnum <= outer.loc_end.pos_cnum
  in
  let check (x : Typedtree.expression) =
    let op, conj =
      match Pat.run and_ u x (fun g r -> (g, r)) with
      | Some gr -> (Some gr, true)
      | None -> (Pat.run or_ u x (fun g r -> (g, r)), false)
    in
    match op with
    | None -> ()
    | Some (g, r) -> (
        let negated =
          if r == target then Some false
          else
            match Pat.run not_ u r Fun.id with
            | Some r' when r' == target -> Some true
            | Some _ | None -> None
        in
        match
          Option.bind negated (fun n ->
              Option.map (fun rel -> (n, rel)) (relation u g c))
        with
        | Some (negated, rel) ->
            let standard =
              match (conj, rel) with
              | true, `Ge | false, `Lt -> Some true
              | true, `Gt | false, `Le -> Some false
              | _ -> None
            in
            Option.iter
              (fun standard ->
                found := Some { whole = x; standard; negated; conj })
              standard
        | _ -> ())
  in
  let default = Tast_iterator.default_iterator in
  let iterator =
    {
      default with
      Tast_iterator.expr =
        (fun sub (x : Typedtree.expression) ->
          if Option.is_none !found && encloses x.exp_loc then begin
            check x;
            if Option.is_none !found then default.expr sub x
          end);
    }
  in
  iterator.structure iterator (Unit.implementation u);
  !found

let message = function
  | Prefix -> "String.sub prefix comparison is String.starts_with"
  | Suffix -> "String.sub suffix comparison is String.ends_with"

(* The call that replaces a positive comparison, when the names it writes
   resolve at [at]. *)
let call u ~at c =
  let fn, label =
    match c.kind with
    | Prefix -> ("String.starts_with", "prefix")
    | Suffix -> ("String.ends_with", "suffix")
  in
  match (Unit.splice u c.p, Unit.splice u c.s) with
  | Some p, Some s when Unit.resolves u ~at fn ("Stdlib." ^ fn) ->
      let arg =
        if String.equal p label then "~" ^ p else "~" ^ label ^ ":" ^ p
      in
      Some (fn ^ " " ^ arg ^ " " ^ s, fn)
  | _ -> None

let negate u ~at positive text =
  if positive then Some text
  else if Unit.resolves u ~at "not" "Stdlib.not" then Some ("not (" ^ text ^ ")")
  else None

let fix u ~safe (at : Typedtree.expression) c ~positive =
  match call u ~at c with
  | None -> None
  | Some (text, fn) -> (
      match negate u ~at positive text with
      | None -> None
      | Some text ->
          let text = Unit.delimited u at text in
          if Unit.keeps_comments u at.exp_loc text then
            let title = "use " ^ fn in
            Some
              (if safe then Fix.safe_replace at.exp_loc text ~title
               else Fix.unsafe_replace at.exp_loc text ~title)
          else None)

(* [uses id x] counts the identifier expressions resolving to [id] in [x]. *)
let uses id walk =
  let n = ref 0 in
  let default = Tast_iterator.default_iterator in
  let iterator =
    {
      default with
      Tast_iterator.expr =
        (fun sub (x : Typedtree.expression) ->
          (match x.exp_desc with
          | Typedtree.Texp_ident (Path.Pident id', _, _) when Ident.same id id'
            ->
              incr n
          | _ -> ());
          default.expr sub x);
    }
  in
  walk iterator;
  !n

(* [last_use u replaced c] is [true] when [c]'s length is a variable whose
   every use lies inside [replaced]: the rewrite would leave its binding
   unused (warning 26, an error under dune's strict set). *)
let last_use u (replaced : Typedtree.expression) c =
  match c.len.exp_desc with
  | Typedtree.Texp_ident (Path.Pident id, _, _) ->
      uses id (fun it -> it.Tast_iterator.structure it (Unit.implementation u))
      = uses id (fun it -> it.Tast_iterator.expr it replaced)
  | _ -> false

let rule =
  Rule.expr meta @@ fun u e ->
  match e.exp_desc with
  | Typedtree.Texp_apply _ -> (
      match cmp u e with
      | None -> []
      | Some c -> (
          match guarded u c with
          | Some g
            when g.standard
                 && Bool.equal g.conj (Bool.equal c.positive (not g.negated))
                 && not (last_use u g.whole c) ->
              (* The guard is [starts_with]'s own domain: the pair goes. *)
              let positive = Bool.equal c.positive (not g.negated) in
              let fix = fix u ~safe:true g.whole c ~positive in
              [ Finding.v ?fix ~loc:g.whole.exp_loc (message c.kind) ]
          | Some _ ->
              (* A guard proves [String.sub] cannot raise: the comparison
                 alone is replaced, the guard kept (and with it any
                 let-bound length the pair would have orphaned). *)
              let fix = fix u ~safe:true e c ~positive:c.positive in
              [ Finding.v ?fix ~loc:e.exp_loc (message c.kind) ]
          | None ->
              let fix =
                if last_use u e c then None
                else fix u ~safe:false e c ~positive:c.positive
              in
              [ Finding.v ?fix ~loc:e.exp_loc (message c.kind) ]))
  | _ -> []
