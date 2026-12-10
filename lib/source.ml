(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(* [line_starts c] is the byte offset at which each line of [c] starts, in
   order. A line starts at offset 0 and after every LF except one ending the
   bytes — a trailing LF closes the last line, it opens no new one. *)
let line_starts contents =
  let len = String.length contents in
  if len = 0 then [||]
  else begin
    let count = ref 1 in
    for i = 0 to len - 2 do
      if contents.[i] = '\n' then incr count
    done;
    let starts = Array.make !count 0 in
    let next = ref 1 in
    for i = 0 to len - 2 do
      if contents.[i] = '\n' then begin
        starts.(!next) <- i + 1;
        incr next
      end
    done;
    starts
  end

(* [comment_spans c] is the byte span of each comment of [c] (docstrings
   included, delimiters included), in order, as the compiler's lexer finds
   them. A lexer error ends the list: past it no comment is known. The
   lexer's state is process-global; [Lexer.init] resets it as [Parse] does,
   and its warnings (a [(*)] opener, a stray [*)]) are silenced — a rule
   prints nothing. *)
let comment_spans contents =
  let lexbuf = Lexing.from_string contents in
  let spans = ref [] in
  let add (loc : Location.t) =
    spans := (loc.loc_start.pos_cnum, loc.loc_end.pos_cnum) :: !spans
  in
  Warnings.without_warnings (fun () ->
      Lexer.init ();
      let rec go () =
        match Lexer.token_with_comments lexbuf with
        | Parser.EOF -> ()
        | Parser.COMMENT (_, loc) ->
            add loc;
            go ()
        | Parser.DOCSTRING d ->
            add (Docstrings.docstring_loc d);
            go ()
        | _ -> go ()
        | exception Lexer.Error _ -> ()
      in
      go ());
  List.rev !spans

(* [code_prefix contents n] is the array [p] of length [n + 1] where [p.(k)]
   is the number of lines among the first [k] that hold a byte neither blank
   nor inside a comment. *)
let code_prefix contents n =
  let code = Array.make (n + 1) false in
  let len = String.length contents in
  let line = ref 0 and i = ref 0 and comments = ref (comment_spans contents) in
  while !i < len do
    match !comments with
    | (start, stop) :: rest when !i >= start ->
        for j = !i to min stop len - 1 do
          if contents.[j] = '\n' then incr line
        done;
        i := max stop (!i + 1);
        comments := rest
    | _ ->
        (match contents.[!i] with
        | '\n' -> incr line
        | ' ' | '\t' | '\r' | '\012' -> ()
        | _ -> code.(!line) <- true);
        incr i
  done;
  let prefix = Array.make (n + 1) 0 in
  for k = 1 to n do
    prefix.(k) <- (prefix.(k - 1) + if code.(k - 1) then 1 else 0)
  done;
  prefix

type t = {
  path : string;
  contents : string;
  index : int array Lazy.t;
  code : int array Lazy.t;
}

let v ~path contents =
  let index = lazy (line_starts contents) in
  let code = lazy (code_prefix contents (Array.length (Lazy.force index))) in
  { path; contents; index; code }

let path s = s.path
let contents s = s.contents
let length s = String.length s.contents
let lines s = Array.length (Lazy.force s.index)

let slice s sp =
  if Span.stop sp > length s then None
  else Some (String.sub s.contents (Span.start sp) (Span.length sp))

let code_lines s ~first ~last =
  let prefix = Lazy.force s.code in
  let n = Array.length prefix - 1 in
  let first = max first 1 and last = min last n in
  if first > last then 0 else prefix.(last) - prefix.(first - 1)

(* [line_stop s starts n] is the stop offset of line [n], LF excluded. The
   1-based [n] must be in [[1;Array.length starts]]. *)
let line_stop s starts n =
  if n < Array.length starts then starts.(n) - 1
  else
    let len = length s in
    if len > 0 && s.contents.[len - 1] = '\n' then len - 1 else len

let line s n =
  let starts = Lazy.force s.index in
  if n < 1 || n > Array.length starts then None
  else Some (Span.v ~start:starts.(n - 1) ~stop:(line_stop s starts n))

(* Greatest [i] with [starts.(i) <= off]. Requires [starts] non-empty and
   [off >= 0]; [starts.(0) = 0] makes the invariant [starts.(lo) <= off]
   hold from the start. *)
let line_of_offset starts off =
  let lo = ref 0 and hi = ref (Array.length starts - 1) in
  while !lo < !hi do
    let mid = (!lo + !hi + 1) / 2 in
    if starts.(mid) <= off then lo := mid else hi := mid - 1
  done;
  !lo

let position s off =
  if off < 0 || off > length s then None
  else
    let starts = Lazy.force s.index in
    let pos_lnum, pos_bol =
      if Array.length starts = 0 then (1, 0)
      else
        let i = line_of_offset starts off in
        (i + 1, starts.(i))
    in
    Some { Lexing.pos_fname = s.path; pos_lnum; pos_bol; pos_cnum = off }

let location s sp =
  match (position s (Span.start sp), position s (Span.stop sp)) with
  | Some loc_start, Some loc_end ->
      Some { Location.loc_start; loc_end; loc_ghost = false }
  | _ -> None

let consistent s (pos : Lexing.position) =
  let starts = Lazy.force s.index in
  let count = Array.length starts in
  let n = pos.pos_lnum in
  1 <= n && n <= count
  && pos.pos_bol = starts.(n - 1)
  &&
  (* Line stop including the LF: the next line's start, or the end of the
     bytes for the last line. *)
  let stop = if n < count then starts.(n) else length s in
  pos.pos_bol <= pos.pos_cnum && pos.pos_cnum <= stop
