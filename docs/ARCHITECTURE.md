# Cautio — Architecture & 14-Day Build Plan

> **Name Origin:** *Cautio* (Latin) — Roman legal term for a signed written bond backed by escrowed security.
> **Tagline:** *"Sign the document hash. Payment activates automatically. The proof lives on-chain forever."*
> **Hackathon:** Gnome Tavern Hackathon (Deadline: Dec 18, 2026, 01:00 UTC)
> **Target Testnet:** Onyx (`onyx-1`) — `https://rpc.latest.testnets.gno.land:443`

---

## 1. Product Overview

**Cautio** unifies three broken freelance / remote-work / open-source workflows into one transparent, programmable on-chain agreement:
1. **Privacy-Preserving Signing:** Parties sign a local SHA-256 hash of any agreement (SOW, NDA, grant contract) without exposing confidential document contents on-chain.
2. **Automated Payment Activation:** Once all required signatures land, the agreement seals permanently and any funded **retainer stream** begins vesting automatically per second, alongside optional **optimistic-release milestones**.
3. **Permanent Public Verification:** Every agreement renders a tamper-proof **Certificate of Execution & Proof of Work** directly on `gnoweb` (plus a structured JSON route for frontends and `gnomcp` AI agents).

---

## 2. Repository & Package Layout

```text
Gnoland/
├── docs/
│   └── ARCHITECTURE.md          # This specification & roadmap
├── research/                    # Hackathon & Gno.land 2026 research notes
├── p/
│   ├── attest/                  # Pure package: SHA-256 hash validation & multi-party signing state machine
│   │   ├── gnomod.toml
│   │   ├── attest.go
│   │   └── attest_test.go
│   └── vesting/                 # Pure package: overflow-safe linear/cliff streaming & optimistic milestone math
│       ├── gnomod.toml
│       ├── vesting.go
│       └── vesting_test.go
├── r/
│   └── cautio/                  # Stateful realm: escrow, pact lifecycle, avl.Tree storage, gnoweb UI
│       ├── gnomod.toml
│       ├── types.go             # Pact structs & read-only value views (no mutable pointer leaks)
│       ├── state.go             # avl.Tree storage & indexes (by ID, by user, by docHash)
│       ├── cautio.go            # Crossing entrypoints (Create, Sign, Withdraw, Deliver, Approve, Claim, Dispute, Cancel)
│       ├── render.go            # gnoweb Markdown UI (mux, mdtable, txlink, <gno-form>, <gno-columns>) + json/ routes
│       └── cautio_test.go       # Unit & integration tests (testing.SetOriginCaller, testing.SetRealm)
└── web/                         # Optional thin static client (local PDF SHA-256 hasher + Adena/vm/qrender verifier)
```

---

## 3. Module Specifications

### A. `p/attest` (Pure Reusable Package)
Stateless, reusable multi-party document signing & verification primitive.

- **Core Types:**
  - `Status`: `StatusPending`, `StatusSealed`, `StatusCancelled`, `StatusExpired`
  - `SignerRecord`: `{ Address address, Signed bool, SignedAt int64 }`
  - `Envelope`: `{ DocHash string, Title string, Creator address, Signers []SignerRecord, CreatedAt int64, ExpiresAt int64, SealedAt int64, Status Status }`
- **Key Functions:**
  - `ValidateSHA256(hash string) error` — validates 64-char lowercase hex SHA-256 digest.
  - `NewEnvelope(docHash, title string, creator address, signers []address, now, expiresAt int64) (*Envelope, error)` — deduplicates signers, validates inputs.
  - `(e *Envelope) Sign(signer address, now int64) (newlySealed bool, err error)` — enforces signer membership, prevents double-sign or expired signing, transitions to `StatusSealed` when all signers have signed.
  - `(e *Envelope) Verify(docHash string) bool` — verifies `StatusSealed` and exact hash match.
  - `(e *Envelope) Clone() Envelope` — returns a deep value copy so realms never leak mutable pointers.

