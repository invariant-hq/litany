(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(* A set is a bit mask over head ranks; 32 heads fit an immediate int. *)
type t = int

let empty = 0
let union = ( lor )
let bit i = 1 lsl i
let i_ident = 0
let i_constant = 1
let i_let = 2
let i_function = 3
let i_apply = 4
let i_match = 5
let i_try = 6
let i_tuple = 7
let i_construct = 8
let i_record = 9
let i_field = 10
let i_ifthenelse = 11
let i_sequence = 12
let count = 32
let all = bit count - 1
let ident = bit i_ident
let constant = bit i_constant
let let_ = bit i_let
let function_ = bit i_function
let apply = bit i_apply
let match_ = bit i_match
let try_ = bit i_try
let tuple = bit i_tuple
let construct = bit i_construct
let record = bit i_record
let field = bit i_field
let ifthenelse = bit i_ifthenelse
let sequence = bit i_sequence

(* Exhaustive, so a head a new compiler minor adds fails to compile here
   rather than sharing a rank. *)
let index (e : Typedtree.expression) =
  match e.exp_desc with
  | Texp_ident _ -> i_ident
  | Texp_constant _ -> i_constant
  | Texp_let _ -> i_let
  | Texp_function _ -> i_function
  | Texp_apply _ -> i_apply
  | Texp_match _ -> i_match
  | Texp_try _ -> i_try
  | Texp_tuple _ -> i_tuple
  | Texp_construct _ -> i_construct
  | Texp_record _ -> i_record
  | Texp_field _ -> i_field
  | Texp_ifthenelse _ -> i_ifthenelse
  | Texp_sequence _ -> i_sequence
  | Texp_variant _ -> 13
  | Texp_atomic_loc _ -> 14
  | Texp_setfield _ -> 15
  | Texp_array _ -> 16
  | Texp_while _ -> 17
  | Texp_for _ -> 18
  | Texp_send _ -> 19
  | Texp_new _ -> 20
  | Texp_instvar _ -> 21
  | Texp_setinstvar _ -> 22
  | Texp_override _ -> 23
  | Texp_assert _ -> 24
  | Texp_lazy _ -> 25
  | Texp_object _ -> 26
  | Texp_pack _ -> 27
  | Texp_letop _ -> 28
  | Texp_unreachable -> 29
  | Texp_extension_constructor _ -> 30
  | Texp_struct_item _ -> 31

let mem i s = s land bit i <> 0
