(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

(* Normalized source-slice equality — the shared technique. A lexical
   scan, not a byte scan: whitespace between tokens collapses to one
   space (leading and trailing runs drop), while the bytes of string,
   quoted-string and character literals are copied verbatim — the
   whitespace inside ["a  b"] is the value, not layout. Comments stay in
   the result (an author's comment is part of what they wrote; a
   comment-only difference is a difference), with their own whitespace
   runs collapsed. Every report built on this equality means "the author
   wrote the same tokens twice". *)

let is_ws c = c = ' ' || c = '\t' || c = '\n' || c = '\r'
let is_quote_id c = (c >= 'a' && c <= 'z') || c = '_'

(* The index just past a double-quoted string literal opening at [i]:
   a backslash escapes the next byte (newline escapes included). An
   unterminated literal runs to the end. *)
let string_end s i =
  let n = String.length s in
  let rec go j =
    if j >= n then n
    else
      match s.[j] with '\\' -> go (j + 2) | '"' -> j + 1 | _ -> go (j + 1)
  in
  go (i + 1)

(* The index just past a character literal opening at [i], or [None]
   when the quote at [i] is not one (a type variable, an identifier's
   prime). ['x'] is three bytes; an escape (['\n'], ['\''], ['\123'],
   ['\xAB']) runs from the backslash's escaped byte to the next quote. *)
let char_end s i =
  let n = String.length s in
  if i + 1 < n && s.[i + 1] = '\\' then
    match String.index_from_opt s (min n (i + 3)) '\'' with
    | Some j when i + 3 <= n -> Some (j + 1)
    | _ -> None
  else if i + 2 < n && s.[i + 2] = '\'' then Some (i + 3)
  else None

(* The index just past a quoted string opening at [i] ([{id|…|id}], or
   the extension forms [{%ext|…|}] and [{%ext id|…|id}]), or [None]
   when the brace at [i] opens no quoted string. *)
let quoted_end s i =
  let n = String.length s in
  let rec ident j = if j < n && is_quote_id s.[j] then ident (j + 1) else j in
  let close ~id_start ~id_stop bar =
    let id = String.sub s id_start (id_stop - id_start) in
    let closing = "|" ^ id ^ "}" in
    let m = String.length closing in
    let rec find j =
      if j + m > n then Some n
      else if String.equal (String.sub s j m) closing then Some (j + m)
      else find (j + 1)
    in
    find (bar + 1)
  in
  if i + 1 >= n then None
  else if s.[i + 1] = '%' then
    (* The extension forms: one or two percent signs, the extension
       name, an optional blank-separated delimiter, then the bar. *)
    let j = if i + 2 < n && s.[i + 2] = '%' then i + 3 else i + 2 in
    let rec ext k =
      if
        k < n
        &&
        match s.[k] with
        | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '.' | '\'' -> true
        | _ -> false
      then ext (k + 1)
      else k
    in
    let k = ext j in
    if k = j then None
    else if k < n && s.[k] = '|' then close ~id_start:k ~id_stop:k k
    else
      let rec blanks k = if k < n && is_ws s.[k] then blanks (k + 1) else k in
      let b = blanks k in
      if b = k then None
      else
        let e = ident b in
        if e < n && s.[e] = '|' then close ~id_start:b ~id_stop:e e else None
  else
    let e = ident (i + 1) in
    if e < n && s.[e] = '|' then close ~id_start:(i + 1) ~id_stop:e e else None

(* The index just past a comment opening at [i] (["(*"]): comments nest,
   and string, quoted-string and character literals inside a comment are
   lexed as such (["*)"] inside one does not close it), as the compiler's
   lexer does. *)
let comment_end s i =
  let n = String.length s in
  let rec go j depth =
    if j >= n then n
    else
      match s.[j] with
      | '(' when j + 1 < n && s.[j + 1] = '*' -> go (j + 2) (depth + 1)
      | '*' when j + 1 < n && s.[j + 1] = ')' ->
          if depth = 1 then j + 2 else go (j + 2) (depth - 1)
      | '"' -> go (string_end s j) depth
      | '\'' -> (
          match char_end s j with
          | Some k -> go k depth
          | None -> go (j + 1) depth)
      | '{' -> (
          match quoted_end s j with
          | Some k -> go k depth
          | None -> go (j + 1) depth)
      | _ -> go (j + 1) depth
  in
  go (i + 2) 1

let normalize s =
  let n = String.length s in
  let b = Buffer.create n in
  let pending = ref false in
  let sep () =
    if !pending && Buffer.length b > 0 then Buffer.add_char b ' ';
    pending := false
  in
  (* Layout bytes: whitespace runs collapse. *)
  let layout i j =
    for k = i to j - 1 do
      let c = s.[k] in
      if is_ws c then pending := true
      else begin
        sep ();
        Buffer.add_char b c
      end
    done
  in
  (* Literal bytes: copied as written. *)
  let verbatim i j =
    sep ();
    Buffer.add_substring b s i (j - i)
  in
  let rec go i =
    if i < n then
      match s.[i] with
      | '"' ->
          let j = string_end s i in
          verbatim i j;
          go j
      | '\'' -> (
          match char_end s i with
          | Some j ->
              verbatim i j;
              go j
          | None ->
              layout i (i + 1);
              go (i + 1))
      | '{' -> (
          match quoted_end s i with
          | Some j ->
              verbatim i j;
              go j
          | None ->
              layout i (i + 1);
              go (i + 1))
      | '(' when i + 1 < n && s.[i + 1] = '*' ->
          let j = comment_end s i in
          layout i j;
          go j
      | _ ->
          layout i (i + 1);
          go (i + 1)
  in
  go 0;
  Buffer.contents b

let slice u (loc : Location.t) =
  if loc.Location.loc_ghost then None
  else Source.slice (Unit.source u) (Span.of_location loc)
