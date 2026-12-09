(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

let on_event (f : int -> unit) = f 0
let check b = assert b
let dim i = i + 1
let stride_of i = i * 2

(* Positives. *)

(* A test sets a flag in a callback and never asserts on it (mosaic
   test_slider.ml:489). *)
let p1 () =
  let parent_fired (* FIRE *) = ref false in
  on_event (fun _ -> parent_fired := true);
  check true

(* Two counters bumped by callbacks, neither asserted (mosaic
   test_scroll_box.ml:303-304). *)
let p2 () =
  let first_count (* FIRE *) = ref 0 in
  let second_count (* FIRE *) = ref 0 in
  on_event (fun _ -> incr first_count);
  on_event (fun _ -> incr second_count);
  ()

(* raven nx/lib/cuda/factor.ml:139: [extent] is updated from itself and
   never read elsewhere; [stride] and [runs] are read. *)
let p3 r =
  let extent (* FIRE *) = ref 1 and stride = ref 0 and runs = ref 0 in
  for i = 0 to r - 3 do
    let e = dim i in
    if e = 0 then extent := 0
    else if e > 1 then begin
      let s = stride_of i in
      if !runs = 0 || !stride <> s * e then incr runs;
      stride := s;
      extent := !extent * e
    end
  done;
  if !runs > 1 then None else Some !stride

(* decr, and the constant kinds: None, [], a string, a negative literal, a
   polymorphic variant, unit. *)
let p4 () =
  let a (* FIRE *) = ref 10 in
  decr a;
  let b (* FIRE *) = ref None in
  b := Some 1;
  let c (* FIRE *) = ref [] in
  c := [ 1 ];
  let d (* FIRE *) = ref "" in
  d := "x";
  let e (* FIRE *) = ref (-1) in
  e := 2;
  let f (* FIRE *) = ref `Idle in
  f := `Busy;
  let g (* FIRE *) = ref () in
  g := ()

(* A type-constrained binding is still a variable. *)
let p5 () =
  let (r (* FIRE *) : int ref) = ref 0 in
  r := 1

(* A later same-spelled binding that is read does not read the first. *)
let p6 () =
  let r (* FIRE *) = ref 0 in
  r := 1;
  let r = ref 2 in
  !r

(* Negatives. *)

(* Read with !. *)
let n1 () =
  let fired = ref false in
  on_event (fun _ -> fired := true);
  check !fired

(* Passed to a function. *)
let n2 () =
  let r = ref 0 in
  incr r;
  ignore r

(* Captured and returned. *)
let n3 () =
  let r = ref 0 in
  on_event (fun _ -> incr r);
  fun () -> !r

(* Returned as is. *)
let n4 () =
  let r = ref 0 in
  incr r;
  r

(* Stored in a list. *)
let n5 () =
  let r = ref 0 in
  incr r;
  [ r ]

(* The GC-root idiom: a non-constant initial value dropped before a
   collection (raven rig/test/test_image.ml:214). *)
let n6 x =
  let i = ref (Some x) in
  i := None;
  Gc.full_major ()

(* Non-constant initial value from a call. *)
let n7 () =
  let r = ref (dim 0) in
  r := 1

(* A toplevel ref: another unit may read it. *)
let n8 = ref 0
let () = n8 := 1

(* A module-level ref inside a local structure. *)
let n9 () =
  let module M = struct
    let r = ref 0
    let () = r := 1
  end in
  ()

(* Read through the field. *)
let n10 () =
  let r = ref 0 in
  incr r;
  r.contents

(* A write through the field counts as a read: the rule stays silent. *)
let n11 () =
  let r = ref 0 in
  r.contents <- 1

(* A local ( := ) is not Stdlib's: the ref is passed to a function. *)
let n12 () =
  let ( := ) r v = r.contents <- v in
  let r = ref 0 in
  r := 1

(* Only the right-hand side of an assignment to the ref itself is a
   self-read: copying into another ref reads it. *)
let n13 () =
  let r = ref 0 in
  incr r;
  let s = ref 0 in
  s := !r;
  !s

(* A bare occurrence in its own right-hand side is a read. *)
let n14 () =
  let r = ref 0 in
  let bump x = !x + 1 in
  r := bump r

(* Never mentioned again: warning 26's case, not this rule's. *)
let[@warning "-26"] n15 () =
  let r = ref 0 in
  ()

(* A partial application of ( := ) is not matched as a write: the ref
   escapes into a closure, which counts as a read. *)
let n17 () =
  let r = ref 0 in
  let set = ( := ) r in
  set 1

(* A tuple is not a constant. *)
let n16 () =
  let r = ref (0, 0) in
  r := (1, 1)
