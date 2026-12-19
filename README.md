<h1 align="center">Presale Project</h1>

## Introduction

A smart contract developed in Solidity to manage an ERC20 token presale, accepting payments in ETH, USDT, and USDC.

The contract implements a three-phase sale mechanism with configurable prices, cumulative selling limits, and expiration times. Users can purchase tokens during the presale and claim them once it ends.

The purpose of this project is to practice smart contract development, decentralized oracle integration, ERC20 token management, and testing with Foundry on an Arbitrum mainnet fork.

## How it works

The system consists of three main components:

- [`Presale.sol`](./src/Presale.sol): Main contract responsible for managing sale phases, purchases, balances, token claims, and administrative operations.
- [`IAggregator.sol`](./src/interfaces/IAggregator.sol): Interface used to retrieve the ETH/USD price from Chainlink.
- [`MockERC20.sol`](./test/mocks/MockERC20.sol): Mock ERC20 token used as the presale token during testing.

During deployment, the owner deposits all tokens allocated to the presale into the contract through prior approval (`approve`).

When a user makes a purchase, the contract calculates the corresponding token amount, updates the user's internal balance, and transfers the payment directly to the configured funds receiver.

Purchased tokens remain stored in the contract until the presale ends.

### Presale phases

Each phase contains three parameters:

- Cumulative token selling limit.
- Token price in USD, expressed with 6 decimals.
- Phase expiration timestamp.

The following configuration is used during testing:

| Phase | Cumulative limit (GLT) | Price (USD) | Expiration from start |
| ----- | ---------------------: | ----------: | --------------------: |
| 1     |             10,000,000 |      0.0005 |         1,000 seconds |
| 2     |             20,000,000 |      0.0010 |         3,000 seconds |
| 3     |             30,000,000 |      0.0015 |         5,000 seconds |

The total presale duration is 5,000 seconds.

Phase transitions occur when:

- The cumulative token selling limit is reached.
- The active phase reaches its expiration timestamp.

If multiple phases have expired, the contract advances to the corresponding phase before calculating the purchase price.

Purchases exceeding the active phase's selling limit are rejected. Purchases are not automatically distributed across multiple phases.

### System flow

```mermaid
flowchart TD
    O[Owner] -->|Deploy and deposit GLT| P[Presale]
    U[User] -->|Buy tokens| P
    P --> V[Validate purchase]
    V --> PH[Update current phase]
    PH --> M{Payment method}

    M -->|ETH| C[Chainlink ETH/USD]
    M -->|USDT / USDC| N[Normalize decimals]

    C --> T[Calculate GLT amount]
    N --> T

    T --> L[Validate selling limits]
    L --> B[Update user balance]
    B --> F[Transfer payment to funds receiver]

    U -->|Claim after presale| P
    P -->|Transfer purchased GLT| U
```

## Technical docs

The core logic is implemented in [`Presale.sol`](./src/Presale.sol).

### 1. Contract initialization

The constructor receives the complete presale configuration:

- Presale token, USDT, and USDC addresses.
- Funds receiver address.
- ETH/USD price feed address.
- Maximum amount of tokens available for sale.
- Configuration of the three presale phases.
- Presale start and end timestamps.

The contract uses `safeTransferFrom()` to receive the tokens allocated to the presale during deployment.

### 2. Stablecoin purchases

```solidity
function buyWithStableCoin(address tokenUsedToBuy_, uint256 amount_) external;
```

Allows users to purchase presale tokens using USDT or USDC.

The contract retrieves the payment token's decimals and normalizes the payment amount to 18 decimals before calculating the corresponding amount of presale tokens.

| Unit                    | Decimals |
| ----------------------- | -------: |
| USDT / USDC on Arbitrum |        6 |
| Presale token (GLT)     |       18 |
| Phase price             |        6 |

The buyer must approve the contract to spend the payment tokens before making a purchase.

ERC20 transfers are handled through OpenZeppelin's `SafeERC20` library.

### 3. ETH purchases

```solidity
function buyWithEther() external payable;
```

