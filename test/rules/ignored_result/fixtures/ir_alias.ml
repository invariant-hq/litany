(* Support unit for the ignored-result fixture: a submodule re-exporting
   an outer functor instance under the same name and under another. A type
   head through [Sub.S] used to hang the type walk. *)

module S = Set.Make (Int)

module Sub = struct
  module S = S
  module T = S
end
