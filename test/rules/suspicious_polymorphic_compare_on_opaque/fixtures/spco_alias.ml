(* Support unit for the suspicious-polymorphic-compare-on-opaque fixture:
   a submodule re-exporting an outer functor instance, under the same name
   ([S], which sent the resolver round forever) and under another ([T],
   which it resolved to nothing). Both aliases name the outer [S]. *)

module S = Set.Make (Int)

module Sub = struct
  module S = S
  module T = S
end
