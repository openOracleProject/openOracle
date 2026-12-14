/-!
# The payout block of `dispute()`, before and after the merge of its swap branches

Models the payout block of `dispute()` in `src/OpenOracleSlim.sol` at `90d36a9` (two
mirrored branches) and at `edcd2e1` (one branch over tokenIn/tokenOut, plus `_fundNet`), and
proves that both have the same effect. Everything else in the contract is identical in the
two commits (`git diff 90d36a9 edcd2e1`).

The block changes contract state only through two operations. The model keeps both abstract,
so the proof holds whatever they do:

- `credit who token amount` is `tokenHolder[who][token] += amount`.
- `pull who token amount tib` is `_tryInternalBalanceFull(who, token, amount, tib)`. It may use
  internal balances and allowances, call the token, and returns the ETH still owed.

Either may change any state, call out to other contracts, or revert. The only fact the proof
uses about them is the first line of `_tryInternalBalanceFull`: with amount 0 it returns 0 and
changes nothing.

Numbers are natural numbers. In Solidity they are `uint256` built from `uint128` amounts and
`uint24` percentages, so no sum or product in the block can overflow. The only subtraction
that is not guarded by a comparison, `newAmount1 - oldAmount1` in the old self-dispute path,
is modelled with its revert.
-/

namespace DisputeEquiv

/-- One effect of the payout block. A block is the list of its effects, in order. -/
inductive Op (Addr Tok : Type) where
  | credit (who : Addr) (tok : Tok) (amount : Nat)
  | pull (who : Addr) (tok : Tok) (amount : Nat) (tib : Bool)
  | revert

/-- Everything the payout block reads. All of it is computed before the block, by code that
is the same in both commits. -/
structure Inputs (Addr Tok : Type) where
  token1 : Tok
  token2 : Tok
  disputer : Addr
  previousReporter : Addr
  protocolFeeRecipient : Addr
  /-- `oracle.protocolFeeRecipient != address(0)` -/
  hasFeeRecipient : Bool
  oldAmount1 : Nat
  oldAmount2 : Nat
  newAmount1 : Nat
  newAmount2 : Nat
  /-- `oracle.feePercentage` -/
  feePercentage : Nat
  /-- `oracle.protocolFee` -/
  protocolFeePercentage : Nat
  tryInternalBalance1 : Bool
  tryInternalBalance2 : Bool
  isSelfDispute : Bool
  swapToken2 : Bool
  chargeFees : Bool

/-- `PERCENTAGE_PRECISION` -/
def P : Nat := 10000000

variable {Addr Tok : Type}

open Op

/-- The payout block at `90d36a9`. -/
def disputeOld (i : Inputs Addr Tok) : List (Op Addr Tok) :=
  if !i.swapToken2 then
    let fee := if i.chargeFees then i.oldAmount1 * i.feePercentage / P else 0
    let protocolFee := if i.chargeFees then i.oldAmount1 * i.protocolFeePercentage / P else 0
    let netToken2Contribution :=
      if i.newAmount2 ≥ i.oldAmount2 then i.newAmount2 - i.oldAmount2 else 0
    let netToken2Receive := if i.newAmount2 < i.oldAmount2 then i.oldAmount2 - i.newAmount2 else 0
    (if protocolFee > 0 ∧ i.hasFeeRecipient then
      [credit i.protocolFeeRecipient i.token1 protocolFee] else []) ++
    (if netToken2Contribution > 0 then
      [pull i.disputer i.token2 netToken2Contribution i.tryInternalBalance2] else []) ++
    (if netToken2Receive > 0 then [credit i.disputer i.token2 netToken2Receive] else []) ++
    (if i.isSelfDispute then
      -- `newAmount1 - oldAmount1 + protocolFee` reverts if newAmount1 < oldAmount1
      if i.newAmount1 < i.oldAmount1 then [revert]
      else [pull i.disputer i.token1 (i.newAmount1 - i.oldAmount1 + protocolFee) i.tryInternalBalance1]
    else
      [pull i.disputer i.token1 (i.newAmount1 + i.oldAmount1 + fee + protocolFee) i.tryInternalBalance1,
       credit i.previousReporter i.token1 (2 * i.oldAmount1 + fee)])
  else
    let fee := if i.chargeFees then i.oldAmount2 * i.feePercentage / P else 0
    let protocolFee := if i.chargeFees then i.oldAmount2 * i.protocolFeePercentage / P else 0
    let netToken1Contribution := if i.newAmount1 > i.oldAmount1 then i.newAmount1 - i.oldAmount1 else 0
    (if protocolFee > 0 ∧ i.hasFeeRecipient then
      [credit i.protocolFeeRecipient i.token2 protocolFee] else []) ++
    (if netToken1Contribution > 0 then
      [pull i.disputer i.token1 netToken1Contribution i.tryInternalBalance1] else []) ++
    (if i.isSelfDispute then
      let token2Needed := i.newAmount2 + protocolFee
      if token2Needed ≥ i.oldAmount2 then
        [pull i.disputer i.token2 (token2Needed - i.oldAmount2) i.tryInternalBalance2]
      else [credit i.disputer i.token2 (i.oldAmount2 - token2Needed)]
    else
      [pull i.disputer i.token2 (i.newAmount2 + i.oldAmount2 + fee + protocolFee) i.tryInternalBalance2,
       credit i.previousReporter i.token2 (2 * i.oldAmount2 + fee)])

