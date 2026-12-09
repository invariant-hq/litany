(* Fixture for unsafe-unmarshal: positives carry the FIRE marker; every
   other line is a negative. *)

let from_channel ic : int list = Marshal.from_channel ic (* FIRE *)
let from_string s : int list = Marshal.from_string s 0 (* FIRE *)
let from_bytes b : int list = Marshal.from_bytes b 0 (* FIRE *)
let legacy ic : int list = input_value ic (* FIRE *)

(* An annotation is the author's claim, not a check. *)
let annotated s = (Marshal.from_string s 0 : int list) (* FIRE *)

(* First-class references and module aliases. *)
let reader : in_channel -> int list = Marshal.from_channel (* FIRE *)

module M = Marshal

let via_alias s : int = M.from_string s 0 (* FIRE *)

(* The writers and the size queries stay clean. *)
let write oc (v : int list) = Marshal.to_channel oc v []
let encode (v : int list) = Marshal.to_string v []
let legacy_write oc (v : int list) = output_value oc v
let header = Marshal.header_size
let size b = Marshal.total_size b 0

(* A later use of an alias is a different identity. *)
let use ic = reader ic

(* A shadowing local Marshal mints its own identities. *)
module Shadow = struct
  module Marshal = struct
    let from_string (s : string) (_ : int) = String.length s
  end

  let same s = Marshal.from_string s 0
end
