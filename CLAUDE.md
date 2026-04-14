# CLAUDE.md

Guidance for Claude Code sessions working on **IntentHub** — a TEE-native Agentic Kernel
for the OKX Onchain OS Hackathon.

## Project Overview

**IntentHub** is *Web3's Agentic Kernel*. A user speaks a natural-language intent (e.g.
"swap 0.1 OKB to USDC and stake it in the test vault"); IntentHub parses, simulates in
TEE, risk-scans via `okx-security`, batch-executes via EIP-7702 (with Multicall
fallback) on X Layer, and writes an immutable audit entry to `IntentHubLog` on X Layer.

Four technical pillars:
- **A. Intent Firewall** — TEE simulation + `okx-security` risk scan before signing
- **B. Dynamic Account Upgrade** — EIP-7702 batch tx; fallback to Multicall if unsupported
- **C. High-frequency Intelligence** — reusable x402 V2 sessions (<100ms queries at $0.001)
- **D. Cross-chain Executor** — AggLayer-style route scoring via OKX DEX aggregator

It composes **10+ OKX Onchain OS skills** (installed as symlinks under `.agents/skills`)
into one coherent intent pipeline:

```
okx-agentic-wallet · okx-dex-swap · okx-x402-payment · okx-security
okx-dex-signal · okx-dex-market · okx-onchain-gateway · okx-wallet-portfolio
okx-defi-invest · okx-defi-portfolio · okx-audit-log
```

The **4 project-specific skills** (the product surface) live in `.agents/project-skills/`:

- `intenthub-action` — parse NL intent → simulate → risk-scan → batch-execute + audit
- `intenthub-analyze` — read-only verdict diagnostic (what would happen if I ran this?)
- `intenthub-fund` — open an x402 session or bridge funds cross-chain into X Layer
- `intenthub-monitor` — 24/7 watcher: polls x402 session + auto-executes on trigger

## Commands

```bash
# Install
pnpm install

# Wallet (one-time)
onchainos wallet login <email>
onchainos wallet verify <code>
onchainos wallet status

# Contracts (X Layer, chainId 196)
pnpm contracts:test              # forge test -vvv
pnpm contracts:deploy            # both IntentHubLog + BatchCallDelegate

# Agent runtime
pnpm agent:demo -- scenario=phishing         # scenario 1
pnpm agent:demo -- scenario=gas-save         # scenario 2
pnpm agent:demo -- scenario=x402-cross       # scenario 3
pnpm agent:monitor                           # 24/7 loop + SSE API on :7777
pnpm agent:mock-x402                         # start the x402 session mock server on :4402

# Frontend
pnpm dev                                     # Next.js dashboard at :3000
pnpm typecheck
```

## Architecture

```
src/ (Next.js dashboard)           agent/ (Node.js runtime)          contracts/ (X Layer)
  ├─ app/firewall/*  ◀──SSE──      ├─ firewall/                       ├─ src/IntentHubLog.sol
  ├─ app/positions/* ◀──REST─      │   planner · simulator            ├─ src/BatchCallDelegate.sol
  ├─ app/audit/*     ◀──read─      │   risk-scan · verdict            ├─ test/*.t.sol
  ├─ hooks/use-*                   ├─ eip7702/                        └─ script/Deploy*.s.sol
  └─ providers/web3-provider.tsx   │   pectra-probe · authorize
                                   │   batch-executor · gas-compare
                                   ├─ x402/
                                   │   session-client · query
                                   │   mock-server (:4402)
                                   ├─ crosschain/
                                   │   quote · scorer · router
                                   ├─ monitor/loop · trigger
                                   ├─ api/server (:7777)
                                   └─ lib/okx-cli · logger · viem-clients

               ┌────────── 10+ OKX skills ──────────┐
               │  .agents/skills/okx-*               │
               │  .agents/project-skills/intenthub-* │
               └─────────────────────────────────────┘
```

## Data Flow

```
User NL  → Claude harness → intenthub-action skill
                             ↓
                            POST /intent {kind, steps}
                             ↓
                            planner → Call[] with on-chain encodings
                             ↓
                            simulator (viem eth_call stateOverride)
                             ↓
                            risk-scan (okx-security tx-scan)
                             ↓
                            verdict (APPROVED / REJECTED / WARN)
                             ↓
                   ┌─────────┴─────────┐
                   │ APPROVED          │ REJECTED
                   ↓                   ↓
            batch-executor         (no exec)
           (7702 or Multicall)        ↓
                   ↓              IntentHubLog.logIntent(REJECTED)
             inner TEE calls             ↓
                   ↓                  SSE event → dashboard
              IntentHubLog.logIntent(EXECUTED)
             + IntentHubLog.logDelegation(mode=7702|Multicall)
                   ↓
             SSE event → dashboard
```

