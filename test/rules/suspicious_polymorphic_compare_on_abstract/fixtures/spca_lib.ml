(* Implementation of the Spca_lib support unit (see its interface). *)

type t = { id : int; mutable memo : float }
type w = Lit of int | Abs of t

let v1 = { id = 1; memo = Float.nan }
let v2 = { id = 2; memo = 0. }
let wrap x = Abs x
let equal = ( == )
let compare a b = Int.compare a.id b.id

module Ordered = struct
  type t = int

  let v = 0
  let compare = Int.compare
end

module Bare = struct
  type t = int

  let v = 0
end

module Imm = struct
  type t = int

  let v = 0
  let equal = Int.equal
end

module Lanes = struct
  type t = int list

  let v = [ 0 ]
  let equal = List.map2 Int.equal
end

module Open = struct
  type t = int

  let v = 0
  let equal = Int.equal
end

module Holder = struct
  type h = H of Ordered.t

  let v = H Ordered.v
  let equal = ( = )
end
