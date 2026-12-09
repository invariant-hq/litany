type t = A [@@deriving_inline zero]

let _ = fun (_ : t) -> 1

[@@@end]

let kept = 2