## Key Files (read these first when onboarding)

- `agent/index.ts` — entry point (monitor / demo / execute-once modes)
- `agent/lib/okx-cli.ts` — the ONE place every `onchainos` invocation goes through
- `agent/firewall/planner.ts` — IntentJSON → `Call[]`
- `agent/firewall/simulator.ts` — viem `publicClient.call({ stateOverride })`
- `agent/firewall/verdict.ts` — decision table (block/warn/safe × sim pass/revert)
- `agent/eip7702/batch-executor.ts` — the dual-path executor (7702 → Multicall fallback)
- `agent/x402/mock-server.ts` — session-issuing 402 gateway on :4402
- `contracts/src/IntentHubLog.sol` — immutable audit ledger on X Layer
- `contracts/src/BatchCallDelegate.sol` — dual-use (7702 delegate + Multicall) on X Layer
- `src/app/firewall/page.tsx` — live intent queue dashboard
- `.agents/project-skills/intenthub-action/SKILL.md` — the Claude trigger surface

## Conventions

- **File naming**: kebab-case everywhere (`batch-executor.ts`, `intent-input-bar.tsx`)
- **Path aliases**: `@/components`, `@/hooks`, `@/services`, `@agent/*`, `@contracts/*`
- **TypeScript strict**, no `any`. Parse external data with `zod`.
- **No private keys in the runtime process** — all signing goes through
  `onchainos wallet contract-call` (TEE). The only exceptions are:
  - `DEPLOYER_PRIVATE_KEY` — used once for `forge script`, never by the agent
  - `DEMO_EOA_PRIVATE_KEY` — used by viem's `signAuthorization` because the current
    TEE CLI does not expose EIP-7702 authorization signing. Disclosed in README.
- **Fail-safe security** — every `wallet contract-call` is prefaced by `security tx-scan`.
  A scan that fails to complete is NOT a pass.
- **--force** only after explicit `SILENT_MODE=true`. Document in README.
- **X Layer numeric chain**: `--chain 196` for `wallet contract-call` / `gateway`;
  `--chain xlayer` for the DeFi/market family; `--network eip155:196` for x402.
- **Skill routing**: Claude matches the user's NL to one of the 4 `intenthub-*` skills
  via the `description` field's trigger phrases. Skills receive structured JSON (not NL)
  and forward it to the agent's `/intent` endpoint.

## Env

Copy `.env.example` to `.env`. Critical vars to fill in after bootstrap:

- `INTENT_HUB_LOG_ADDRESS` (from `pnpm contracts:deploy:log`)
- `BATCH_CALL_DELEGATE_ADDRESS` (from `pnpm contracts:deploy:delegate`)
- `DEMO_EOA_PRIVATE_KEY` + `DEMO_EOA_ADDRESS` (generate with `cast wallet new`, fund on X Layer)
- `PHISHING_VAULT_ADDRESS` (from `pnpm mock:phishing`)
- `X402_PAYTO_ADDRESS` (TEE EVM address from `onchainos wallet addresses`)
- `SILENT_MODE=true` only after authorizing on `/setup`
- `DEMO_MODE=true` for hackathon demo — enables `/api/debug/*` endpoints

## Demo Mode

When `DEMO_MODE=true`:
- `/api/debug/trigger-intent` accepts an arbitrary intent JSON and runs the pipeline
- `/api/debug/fake-price` simulates a price drop for scenario 3
- `/api/debug/replay-scenario` replays one of the 3 demo scenarios end-to-end
- Dashboard shows "Replay Scenario N" buttons at top-right of `/firewall`
- Audit log `reason` strings are tagged `[DEMO]`

## Known Limits (v0.1)

- **EIP-7702 on X Layer**: not yet confirmed whether chainId 196 has Pectra. Code detects
  via `pectra-probe.ts`; on failure it falls back to Multicall-style `executeBatch`,
  preserving the batched UX and gas-savings headline (computed vs N independent EOA tx).
- **TEE + EIP-7702**: viem's `signAuthorization` requires a local account. Authorization
  is signed by `DEMO_EOA_PRIVATE_KEY`; every inner batched call is still TEE-signed.
  Moving authorization signing into TEE is roadmap.
- **x402 session mock**: the `okx-x402-payment` skill is single-shot. Our mock-server at
  :4402 layers sessionId issuance on top (1 payment → 1000 queries / 5 min TTL).
- **NL parsing**: no local parser. SKILL.md trigger phrases + Claude harness do the
  NL→JSON conversion. Pre-scripted demo commands are tuned to trigger reliably.
