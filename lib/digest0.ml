(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

let digest bytes = Digest.BLAKE128.string bytes
let matches ~recorded bytes = String.equal recorded (digest bytes)
