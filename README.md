## Core idea
- Exchange plastic waste deposits for digital credits at a configurable rate.
- Credits represent proof of collection and can be redeemed for off-chain benefits.
- Transparent on-chain records for deposits and redemptions.

## Roles
- Collector: Registers, deposits waste, receives credits, transfers, and requests redemption.
- Admin: Bootsraps ownership, sets rate/limits, pauses/unpauses, approves/denies redemptions.

## Key mechanics
- Conversion: credits = (grams * rate-per-kg) / 1000.
- Mint: On deposit, credits are minted to the collector and added to total supply.
- Transfer: Peer-to-peer transfer of credits.
- Redemption: Moves credits to escrow. If approved, they are burned; if denied/canceled, they are refunded.
- Pause: Admin can pause actions that mutate balances (deposit, transfer, redeem).

## Data model (high level)
- balances: principal -> uint (credit balance)
- collectors: principal -> { name, region, joined-at }
- deposits: id -> { who, waste-type, grams, credits, note }
- redemptions: id -> { who, amount, status, note }
- vars: owner (option principal), paused (bool), rate-per-kg (uint), min-deposit-grams (uint), total-supply (uint), total-escrowed (uint), next ids

Status codes: pending=0, approved=1, rejected=2, canceled=3.

Waste types (codes): PET=1, HDPE=2, PVC=3, LDPE=4, PP=5, PS=6, OTHER=7.

## Admin bootstrap
- Call `bootstrap-owner` once to set the contract owner to the caller.

## Developer quickstart
1. Create project (done): `clarinet new plasticfi`
2. Create contract scaffold (done later): `clarinet contract new plastic-bank`
3. Implement contract at `contracts/plastic-bank.clar`.
4. Check syntax: `clarinet check`

## Building and checking
- Install Clarinet: https://docs.hiro.so/clarinet
- From the project root:
  - `clarinet check`

## Assumptions and notes
- No cross-contract calls or traits are used.
- No price oracles or external I/O; redemption is an off-chain process initiated on-chain and finalized by admin decision.
- Timestamps are not required for correctness; IDs provide ordering.
- This is a minimal MVP focusing on core flows and auditability.
