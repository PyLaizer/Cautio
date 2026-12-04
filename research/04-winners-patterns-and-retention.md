# 04 — Competitive Bar, Best Practices & Retention Strategy

> Research for the **Gnome Tavern Hackathon** (Nov 23 – Dec 18, 2026).

---

## 1. Strongest Current Submissions (Competitive Bar)

Beyond the literal tavern apps noted in Step 2, stronger non-tavern submissions already on DoraHacks include:
- **FairDrop** — Commit-reveal raffle & fair-draw engine where anyone can independently recompute winners from chain data.
- **Verdict** — Prediction market for GNOT holders betting on GovDAO proposals & community questions, settling automatically from on-chain data (no external oracle).
- **BagiDuit** — Split-payment links & campaign escrow with on-chain fee splitting and pro-rata refunds.
- **Journeyman** — On-chain learning platform that grades smart contract challenges via inter-realm rules and awards persistent badges.

### What This Tells Us
- **Already taken niches:** tavern escrows/RPGs, basic prediction markets on GovDAO, split-payment links, commit-reveal raffles, on-chain coding quizzes, product release registries.
- **The winning bar:** Judges are seeing projects with **real on-chain mechanics** (cryptographic verification, inter-realm composition, zero-oracle settlement, pro-rata math) — not simple CRUD apps.

---

## 2. How to Maximize Technical Quality (40% of Score)

Gno core judges and `Effective Gno` / Security Guide standards look for:
1. **Clean `/p/` + `/r/` Architecture:** Put reusable stateless logic/types in a pure package (`/p/`) and stateful storage/entry points in a realm (`/r/`).
2. **AVL Trees over Native Maps:** Use `gno.land/p/nt/avl/v0` for growing or sorted datasets ($O(\log n)$ lookups, range scans, pagination).
3. **Strict Caller & Realm Security:**
   - Never trust a raw `address` argument for auth; derive caller from the crossing frame (`cur.Previous().Address()`).
   - Guard crossing state with `cur.IsCurrent()` and restrict sensitive/payment flows with `cur.Previous().IsUserCall()` (or `runtime.AssertOriginCall()`).
   - **Never return pointers to mutable internal state** — return value copies or read-only views so external realms cannot mutate your storage.
4. **Thorough Unit Tests (`_test.gno`):** Cover happy paths, edge cases, access-control rejections, and coin/banker flows using `testing.SetOriginCaller` and `testing.SetRealm`.
5. **Idiomatic `Render(path string) string`:** Working `gnoweb` UI with `<gno-form>`, `<gno-columns>`, `txlink`, `mdtable`, and `mux`.

---

## 3. Docs & Demo (20% of Score)

- **Demo video:** Keep it **under 3 minutes**. Show **real on-chain transactions** on `onyx-1` (state before → tx execution → state after in `gnoweb`/explorer), not slides.
- **README:** Clear problem statement, architecture diagram (`/p/` vs `/r/`), live `onyx-1` deployment links, how to run `gno test` locally, and exact CLI/`gnoweb` usage examples.
- **Naming rule:** Never prefix the project name with `"Gno"`.

---

## 4. Unlocking the Builder Retention Prizes (Up to \$30,000)

Winning an upfront prize (\$2,000 / \$1,000 / \$500) unlocks post-hackathon retention checkpoints:
- **3-Month Checkpoint:** Up to **3×** upfront prize.
- **6-Month Checkpoint:** Up to **2×** upfront prize.

### Exact Retention Criteria
| Metric | 3-Month Target | 6-Month Target |
| :--- | :--- | :--- |
| **Mainnet Liveness** | Live on `gnoland-1` | Live on `gnoland-1` |
| **Active Development** | ≥ 1 release / deployment per month | ≥ 1 release / deployment per month |
| **Transactions** | **500+ txs** calling your realm | **1,500+ txs** calling your realm |
| **Unique Users** | **50+ unique users** | **100+ unique users** |
| **Ecosystem Integration** | Other realms/projects importing your `/p/` or calling your `/r/` | Ongoing ecosystem adoption |
| **Community Presence** | Public updates (X, Telegram, or Discord) | Ongoing updates |

### Strategic Implication
Design for **both**:
- **Repeat transactions per user** (so 50–100 users naturally generate 500–1,500+ txs), AND
- **Composable `/p/` + `/r/` interfaces** that other Gno builders can easily import or integrate.
