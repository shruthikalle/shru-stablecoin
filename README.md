# SHRU — Decentralized Stablecoin

A decentralized, algorithmic stablecoin pegged to $1 USD, backed by exogenous crypto collateral. Built with Foundry and inspired by MakerDAO's DAI.

## Overview

SHRU maintains its $1 peg through overcollateralization and on-chain liquidations — no banks, no governance, no trust required.

| Property | Value |
|---|---|
| Peg | $1.00 USD |
| Collateral | Exogenous (WETH, WBTC) |
| Collateral Ratio | 200% minimum |
| Minting | Algorithmic |
| Price Feeds | Chainlink |

## How It Works

1. **Deposit collateral** — lock WETH or WBTC into the protocol
2. **Mint SHRU** — borrow up to 50% of your collateral's USD value
3. **Maintain health factor** — if your collateral drops in value, you risk liquidation
4. **Redeem** — burn SHRU to get your collateral back

```
User deposits $200 WETH
         ↓
Can mint up to $100 SHRU (200% collateral ratio)
         ↓
ETH price drops → collateral worth < threshold → liquidated
         ↓
SHRU stays at $1 because always overcollateralized
```

## Contracts

| Contract | Description |
|---|---|
| `DecentralizedStableCoin.sol` | ERC20 token — the SHRU stablecoin itself |
| `DSCEngine.sol` | Core logic — deposit, mint, redeem, liquidate, health factor |

## Getting Started

### Prerequisites

- [Foundry](https://getfoundry.sh/)
- [Git](https://git-scm.com/)

### Install

```bash
git clone https://github.com/shruthikalle/shru-stablecoin
cd shru-stablecoin
forge install
```

### Build

```bash
forge build
```

### Test

```bash
forge test
```

### Deploy (Sepolia)

Create a `.env` file:
```
PRIVATE_KEY=your_private_key
SEPOLIA_RPC_URL=your_rpc_url
```

Then run:
```bash
forge script script/DeployShru.s.sol --rpc-url $SEPOLIA_RPC_URL --broadcast
```

## Tech Stack

- [Foundry](https://getfoundry.sh/) — smart contract development framework
- [OpenZeppelin](https://openzeppelin.com/) — ERC20, Ownable, ReentrancyGuard
- [Chainlink](https://chain.link/) — decentralized price feeds

## Author

Srishruthik Alle
