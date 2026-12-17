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
