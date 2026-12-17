(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(* Every other operator holds a character no identifier has; the bytes past
   ASCII are letters in UTF-8. *)
let is_operator = function
  | "mod" | "land" | "lor" | "lxor" | "lsl" | "lsr" | "asr" | "or" -> true
  | name ->
      String.exists
        (function
          | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '\'' | '\128' .. '\255'
            ->
              false
          | _ -> true)
        name

(* The lexer fills its table of keywords when it is initialised. *)
let is_keyword =
  let initialised = lazy (Lexer.init ()) in
  fun name ->
    Lazy.force initialised;
    Lexer.is_keyword name

let written lid =
  match List.rev (Longident.flatten lid) with
  | [] -> ""
  | last :: rest ->
      let last =
        if is_operator last then "( " ^ last ^ " )"
        else if is_keyword last then "\\#" ^ last
        else last
      in
      String.concat "." (List.rev (last :: rest))
