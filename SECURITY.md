# Security Considerations

## Threat Model

The DAO contract handles treasury ETH transfers and governance decisions. Primary threats:

- malicious proposal execution
- rushed governance capture
- access-control abuse
- delegation manipulation
- transfer/reentrancy risks

## Mitigations Implemented

### 1. Reentrancy and ETH Transfer Safety

- `execute()` is protected with `ReentrancyGuard`.
- State updates and bucket accounting occur before external transfer call.
- Transfer failure reverts with `TransferFailed()`.

### 2. Governance Delay and Emergency Controls

- All successful proposals must be queued before execution.
- Type-based timelocks prevent immediate execution.
- Grace period enforces bounded execution windows.
- Guardian can cancel queued proposals before execution.

### 3. Access Control Separation

- `EXECUTOR_ROLE` required for execution.
- `GUARDIAN_ROLE` required for cancel and pause actions.
- `PROPOSER_ROLE` gated by minimum weighted power threshold.

### 4. Anti-Plutocracy Weighting

- Voting power is `sqrt(stakeWei)` to reduce linear whale dominance.
- Quorum and approval checks are required before queueing.

### 5. Delegation Safety

- Delegation loops are rejected.
- Delegators that have delegated cannot cast direct votes.
- Delegated power is included in delegate voting and excluded when delegator has already voted.

### 6. Spam and Griefing Resistance

- Minimum proposer threshold required.
- Active proposal count per proposer is capped.
- Bucket allocation checks prevent over-allocation per category.

## Residual Risks and Improvement Paths

- Sybil splitting of stake can still distribute influence across many addresses.
- Admin role is powerful; production setups should route role changes through timelocked governance.
- Consider on-chain checkpoints for historical power snapshots to harden against rapid stake changes.
- Consider integrating formal audits and static analysis before mainnet deployment.
# Security Considerations

## Threat Model

- Malicious proposer attempts rapid drain of treasury
- Whale governance capture via oversized stake
- Governance attack through immediate execution
- Role abuse on critical operations
- Delegation loops and vote accounting manipulation

## Mitigations

- **Weighted voting:** `sqrt(stakeWei)` reduces linear whale dominance.
- **Timelock:** approved proposals require delay before execution.
- **Grace period:** prevents indefinite queue abuse.
- **Guardian cancel:** queued malicious proposals can be stopped.
- **Role separation:** executor and guardian powers are explicitly role-gated.
- **Pausable emergency mode:** halts sensitive paths during incidents.
- **Reentrancy protection:** `execute()` protected and follows CEI.
- **Validation checks:** proposal amount cap by bucket, vote uniqueness, active window checks.

## Operational Recommendations

- Put `DEFAULT_ADMIN_ROLE` behind multisig or governance timelock.
- Monitor indexed events via subgraph/indexer for anomaly detection.
- Add formal fuzzing and invariant tests before mainnet deployment.
- Periodically review role holders and revoke stale privileges.