Allows users to purchase tokens by sending ETH through `msg.value`.

The contract retrieves the ETH/USD price, calculates the USD value of the payment, and determines the corresponding token amount based on the active phase price.

The ETH price is retrieved through:

```solidity
function getEtherPrice() public view returns (uint256);
```

Chainlink integration is implemented using `latestRoundData()`, defined in [`IAggregator.sol`](./src/interfaces/IAggregator.sol).

The contract verifies that:

- The oracle price is greater than zero.
- The oracle timestamp is valid.
- The price data is no more than one hour old.

The retrieved price, expressed with 8 decimals, is normalized to 18 decimals.

Reference: [Chainlink Data Feeds](https://docs.chain.link/data-feeds).

### 4. Token claim

```solidity
function claim() external;
```

Allows users to claim purchased tokens only after the presale has ended.

The contract retrieves the user's pending token balance, clears it, and transfers the corresponding tokens. This prevents users from claiming the same purchased tokens multiple times.

### 5. Administrative functions

The following functions are restricted to the contract owner through OpenZeppelin's `Ownable`.

| Function                                   | Description                                                              |
| ------------------------------------------ | ------------------------------------------------------------------------ |
| `blacklist(address)`                       | Prevents a user from making purchases.                                   |
| `removeBlacklist(address)`                 | Restores a user's purchasing permissions.                                |
| `emergencyERC20Withdraw(address, uint256)` | Recovers ERC20 tokens held by the contract, excluding the presale token. |
| `emergencyETHWithdraw()`                   | Recovers ETH held by the contract.                                       |

### 6. State variables and events

The main state variables used to manage the presale are:

| Variable           | Description                                   |
| ------------------ | --------------------------------------------- |
| `totalSold`        | Cumulative amount of tokens sold.             |
| `currentPhase`     | Recorded active phase index (0–2).            |
| `phases`           | Configuration of the three presale phases.    |
| `userTokenBalance` | Purchased tokens pending claim for each user. |
| `isBlacklisted`    | Blacklist status of each user.                |
| `maxSellingAmount` | Maximum amount of tokens available for sale.  |

Every successful purchase emits the following event:

```solidity
event tokenBuy(address user, uint256 amount);
```

## Execution example

### Environment

- Network: Arbitrum One (mainnet fork).
- Chain ID: `42161`.
- Framework: Foundry.
- Presale token: GALLIPAT (GLT).

### Actors

- **Owner:** Deploys, funds, and manages the presale contract.
- **Buyer:** Purchases and claims presale tokens.
- **Funds receiver:** Receives payments directly from buyers.

### Execution steps

Example of a 100 USDT purchase during the first phase:

1. The owner deploys the token and presale contracts, depositing the 30 million GLT allocated to the sale.
2. The buyer authorizes the Presale contract through `approve()`.
3. The buyer calls `buyWithStableCoin()` with an amount of `100 * 1e6`.
4. The contract calculates the corresponding token amount:

   ```text
   Payment:     100 USDT
   Token price: 0.0005 USD
   Tokens:      200,000 GLT
   ```

5. The 100 USDT is transferred to the funds receiver, and 200,000 GLT is recorded in the buyer's internal balance.
6. Once the presale ends, the buyer calls `claim()` and receives the purchased tokens in their wallet.

This scenario can be reproduced through the `testBuyWithStableCoin()` and `testClaim()` tests.

## Testing

Tests are implemented in [`Presale.t.sol`](./test/Presale.t.sol) using Foundry and Forge Standard Library.

The testing environment combines an Arbitrum mainnet fork, existing USDT and USDC contracts, and a mock ERC20 presale token.

Oracle responses are simulated through `vm.mockCall()`, allowing price and timestamp validation without relying on live market conditions.

### Test suite

The project contains 23 tests.

| Category              |  Tests |
| --------------------- | -----: |
| Constructor           |      2 |
| Blacklist             |      1 |
| Stablecoin purchases  |      6 |
| ETH purchases         |      4 |
| Phase changes         |      2 |
| Token claim           |      2 |
| Price oracle          |      3 |
| Emergency withdrawals |      3 |
| **Total**             | **23** |

Run all tests:

```bash
forge test -vv
```

Run a specific test with detailed execution traces:

```bash
forge test --match-test testBuyWithEther -vvvv
```

### Test coverage

Generate the coverage report:

```bash
forge coverage
```

Coverage results for `Presale.sol`:

| Metric     | Coverage | Result |
| ---------- | -------: | -----: |
| Lines      |   98.59% |  70/71 |
| Statements |   98.67% |  74/75 |
| Branches   |   85.37% |  35/41 |
| Functions  |  100.00% |  11/11 |

The test suite covers all contract functions and their main execution scenarios, including successful operations and revert conditions.

## External contracts

The following Arbitrum One contracts are used during testing.

| Contract          | Address                                                                                                                |
| ----------------- | ---------------------------------------------------------------------------------------------------------------------- |
| USDT              | [`0xFd086bC7CD5C481DCC9C85ebE478A1C0b69FCbb9`](https://arbiscan.io/address/0xFd086bC7CD5C481DCC9C85ebE478A1C0b69FCbb9) |
| USDC              | [`0xaf88d065e77c8cC2239327C5EDb3A432268e5831`](https://arbiscan.io/address/0xaf88d065e77c8cC2239327C5EDb3A432268e5831) |
| Chainlink ETH/USD | [`0x639Fe6ab55C921f74e7fac1ee960C0B6293ba612`](https://arbiscan.io/address/0x639Fe6ab55C921f74e7fac1ee960C0B6293ba612) |

The Presale contract and GLT token are deployed locally during test execution.

## Project structure

```text
Presale Project/
├── src/
│   ├── Presale.sol
│   └── interfaces/
│       └── IAggregator.sol
├── test/
│   ├── Presale.t.sol
│   └── mocks/
│       └── MockERC20.sol
├── lib/
│   ├── forge-std/
│   └── openzeppelin-contracts/
├── .env
├── foundry.toml
├── LICENSE
└── README.md
```

## Requirements

- [Solidity 0.8.24](https://docs.soliditylang.org/en/v0.8.24/).
- [Foundry](https://getfoundry.sh/) — version used: 1.8.3.
- [Forge Standard Library](https://github.com/foundry-rs/forge-std).
- [OpenZeppelin Contracts](https://github.com/OpenZeppelin/openzeppelin-contracts).
- [Chainlink Data Feeds](https://docs.chain.link/data-feeds).
- Access to an [Arbitrum](https://arbitrum.io/) RPC endpoint.

## Installation

Install the project dependencies from the root directory:

```bash
forge install
```

### Environment variables

Create a `.env` file containing the Arbitrum RPC endpoint:

```env
ARBITRUM_RPC_URL=https://arb1.arbitrum.io/rpc
```

This endpoint is used to create the mainnet fork through `vm.createSelectFork()` during testing.

### Foundry configuration

Configure [`foundry.toml`](./foundry.toml) as follows:

```toml
[profile.default]
src = "src"
out = "out"
libs = ["lib"]
dynamic_test_linking = false
isolate = false
```

These settings prevent conflicts encountered during testing related to contract deployment and nonce-based address calculation.

The future address of the Presale contract must be calculated before deployment to provide the ERC20 allowance required by its constructor.

## Build

Compile the smart contracts:

```bash
forge build
```

Remove artifacts generated by previous compilations:

```bash
forge clean
```

## Security considerations

The contract implements the following security measures:

- Administrative access control through `Ownable`.
- Safe ERC20 transfers through `SafeERC20`.
- Validation of the active presale period.
- Enforcement of phase-specific selling limits.
- Oracle price and data freshness validation.
- Clearing pending user balances before transferring claimed tokens.
- Protection of presale tokens against administrative withdrawals.

This project is intended for educational purposes only. It has not been audited and is not intended for production use.

## License

This project is licensed under the [MIT License](./LICENSE).
