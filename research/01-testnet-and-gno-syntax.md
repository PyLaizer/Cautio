# 01 — Active Testnet & Current Gno Syntax / Stdlib (Dec 2026)

> Research for the **Gnome Tavern Hackathon** (Nov 23 – Dec 18, 2026).

---

## 1. Active Testnet: Onyx (`onyx-1`)

The hackathon requires a **live deployment on the Gno.land testnet**.

| Field | Value |
| :--- | :--- |
| **Network** | Onyx Testnet |
| **Chain ID** | `onyx-1` |
| **RPC Endpoint** | `https://rpc.latest.testnets.gno.land:443` *(community fallback: `https://gno.rpc.testnet.cumulo.me`)* |
| **Gnoweb UI** | `https://latest.testnets.gno.land` |
| **Faucet** | `https://faucet.gno.land` (Gno Faucet Hub) |
| **Explorer** | `https://gnoscan.io` |
| **Docs** | `https://docs.gno.land` |

*(For reference, Mainnet is `gnoland-1` at `https://rpc.gno.land` / `https://gno.land`, with no faucet.)*

---

## 2. Project Configuration (`gnomod.toml`)

Gno uses `gnomod.toml` (not `go.mod` or legacy `gno.mod`) at the root of every package or realm directory. Generate it with `gno mod init`:

```toml
module = "gno.land/r/<namespace>/<realmname>"
gno = "0.9"
```

---

## 3. Modern Gno Syntax & Realm Crossing (`cur realm`)

Older Gno tutorials used `std` and implicit crossing. **Modern Gno (2026)** uses explicit realm crossing with `cur realm` as the first parameter:

### Defining a Crossing Function (in a `/r/` realm)
- Any public state-mutating or caller-aware function that can be crossed into takes `cur realm` as **parameter index `0`**.
- `cur realm` is **not** allowed in pure packages (`/p/`).
- `cur` is an ephemeral capability token for the active call frame (distinct from the `chain/runtime.Realm` struct).

```go
package myrealm

import (
    "chain/runtime"
)

// Crossing function callable by users or other realms
func Deposit(cur realm, amount int64) error {
    // Immediate caller realm / address
    prev := cur.Previous()
    _ = prev.Address()
    _ = prev.PkgPath()

    // Optional: restrict to direct EOA calls only (blocks MsgRun / contract calls)
    runtime.AssertOriginCall()

    return nil
}
```

### Calling Another Realm's Crossing Function
Use the `cross(...)` wrapper when crossing into another realm:

```go
myrealm.Deposit(cross(myrealm), 1000)
```

---

## 4. Standard Library (`stdlib`) Changes

Legacy `import "std"` has been replaced by dedicated `chain` packages alongside deterministic Go-compatible packages:

### Gno Chain Packages
- **`chain`**: Core blockchain types and helpers (coins: `Coin`, `Coins`, block height/time, events, etc.).
- **`chain/runtime`**: Execution context & guards:
  - `runtime.AssertOriginCall()` — panics if caller is not a direct EOA (`MsgCall`).
  - `chain/runtime/unsafe` — low-level helpers (`unsafe.OriginCaller()`, `unsafe.PreviousRealm()`).
- **`chain/banker`**: Native coin ledger & transfers:
  - `banker.NewBanker(banker.<BankerType>, cur)`
  - `BankerTypeReadonly` — read balances.
  - `BankerTypeOriginSend` — spend coins sent with the transaction (`OriginSend`).
  - `BankerTypeRealmSend` — transfer coins owned by the realm.
  - `BankerTypeRealmIssue` — mint/issue coins (for realms with issuance capability).
- **`chain/markdown`**: On-chain Markdown escaping/sanitizing utilities.

### Classic Go-Compatible Stdlib (Deterministic Subset)
`strings`, `bytes`, `strconv`, `math`, `sort`, `time`, `errors`, `testing`, `crypto/sha256`, `crypto/cipher`, `encoding/binary`, `encoding/base64`, etc. *(No OS, filesystem, network, or nondeterministic reflection.)*

---

## 5. Key On-Chain Pure Packages (`gno.land/p/...`)

Prefer versioned `p/nt/...` core pure packages instead of legacy `p/demo/...`:

| Package | Purpose |
| :--- | :--- |
| `gno.land/p/nt/avl/v0` | Deterministic sorted AVL tree (use instead of native Go maps for large/ordered on-chain state) |
| `gno.land/p/nt/ufmt/v0` | Lightweight string formatting (`ufmt.Sprintf`) without heavy reflection |
| `gno.land/p/nt/ownable/v0` | Owner-gated access control (ownership check, transfer, drop) |
| `gno.land/p/nt/mux/v0` | Lightweight URL path router for `Render(path string) string` |
| `gno.land/p/nt/grc20/v0` | Standard fungible token (GRC20) interface & helpers |
| `gno.land/p/nt/markdown/sanitize/v0` | Markdown sanitization for safe `gnoweb` rendering |
| `gno.land/p/moul/txlink/v0` | Generates clickable transaction links/buttons in `gnoweb` Markdown UIs |

*(Verify exact available packages on `onyx-1` via `gno doc` or `https://latest.testnets.gno.land` before importing.)*

---

## 6. Testing Context Overrides (`_test.gno`)

Gno's `testing` package lets you simulate callers and realm contexts in unit tests (`gno test`):
- **`testing.SetOriginCaller(addr)`** — sets the simulated transaction signer (`OriginCaller`) for access-control tests.
- **`testing.SetRealm(rlm)`** — sets the active realm frame using:
  - `testing.NewUserRealm(addr)` (simulate an EOA user)
  - `testing.NewCodeRealm("gno.land/r/...")` (simulate another realm calling your contract)

---

## Key Takeaways for Our Hackathon Build
1. **Target `onyx-1`** (`https://rpc.latest.testnets.gno.land:443`) from day one—avoid old `std` or `p/demo/` snippets from 2024–2025 tutorials.
2. **Use `cur realm` + `cross(...)` + `gnomod.toml`** cleanly; Technical Quality is **40%** of the score.
3. **Use `p/nt/avl/v0`, `p/nt/mux/v0`, `p/nt/ownable/v0`, and `p/moul/txlink/v0`** to ship fast with idiomatic, battle-tested Gno patterns.
4. **Write thorough `_test.gno` tests** with `testing.SetOriginCaller` and `testing.SetRealm` to lock down that 40% Technical Quality score.
