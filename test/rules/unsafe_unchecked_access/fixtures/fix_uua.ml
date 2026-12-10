(* Fixture for unsafe-unchecked-access: positives carry the FIRE marker,
   one value per line; every other line is a negative. *)

let a = [| 1; 2 |]
let fa = Float.Array.make 2 0.
let b = Bytes.make 4 'a'
let s = "abcd"
let ia = Iarray.of_list [ 1; 2 ]
let ba1 = Bigarray.(Array1.create int c_layout 2)
let ba2 = Bigarray.(Array2.create int c_layout 2 2)
let ba3 = Bigarray.(Array3.create int c_layout 2 2 2)
let p1 = Array.unsafe_get a 0 (* FIRE *)
let p2 = Array.unsafe_set a 0 1 (* FIRE *)
let p3 = Array.Floatarray.unsafe_get fa 0 (* FIRE *)
let p4 = Array.Floatarray.unsafe_set fa 0 1. (* FIRE *)
let p5 = ArrayLabels.unsafe_get a 0 (* FIRE *)
let p6 = ArrayLabels.unsafe_set a 0 1 (* FIRE *)
let p7 = ArrayLabels.Floatarray.unsafe_get fa 0 (* FIRE *)
let p8 = ArrayLabels.Floatarray.unsafe_set fa 0 1. (* FIRE *)
let p9 = Float.Array.unsafe_get fa 0 (* FIRE *)
let p10 = Float.Array.unsafe_set fa 0 1. (* FIRE *)
let p11 = Float.ArrayLabels.unsafe_get fa 0 (* FIRE *)
let p12 = Float.ArrayLabels.unsafe_set fa 0 1. (* FIRE *)
let p13 = Bytes.unsafe_get b 0 (* FIRE *)
let p14 = Bytes.unsafe_set b 0 'b' (* FIRE *)
let p15 = Bytes.unsafe_blit b 0 b 1 1 (* FIRE *)
let p16 = Bytes.unsafe_blit_string s 0 b 1 1 (* FIRE *)
let p17 = Bytes.unsafe_fill b 0 1 'c' (* FIRE *)
let p18 = BytesLabels.unsafe_get b 0 (* FIRE *)
let p19 = BytesLabels.unsafe_set b 0 'b' (* FIRE *)
let p20 = BytesLabels.unsafe_blit (* FIRE *)
let p21 = BytesLabels.unsafe_blit_string (* FIRE *)
let p22 = BytesLabels.unsafe_fill b ~pos:0 ~len:1 'c' (* FIRE *)
let p23 = String.unsafe_get s 0 (* FIRE *)
let p24 = String.unsafe_blit s 0 b 1 1 (* FIRE *)
let p25 = StringLabels.unsafe_get s 0 (* FIRE *)

let p26 =
  StringLabels.unsafe_blit ~src:s ~src_pos:0 ~dst:b ~dst_pos:1 ~len:1 (* FIRE *)

let p27 = Bigarray.Array1.unsafe_get ba1 0 (* FIRE *)
let p28 = Bigarray.Array1.unsafe_set ba1 0 1 (* FIRE *)
let p29 = Bigarray.Array2.unsafe_get ba2 0 0 (* FIRE *)
let p30 = Bigarray.Array2.unsafe_set ba2 0 0 1 (* FIRE *)
let p31 = Bigarray.Array3.unsafe_get ba3 0 0 0 (* FIRE *)
let p32 = Bigarray.Array3.unsafe_set ba3 0 0 0 1 (* FIRE *)
let p33 = Iarray.unsafe_get ia 0 (* FIRE *)

(* First-class references, opened uses and module aliases. *)
let reader : int array -> int -> int = Array.unsafe_get (* FIRE *)
let opened = Bytes.(unsafe_get b 0) (* FIRE *)

module A = Array

let via_alias = A.unsafe_get a 0 (* FIRE *)

(* The checked accessors stay clean, and so does the indexing sugar. *)
let n1 = Array.get a 0
let n2 = a.(0)
let n3 = s.[0]
let n4 = Bytes.blit b 0 b 1 1
let n5 = ba1.{0}

(* Values that break another invariant than memory bounds. *)
let n6 = Bytes.unsafe_to_string (Bytes.create 1)
let n7 = Bytes.unsafe_of_string "x"
let n8 = Bytes.unsafe_escape b
let n9 = Char.unsafe_chr 65
let n10 = Uchar.unsafe_of_int 65
let n11 = Uchar.unsafe_to_char (Uchar.of_int 65)
let n12 = Dynarray.unsafe_to_iarray ~capacity:1 (fun d -> Dynarray.add_last d 1)

(* A local value named unsafe_get is not the stdlib's. *)
let n13 =
  let unsafe_get a i = a.(i) in
  unsafe_get a 0

(* A shadowing local Array mints its own identities. *)
module Shadow = struct
  module Array = struct
    let unsafe_get (a : int array) (_ : int) = Stdlib.Array.length a
  end

  let same = Array.unsafe_get a 0
end
