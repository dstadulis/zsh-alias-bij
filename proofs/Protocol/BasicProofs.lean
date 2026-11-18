/-
  Untrusted Proof Module (~99% Prover Work):
  Discharges proof obligations against `specs/Protocol/Basic.lean`.
-/
import Protocol.Basic

namespace Protocol.Proofs

theorem sealed_batch_is_balanced (n : Nat) :
    Protocol.ValidTransition { totalInput := n, totalOutput := n, sealed := true } := by
  exact ⟨rfl, rfl⟩

end Protocol.Proofs
