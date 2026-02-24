# AquaProof

AquaProof is a Stacks smart contract that tokenizes water quality metrics via decentralized oracles, enabling on-chain purity verification and source authentication. Registered oracles submit cryptographically-anchored water quality reports, which are scored, disputed, and ultimately minted as tradeable quality certificates backed by the AQP fungible token.

---

## Features

- **Decentralized oracle network** — Oracles stake STX to participate and are rewarded or slashed based on report validity.
- **Multi-metric water quality scoring** — Reports incorporate pH, turbidity, TDS, bacteria, and chemical scores into a single weighted purity score (0–1000).
- **On-chain dispute resolution** — Any principal can challenge a report within a 5-day window; staked oracles vote to uphold or invalidate it.
- **Quality certificate NFTs** — Validated reports automatically mint a transferable quality certificate to the source owner.
- **AQP fungible token** — Oracles earn AQP tokens on each report submission; tokens can be transferred or minted for incentive programs.
- **Source certification** — The contract owner can grant timed certifications to water sources that pass verification.
- **Full read-only verification API** — Any consumer can verify the current purity grade and certification status of a source in a single call.

---

## Purity Grading

| Grade      | Score Range |
|------------|-------------|
| EXCELLENT  | 900 – 1000  |
| GOOD       | 700 – 899   |
| ACCEPTABLE | 500 – 699   |
| POOR       | 0 – 499     |

Purity score is a weighted average:

| Metric    | Weight |
|-----------|--------|
| pH        | 20%    |
| Turbidity | 20%    |
| TDS       | 15%    |
| Bacteria  | 30%    |
| Chemical  | 15%    |

---

## Contract Functions

### Oracle Management

#### `register-oracle`
Registers the caller as an oracle by transferring the minimum stake (1 STX) to the contract.

| Parameter | Type | Description |
|-----------|------|-------------|
| — | — | No parameters |

#### `add-oracle-stake`
Adds additional STX stake to an existing oracle account, increasing dispute voting weight.

| Parameter | Type | Description |
|-----------|------|-------------|
| `amount` | `uint` | Amount of uSTX to add |

#### `deregister-oracle`
Withdraws the oracle's full stake and removes them from the registry. Not available to slashed oracles.

| Parameter | Type | Description |
|-----------|------|-------------|
| — | — | No parameters |

---

### Water Source Management

#### `register-water-source`
Registers a new water source on-chain. Returns the assigned source ID.

| Parameter | Type | Description |
|-----------|------|-------------|
| `name` | `string-ascii 64` | Human-readable name of the source |
| `location` | `string-ascii 128` | Physical or geographic location descriptor |
| `source-type` | `string-ascii 32` | Type of source (e.g., "river", "well", "municipal") |

#### `deactivate-source`
Marks a source as inactive, preventing new oracle reports. Callable only by the source owner.

| Parameter | Type | Description |
|-----------|------|-------------|
| `source-id` | `uint` | ID of the water source to deactivate |

#### `certify-source`
Grants a timed certification to a water source. Callable only by the contract owner.

| Parameter | Type | Description |
|-----------|------|-------------|
| `source-id` | `uint` | ID of the water source to certify |
| `validity-blocks` | `uint` | Number of blocks the certification remains valid |

---

### Oracle Reporting

#### `submit-quality-report`
Submits a water quality report for a registered active source. Computes individual metric scores and a weighted purity score, mints 100 AQP to the oracle, and updates the source's rolling average. Subject to a per-oracle cooldown of 144 blocks (~1 day).

| Parameter | Type | Description |
|-----------|------|-------------|
| `source-id` | `uint` | Target water source ID |
| `ph-value` | `uint` | pH multiplied by 100 (e.g., 700 = pH 7.00) |
| `turbidity-ntu` | `uint` | Turbidity in NTU multiplied by 100 |
| `tds-ppm` | `uint` | Total dissolved solids in PPM multiplied by 100 |
| `bacteria-score` | `uint` | Direct bacteria safety score (0–1000) |
| `chemical-score` | `uint` | Direct chemical safety score (0–1000) |
| `ipfs-hash` | `string-ascii 64` | IPFS CID of the raw sensor data or lab report |
| `notes` | `string-ascii 256` | Optional freeform notes |

