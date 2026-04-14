# AGENTS.md

Instructions for agentic harnesses (Claude, Cursor, OpenAI codex, etc.) operating on
the IntentHub codebase.

## Setup (fresh clone)

```bash
pnpm install                    # node deps
cp .env.example .env            # fill DEPLOYER_PRIVATE_KEY + DEMO_EOA_PRIVATE_KEY etc.
pnpm wallet:generate            # generates a fresh demo EOA into .env
cd contracts && forge install foundry-rs/forge-std --no-commit && cd -
```

Optional — only needed if driving the project through Claude Code's skill
router (not required to run the frontend or the agent directly):

```bash
# Install OKX's official Onchain OS skills into .agents/skills/
# via the onchainos CLI, OR symlink from another workspace that has them:
ln -s /path/to/your/okx-skills .agents/skills
```

The 4 project-specific skills (`intenthub-action` / `-analyze` / `-fund` /
`-monitor`) live in `.agents/project-skills/` and are committed with this repo.

## Skill routing (how Claude picks a skill)

The 4 project-specific skills under `.agents/project-skills/intenthub-*/SKILL.md`
each have a `description` that Claude matches against the user's message:

- **intenthub-action** — fires the full pipeline (parse → simulate → scan → batch → audit)
- **intenthub-analyze** — read-only simulation + scan, no execution
- **intenthub-fund** — opens an x402 session OR runs a cross-chain bridge
- **intenthub-monitor** — registers a `(condition, then_intent)` watcher

When Claude triggers any of these, it must:

1. Parse the user's natural language into `IntentJSON` conforming to the schema
   in the skill's "Input schema" section.
2. POST the JSON to the agent API: `http://localhost:${AGENT_API_PORT:-7777}/<endpoint>`
   where endpoint is `intent`, `analyze`, `fund`, or `monitor/register`.
3. Interpret the response: verdict, confidence, reason, findings.
4. For EXECUTED results, link the user to the X Layer audit entry.

## Never do

- **Do not write a local NL parser in the agent.** Parsing is the harness's job; the
  agent's `/intent` endpoint expects structured JSON.
- **Do not bypass the firewall.** There is no "skip-scan" flag in production.
- **Do not sign EIP-7702 authorizations from user-controlled private keys.** The
  `DEMO_EOA_PRIVATE_KEY` is the only source; README discloses this.
- **Do not log secrets.** `.env` is gitignored; `okx-cli.ts` redacts sensitive env vars.

## Demo scripts (for judges)

```bash
# 1. Verify environment
pnpm verify:wallet

# 2. Seed the audit log with 20+ entries
pnpm seed:audit

# 3. Replay a scenario in the browser
#    open http://localhost:3000/firewall and click "Replay: ..." buttons
```

## Harness tips

- The `/sse` stream emits every poll, fire, and verdict. Listen for `type: "verdict"`
  to know when an intent resolved.
- The agent exposes `/debug/*` endpoints only when `DEMO_MODE=true` — use these for
  scripted demos so you don't need a real x402 payment for scenario 2.
- The Pectra probe caches its result to `.agent-state.json`. Delete that file if
  you add X Layer Pectra support and want the agent to re-probe.

## Testing expectations

- `pnpm typecheck` must pass (zero TS errors)
- `pnpm contracts:test` must pass (all forge tests green)
- `pnpm test` runs the vitest unit suite (planner / verdict / scorer / log-encoder)
- Smoke: `pnpm agent:demo -- scenario=phishing` must end with `verdict=REJECTED`

## Key invariants

1. The `intentHash` in an audit entry must match `keccak256(sortedJson(intent))` —
   provides a tamper-evident tie between off-chain intent and on-chain record.
2. Every call that ends up on-chain passes through `okx-security tx-scan` via
   `risk-scan.ts`, except for the audit write itself (which targets our own contract).
3. `BatchCallDelegate.executeBatch` reverts atomically if any inner call reverts.
4. Both EIP-7702 and Multicall paths hit the same target contract and encode the
   same calldata — downstream observers see identical behavior.
