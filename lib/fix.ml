(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

type applicability = Safe | Unsafe

let applicability_to_string = function Safe -> "safe" | Unsafe -> "unsafe"

type availability = Never | Sometimes | Always

let availability_to_string = function
  | Never -> "never"
  | Sometimes -> "sometimes"
  | Always -> "always"

(* {1 Names} *)

type name = Value of Naming.Name.t | Nil

let registry : (string, Naming.Name.t) Hashtbl.t = Hashtbl.create 32

let value canonical =
  match Naming.Name.of_string canonical with
  | Error e ->
      invalid_arg (Format.asprintf "Fix.value: %a" Naming.Name.pp_error e)
  | Ok n ->
      if not (Hashtbl.mem registry canonical) then
        Hashtbl.add registry canonical n;
      Value n

let nil = Nil

let names () =
  List.sort Naming.Name.compare
    (Hashtbl.fold (fun _ n acc -> n :: acc) registry [])

(* {1 Pieces} *)

type piece = Src of Location.t | Name of name | Tok of string

let src loc = Src loc
let name n = Name n

(* The token check: a scan of [s] that admits only what no program can
   rebind. Anything it does not recognise is refused — the scan is a
   whitelist, so a token class it forgets is a refused fix, never a
   written name. *)
let keywords =
  [
    "and";
    "as";
    "assert";
    "begin";
    "class";
    "constraint";
    "do";
    "done";
    "downto";
    "else";
    "end";
    "exception";
    "external";
    "for";
    "fun";
    "function";
    "functor";
    "if";
    "in";
    "include";
    "inherit";
    "initializer";
    "lazy";
    "let";
    "match";
    "method";
    "module";
    "mutable";
    "new";
    "nonrec";
    "object";
    "of";
    "open";
    "private";
    "rec";
    "sig";
    "struct";
    "then";
    "to";
    "try";
    "type";
    "val";
    "virtual";
    "when";
    "while";
    "with";
  ]

let tok s =
  let n = String.length s in
  let refuse what =
    invalid_arg
      (Printf.sprintf "Fix.tok %S: %s is a name a program can rebind" s what)
  in
  let is_space c = c = ' ' || c = '\t' || c = '\n' || c = '\r' in
  let is_ident c =
    match c with
    | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '\'' -> true
    | _ -> false
  in
  let is_symbol c = String.contains "!$%&*+-./:<=>?@^|~#" c in
  let rec skip i = if i < n && is_space s.[i] then skip (i + 1) else i in
  let ident_end i =
    let j = ref i in
    while !j < n && is_ident s.[!j] do
      incr j
    done;
    !j
  in
  let digits_end i =
    let j = ref i in
    while !j < n && (('0' <= s.[!j] && s.[!j] <= '9') || s.[!j] = '_') do
      incr j
    done;
    if !j < n && (is_ident s.[!j] || s.[!j] = '.') then
      refuse "a literal with a suffix or a fraction"
    else !j
  in
  let rec string_end i =
    if i >= n then refuse "an unterminated string"
    else
      match s.[i] with
      | '\\' -> string_end (i + 2)
      | '"' -> i + 1
      | _ -> string_end (i + 1)
  in
  (* [prev] is the previous token, for the pairs that spell a constructor:
     [()], [[]] and [begin end]. *)
  let rec go prev i =
    let i = skip i in
    if i >= n then ()
    else
      let c = s.[i] in
      match c with
      | 'a' .. 'z' | '_' ->
          let j = ident_end i in
          let w = String.sub s i (j - i) in
          if not (List.mem w keywords) then refuse (Printf.sprintf "%S" w)
          else if String.equal prev "begin" && String.equal w "end" then
            refuse "begin end"
          else go w j
      | 'A' .. 'Z' ->
          refuse (Printf.sprintf "%S" (String.sub s i (ident_end i - i)))
      | '0' .. '9' -> go "0" (digits_end i)
      | '"' -> go "\"" (string_end (i + 1))
      | '\'' ->
          if i + 2 < n && s.[i + 1] <> '\\' && s.[i + 2] = '\'' then
            go "'" (i + 3)
          else if i + 3 < n && s.[i + 1] = '\\' && s.[i + 3] = '\'' then
            go "'" (i + 4)
          else refuse "a character literal it cannot read"
      | '(' ->
          if i + 1 < n && s.[i + 1] = '*' then refuse "a comment"
          else go "(" (i + 1)
      | ')' -> if String.equal prev "(" then refuse "()" else go ")" (i + 1)
      | '[' -> go "[" (i + 1)
      | ']' -> if String.equal prev "[" then refuse "[]" else go "]" (i + 1)
      | '{' | '}' | ',' | ';' -> go (String.make 1 c) (i + 1)
      | '-' when i + 1 < n && s.[i + 1] = '>' ->
          if i + 2 < n && is_symbol s.[i + 2] then refuse "an operator"
          else go "->" (i + 2)
      | '-' when i + 1 < n && '0' <= s.[i + 1] && s.[i + 1] <= '9' ->
          if String.equal prev "(" then go "0" (digits_end (i + 1))
          else refuse "a minus outside parentheses"
      | ':' when i + 1 < n && s.[i + 1] = '>' -> go ":>" (i + 2)
      | ':' ->
          if i + 1 < n && is_symbol s.[i + 1] then refuse "an operator"
          else go ":" (i + 1)
      | '|' ->
          if i + 1 < n && is_symbol s.[i + 1] then refuse "an operator"
          else go "|" (i + 1)
      | ('~' | '?') when i + 1 < n && s.[i + 1] >= 'a' && s.[i + 1] <= 'z' ->
          (* A label: [~default:]. Without its colon it is a pun, which
             names a variable. *)
          let j = ident_end (i + 1) in
          if j < n && s.[j] = ':' then go "label" (j + 1)
          else refuse "a punned label"
      | '~' | '?' ->
          if i + 1 < n && is_symbol s.[i + 1] then refuse "an operator"
          else go (String.make 1 c) (i + 1)
      | _ -> refuse (Printf.sprintf "%C" c)
  in
  go "" 0;
  Tok s

(* {1 Fixes} *)

type edit = { span : Span.t; text : string }

(* A fix is text, or pieces the engine has yet to prove. *)
type body = Edits of edit list | Pieces of Location.t * Span.t * piece list

type t = {
  title : string;
  applicability : applicability;
  body : body;  (** [Edits] sorted by [Span.compare] of their spans. *)
}

let v applicability ~title edits =
  if edits = [] then invalid_arg "Fix.v: no edits";
  let edits =
    List.stable_sort (fun e e' -> Span.compare e.span e'.span) edits
  in
  (* Pairwise conflict-freedom over the sorted list — the relation the
     applier's [plan] enforces: no overlap, and no insertion point strictly
     inside a replaced range. Every edit (empty spans included) is checked
     against the greatest stop seen so far; only non-empty spans advance
     it. Adjacent-pair checking is not enough — an empty span sorted
     between two overlapping neighbours would mask them. *)
  let max_stop = ref (-1) in
  List.iter
    (fun e ->
      if Span.start e.span < !max_stop then
        invalid_arg
          "Fix.v: conflicting edits (overlapping, or an insertion inside a \
           replaced range)";
      if not (Span.is_empty e.span) then
        max_stop := max !max_stop (Span.stop e.span))
    edits;
  { title; applicability; body = Edits edits }

let safe loc pieces ~title =
  {
    title;
    applicability = Safe;
    body = Pieces (loc, Span.of_location loc, pieces);
  }

let unsafe loc text ~title =
  {
    title;
    applicability = Unsafe;
    body = Edits [ { span = Span.of_location loc; text } ];
  }

let delete loc ~title = safe loc [] ~title
let downgrade f = { f with applicability = Unsafe }
let title f = f.title
let applicability f = f.applicability

let edits f =
  match f.body with
  | Edits es -> es
  | Pieces _ -> invalid_arg "Fix.edits: the engine has not proven this fix"

let replacement f = match edits f with [ e ] -> Some e.text | _ -> None

let pieces f =
  match f.body with Pieces (loc, _, ps) -> Some (loc, ps) | Edits _ -> None

let proven f text =
  match f.body with
  | Pieces (_, span, _) -> { f with body = Edits [ { span; text } ] }
  | Edits _ -> invalid_arg "Fix.proven: already text"

let pp ppf f =
  Format.fprintf ppf "@[<h>fix (%s) %S:"
    (applicability_to_string f.applicability)
    f.title;
  (match f.body with
  | Edits es ->
      List.iter (fun e -> Format.fprintf ppf " %a %S" Span.pp e.span e.text) es
  | Pieces (_, span, ps) ->
      Format.fprintf ppf " %a <%d pieces>" Span.pp span (List.length ps));
  Format.fprintf ppf "@]"
