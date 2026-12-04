# Cautio — Architecture & Project Decision Log

All architectural, product, naming, and workflow decisions reviewed and approved by the team are recorded here.

---

### ADR-001: Project Concept — Hybrid Document Signing + Automated Streaming/Milestone Escrow
- **Date:** 2026-12-04
- **Status:** Approved
- **Decision:** Build a unified on-chain agreement protocol combining privacy-preserving SHA-256 multi-party signing (`ProofStamp`) with continuous retainer streaming and optimistic-release milestones (`PactStream`).
- **Rationale:** Solves a genuine real-world problem (freelance/remote-work/open-source contract trust, payment cashflow, and verifiable proof of work), avoids crowded hackathon niches (tavern escrows, GovDAO prediction markets, split links), and supports long-term mainnet maintenance & 3–6 month Builder Retention goals.

---

### ADR-002: Project Name — **Cautio**
- **Date:** 2026-12-04
- **Status:** Approved
- **Decision:** Name the project **Cautio** (Latin legal term for a signed written bond backed by escrowed security). Primary realm path: `gno.land/r/<namespace>/cautio`.
- **Rationale:** Complies strictly with the hackathon rule banning `"Gno"` prefixes, fits Gno.land's protocol aesthetic, and maps 1:1 to the product's core mechanic.

---

### ADR-003: Modular Package Architecture (`/p/` + `/r/`)
- **Date:** 2026-12-04
- **Status:** Approved
- **Decision:** Split into two reusable pure packages (`p/attest`, `p/vesting`) and one stateful realm (`r/cautio`), plus an optional zero-backend static web verifier (`web/`) in Stage 5.
- **Rationale:** Maximizes **Technical Quality (40%)** and enables other Gno.land realms to import `p/attest` or `p/vesting` directly (boosting ecosystem integration and retention scoring).

---

### ADR-004: Target Network & Modern Gno Conventions
- **Date:** 2026-12-04
- **Status:** Approved
- **Decision:** Target **Onyx Testnet (`onyx-1`)** using modern Gno conventions: `gnomod.toml`, `cur realm` / `cross(...)`, `chain` / `chain/runtime` / `chain/banker`, `gno.land/p/nt/*` packages, and `gnoweb`-first interactive UI (`<gno-form>`, `<gno-columns>`, `txlink`, `mdtable`, `mux`, plus `/json/` routes).
- **Rationale:** Avoids breaking-change friction from legacy `std` / `p/demo/` syntax and guarantees judges can test live on `https://latest.testnets.gno.land`.

---

### ADR-005: Staged Development & Git Branching Workflow
- **Date:** 2026-12-04
- **Status:** Approved
- **Decision:**
  - Break work into **Stages 0–6** (with sub-stages), reviewing each stage's scope before starting it.
  - Create a **dedicated Git branch per stage** (e.g., `stage-0-foundation`, `stage-1-pure-packages`, etc.), do all stage work there, and merge back into `main` on completion.
  - **Never delete any stage branch** after merging.
  - Initialize Git locally first; connect GitHub remote later.
  - Use subagents for parallel implementation and `code-review` skill checks.
- **Rationale:** Keeps every stage auditable, reversible, and low-risk while maintaining clean Git history for judges.

---

### ADR-006: On-Chain Namespace — `cautio001`
- **Date:** 2026-12-04
- **Status:** Approved
- **Decision:** Use `cautio001` as the planned `onyx-1` namespace (`gno.land/p/cautio001/attest`, `gno.land/p/cautio001/vesting`, `gno.land/r/cautio001/cautio`).
- **Rationale:** Satisfies `r/gnoland/users/v1` rules (starts with ≥3 letters, ends with 3 digits, ≤20 chars) and avoids path rewrites during Stage 4 deployment.

---

### ADR-007: Optional Arbitrator on Funded Pacts
- **Date:** 2026-12-04
- **Status:** Approved
- **Decision:** Include an optional `arbitrator` address on `CreateFundedPact` (empty = mutual resolution via client `ApproveMilestone` or contractor `RefundMilestone`; set = arbitrator may call `ResolveDispute`).
- **Rationale:** Prevents permanently locked milestone funds in disputed contracts while keeping trust-minimized defaults.

---

### ADR-008: Google Stitch UI Prototype Before Stage 5
- **Date:** 2026-12-04
- **Status:** Planned (Stage 5)
- **Decision:** Before building the Stage 5 custom web frontend (`web/`), prototype and review the UI design in **Google Stitch** (via StitchMCP).
- **Rationale:** Lets us align on the visual experience and user flow before writing frontend code.
