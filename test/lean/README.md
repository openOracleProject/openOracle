# Lean proof for the `dispute()` merge

`DisputeEquiv.lean` proves that commit `edcd2e1` ("Merge the two mirrored swap branches in
dispute()") did not change what `dispute()` does. The commit changed only the payout block
of `dispute()` and added `_fundNet`; the rest of the contract is identical to `90d36a9`
(`git diff 90d36a9 edcd2e1`). The file models that block at both commits and proves them
equal.

## What is proven

`dispute_equiv_of_accepted`: for every input to the block, every starting state and every
behaviour of the two operations the block uses, the old and new blocks either both revert,
or end in the same state with the same amount of ETH owed.

- **The two operations:** each block is written as the list of its effects, in order.
  `credit` is `tokenHolder[who][token] += amount`, and `pull` is
  `_tryInternalBalanceFull(who, token, amount, tib)`. Both are kept abstract: they may
  change any state, call the token, re-enter the oracle or revert.
- **Covered by that:** paying from internal balances and allowances, ETH as either token,
  any token, and re-entry from a token, because all of it happens inside these two
  operations, in the same order in both versions.
- **Fact used about `pull`:** with amount 0 it returns 0 and changes nothing. That is the
  first line of `_tryInternalBalanceFull`. The new code sometimes pulls 0 where the old code
  skipped the call.
- **Fact used about the inputs:** the new token1 amount is never below the old one.
  `accepted_amount1_ge_old` proves this from the escalation checks earlier in `dispute()`
  and `report()`'s rule that the multiplier is at least 100.
- **Every input:** all amounts, fees, swap directions, self or normal disputes, funding
  flags, fee settings and earlier disputes on the same report.

Two checks back this up. The proof uses only Lean's standard axioms (`propext`,
`Classical.choice`, `Quot.sound`) and leaves no step open (`sorry`). It also fails for both
bugs planted in the Halmos runs (see `test/halmos/README.md`).

## What it relies on

- **The hand-written model:** the two blocks are copied from Solidity by hand. Compare
  `disputeOld`, `disputeNew` and `fundNet` with the Solidity, line by line, using
  `git diff 90d36a9 edcd2e1 -- src/OpenOracleSlim.sol`. This is the main thing to review.
- **Numbers:** they are modelled as natural numbers without overflow. In Solidity they are
  `uint256` built from `uint128` amounts and `uint24` percentages, so no sum or product in
  the block can overflow. The one subtraction not guarded by a comparison is modelled with
  its revert.
- **The compiler:** unlike Halmos, the proof is about the source, not the compiled code.
- **Gas:** not modelled. The new block uses slightly different gas, up to 170 more per
  dispute, so a transaction sent with just enough gas for one version could run out in the
  other.
- **Events:** not modelled. The event is emitted after the block, from data the block
  doesn't change.

## Running it

Install Lean with [elan](https://github.com/leanprover/elan), then:

```sh
cd test/lean && lean DisputeEquiv.lean
```

No output means every theorem checked. It takes about two seconds. `lean-toolchain` pins
Lean 4.36.0, which elan installs on first use. The file needs only Lean's core library, not
Mathlib.

## How it relates to the Halmos proofs

The two cover each other's gaps:

- **Halmos** (`test/halmos`) checks the compiled bytecode, so it doesn't depend on a
  hand-written model. But it only finished for some inputs, and paying from an existing
  internal balance stayed unproven.
- **Lean** covers every input and every behaviour of the token and balance operations,
  including that gap. But it relies on the model matching the Solidity.
