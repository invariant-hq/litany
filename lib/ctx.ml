(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

module Node = struct
  type t =
    | Expression of Typedtree.expression
    | Pattern : 'k Typedtree.general_pattern -> t
    | Case : 'k Typedtree.case -> t
    | Value_binding of Typedtree.value_binding
    | Binding_op of Typedtree.binding_op
    | Structure_item of Typedtree.structure_item
    | Module_binding of Typedtree.module_binding
    | Module_expr of Typedtree.module_expr
    | Class_expr of Typedtree.class_expr
    | Class_field of Typedtree.class_field
end

(* The engine's ancestor stack: one block per entered node, so entering
   costs one allocation and leaving none. [ancestors] builds the rule-facing
   list from it on demand. *)
type frame =
  | Root
  | Expression of Typedtree.expression * frame
  | Pattern : 'k Typedtree.general_pattern * frame -> frame
  | Case : 'k Typedtree.case * frame -> frame
  | Value_binding of Typedtree.value_binding * frame
  | Binding_op of Typedtree.binding_op * frame
  | Structure_item of Typedtree.structure_item * frame
  | Module_binding of Typedtree.module_binding * frame
  | Module_expr of Typedtree.module_expr * frame
  | Class_expr of Typedtree.class_expr * frame
  | Class_field of Typedtree.class_field * frame

type t = {
  unit : Unit.t;
  mutable frame : frame;
  mutable item : Typedtree.value_binding option;
}

let v unit = { unit; frame = Root; item = None }
let unit c = c.unit
let item c = c.item
let frame c = c.frame
let set_frame c f = c.frame <- f
let set_item c i = c.item <- i

let rec to_list : frame -> Node.t list = function
  | Root -> []
  | Expression (x, up) -> Node.Expression x :: to_list up
  | Pattern (x, up) -> Node.Pattern x :: to_list up
  | Case (x, up) -> Node.Case x :: to_list up
  | Value_binding (x, up) -> Node.Value_binding x :: to_list up
  | Binding_op (x, up) -> Node.Binding_op x :: to_list up
  | Structure_item (x, up) -> Node.Structure_item x :: to_list up
  | Module_binding (x, up) -> Node.Module_binding x :: to_list up
  | Module_expr (x, up) -> Node.Module_expr x :: to_list up
  | Class_expr (x, up) -> Node.Class_expr x :: to_list up
  | Class_field (x, up) -> Node.Class_field x :: to_list up

let ancestors c = to_list c.frame
