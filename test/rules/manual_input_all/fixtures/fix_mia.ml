(* Fixture for manual-input-all: positives carry the FIRE marker; every
   other binding is a negative lookalike from the spec plus adversarial
   extras. Every fix is unsafe, so the safe golden is this file. *)

(* The direct form, in the five-line block of kaun_hf.ml:174. *)
let p1 path =
  let ic = open_in_bin path in
  Fun.protect
    ~finally:(fun () -> close_in ic)
    (fun () -> really_input_string ic (in_channel_length ic) (* FIRE *))

(* The let form, the length's only use the read. *)
let p2 ic =
  let len = in_channel_length ic in
  let content = really_input_string ic len (* FIRE *) in
  close_in ic;
  content

(* In argument position: the parenthesis stays. *)
let p3 ic = String.length (really_input_string ic (in_channel_length ic)) (* FIRE *)

(* Qualified spellings resolve to the same declarations. *)
let p4 ic = Stdlib.really_input_string ic (Stdlib.in_channel_length ic) (* FIRE *)

(* A fix-site scope where [In_channel.input_all] is not the standard
   library's: the finding ships without a fix ([Unit.resolves]). *)
let s1 ic =
  let module In_channel = struct
    let input_all _ = ""
  end in
  In_channel.input_all ic ^ really_input_string ic (in_channel_length ic) (* FIRE *)

(* A delimited let form keeps its parenthesis out of the deletion: the
   finding ships without a fix. *)
let d1 ic = (let n = in_channel_length ic in really_input_string ic n (* FIRE *))

(* A comment the rewrite would delete withholds the fix. *)
let c1 ic = really_input_string ic ((* size *) in_channel_length ic) (* FIRE *)

(* negative: a different channel's length *)
let n1 ic ic2 = really_input_string ic (in_channel_length ic2)

(* negative: seek arithmetic on the length (windtrap capture.ml:202) *)
let n2 ic cursor =
  let length = in_channel_length ic in
  seek_in ic cursor;
  really_input_string ic (max 0 (length - cursor))

(* negative: the length is also used for seek_in *)
let n3 ic =
  let n = in_channel_length ic in
  seek_in ic (n - 4);
  really_input_string ic 4

(* negative: the length is also reported *)
let n4 ic =
  let n = in_channel_length ic in
  let s = really_input_string ic n in
  (s, n)

(* negative: In_channel.really_input_string, whose [None] is the short
   read reported on purpose (windtrap instr.ml:143) *)
let n5 ic =
  match In_channel.really_input_string ic (in_channel_length ic) with
  | Some contents -> Ok contents
  | None -> Error "file changed while reading"

(* negative: a shadowed really_input_string *)
let n6 ic =
  let really_input_string _ _ = "" in
  really_input_string ic (in_channel_length ic)

(* negative: a shadowed in_channel_length *)
let n7 ic =
  let in_channel_length _ = 0 in
  really_input_string ic (in_channel_length ic)

(* negative: a length other than the channel's *)
let n8 ic = really_input_string ic (in_channel_length ic - 1)

(* negative: the let-bound length read from another channel *)
let n9 ic ic2 =
  let n = in_channel_length ic2 in
  really_input_string ic n
