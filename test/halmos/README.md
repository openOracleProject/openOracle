# Halmos equivalence proofs for `dispute()`

These tests check that commit `edcd2e1` ("Merge the two mirrored swap branches in
dispute()") did not change what `dispute()` does. `OpenOracleOld.sol` is a frozen copy of
`src/OpenOracleSlim.sol` from the commit before it, `90d36a9`. `DisputeEquiv.t.sol` deploys
both versions side by side, makes the same report on each, sends both the same dispute,
and requires:

- the same success or revert, and the same return or revert data
- the same stored state hash (`oracleGame`)
- the same internal balances (`tokenHolder`) for the reporter, the disputer and the
  protocol fee recipient, for both tokens
- the same amount of each token pulled from the disputer, and the same oracle token balances

[Halmos](https://github.com/a16z/halmos) runs each `prove_` function with symbolic inputs,
so a pass covers every possible value of those inputs, not a sample.

## Results

Halmos 0.3.3 with its default solver (Yices), `--loop 100 --solver-timeout-assertion 5m`,
on the deployment compiler settings (via-IR, 190 optimizer runs, Cancun). The runs used a
scratch copy of the repo with the same sources; `prove_fund_n00` was then rerun here with the
`halmos` profile and passed again.

| Case | Symbolic inputs | Planted bug found | Result |
|---|---|---|---|
| `prove_fund_n00` | both report amounts, new token2 amount, both fees | 3.7 s | **Proven**: 1,950 paths, 197 s |
| `prove_fund_n01`, `_n10`, `_n11` | same | about 4 s each | **Proven**: about 1,940 paths, 197 s each |
| `prove_fund_s00`, `_s01`, `_s10`, `_s11` | same | about 102 s each | **Proven**: about 2,620 paths, 960 s each |
| `prove_escalation` | all four amounts, both fees, multiplier, escalation halt | 4.3 s | **Proven**: 8,082 paths, 644 s; 9 checks undecided by Yices, all settled by Bitwuzla |
| `prove_bal_n00` | funding inputs plus both starting internal balances | 3.6 s | Not proven: 7,957 paths, 60 checks undecided |
| `prove_bal_n01` | same | 4.2 s | Not proven: 11,565 paths, 66 checks undecided |
| `prove_bal_n10` | same | 4.1 s | Not proven: 10,693 paths, 66 checks undecided |
| `prove_bal_n11`, `prove_bal_s00` to `_s11` | same | `n11` in 4.0 s | Not run to the end |

In the case names, `n` is a normal dispute and `s` a self-dispute. The two digits are the
funding flags for token1 and token2, with `1` meaning "try internal balance first".

- **Funding cases:** multiplier 110%, no escalation halt, and the disputer starts with no
  internal balance. So with a flag set, the code tries the internal balance and falls back
  to the wallet.
- **Escalation case:** normal dispute paid from the wallet. Bitwuzla 0.11.1 answered `unsat`
  ("no difference possible") on all 9 undecided checks, each in 12 to 158 s.
- **Balances cases:** every check that got an answer said "no difference possible", but
  60 to 66 checks per case stayed undecided after 5 minutes. Bitwuzla, given a total of
  1 hour per case and 25 minutes per check, settled 21 of the ones it tried and gave no
  answer on 13. The rest were never tried.

### Planted-bug controls

Before each clean run, the same case ran with a bug planted in the new version and
`--early-exit`. A pass on the clean code only counts if Halmos found the planted bug first.

| Dispute kind | Planted bug in `src/OpenOracleSlim.sol` |
|---|---|
| Normal | `tokenHolder[previousReporter][tokenIn] += 2 * oldIn + fee;` → `+= 2 * oldIn;` (the previous reporter loses the fee) |
| Self | `_fundNet(disputer, tokenIn, newIn + protocolFee, oldIn, tibIn)` → `_fundNet(disputer, tokenIn, newIn, oldIn, tibIn)` (the protocol fee is no longer paid for) |

The normal-dispute bug can't show up in a self-dispute, which pays no fee to the previous
reporter. That's why self-disputes need their own planted bug.

## What the proofs do not cover

- **Paying from an existing internal balance.** That is the balances cases, which are not
  proven.
- **Self-disputes with a multiplier other than 110% or an escalation halt.**
- **ETH as one of the tokens.** Both tokens are the simple ERC20 in the test file.
- **Flags other than `FLAG_TIME_TYPE`,** and timing boundaries (all zero, so unchecked).
- **Emitted events.**
- **Any dispute after the first** on a report.
- **Hash collisions.** Halmos assumes two different inputs never produce the same keccak
  hash.

The Lean proof in `test/lean` covers the internal balances, self-disputes, ETH, other flags
and later disputes for the changed block. It works on a hand-written model of the Solidity
rather than the compiled code, and leaves out events. See its README.

The tests compare `OpenOracleOld` against whatever `src/OpenOracleSlim.sol` is now. Once
`dispute()` changes on purpose, these cases are expected to fail.

## Running them

Install Halmos in its own Python environment, for example
`python3 -m venv .venv && .venv/bin/pip install halmos==0.3.3`. Then, from the repo root:

```sh
FOUNDRY_PROFILE=halmos halmos --forge-build-out cache/halmos/out \
  --contract DisputeEquivTest --function prove_fund_n00 \
  --loop 100 --solver-timeout-assertion 5m --statistics
```

- **Profile:** the `halmos` profile in `foundry.toml` builds only `src` and `test/halmos`,
  into `cache/halmos/out`. Halmos always runs its own `forge build`, and the full project
  takes much longer to build.
- **Selecting cases:** `--function` is a prefix, so `--function prove_fund` runs all eight
  funding cases one after another.
- **Controls:** to repeat one, apply the planted bug to `src/OpenOracleSlim.sol`, rerun the
  case with `--early-exit`, expect `[FAIL]` with a counterexample, then revert the change.
- **Undecided checks:** when a run ends in `[TIMEOUT]`, Halmos saves the undecided checks as
  `.smt2` files in `$TMPDIR/<test>-<random>-timeout`. Run each one through Bitwuzla
  (`bitwuzla file.smt2`). `unsat` means no difference is possible on that path, and `sat`
  would need a closer look.
- **Memory:** run each case under a memory cap. On Linux, prefix the command with
  `systemd-run --user --scope -p MemoryMax=22G -p MemorySwapMax=0`. The same harness under
  hevm (below) ran past 22 GB.

The `test_` and `testFuzz_` functions are ordinary forge tests of the harness itself. They
run with the normal suite, for example
`FOUNDRY_PROFILE=quick forge test --match-path "test/halmos/**"`.

## What did not work

- **hevm 0.58.0** (with Bitwuzla as its solver) found no result in any setup. Comparing the
  two compiled contracts directly with `hevm equivalence` ran out of memory at 13 GB, then
  hit a 16 GB cap after 14 minutes. `hevm test` on the full 13-input case and on `prove_fund_n00` hit the 22 GB cap
  after 59 and 12 minutes. None of these runs found the planted bug.
- **Halmos on wider cases:** with all 13 inputs symbolic, Halmos didn't find the planted bug
  within 9.5 minutes. With the self-dispute and funding flags symbolic in one case, the clean
  run had no verdict after 30 minutes. Splitting by the true/false inputs, as in the cases
  above, is what made the proofs finish.

## Suggested next steps

- **Balances cases with fixed fees:** the undecided checks contain dozens of multiplications
  where both numbers are unknown, such as an amount times a fee rate. The funding cases
  already prove the fee math for every fee. Rerunning the balances cases with the fees fixed
  to a few settings, for example none, 0.3% and 0.1%, and 100% combined, leaves only
  multiplications by fixed numbers, which solvers handle far better.
- **Self-disputes with escalation:** the escalation case with `self = true`, split the same way.
