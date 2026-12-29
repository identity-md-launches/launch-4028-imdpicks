# IMDPICKS

[IMDPICKS](src/IMDPICKS.sol) is a fixed-supply ERC-20 for Ethereum mainnet. Its constructor mints the entire supply once to the immediate deployer (`msg.sender`). The token has no owner, upgrade mechanism, additional minting, public burn, transfer tax, pause or blocklist.

## Deployment parameters

| Parameter | Value |
| --- | --- |
| Chain | Ethereum, chain ID 1 |
| Solidity contract | `src/IMDPICKS.sol:IMDPICKS` |
| Constructor arguments | None (`[]`) |
| ETH sent on creation | 0 |
| Name and symbol | `IMDPICKS` |
| Decimals | 18 |
| Supply | 1,000,000,000 IMDPICKS |
| Total supply in base units | `1000000000000000000000000000` |

The launch assumes `ProjectFactory.launchCustom` creates the token directly. Deploying through a different account or intermediary gives that address the entire supply. The constructor makes no external calls. It emits one `Transfer` from the zero address to the deployer.

## Launch responsibilities

The launch operator prepares the manifest, arranges independent review and deploys the approved bytecode through the factory. The factory handles all allocations after construction.

| Destination | Allocation |
| --- | --- |
| Swarm Merkle distributor | 10% (100,000,000 IMDPICKS) |
| Uniswap v4 pool | 80% budget (800,000,000 IMDPICKS) |
| Remainder to `0xfa04f15c8c5b9c8d6b80c968dc0523365c623db3` | 10% (100,000,000 IMDPICKS) before any liquidity rounding |

The pool pairs IMDPICKS with IMD (`0xd34a99bc0f67ae1bbd63c660e6d0b0dd03e263b7`). The launch uses a pool fee of 12,500 (1.25%), tick spacing 60 and an opening market cap of 11,999 IMD. The deployer derives the opening price. These settings belong to the launch infrastructure. The token transfers the full requested amount between all valid accounts.

## After launch

The operator should verify the deployed source and bytecode, check metadata and total supply, then reconcile the mint and distribution events against the launch parameters. The token requires no initialization or ongoing administration. There is no recovery function for tokens sent to the token contract itself.

Holders control their balances and approvals. Use limited allowances and revoke unused approvals. An approval of `type(uint256).max` stays in force until replaced or revoked. When changing a nonzero allowance, confirm its revocation before granting the new amount and check for intervening spending.

## Build and test

With Foundry and Solidity 0.8.26 installed, run from the repository root. The build targets Cancun with 200 optimizer runs and `bytecode_hash = "none"`. The required [OpenZeppelin Contracts v5.4.0](https://github.com/OpenZeppelin/openzeppelin-contracts/tree/v5.4.0) sources and [MIT license](lib/openzeppelin-contracts/LICENSE) are included under `lib/` for offline use.

```sh
forge fmt --check
forge build
FOUNDRY_FUZZ_SEED=0x8125da4f583c8d7718ffc0cfdeb097afcfdcfae7edc6dcde7bf09c3595bb30de forge test
```

[The tests](test/IMDPICKS.t.sol) check the CREATE2 mint event, supply, exact transfers, allowances, rejection of invalid operations and rollback on failure. The fuzz test checks balances, approvals and supply across delegated transfers. Local launch tests simulate the token movements. The launch verifier separately exercises pool initialization, seeding and swaps against the actual pool manager implementation.
