# 03 — Modern Gno UX & Tooling (`gnoweb`, `gnomcp`, Adena & JS SDKs)

> Research for the **Gnome Tavern Hackathon** (Nov 23 – Dec 18, 2026).

---

## 1. `gnoweb`-Native UI Capabilities (Zero-Frontend Option)

Every Gno realm can expose `Render(path string) string` returning Markdown. Modern **`gnoweb`** supports interactive extensions so realms can act as full web apps without off-chain hosting:

### Interactive Forms: `<gno-form>`
Trigger state-changing crossing functions directly from `gnoweb` (handled via GnoConnect / Adena):
```html
<gno-form exec="CreateProposal">
  <gno-input name="title" type="text" placeholder="Proposal title" required="true" />
  <gno-input name="amount" type="number" placeholder="Amount in ugnot" required="true" />
</gno-form>
```
- Helper package: `gno.land/p/jeronimoalbi/mdform/v0` (programmatic form builder in Gno).

### Multi-Column Layouts: `<gno-columns>`
Build side-by-side dashboards, cards, or profiles inside Markdown:
```html
<gno-columns>
  ### Metric A
  **42,000 GNOT**
  <gno-columns-sep />
  ### Metric B
  **128 Active Users**
</gno-columns>
```
- Helper package: `gno.land/p/moul/md/v0`.

### Clickable Transaction Links: `txlink`
- Package: `gno.land/p/moul/txlink/v0`
- Generates `$help&func=...` links (including arguments and `.send` coin attachments) that `gnoweb` and Adena intercept to pre-fill a transaction signing prompt.

### Structured Tables: `mdtable`
- Package: `gno.land/p/moul/mdtable/v0`
- Programmatically builds aligned Markdown tables without brittle string concatenation.

### Routing: `mux`
- Package: `gno.land/p/nt/mux/v0`
- Clean URL path routing inside `Render(path string)` (e.g., `/`, `/item/:id`, `/user/:addr`).

---

## 2. AI & MCP Tooling: `gnomcp`

- **Repo:** [gnoverse/gno-mcp](https://github.com/gnoverse/gno-mcp) (`cmd/gnomcp`)
- **Docs:** [docs/gnomcp.md](https://github.com/gnoverse/gno-mcp/blob/main/docs/gnomcp.md)
- **Capabilities:**
  - Connects AI agents (Claude, Cursor, Gemini CLI, etc.) directly to Gno.land.
  - Read & evaluate Gno code, query realms, inspect accounts, manage testnet keys, and simulate or broadcast transactions on `onyx-1` or local `gnodev`.
- **Hackathon angle:** Can be used *both* to speed up our development workflow and as a native integration target if we build an AI/agent-accessible realm (e.g., exposing clean JSON/structured `Render("api/...")` routes alongside human-readable Markdown).

---

## 3. Custom Frontend Stack (Optional Layer on Top of `gnoweb`)

If our app benefits from richer interactivity (live charts, canvas/game UI, custom wallet flows), use:

### Reading State (Zero Gas, No Signing)
- **SDK:** `@gnolang/gno-js-client` (official TypeScript/JS client built on `tm2-js-client`).
- **ABCI Queries:**
  - `vm/qrender` — invokes `Render(path)` on a deployed realm (fast, unrestricted, zero gas). Can serve Markdown or structured JSON via a subpath like `Render("json/...")`.
  - `vm/qeval` — evaluates read-only exported functions/expressions (note: may have restrictions on some public RPC nodes, so prefer `vm/qrender` for public frontend reads).

### Writing State (Wallet Signing)
- **Adena Wallet (`window.adena`):**
  - Connect wallet & retrieve `g1...` address (`GetAccount`).
  - Switch network to `onyx-1` (`SwitchNetwork`).
  - Sign & broadcast `MsgCall` / `MsgAddPackage` transactions (`AddTransaction` / `DoContract`).

---

## Architectural Recommendation for the Hackathon

| Approach | Pros | Best For |
| :--- | :--- | :--- |
| **`gnoweb`-First** (`<gno-form>`, `<gno-columns>`, `txlink`, `mdtable`, `mux`) | 100% on-chain, zero hosting failure risk, instant judge testing at `latest.testnets.gno.land/r/...`, very idiomatic Gno | Registries, DAOs, DeFi dashboards, dev tools, prediction markets, utilities |
| **Hybrid (`gnoweb` + Thin React/Next.js UI)** | Best of both worlds: verifiable on-chain `gnoweb` UI *plus* high-polish web UX for **User Appeal (20%)** | Interactive games, visual analytics, consumer apps targeting 3–6 month retention |

**Rule of thumb:** Always make `Render()` look great in `gnoweb` first—even if we add a custom frontend later, judges *will* open the realm URL directly on `latest.testnets.gno.land`.
