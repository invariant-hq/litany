(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(* Cram-side oracle: [json_lines FIELD...] reads JSON Lines on stdin,
   parses each line as one JSON value (RFC 8259: no trailing commas, no
   bare words, nothing after the value), and prints, per line, the
   object's members named FIELD in that order, each re-serialized
   compactly and separated by a space. A line that does not parse, or a
   missing field, is reported with its line number and exit 1. *)

type t =
  | Null
  | Bool of bool
  | Number of string
  | String of string
  | Array of t list
  | Object of (string * t) list

exception Error of string

let parse s =
  let n = String.length s in
  let i = ref 0 in
  let fail what = raise (Error (Printf.sprintf "%s at byte %d" what !i)) in
  let peek () = if !i < n then Some s.[!i] else None in
  let skip_ws () =
    while !i < n && List.mem s.[!i] [ ' '; '\t'; '\r'; '\n' ] do
      incr i
    done
  in
  let expect c =
    if peek () = Some c then incr i else fail (Printf.sprintf "expected %C" c)
  in
  let literal word v =
    let l = String.length word in
    if !i + l <= n && String.sub s !i l = word then (
      i := !i + l;
      v)
    else fail "bad literal"
  in
  let hex () =
    if !i + 4 > n then fail "short \\u escape";
    let v = int_of_string_opt ("0x" ^ String.sub s !i 4) in
    i := !i + 4;
    match v with Some v -> v | None -> fail "bad \\u escape"
  in
  let string () =
    expect '"';
    let buf = Buffer.create 16 in
    let rec go () =
      match peek () with
      | None -> fail "unterminated string"
      | Some '"' -> incr i
      | Some '\\' ->
          incr i;
          (match peek () with
          | Some (('"' | '\\' | '/') as c) -> Buffer.add_char buf c
          | Some 'n' -> Buffer.add_char buf '\n'
          | Some 't' -> Buffer.add_char buf '\t'
          | Some 'r' -> Buffer.add_char buf '\r'
          | Some 'b' -> Buffer.add_char buf '\b'
          | Some 'f' -> Buffer.add_char buf '\012'
          | Some 'u' ->
              incr i;
              let u = hex () in
              if not (Uchar.is_valid u) then fail "surrogate \\u escape";
              Buffer.add_utf_8_uchar buf (Uchar.of_int u);
              decr i
          | _ -> fail "bad escape");
          incr i;
          go ()
      | Some c when Char.code c < 0x20 -> fail "control byte in string"
      | Some c ->
          Buffer.add_char buf c;
          incr i;
          go ()
    in
    go ();
    Buffer.contents buf
  in
  let number () =
    let start = !i in
    let digits () =
      let d = !i in
      while !i < n && s.[!i] >= '0' && s.[!i] <= '9' do
        incr i
      done;
      if !i = d then fail "expected a digit"
    in
    if peek () = Some '-' then incr i;
    if peek () = Some '0' then incr i else digits ();
    if peek () = Some '.' then (
      incr i;
      digits ());
    (match peek () with
    | Some ('e' | 'E') ->
        incr i;
        (match peek () with Some ('+' | '-') -> incr i | _ -> ());
        digits ()
    | _ -> ());
    Number (String.sub s start (!i - start))
  in
  let rec value () =
    skip_ws ();
    let v =
      match peek () with
      | Some '{' ->
          incr i;
          skip_ws ();
          if peek () = Some '}' then (
            incr i;
            Object [])
          else
            let rec members acc =
              skip_ws ();
              let k = string () in
              skip_ws ();
              expect ':';
              let v = value () in
              match peek () with
              | Some ',' ->
                  incr i;
                  members ((k, v) :: acc)
              | Some '}' ->
                  incr i;
                  Object (List.rev ((k, v) :: acc))
              | _ -> fail "expected , or }"
            in
            members []
      | Some '[' ->
          incr i;
          skip_ws ();
          if peek () = Some ']' then (
            incr i;
            Array [])
          else
            let rec elements acc =
              let v = value () in
              match peek () with
              | Some ',' ->
                  incr i;
                  elements (v :: acc)
              | Some ']' ->
                  incr i;
                  Array (List.rev (v :: acc))
              | _ -> fail "expected , or ]"
            in
            elements []
      | Some '"' -> String (string ())
      | Some 't' -> literal "true" (Bool true)
      | Some 'f' -> literal "false" (Bool false)
      | Some 'n' -> literal "null" Null
      | Some ('-' | '0' .. '9') -> number ()
      | _ -> fail "expected a value"
    in
    skip_ws ();
    v
  in
  let v = value () in
  if !i <> n then fail "trailing bytes";
  v

let rec show = function
  | Null -> "null"
  | Bool b -> string_of_bool b
  | Number n -> n
  | String s -> Printf.sprintf "%S" s
  | Array vs -> "[" ^ String.concat "," (List.map show vs) ^ "]"
  | Object ms ->
      "{"
      ^ String.concat ","
          (List.map (fun (k, v) -> Printf.sprintf "%S:%s" k (show v)) ms)
      ^ "}"

let () =
  let fields = List.tl (Array.to_list Sys.argv) in
  let rec go lnum =
    match In_channel.input_line stdin with
    | None -> ()
    | Some line ->
        (match parse line with
        | exception Error e ->
            Printf.printf "line %d: %s\n" lnum e;
            exit 1
        | Object ms ->
            print_endline
              (String.concat " "
                 (List.map
                    (fun f ->
                      match List.assoc_opt f ms with
                      | Some v -> show v
                      | None ->
                          Printf.printf "line %d: no field %S\n" lnum f;
                          exit 1)
                    fields))
        | _ ->
            Printf.printf "line %d: not an object\n" lnum;
            exit 1);
        go (lnum + 1)
  in
  go 1
