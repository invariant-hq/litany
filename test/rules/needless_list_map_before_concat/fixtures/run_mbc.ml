(* The fixture before and after --fix: same lists, same effects, in the
   same order. *)
let () =
  assert (Fix_mbc.results () = Fix_mbc_fixed.results ());
  assert (Fix_mbc.trace () = Fix_mbc_fixed.trace ());
  assert (List.length (Fix_mbc.trace ()) = 10)