/-- `_fundNet` -/
def fundNet (owner : Addr) (token : Tok) (needed held : Nat) (tib : Bool) : List (Op Addr Tok) :=
  if needed ≥ held then [pull owner token (needed - held) tib]
  else [credit owner token (held - needed)]

/-- The payout block at `edcd2e1`. -/
def disputeNew (i : Inputs Addr Tok) : List (Op Addr Tok) :=
  let (tokenIn, oldIn, newIn, tibIn) := (i.token1, i.oldAmount1, i.newAmount1, i.tryInternalBalance1)
  let (tokenOut, oldOut, newOut, tibOut) :=
    (i.token2, i.oldAmount2, i.newAmount2, i.tryInternalBalance2)
  let (tokenIn, tokenOut) := if i.swapToken2 then (tokenOut, tokenIn) else (tokenIn, tokenOut)
  let (oldIn, oldOut) := if i.swapToken2 then (oldOut, oldIn) else (oldIn, oldOut)
  let (newIn, newOut) := if i.swapToken2 then (newOut, newIn) else (newIn, newOut)
  let (tibIn, tibOut) := if i.swapToken2 then (tibOut, tibIn) else (tibIn, tibOut)
  let fee := if i.chargeFees then oldIn * i.feePercentage / P else 0
  let protocolFee := if i.chargeFees then oldIn * i.protocolFeePercentage / P else 0
  (if protocolFee > 0 ∧ i.hasFeeRecipient then
    [credit i.protocolFeeRecipient tokenIn protocolFee] else []) ++
  fundNet i.disputer tokenOut newOut oldOut tibOut ++
  (if i.isSelfDispute then fundNet i.disputer tokenIn (newIn + protocolFee) oldIn tibIn
  else
    [pull i.disputer tokenIn (newIn + oldIn + fee + protocolFee) tibIn,
     credit i.previousReporter tokenIn (2 * oldIn + fee)])

/-! ## Running a block -/

/-- Runs a block's effects in order from state `s`, adding up the ETH owed. `none` is a revert. -/
def run {σ : Type} (creditOp : Addr → Tok → Nat → σ → Option σ)
    (pullOp : Addr → Tok → Nat → Bool → σ → Option (σ × Nat)) :
    List (Op Addr Tok) → σ → Nat → Option (σ × Nat)
  | [], s, eth => some (s, eth)
  | credit w t a :: rest, s, eth =>
    (creditOp w t a s).bind fun s' => run creditOp pullOp rest s' eth
  | pull w t a b :: rest, s, eth =>
    (pullOp w t a b s).bind fun r => run creditOp pullOp rest r.1 (eth + r.2)
  | revert :: _, _, _ => none

def isZeroPull : Op Addr Tok → Bool
  | pull _ _ a _ => a == 0
  | _ => false

def dropZeroPulls (l : List (Op Addr Tok)) : List (Op Addr Tok) :=
  l.filter fun op => !isZeroPull op

/-- Pulls of 0 can be dropped, because `_tryInternalBalanceFull` returns 0 and does nothing
for them. -/
theorem run_dropZeroPulls {σ : Type} (creditOp : Addr → Tok → Nat → σ → Option σ)
    (pullOp : Addr → Tok → Nat → Bool → σ → Option (σ × Nat))
    (hpull0 : ∀ w t b s, pullOp w t 0 b s = some (s, 0)) :
    ∀ (l : List (Op Addr Tok)) (s : σ) (eth : Nat),
      run creditOp pullOp (dropZeroPulls l) s eth = run creditOp pullOp l s eth := by
  intro l
  induction l with
  | nil => intro s eth; rfl
  | cons op rest ih =>
    intro s eth
    cases op with
    | credit w t a =>
      simp only [dropZeroPulls, List.filter, isZeroPull, Bool.not_false, run] at ih ⊢
      simp [ih]
    | pull w t a b =>
      by_cases ha : a = 0
      · subst ha
        simp only [dropZeroPulls, List.filter, isZeroPull, beq_self_eq_true, Bool.not_true] at ih ⊢
        simp [run, hpull0, ih]
      · have : (a == 0) = false := by simp [ha]
        simp only [dropZeroPulls, List.filter, isZeroPull, this, Bool.not_false, run] at ih ⊢
        simp [ih]
    | revert => rfl

/-! ## The two blocks have the same effects -/

