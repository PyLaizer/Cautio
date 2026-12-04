# 05 — Deployment Workflow, Testnet Constraints & Local Environment

> Research for the **Gnome Tavern Hackathon** (Nov 23 – Dec 18, 2026).

---

## 1. Local Environment Audit (Checked Dec 4, 2026)

| Tool | Status | Details |
| :--- | :---: | :--- |
| **Go** | Installed | `go1.25.4 windows/amd64` (`C:\Program Files\Go\bin\go.exe`) |
| **Git** | Installed | `C:\Program Files\Git\cmd\git.exe` |
| **Gno CLI (`gno`, `gnodev`, `gnokey`)** | **Not installed** | Needs installation from `github.com/gnolang/gno` |
| **Node.js / npm** | **Inactive (`nvm`)** | `nvm` is present, but no active Node version is selected (`nvm use <ver>` if we add a web frontend) |

### Installing the Gno Toolchain
Clone `gnolang/gno` (matching the `onyx-1` testnet release/tag) and install the three core binaries:
```powershell
git clone https://github.com/gnolang/gno.git
cd gno
go install ./gnovm/cmd/gno
go install ./contribs/gnodev
go install ./gno.land/cmd/gnokey
```
*(Verify `%USERPROFILE%\go\bin` is in your `PATH`.)*

---

## 2. End-to-End Testnet Deployment Workflow (`onyx-1`)

### Step A: Create/Import Key & Fund from Faucet
```powershell
gnokey add mykey
# Copy your g1... address and request testnet GNOT at https://faucet.gno.land
```

### Step B: Register a Clean Namespace (Recommended)
Deploying under a readable namespace (`gno.land/r/<username>/...`) looks much cleaner for judges than a raw `g1...` address.
- **Registry Realm:** `gno.land/r/gnoland/users/v1` (`Register`)
- **Naming Rules:** Starts with **3 letters**, ends with **3 numbers**, max **20 chars**, only `_` allowed (e.g., `acme001`).
- **Fee:** Typically `1000000ugnot` (1 GNOT).

```powershell
gnokey maketx call `
  --pkgpath "gno.land/r/gnoland/users/v1" `
  --func "Register" `
  --args "yourname001" `
  --gas-fee "1000000ugnot" `
  --gas-wanted "10000000" `
  --send "1000000ugnot" `
  --broadcast `
  --chainid "onyx-1" `
  --remote "https://rpc.latest.testnets.gno.land:443" `
  mykey
```

### Step C: Deploy Pure Package (`/p/`) First, Then Realm (`/r/`)
Dependencies must exist on-chain before any realm that imports them is deployed.

```powershell
gnokey maketx addpkg `
  --pkgpath "gno.land/p/yourname001/mylib" `
  --pkgdir "./p/mylib" `
  --deposit "10000000ugnot" `
  --gas-fee "1000000ugnot" `
  --gas-wanted "20000000" `
  --broadcast `
  --chainid "onyx-1" `
  --remote "https://rpc.latest.testnets.gno.land:443" `
  mykey
```

Then deploy the realm (`gno.land/r/yourname001/myapp`) the same way, and verify it live at:
`https://latest.testnets.gno.land/r/yourname001/myapp`

---

## 3. Testnet Gotchas & Constraints to Watch Out For

1. **Storage Deposits (`--deposit` / `--max-deposit`):**
   - `addpkg` charges a storage fee proportional to the byte delta (~`100ugnot` per byte). Keep a healthy faucet balance and set `--deposit` high enough so deployment doesn't fail mid-flight.
2. **Packages/Realms Are Immutable Once Published:**
   - You cannot overwrite an existing `pkgpath` on `onyx-1`. Develop and iterate locally with `gno test` and `gnodev` first; if you need to redeploy to testnet, bump the path suffix (e.g., `myapp_v1`, `myapp_v2`, or deploy final under `myapp`).
3. **Deploy Order Matters:**
   - Always deploy `/p/` pure packages *before* `/r/` realms that import them, and update `gnomod.toml` / import paths to match the exact deployed paths.
4. **No `"Gno"` Prefix:**
   - Keep the project name and realm name free of the `"Gno"` prefix per hackathon rules.