### B. `p/vesting` (Pure Reusable Package)
Stateless, overflow-safe streaming and optimistic milestone accounting primitive.

- **Core Types:**
  - `Stream`: `{ Total int64, Withdrawn int64, StartAt int64, CliffAt int64, EndAt int64, CancelledAt int64 }`
  - `MilestoneStatus`: `MilestoneOpen`, `MilestoneDelivered`, `MilestoneDisputed`, `MilestoneReleased`, `MilestoneRefunded`
  - `Milestone`: `{ Title string, Amount int64, ReviewWindow int64, DeliverableHash string, DeliveredAt int64, Status MilestoneStatus }`
- **Key Functions:**
  - `NewStream(total, startAt, cliffAt, endAt int64) (*Stream, error)` — validates positive amounts and monotonic timestamps.
  - `(s *Stream) VestedAt(now int64) int64` — overflow-safe linear vesting calculation (using `int64` safe division / `math/big` fallback if needed).
  - `(s *Stream) Withdrawable(now int64) int64` — `VestedAt(now) - Withdrawn`.
  - `(s *Stream) Withdraw(now int64) (amount int64, err error)` — advances `Withdrawn` and returns payout.
  - `(s *Stream) Cancel(now int64) (toRecipient int64, toPayer int64, err error)` — settles accrued amount to recipient and unvested remainder to payer.
  - `(m *Milestone) Deliver(deliverableHash string, now int64) error`
  - `(m *Milestone) CanOptimisticClaim(now int64) bool` — `Status == MilestoneDelivered && now >= DeliveredAt + ReviewWindow`.

### C. `r/cautio` (Stateful Realm)
Composes `p/attest` + `p/vesting` with on-chain `ugnot` escrow via `chain/banker` and indexed `avl.Tree` storage.

#### State & Indexes (`avl.Tree`)
- `pactsByID` (`uint64` zero-padded key → `*Pact`)
- `pactsByAddress` (`"<addr>:<id>"` → `uint64`) — fast lookup of all pacts for any user
- `pactsByHash` (`"<docHash>:<id>"` → `uint64`) — instant verification lookup by document SHA-256 hash
- `nextPactID uint64`

#### Crossing Entrypoints (`cur realm`)
1. `CreateSignOnlyPact(cur realm, title, docHash string, signersCSV string, expiresInSec int64) uint64`
   - Zero-deposit NDA / agreement / credential notarization.
2. `CreateFundedPact(cur realm, title, docHash string, contractor address, streamDurationSec, cliffSec int64, milestoneTitlesCSV, milestoneAmountsCSV string, reviewWindowSec, signDeadlineSec int64) uint64`
   - Reads attached `ugnot` via `banker.NewBanker(banker.BankerTypeOriginSend, cur).OriginSend()`.
   - Verifies attached `ugnot == streamTotal + sum(milestoneAmounts)`.
   - Automatically marks the creator (client) as signed; waits for contractor signature to seal & start stream.
3. `SignPact(cur realm, pactID uint64)`
   - Verifies caller via `cur.Previous().Address()`.
   - Signs envelope; if newly sealed and funded, starts the retainer stream at `time.Now().Unix()`.
4. `WithdrawStream(cur realm, pactID uint64) int64`
   - Only contractor (`cur.Previous().Address() == pact.Contractor`).
   - Transfers withdrawable `ugnot` via `banker.NewBanker(banker.BankerTypeRealmSend, cur)`.
5. `DeliverMilestone(cur realm, pactID uint64, milestoneIdx int, deliverableHash string)`
   - Only contractor; validates SHA-256 deliverable hash and starts the optimistic review clock.
6. `ApproveMilestone(cur realm, pactID uint64, milestoneIdx int)`
   - Only client; immediately releases milestone `ugnot` to contractor.
7. `ClaimMilestone(cur realm, pactID uint64, milestoneIdx int)`
   - Only contractor; succeeds once `now >= DeliveredAt + ReviewWindow` (anti-ghosting optimistic release!).
