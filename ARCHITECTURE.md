# Architecture

## Modules

- `DAOGovernance`: orchestrates proposal lifecycle, vote recording, delegation, queue/execute/cancel.
- `Treasury`: stores bucket configs and tracks spending by proposal type.
- `Timelock`: reusable checks for ETA and grace period expiration.
- `VotingPowerCalculator`: square-root weighting strategy.
- `DAOAccessControl`: role constants and role infrastructure.

## Data Flow

1. Member deposits ETH.
2. Contract updates member stake and weighted power (`sqrt(stakeWei)`).
3. Proposer creates proposal with type, recipient, and amount.
4. Voting opens after delay.
5. Voters or delegates cast votes.
6. Proposal success requires quorum + approval threshold.
7. Successful proposal is queued with type-specific timelock.
8. Executor executes after timelock and before grace-period expiry.

## State Machine

- `Pending`: before `startTime`
- `Active`: between `startTime` and `endTime`
- `Defeated`: failed quorum, approval threshold, tie, or zero participation
- `Succeeded`: passed and waiting to be queued
- `Queued`: queued and waiting for ETA
- `Executed`: transferred
- `Canceled`: guardian canceled while queued
- `Expired`: queued but execution window closed

## Eventing

Critical lifecycle functions emit indexed events for off-chain indexing and dashboards:

- `ProposalCreated`
- `VoteCast`
- `DelegationChanged`
- `ProposalQueued`
- `ProposalExecuted`
- `ProposalCanceled`
- `FundsTransferred`
