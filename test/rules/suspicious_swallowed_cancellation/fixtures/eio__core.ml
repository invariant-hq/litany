module Cancel = struct
  exception Cancelled of exn
end

module Fiber = struct
  let yield () = ()
end
