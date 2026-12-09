(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let names = [ "test"; "test_unit"; "test_module"; "expect_test" ]

let inside u (loc : Location.t) =
  match Unit.parsetree u with
  | None -> false
  | Some tree ->
      let p = loc.loc_start.pos_cnum in
      let encloses (l : Location.t) =
        l.loc_start.pos_cnum <= p && p < l.loc_end.pos_cnum
      in
      let found = ref false in
      let default = Ast_iterator.default_iterator in
      let iterator =
        {
          default with
          Ast_iterator.structure_item =
            (fun sub item ->
              if (not !found) && encloses item.Parsetree.pstr_loc then
                match item.pstr_desc with
                | Parsetree.Pstr_extension (({ txt; _ }, _), _)
                  when List.mem txt names ->
                    found := true
                | _ -> default.structure_item sub item);
        }
      in
      iterator.structure iterator tree;
      !found