8. `DisputeMilestone(cur realm, pactID uint64, milestoneIdx int, reason string)`
   - Only client, before review window expires; freezes optimistic claim until resolved (or mutually cancelled/refunded).
9. `CancelPact(cur realm, pactID uint64)`
   - If `PENDING`: client can cancel and reclaim 100% of escrowed `ugnot`.
   - If `ACTIVE`: settles accrued stream to contractor and refunds unvested stream + open milestones to client.

#### Read-Only Queries (Return Value Copies Only)
- `GetPact(pactID uint64) PactView`
- `VerifyHash(docHash string) []uint64`
- `IsSealed(pactID uint64) bool` *(composable cross-realm check!)*

#### `gnoweb` Routes (`Render(path string) string`)
- `/` — Overview dashboard (`<gno-columns>` stats: total pacts, sealed agreements, TVL `ugnot`, recent pacts table via `mdtable`, quick links)
- `/new` — Interactive `<gno-form>` pages to create a Sign-Only Pact or Funded Pact
- `/pact/:id` — Full Pact detail & **Certificate of Execution** (hash, signers table, live stream progress bar, milestones table, `<gno-form>` / `txlink` buttons for Sign, Withdraw, Deliver, Approve, Claim, Cancel)
- `/verify/:hash` — Instant verification page for any SHA-256 document hash
- `/user/:addr` — All pacts & verifiable Proof-of-Work history for an address
- `/json/pact/:id` & `/json/verify/:hash` — Clean JSON output for `vm/qrender` frontends and `gnomcp` AI agents

---

## 4. Security Invariants (Targeting 40% Technical Quality)
1. **No raw address auth:** Always derive caller from `cur.Previous().Address()` with `cur.IsCurrent()` and `cur.Previous().IsUserCall()` on financial actions.
2. **Checks-Effects-Interactions:** Always update `Withdrawn` / `MilestoneStatus` / `Status` *before* calling `banker.SendCoins(...)`.
3. **Zero mutable pointer leaks:** Internal `*Pact` / `*Envelope` / `*Stream` pointers are never returned from exported functions; read accessors return value-copied `PactView` structs.
4. **Conservation of funds:** `totalDeposited == totalPaidToContractor + totalRefundedToClient + currentEscrowBalance` enforced in unit tests across every state transition.
5. **Deterministic integer math:** No floats anywhere in vesting/escrow accounting.

---

## 5. 14-Day Execution Plan (Dec 4 – Dec 18, 2026)

| Days | Phase | Deliverables |
| :--- | :--- | :--- |
| **Day 1 (Dec 4)** | Setup | Install `gno`, `gnodev`, `gnokey`; verify `gno test` & `gnodev` locally; create testnet key & fund from faucet |
| **Days 2–3 (Dec 5–6)** | Pure Packages | Build & test `p/attest` and `p/vesting` with comprehensive edge-case `_test.gno` suites |
| **Days 4–7 (Dec 7–10)** | Core Realm | Build `r/cautio` (storage, banker escrow, all crossing functions, conservation-of-funds tests) |
| **Days 8–9 (Dec 11–12)** | `gnoweb` UI | Build `render.go` (`mux`, `<gno-columns>`, `<gno-form>`, `mdtable`, `txlink`, `/json/` routes) & test live on `gnodev` |
| **Day 10 (Dec 13)** | Testnet Deploy | Register `onyx-1` username, deploy `p/attest`, `p/vesting`, `r/cautio`, seed live demo pacts |
| **Days 11–12 (Dec 14–15)** | Web Verifier | Build lightweight static local PDF SHA-256 hasher & `vm/qrender` verifier (zero backend) |
| **Days 13–14 (Dec 16–17)** | Polish & Submit | Final audit, README + architecture diagram, record <3-min live `onyx-1` demo video, submit on DoraHacks before Dec 18 01:00 UTC |