#### `validate-report`
Marks a report as validated and mints a quality certificate NFT to the source owner. Callable by the contract owner or any oracle with a reputation score of 750 or higher.

| Parameter | Type | Description |
|-----------|------|-------------|
| `report-id` | `uint` | ID of the report to validate |

---

### Dispute Mechanism

#### `open-dispute`
Opens a dispute against a report within 720 blocks (~5 days) of submission. Each report may have at most one active dispute.

| Parameter | Type | Description |
|-----------|------|-------------|
| `report-id` | `uint` | ID of the report being challenged |
| `reason` | `string-ascii 256` | Description of the grounds for the dispute |

#### `vote-on-dispute`
Casts a weighted vote on an open dispute. Weight is proportional to the oracle's staked amount relative to the minimum stake. Each oracle may vote once per dispute.

| Parameter | Type | Description |
|-----------|------|-------------|
| `dispute-id` | `uint` | ID of the dispute to vote on |
| `vote-valid` | `bool` | `true` to uphold the report, `false` to invalidate it |

#### `resolve-dispute`
Finalizes a dispute after the voting window closes. If the report is upheld, the reporting oracle gains 20 reputation points. If invalidated, 20% of the oracle's stake is slashed and transferred to the challenger, and the oracle's reputation is reduced.

| Parameter | Type | Description |
|-----------|------|-------------|
| `dispute-id` | `uint` | ID of the dispute to resolve |

---

### AQP Token

#### `transfer-aqp`
Transfers AQP tokens from the caller to a recipient.

| Parameter | Type | Description |
|-----------|------|-------------|
| `amount` | `uint` | Number of AQP tokens to transfer |
| `recipient` | `principal` | Destination principal |

#### `mint-aqp`
Mints new AQP tokens to a specified recipient. Callable only by the contract owner.

| Parameter | Type | Description |
|-----------|------|-------------|
| `amount` | `uint` | Number of AQP tokens to mint |
| `recipient` | `principal` | Recipient of the minted tokens |

---

### Certificate Management

#### `transfer-certificate`
Transfers a quality certificate NFT to another principal. Callable only by the current certificate owner.

| Parameter | Type | Description |
|-----------|------|-------------|
| `token-id` | `uint` | ID of the certificate to transfer |
| `recipient` | `principal` | Destination principal |

---

### Read-Only Functions

| Function | Parameters | Returns |
|----------|------------|---------|
| `get-water-source` | `source-id: uint` | Full source record or `none` |
| `get-quality-report` | `report-id: uint` | Full report record or `none` |
| `get-oracle-info` | `oracle: principal` | Oracle record or `none` |
| `get-dispute` | `dispute-id: uint` | Dispute record or `none` |
| `get-certificate` | `token-id: uint` | Certificate record or `none` |
| `get-certificate-owner` | `token-id: uint` | Owner record or `none` |
| `get-aqp-balance` | `who: principal` | AQP token balance |
| `get-aqp-total-supply` | — | Total AQP supply |
| `get-purity-grade` | `score: uint` | Grade string |
| `get-total-reports` | — | Total report count |
| `get-next-source-id` | — | Next source ID |
| `is-source-certified` | `source-id: uint` | `true` if certified and not expired |
| `is-oracle-active` | `oracle: principal` | `true` if registered and not slashed |
| `get-owner-source-count` | `owner: principal` | Number of sources owned |
| `get-owner-source-at` | `owner: principal`, `index: uint` | Source ID at index |
| `get-owner-certificate-count` | `owner: principal` | Number of certificates held |
| `get-owner-certificate-at` | `owner: principal`, `index: uint` | Certificate token ID at index |
| `verify-water-quality` | `source-id: uint` | `{ verified, score, grade, certified }` |

