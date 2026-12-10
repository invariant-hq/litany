The manual-option-map miscompilation, end to end: the rewrite names
Option.map, and where a local module or a sibling option.ml shadows the
standard library's, writing that bare spelling would call another
function — the program would print something else and the re-lint would
be clean. The engine proves the name at the fix site and writes the
shortest spelling that resolves to Stdlib.Option.map there. A nested dune
project built for real inside the sandbox; cram commands run inside
dune, so the shell unsets INSIDE_DUNE exactly as a user's shell has it.

  $ unset GITHUB_ACTIONS

  $ mkdir -p proj/lib proj/bin && cd proj
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP

An unwrapped library whose sibling option.ml shadows Stdlib.Option for
every unit of the library (the compiler adds the load path's units after
opening Stdlib), and a unit that does not name Option yet — so the build
may compile it before option.cmi exists, and its typing environment then
records no shadow at all.

  $ cat > lib/dune <<'EOP'
  > (library (name optlib) (wrapped false))
  > EOP
  $ cat > lib/option.ml <<'EOP'
  > let map f o = match o with Some x -> Some (f (f x)) | None -> None
  > EOP
  $ cat > lib/bump.ml <<'EOP'
  > let bump o = match o with Some x -> Some (x + 1) | None -> None
  > EOP

An executable whose local module Option shadows the standard library's.

  $ cat > bin/dune <<'EOP'
  > (executable (name main) (libraries optlib))
  > EOP
  $ cat > bin/main.ml <<'EOP'
  > module Option = struct
  >   let map f o = match o with Some x -> Some (f (f x)) | None -> None
  > end
  > 
  > let local o = match o with Some x -> Some (x + 1) | None -> None
  > 
  > let show = function Some v -> string_of_int v | None -> "none"
  > 
  > let () =
  >   ignore (Option.map succ None);
  >   print_endline (show (local (Some 1)) ^ " " ^ show (Bump.bump (Some 1)))
  > EOP

  $ dune build 2>&1 && ./_build/default/bin/main.exe
  2 2

Every fix spells Stdlib.Option.map: the bare Option.map is the local
module in main.ml and the sibling in bump.ml (option.ml's own fix is
qualified too, since the load path's option.cmi is the unit itself).

  $ env -u INSIDE_DUNE litany check --select manual-option-map
  File "bin/main.ml", line 2, characters 16-68:
  2 |   let map f o = match o with Some x -> Some (f (f x)) | None -> None
                      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Warning 0 [manual-option-map]: this match unwraps, transforms, and rewraps the option; use Option.map
    fix (safe): Stdlib.Option.map (fun x -> (f (f x))) o
    
  File "bin/main.ml", line 5, characters 14-64:
  5 | let local o = match o with Some x -> Some (x + 1) | None -> None
                    ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Warning 0 [manual-option-map]: this match unwraps, transforms, and rewraps the option; use Option.map
    fix (safe): Stdlib.Option.map (fun x -> (x + 1)) o
    
  File "lib/bump.ml", line 1, characters 13-63:
  1 | let bump o = match o with Some x -> Some (x + 1) | None -> None
                   ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Warning 0 [manual-option-map]: this match unwraps, transforms, and rewraps the option; use Option.map
    fix (safe): Stdlib.Option.map (fun x -> (x + 1)) o
    
  File "lib/option.ml", line 1, characters 14-66:
  1 | let map f o = match o with Some x -> Some (f (f x)) | None -> None
                    ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Warning 0 [manual-option-map]: this match unwraps, transforms, and rewraps the option; use Option.map
    fix (safe): Stdlib.Option.map (fun x -> (f (f x))) o
  
  1 rule selected · 3 of 3 units judged · 4 findings (4 fixable — run `litany check --fix`)
  [1]

  $ env -u INSIDE_DUNE litany check --select manual-option-map --fix
  fix bin/main.ml: 2 applied
  fix lib/bump.ml: 1 applied
  fix lib/option.ml: 1 applied
  pass 1: 4 fixes applied (3 files)
  pass 2 (rebuild + re-lint): clean
  1 rule selected · 3 of 3 units judged · 0 findings · 4 fixes applied
  $ cat bin/main.ml lib/bump.ml lib/option.ml
  module Option = struct
    let map f o = Stdlib.Option.map (fun x -> (f (f x))) o
  end
  
  let local o = Stdlib.Option.map (fun x -> (x + 1)) o
  
  let show = function Some v -> string_of_int v | None -> "none"
  
  let () =
    ignore (Option.map succ None);
    print_endline (show (local (Some 1)) ^ " " ^ show (Bump.bump (Some 1)))
  let bump o = Stdlib.Option.map (fun x -> (x + 1)) o
  let map f o = Stdlib.Option.map (fun x -> (f (f x))) o

The program prints the same after the fixes.

  $ dune build 2>&1 && ./_build/default/bin/main.exe
  2 2

The bare spelling the rule used to write would not: in bump.ml it is the
sibling's map, and the program changes.

  $ cat > lib/bump.ml <<'EOP'
  > let bump o = Option.map (fun x -> (x + 1)) o
  > EOP
  $ dune build 2>&1 && ./_build/default/bin/main.exe
  2 3
