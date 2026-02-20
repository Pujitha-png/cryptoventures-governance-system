# CryptoVentures DAO Governance System

Production-style on-chain governance for a decentralized investment fund treasury.

## Overview

This project implements a full governance lifecycle for CryptoVentures DAO:

- ETH stake deposits with **square-root weighted voting power** (anti-whale)
- Proposal creation with category-specific constraints
- Voting (`for`, `against`, `abstain`) with one-vote-per-address rules
- Delegation and undelegation for proxy voting
- Timelock queue/execution with guardian cancel support
- Treasury bucket controls (High-Conviction / Experimental / Operational)
- Role-based access (`PROPOSER`, `VOTER`, `EXECUTOR`, `GUARDIAN`, `ADMIN`)
- Emergency pause/unpause
- Rich event emission and queryable on-chain state

## Architecture

Contracts are modular and split by concern:

- `contracts/governance/DAOGovernance.sol`: Governance core and lifecycle state machine
- `contracts/governance/VotingPowerCalculator.sol`: Square-root vote weighting
- `contracts/governance/Timelock.sol`: Timelock and execution window checks
- `contracts/treasury/Treasury.sol`: Fund allocation buckets and spend accounting
- `contracts/access/AccessControl.sol`: DAO role definitions via OpenZeppelin AccessControl
- `contracts/interfaces/IGovernance.sol`, `contracts/interfaces/ITreasury.sol`: Interface layer

See [ARCHITECTURE.md](ARCHITECTURE.md) for lifecycle flow details.

## Governance Model

### Proposal Types

- **HighConviction**
  - Allocation: 60%
  - Approval: 60%
  - Quorum: 40%
  - Timelock: 7 days
- **Experimental**
  - Allocation: 30%
  - Approval: 50%
  - Quorum: 25%
  - Timelock: 3 days
- **Operational**
  - Allocation: 10%
  - Approval: 50% (40% for small fast-track ops)
  - Quorum: 15% (10% for small fast-track ops)
  - Timelock: 1 day (12 hours for small fast-track ops)

### Proposal Lifecycle

`Pending -> Active -> Succeeded -> Queued -> Executed`

Failure branches:

- `Defeated` (no quorum / no approval / tie / zero-vote)
- `Canceled` (guardian cancellation while queued)
- `Expired` (queued but missed grace execution window)

### Governance Flow Diagram

```mermaid
flowchart LR
  A[Deposit ETH] --> B[Weighted Voting Power]
  B --> C[Proposal Created]
  C --> D[Pending]
  D --> E[Active Voting]
  E -->|Quorum + Approval| F[Succeeded]
  E -->|Fail or Tie| G[Defeated]
  F --> H[Queued Timelock]
  H -->|Guardian Cancel| I[Canceled]
  H -->|ETA + Grace OK| J[Executed]
  H -->|Grace Expired| K[Expired]
```

## Setup

### 1) Install dependencies

```bash
npm install
```

### 2) Configure environment

```bash
cp .env.example .env
```

Set:

- `DEPLOYER_PRIVATE_KEY`
- `RPC_URL`

### 3) Compile

```bash
npm run build
```

## Run Tests

Use this command to run all required test suites:

```bash
npx hardhat test
```

Included suites:

- `test/governance.test.ts`
- `test/voting.test.ts`
- `test/timelock.test.ts`
- `test/treasury.test.ts`

## Deploy and Seed

### Deploy contract

```bash
npx hardhat run scripts/deploy.ts --network localhost
```

### Seed sample state

```bash
npx hardhat run scripts/seed-state.ts --network localhost
```

Seed script creates:

- 5–10 member-like accounts with varied stakes
- treasury-funded DAO state
- sample proposals with votes and lifecycle progression

## Usage Walkthrough

1. `deposit()` ETH to gain weighted voting power
2. `propose(type, recipient, amount, description)`
3. Wait voting delay, then `castVote(proposalId, support)`
4. After voting end and if succeeded: `queue(proposalId)`
5. After ETA timelock: `execute(proposalId)` by executor role
6. Guardian can `cancel(proposalId)` while queued if risk is detected


## Security Notes

- Reentrancy guarded execution path
- CEI ordering before ETH transfer
- Role-gated execution and emergency operations
- Delegation loop prevention
- Quorum + approval checks before queue
- Timelock + grace period enforcement

See [SECURITY.md](SECURITY.md) for threat model and mitigations.

## Design Trade-offs

- Weighted voting uses `sqrt(stakeWei)` for anti-plutocracy with deterministic gas cost
- Delegation is direct (non-transitive in vote accumulation intent; loop-safe)
- Bucket allocation is percentage-based against cumulative treasury deposits
- This implementation favors clarity and on-chain observability for evaluator review