/-- Once pulls of 0 are dropped, both blocks are the same list of effects, provided the new
token1 amount is at least the old one. `dispute()` guarantees that before the block
(see `accepted_amount1_ge_old`). -/
theorem same_effects (i : Inputs Addr Tok) (h : i.oldAmount1 ≤ i.newAmount1) :
    dropZeroPulls (disputeOld i) = dropZeroPulls (disputeNew i) := by
  obtain ⟨t1, t2, d, prev, rcpt, hasR, o1, o2, n1, n2, fp, pp, tib1, tib2, self, swap, charge⟩ := i
  simp only at h
  -- Split on swap direction, self-dispute and fees, then on how the new amounts compare
  -- with the old ones. Every case reduces to the same list.
  have hsub : ∀ x, n1 + x - o1 = n1 - o1 + x := fun x => by omega
  have hle : ∀ x, o1 ≤ n1 + x := fun x => by omega
  have hnlt : ¬ n1 < o1 := by omega
  cases swap <;> cases self <;> cases charge <;>
    simp [disputeOld, disputeNew, fundNet, dropZeroPulls, isZeroPull, List.filter_append, hsub, hle, hnlt] <;>
    rcases Nat.lt_trichotomy o2 n2 with h2 | h2 | h2 <;>
    rcases Nat.lt_or_eq_of_le h with h1 | h1 <;>
    (try subst h2) <;> (try subst h1) <;>
    simp_all [Nat.le_of_lt, Nat.not_le_of_lt, Nat.sub_eq_zero_iff_le, Nat.sub_pos_iff_lt]

/-- The two blocks do the same thing, for every state and every behaviour of `credit` and
`pull` in which a pull of 0 does nothing. -/
theorem dispute_equiv {σ : Type} (creditOp : Addr → Tok → Nat → σ → Option σ)
    (pullOp : Addr → Tok → Nat → Bool → σ → Option (σ × Nat))
    (hpull0 : ∀ w t b s, pullOp w t 0 b s = some (s, 0))
    (i : Inputs Addr Tok) (h : i.oldAmount1 ≤ i.newAmount1) (s : σ) :
    run creditOp pullOp (disputeOld i) s 0 = run creditOp pullOp (disputeNew i) s 0 := by
  rw [← run_dropZeroPulls creditOp pullOp hpull0 (disputeOld i), same_effects i h,
    run_dropZeroPulls creditOp pullOp hpull0]

/-! ## Why the new token1 amount is never below the old one -/

/-- `expectedAmount1` in `dispute()`. -/
def expectedAmount1 (oldAmount1 multiplier escalationHalt : Nat) : Nat :=
  if escalationHalt > oldAmount1 then
    let e := oldAmount1 * multiplier / 100
    if e > escalationHalt then escalationHalt else e
  else oldAmount1 + 1

/-- `dispute()` reverts before the payout block unless this holds. -/
def amount1Accepted (oldAmount1 newAmount1 multiplier escalationHalt : Nat) (flexEsc : Bool) : Prop :=
  newAmount1 = expectedAmount1 oldAmount1 multiplier escalationHalt ∨
    (flexEsc = true ∧ newAmount1 ≥ expectedAmount1 oldAmount1 multiplier escalationHalt ∧
      newAmount1 ≤ escalationHalt)

/-- `report()` rejects multipliers below `MULTIPLIER_PRECISION` (100), so every accepted
dispute has `newAmount1 ≥ oldAmount1`. -/
theorem accepted_amount1_ge_old {o n m halt : Nat} {flex : Bool} (h100 : 100 ≤ m)
    (h : amount1Accepted o n m halt flex) : o ≤ n := by
  have hmul : o ≤ o * m / 100 := by
    rw [Nat.le_div_iff_mul_le (by decide)]
    exact Nat.mul_le_mul_left o h100
  have hexp : o ≤ expectedAmount1 o m halt := by
    unfold expectedAmount1
    split
    · simp only
      split <;> omega
    · omega
  unfold amount1Accepted at h
  omega

/-- The main result, with the escalation rules in place of `oldAmount1 ≤ newAmount1`. -/
theorem dispute_equiv_of_accepted {σ : Type} (creditOp : Addr → Tok → Nat → σ → Option σ)
    (pullOp : Addr → Tok → Nat → Bool → σ → Option (σ × Nat))
    (hpull0 : ∀ w t b s, pullOp w t 0 b s = some (s, 0))
    (i : Inputs Addr Tok) {multiplier escalationHalt : Nat} {flexEsc : Bool}
    (h100 : 100 ≤ multiplier)
    (hacc : amount1Accepted i.oldAmount1 i.newAmount1 multiplier escalationHalt flexEsc) (s : σ) :
    run creditOp pullOp (disputeOld i) s 0 = run creditOp pullOp (disputeNew i) s 0 :=
  dispute_equiv creditOp pullOp hpull0 i (accepted_amount1_ge_old h100 hacc) s

end DisputeEquiv
