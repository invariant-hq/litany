(* Fixture for suspicious-iteration-mutation: positives carry the FIRE
   marker on the iterator's line and a cell tag ([visited], [other],
   [length]) the suite checks the message against; every other line is a
   spec negative. *)

let t : (int, int) Hashtbl.t = Hashtbl.create 8
let u : (int, int) Hashtbl.t = Hashtbl.create 8
let norm v = v * 2

(* The visited-key cell: unspecified, works on 5.5, filter_map_inplace. *)
let p1 () = Hashtbl.iter (fun k v -> Hashtbl.replace t k (norm v)) t (* FIRE *) (* [visited] *)

let p2 () =
  Hashtbl.fold (* FIRE *) (* [visited] *)
    (fun k _ acc ->
      Hashtbl.remove t k;
      acc + 1)
    t 0

(* The other-binding cell: add, another key's remove, clear, reset,
   filter_map_inplace, the seq bulk mutators. *)
let p3 () = Hashtbl.iter (fun k v -> Hashtbl.add t (k + 1) v) t (* FIRE *) (* [other] *)
let p4 () = Hashtbl.iter (fun k _ -> Hashtbl.remove t (k + 1)) t (* FIRE *) (* [other] *)
let p5 () = Hashtbl.iter (fun _ _ -> Hashtbl.clear t) t (* FIRE *) (* [other] *)
let p6 () = Hashtbl.iter (fun _ _ -> Hashtbl.reset t) t (* FIRE *) (* [other] *)

let p7 () =
  Hashtbl.iter (fun _ _ -> Hashtbl.filter_map_inplace (fun _ v -> Some v) t) t (* FIRE *) (* [other] *)

let p8 () = Hashtbl.iter (fun _ _ -> Hashtbl.add_seq t Seq.empty) t (* FIRE *) (* [other] *)

(* A visited-key replace next to an add reports the worse cell. *)
let p9 () =
  Hashtbl.iter (* FIRE *) (* [other] *)
    (fun k v ->
      Hashtbl.replace t k v;
      Hashtbl.add t (-k) v)
    t

(* A pure field path is the same table. *)
type st = { table : (int, int) Hashtbl.t; name : string }

let st = { table = t; name = "st" }
let p10 () = Hashtbl.iter (fun k v -> Hashtbl.replace st.table k (norm v)) st.table (* FIRE *) (* [visited] *)

(* Functor instances and module aliases resolve to the same identities. *)
module H = Hashtbl.Make (Int)

let h : int H.t = H.create 8
let p11 () = H.iter (fun k v -> H.replace h k (norm v)) h (* FIRE *) (* [visited] *)
let p12 () = H.fold (fun k _ () -> H.add h (k + 1) k) h () (* FIRE *) (* [other] *)

module Tbl = Hashtbl

let p13 () = Tbl.iter (fun k _ -> Tbl.remove t k) t (* FIRE *) (* [visited] *)

(* A nested fun passed directly as an argument runs during the
   traversal; so does a partial application of a mutator. The inner [k]
   is not the visited key. *)
let p14 ks = Hashtbl.iter (fun _ _ -> List.iter (fun k -> Hashtbl.remove t k) ks) t (* FIRE *) (* [other] *)
let p15 ks = Hashtbl.iter (fun _ _ -> List.iter (Hashtbl.remove t) ks) t (* FIRE *) (* [other] *)

(* The Dynarray cell: any length change raises Invalid_argument. *)
let a : int Dynarray.t = Dynarray.create ()
let p16 () = Dynarray.iter (fun x -> Dynarray.add_last a x) a (* FIRE *) (* [length] *)

let p17 () =
  Dynarray.fold_left (* FIRE *) (* [length] *)
    (fun acc x ->
      ignore (Dynarray.pop_last_opt a);
      acc + x)
    0 a

let p18 b = Dynarray.exists2 (fun _ _ -> Dynarray.clear b; true) a b (* FIRE *) (* [length] *)
let p19 () = Dynarray.iteri (fun _ _ -> Dynarray.truncate a 0) a (* FIRE *) (* [length] *)

(* Mutation of another table: most mutating callbacks fill a second
   table. *)
let n1 () = Hashtbl.iter (fun k v -> Hashtbl.replace u k v) t

(* A mutation inside a nested closure that is only stored. *)
let n2 () =
  let pending = ref [] in
  Hashtbl.iter
    (fun k _ ->
      let drop () = Hashtbl.remove t k in
      pending := drop :: !pending)
    t;
  List.iter (fun f -> f ()) !pending

(* A callback that is not a literal fun. *)
let update tbl k v = Hashtbl.replace tbl k v
let n3 () = Hashtbl.iter (update t) t

(* Subjects that are applications or dereferences. *)
let get () = t
let n4 () = Hashtbl.iter (fun k v -> Hashtbl.replace (get ()) k v) (get ())
let r = ref t
let n5 () = Hashtbl.iter (fun k v -> Hashtbl.replace !r k v) !r

(* A rebinding of the table's name is another table. *)
let n6 () =
  Hashtbl.iter
    (fun k v ->
      let t = Hashtbl.create 1 in
      Hashtbl.replace t k v)
    t

(* Reads, and Dynarray writes that keep the length. *)
let n7 () = Hashtbl.iter (fun k _ -> ignore (Hashtbl.find_opt t k)) t
let n8 () = Dynarray.iteri (fun i x -> Dynarray.set a i (x + 1)) a

(* filter_map_inplace is the remedy, not an iterator this rule reads. *)
let n9 () = Hashtbl.filter_map_inplace (fun k v -> Hashtbl.replace t k v; Some v) t

(* A shadowing Hashtbl module mints its own identities. *)
module Shadow = struct
  module Hashtbl = struct
    let iter f (tbl : (int, int) Stdlib.Hashtbl.t) = Stdlib.Hashtbl.iter f tbl
    let replace = Stdlib.Hashtbl.replace
  end

  let n10 () = Hashtbl.iter (fun k v -> Hashtbl.replace t k v) t
end

(* Another field of the same record is another place. *)
let n11 other = Hashtbl.iter (fun k v -> Hashtbl.replace other.table k v) st.table
