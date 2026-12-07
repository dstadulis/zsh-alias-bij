-- SPDX-License-Identifier: MIT
/-
  Transitional standalone proof module decoupling `proofs/Protocol/BasicProofs.lean`
  from `Protocol.Basic` so `specs/Protocol/Basic.lean` can be retired in Step 3b
  before this template seed module is removed in Step 3c.
-/
namespace Protocol.Proofs

theorem seed_decoupled : True := trivial

end Protocol.Proofs
