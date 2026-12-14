# Cautio — Project Progress Tracker

**Hackathon:** Gnome Tavern Hackathon (DoraHacks)
**Deadline:** December 18, 2026, 01:00 UTC
**Target Testnet:** Onyx (`onyx-1`)

---

## Stage Overview

| Stage | Name | Branch | Status | Notes |
| :---: | :--- | :--- | :---: | :--- |
| **0** | Foundation, Tracking & Environment | `stage-0-foundation` | `DONE` | Git initialized, docs/tracking created, `gno`/`gnokey`/`gnodev` installed & verified |
| **1** | Pure Packages (`p/attest`, `p/vesting`) | `stage-1-pure-packages` | `DONE` | `p/attest` (10 tests) & `p/vesting` (14 tests) built, code-reviewed, and passing |
| **2** | Core Realm (`r/cautio`) | `stage-2-core-realm` | `DONE` | `r/cautio` built, code-reviewed, hardened, `gno lint` clean, 7/7 realm tests passing |
| **3** | `gnoweb` UI & JSON Routes | `stage-3-gnoweb-ui` | `DONE` | `render.gno`, `render_json.gno`, `render_test.gno` built, code-reviewed, `gno lint` clean, 37/37 tests passing |
| **4** | Onyx Testnet Deployment | `stage-4-testnet-deploy` | `PENDING` | Awaiting Stage 4 scope review |
| **5** | Thin Static Web Verifier (`web/`) | `stage-5-web-verifier` | `PENDING` | Prototype UI in **Google Stitch** first before building `web/` |
| **6** | Final Polish, Demo Video & Submission | `stage-6-submission` | `PENDING` | Awaiting Stage 6 scope review |

---

## Stage 0 Sub-Stages (`stage-0-foundation`)
- [x] **0.1** Update `docs/ARCHITECTURE.md` to **Cautio** and create `docs/DECISIONS.md` & `docs/PROGRESS.md`
- [x] **0.2** Initialize Git locally on `main`, add `.gitignore`, and branch `stage-0-foundation`
- [x] **0.3** Install and verify `gno`, `gnodev`, and `gnokey` locally (`C:\Users\Laizer\go\bin`, source cloned at `C:\Users\Laizer\gno`)
- [x] **0.4** Commit Stage 0 changes and merge `stage-0-foundation` into `main` (branch preserved)

---

## Stage 1 Sub-Stages (`stage-1-pure-packages`)
- [x] **1.1** `p/attest` (`gnomod.toml`, `attest.gno`, `attest_test.gno` — 10 unit tests passing)
- [x] **1.2** `p/vesting` (`gnomod.toml`, `vesting.gno`, `vesting_test.gno` — 14 unit tests passing, 128-bit overflow-safe math)
- [x] **1.3** Dedicated Code Review subagent audit (fixed 2 critical `p/vesting` bugs + edge-case hardening across both packages)
- [x] **1.4** Commit Stage 1 and merge `stage-1-pure-packages` into `main` (branch preserved)

---

## Stage 2 Sub-Stages (`stage-2-core-realm`)
- [x] **2.1** State, `avl.Tree` indexes, and read-only value-copy views (`r/cautio/types.gno`, `r/cautio/state.gno`)
- [x] **2.2** Crossing entrypoints, `chain/banker` escrow, optional arbitrator, and `chain.Emit` events (`r/cautio/cautio.gno`)
- [x] **2.3** Integration tests + dedicated Code Review subagent audit (0 critical bugs, 8 hardening fixes + regression tests; `gno lint` & 31/31 `gno test` passing)
- [x] **2.4** Commit Stage 2, merge `stage-2-core-realm` into `main` (branch preserved), and push to GitHub

---

## Stage 3 Sub-Stages (`stage-3-gnoweb-ui`)
- [x] **3.1** Native `gnoweb` Markdown UI (`r/cautio/render.gno`: `/`, `/new`, `/pact/:id`, `/verify/:hash`, `/user/:addr`, `<gno-columns>`, `<gno-form>`, `txLink`, integer progress bar, Markdown/code-span sanitization)
- [x] **3.2** RFC 8259 JSON routes (`r/cautio/render_json.gno`: `/json/stats`, `/json/pact/:id`, `/json/verify/:hash`, `/json/user/:addr`)
- [x] **3.3** Render tests & dedicated Code Review subagent audit (fixed 2 critical + 3 moderate + 3 minor findings; `gno lint` clean, 37/37 `gno test` passing)
- [x] **3.4** Commit Stage 3, merge `stage-3-gnoweb-ui` into `main` (branch preserved), and push to GitHub

---

## Submission Deliverables Checklist (`AGENTS.md`)
- [ ] Live deployment on Gno.land `onyx-1` testnet + live link
- [ ] Public GitHub repository
- [ ] Genuine Gno components (`p/attest`, `p/vesting`, `r/cautio`)
- [ ] Clear `README.md` explaining what Cautio does and how to use it
- [ ] Demo video (< 3 minutes) showing live on-chain workflow
- [ ] Short written project description