---

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | ERR-NOT-AUTHORIZED | Caller lacks permission |
| u101 | ERR-ALREADY-REGISTERED | Entity already registered |
| u102 | ERR-SOURCE-NOT-FOUND | Water source does not exist or is inactive |
| u103 | ERR-ORACLE-NOT-FOUND | Oracle not registered |
| u104 | ERR-ALREADY-ORACLE | Caller is already an oracle |
| u105 | ERR-INVALID-METRIC | Metric value out of allowed range |
| u106 | ERR-REPORT-NOT-FOUND | Report does not exist |
| u107 | ERR-INSUFFICIENT-STAKE | Stake below minimum threshold |
| u108 | ERR-ALREADY-VOTED | Oracle has already voted on this dispute |
| u109 | ERR-VOTE-CLOSED | Dispute window is closed |
| u110 | ERR-TOKEN-NOT-FOUND | Certificate token does not exist |
| u111 | ERR-TRANSFER-FAILED | Token transfer failed |
| u112 | ERR-INVALID-PARAMS | One or more parameters are invalid |
| u113 | ERR-COOLDOWN-ACTIVE | Oracle must wait before submitting another report |
| u114 | ERR-DISPUTE-NOT-FOUND | Dispute does not exist |
| u115 | ERR-ORACLE-SLASHED | Oracle is slashed and cannot perform this action |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.x or later
- [Node.js](https://nodejs.org/) 18+ (optional, for testing scripts)
- A Stacks wallet and testnet STX (for testnet deployment)

### Setup

Clone the repository and install Clarinet if you have not already:

```bash
git clone https://github.com/your-org/aquaproof.git
cd aquaproof
```

Install Clarinet via Homebrew (macOS/Linux):

```bash
brew install clarinet
```

Or via the installer script:

```bash
curl -L https://github.com/hirosystems/clarinet/releases/latest/download/clarinet-linux-x64.tar.gz | tar xz
sudo mv clarinet /usr/local/bin
```

Verify the installation:

```bash
clarinet --version
```

### Project Initialization

If starting from scratch, initialize a Clarinet project and add the contract:

```bash
clarinet new aquaproof
cd aquaproof
clarinet contract new aquaproof
```

Copy the contract source into `contracts/aquaproof.clar`.

---

## Testing

Run the Clarinet console for interactive testing:

```bash
clarinet console
```

Run the full test suite:

```bash
clarinet test
```

Check the contract for syntax and type errors:

```bash
clarinet check
```

---

## Deployment

### Testnet

1. Configure your deployer wallet in `settings/Testnet.toml` with a funded testnet STX address.

2. Deploy to the Stacks testnet:

```bash
clarinet deployments apply --testnet
```

3. Confirm the deployment transaction in the [Stacks Explorer](https://explorer.hiro.so/?chain=testnet).

### Mainnet

1. Ensure your deployer wallet in `settings/Mainnet.toml` holds sufficient STX to cover the contract deployment fee.

2. Generate the deployment plan:

```bash
clarinet deployments generate --mainnet
```

3. Review the generated plan in `deployments/default.mainnet-plan.yaml`.

4. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

5. Confirm the deployment transaction in the [Stacks Explorer](https://explorer.hiro.so/).

---

## Usage Example

The following shows a typical end-to-end flow using the Clarinet console or a Stacks.js client.

**1. Register as an oracle (stake 1 STX)**
```clarity
(contract-call? .aquaproof register-oracle)
```

**2. Register a water source**
```clarity
(contract-call? .aquaproof register-water-source
  "River Alpha" "44.4268° N, 26.1025° E" "river")
```

**3. Submit a quality report**
```clarity
(contract-call? .aquaproof submit-quality-report
  u1          ;; source-id
  u720        ;; pH 7.20
  u500        ;; 5.00 NTU
  u15000      ;; 150.00 PPM
  u950        ;; bacteria score
  u880        ;; chemical score
  "QmXyz..."  ;; IPFS hash
  "Collected at 06:00 UTC")
```

**4. Verify water quality for a source**
```clarity
(contract-call? .aquaproof verify-water-quality u1)
```

---

## License

MIT