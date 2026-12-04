# 02 — Ecosystem Gaps & Current Submissions (Dec 2026)

> Research for the **Gnome Tavern Hackathon** (Nov 23 – Dec 18, 2026).

---

## 1. Current Gnome Tavern Submissions (Already on DoraHacks)

Several early submissions lean heavily into the literal "Tavern" theme:
- **Tavern Quest** — On-chain tavern RPG (mint adventurers, quests, gold/XP, brew potions).
- **Gnome Tavern** — Realm serving Tavern Ale (`ALE`) via a faucet, drink menu, and per-patron tabs.
- **TavernTab** — Tavern tab / escrow realm.
- **TavernBoard** — Guild Quest Escrow, Soulbound Reputation Ledger, and JSON-RPC 2.0 MCP Agent Gateway on `onyx-1`.
- **ReleaseTrail** — On-chain product release registry with wallet-signed reviews and verifiable evidence.

### Takeaway: What to Avoid
- **Avoid literal tavern-themed escrows, ale faucets, or generic quest boards** — that niche is already crowded, which hurts **Creativity (20%)**.
- **Remember the naming rule:** Do **not** prefix your project name with `"Gno"`.

---

## 2. Existing Gno.land Ecosystem (Don't Reinvent)

| Category | Existing Projects |
| :--- | :--- |
| **Wallet** | Adena Wallet (by Onbloc) |
| **Explorer** | Gnoscan (by Onbloc) |
| **DEX / AMM** | GnoSwap (swaps, LP, token launchpad) |
| **IDE / Playground** | Gno Playground (`play.gno.land`) |
| **AI / MCP Tooling** | `gnomcp` (MCP server for Gno.land dev/testnet workflows), `gnosh.ai` |
| **Social / Community** | Boards (on-chain forums), Teritori (community/governance/NFTs) |
| **Games / Demos** | Akkadia, Flippando |

---

## 3. High-Leverage Ecosystem Gaps (Where to Win)

To maximize **Creativity (20%)**, **User Appeal (20%)**, and long-term **Builder Retention Prizes (up to \$30,000 at 3 & 6 months)**, target underserved areas with real repeat usage or reusable value:

### A. DeFi Primitives Beyond Swaps
GnoSwap covers spot AMM swaps, leaving other DeFi building blocks wide open:
- **Token Streaming / Vesting / Payroll** (linear/cliff streams for DAO contributors & grant recipients).
- **Prediction Markets / Pari-Mutuel Pools** (high repeat engagement + natural fit for `gnoweb` UI).
- **On-Chain Auctions & Revenue Splitters** (Dutch/English/sealed-bid auctions, automatic royalty/revenue splitting across contributors).

### B. DAO, Governance & Proof-of-Contribution (PoC) Tooling
Aligns directly with Gno.land's core mission:
- **Lightweight Multisig / Treasury Timelock** with clean `gnoweb` proposal/approval UX.
- **Quadratic Funding / Retroactive Public Goods Rounds** for ecosystem micro-grants.
- **Verifiable Contributor Attestations / Milestone Escrow** tailored for open-source repos.

### C. Reusable Pure Packages (`/p/`) + Developer / Security Tooling
Highly valued by Gno core judges (**Technical Quality: 40%**):
- **Static Analyzer / Security Linter** for modern Gno (`cur realm`, `cross()`, `chain/banker` pitfalls, panic/reentrancy checks).
- **Composable Pure Packages (`/p/`)**: e.g., Merkle tree/proof verifier, on-chain SVG/chart generator for `gnoweb` dashboards, cron/scheduler primitives, or reusable auction/escrow libraries paired with a live demo realm.

### D. AI Agent Coordination (Timely 2026 Focus)
Gno.land is actively leaning into AI agents (`gnomcp`, `gnosh.ai`):
- **On-Chain AI Agent Registry & Capability Directory** (agents register schemas, endpoints, staked reputation, and verifiable execution logs).
- **Agent-to-Agent / Human-to-Agent Micro-Bounty & Verification Protocol** using `gnomcp`.

### E. High-Retention Consumer / Daily-Use `gnoweb` Apps
Strong angle for the **3- and 6-month Builder Retention Prizes**:
- **Daily On-Chain Puzzles / Tournaments / Leaderboards** with GRC20/GNOT entry pools or verifiable streaks.
- **On-Chain Bookmarking / Curated Directories / Package Ratings** for the Gno.land ecosystem itself.

---

## Strategic Takeaway
The sweet spot is a project that:
1. **Solves a real, non-tavern problem** (stands out immediately from early submissions).
2. **Splits cleanly into a reusable pure package (`/p/`) + a stateful realm (`/r/`)** (maximizes Technical Quality & ecosystem reuse).
3. **Has a natural reason for users to come back weekly/monthly** (positions us for the \$30,000 Builder Retention Prizes).
