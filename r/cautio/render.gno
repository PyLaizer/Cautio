package cautio

import (
	"strconv"
	"strings"
	"time"

	"gno.land/p/cautio001/attest"
	"gno.land/p/cautio001/vesting"
)

const (
	realmPath        = "/r/cautio001/cautio"
	ugnotPerGNOT     = 1_000_000
	progressBarWidth = 20
	recentPactsLimit = 25
	userPactsLimit   = 50
)

// Render serves the read-only gnoweb Markdown UI and JSON endpoints for Cautio.
func Render(path string) string {
	clean := path
	if idx := strings.IndexByte(clean, '?'); idx >= 0 {
		clean = clean[:idx]
	}
	clean = strings.Trim(clean, "/")

	switch {
	case clean == "":
		return renderDashboard()
	case clean == "new":
		return renderNewPactPage()
	case clean == "verify":
		return renderVerifyPrompt()
	case strings.HasPrefix(clean, "verify/"):
		return renderVerifyHash(strings.TrimPrefix(clean, "verify/"))
	case strings.HasPrefix(clean, "pact/"):
		return renderPactDetail(strings.TrimPrefix(clean, "pact/"))
	case strings.HasPrefix(clean, "user/"):
		return renderUserPage(strings.TrimPrefix(clean, "user/"))
	case clean == "json" || strings.HasPrefix(clean, "json/"):
		return renderJSON(clean)
	default:
		return renderNotFound(clean)
	}
}

func renderNav() string {
	return "[Dashboard](" + realmPath + ") · [+ New Pact](" + realmPath + ":new) · [Verify Hash](" + realmPath + ":verify)"
}

func renderDashboard() string {
	st := GetStats()
	recent := ListRecentPacts(0, recentPactsLimit)

	var b strings.Builder
	b.WriteString("# Cautio\n\n")
	b.WriteString("> *Cautio — Sign the document hash. Payment activates automatically. The proof lives on-chain forever.*\n\n")
	b.WriteString(renderNav() + "\n\n")
	b.WriteString("---\n\n")

	b.WriteString("<gno-columns>\n")
	b.WriteString("### Total Pacts\n\n**")
	b.WriteString(strconv.FormatUint(st.TotalPacts, 10))
	b.WriteString("**\n\n|||\n")
	b.WriteString("### Sealed Agreements\n\n**")
	b.WriteString(strconv.FormatUint(st.SealedPacts, 10))
	b.WriteString("**\n\n|||\n")
	b.WriteString("### Active Funded\n\n**")
	b.WriteString(strconv.FormatUint(st.ActiveFundedPacts, 10))
	b.WriteString("**\n")
	b.WriteString("</gno-columns>\n\n")

	b.WriteString("<gno-columns>\n")
	b.WriteString("### Total Escrowed\n\n**")
	b.WriteString(formatUGNOT(st.TotalEscrowed))
	b.WriteString("**\n\n|||\n")
	b.WriteString("### Total Paid Out\n\n**")
	b.WriteString(formatUGNOT(st.TotalPaidOut))
	b.WriteString("**\n")
	b.WriteString("</gno-columns>\n\n")

	b.WriteString("## Recent Pacts\n\n")
	if len(recent) == 0 {
		b.WriteString("_No pacts created yet. [Create the first pact](" + realmPath + ":new) to get started._\n\n")
	} else {
		rows := make([][]string, 0, len(recent))
		for _, p := range recent {
			idStr := strconv.FormatUint(p.ID, 10)
			deposited := "—"
			if p.Kind == KindFunded {
				deposited = formatUGNOT(p.TotalDeposited)
			}
			rows = append(rows, []string{
				"[#" + idStr + "](" + realmPath + ":pact/" + idStr + ")",
				escapeMD(p.Envelope.Title),
				p.Kind.String(),
				strings.ToUpper(p.Status.String()),
				deposited,
				formatTimestamp(p.CreatedAt),
			})
		}
		b.WriteString(renderTable(
			[]string{"ID", "Title", "Kind", "Status", "Escrowed / Deposited", "Created"},
			rows,
		))
		b.WriteString("\n")
	}

	b.WriteString("---\n\n")
	b.WriteString("API: [Protocol Stats JSON](" + realmPath + ":json/stats)\n")
	return b.String()
}

func renderNewPactPage() string {
	var b strings.Builder
	b.WriteString("# Create a New Pact\n\n")
	b.WriteString(renderNav() + "\n\n")
	b.WriteString("---\n\n")

	b.WriteString("## 1. Sign-Only Attestation Pact\n\n")
	b.WriteString("Create a multi-party on-chain document attestation with no escrowed funds. ")
	b.WriteString("Provide a 64-character lowercase hex SHA-256 hash of the agreement document and a comma-separated list of signer addresses.\n\n")

	b.WriteString("<gno-form exec=\"CreateSignOnlyPact\">\n")
	b.WriteString("<gno-input name=\"title\" placeholder=\"Agreement title (e.g. Mutual NDA)\" required=\"true\" />\n")
	b.WriteString("<gno-input name=\"docHash\" placeholder=\"64-char lowercase hex SHA-256 hash\" required=\"true\" />\n")
	b.WriteString("<gno-input name=\"signersCSV\" placeholder=\"Comma-separated signer addresses (g1..., g1...)\" required=\"true\" />\n")
	b.WriteString("<gno-input name=\"expiresInSec\" type=\"number\" placeholder=\"Expiration in seconds (0 for no expiry)\" value=\"0\" />\n")
	b.WriteString("</gno-form>\n\n")

	b.WriteString("---\n\n")

	b.WriteString("## 2. Funded Pact (Escrow + Vesting Stream / Milestones)\n\n")
	b.WriteString("Create a 2-party escrowed agreement that activates automatically once the contractor signs.\n\n")
	b.WriteString("> **Important — Attach Exact Escrow Funds:** You must send the exact sum of `streamAmount + sum(milestoneAmounts)` in `ugnot` with this transaction ")
	b.WriteString("(via `-send <amount>ugnot` in `gnokey` or the send field in Adena). ")
	b.WriteString("Leave `arbitrator` empty if no dispute arbitrator is needed, and leave milestone fields empty for stream-only pacts.\n\n")

	b.WriteString("<gno-form exec=\"CreateFundedPact\">\n")
	b.WriteString("<gno-input name=\"title\" placeholder=\"Agreement title (e.g. Q2 Engineering Retainer)\" required=\"true\" />\n")
	b.WriteString("<gno-input name=\"docHash\" placeholder=\"64-char lowercase hex SHA-256 hash\" required=\"true\" />\n")
	b.WriteString("<gno-input name=\"contractor\" placeholder=\"Contractor address (g1...)\" required=\"true\" />\n")
	b.WriteString("<gno-input name=\"arbitrator\" placeholder=\"Optional arbitrator address (g1... or empty)\" />\n")
	b.WriteString("<gno-input name=\"streamAmount\" type=\"number\" placeholder=\"Stream amount in ugnot (0 if none)\" value=\"0\" />\n")
	b.WriteString("<gno-input name=\"streamDurationSec\" type=\"number\" placeholder=\"Stream duration in seconds (0 if no stream)\" value=\"0\" />\n")
	b.WriteString("<gno-input name=\"cliffSec\" type=\"number\" placeholder=\"Cliff duration in seconds (0 if none)\" value=\"0\" />\n")
	b.WriteString("<gno-input name=\"milestoneTitlesCSV\" placeholder=\"Comma-separated milestone titles (or empty)\" />\n")
	b.WriteString("<gno-input name=\"milestoneAmountsCSV\" placeholder=\"Comma-separated milestone amounts in ugnot (or empty)\" />\n")
	b.WriteString("<gno-input name=\"reviewWindowSec\" type=\"number\" placeholder=\"Milestone review window in seconds (e.g. 259200)\" value=\"0\" />\n")
	b.WriteString("<gno-input name=\"signDeadlineSec\" type=\"number\" placeholder=\"Signing deadline in seconds (0 for no deadline)\" value=\"0\" />\n")
	b.WriteString("</gno-form>\n")

	return b.String()
}

func renderPactDetail(idStr string) string {
	id, err := strconv.ParseUint(idStr, 10, 64)
	if err != nil || id == 0 {
		return renderNotFound("pact/" + idStr)
	}
	p, ok := GetPact(id)
	if !ok {
		return renderNotFound("pact/" + idStr)
	}

	now := time.Now().Unix()
	idCanonical := strconv.FormatUint(p.ID, 10)

	verificationBadge := p.Envelope.Status.String()
	if p.Envelope.Status == attest.StatusSealed {
		verificationBadge = "SEALED & VERIFIED"
	}

	var b strings.Builder
	b.WriteString("# Pact #" + idCanonical + " — " + escapeMD(p.Envelope.Title) + "\n\n")
	b.WriteString(renderNav() + "\n\n")
	b.WriteString("**Kind:** `" + p.Kind.String() + "` · **Status:** `" + strings.ToUpper(p.Status.String()) + "` · **Attestation:** **" + verificationBadge + "**\n\n")
	b.WriteString("---\n\n")

	// Document Attestation Box
	b.WriteString("## Document Attestation\n\n")
	b.WriteString("- **SHA-256 Document Hash:** `" + p.Envelope.DocHash + "` ([Verify Hash](" + realmPath + ":verify/" + p.Envelope.DocHash + "))\n")
	b.WriteString("- **Creator / Client:** [" + string(p.Client) + "](" + realmPath + ":user/" + string(p.Client) + ")\n")
	if p.Contractor != "" {
		b.WriteString("- **Contractor:** [" + string(p.Contractor) + "](" + realmPath + ":user/" + string(p.Contractor) + ")\n")
	}
	if p.Arbitrator != "" {
		b.WriteString("- **Arbitrator:** [" + string(p.Arbitrator) + "](" + realmPath + ":user/" + string(p.Arbitrator) + ")\n")
	}
	b.WriteString("- **Created At:** " + formatTimestamp(p.CreatedAt) + "\n")
	if p.Envelope.SealedAt > 0 {
		b.WriteString("- **Sealed At:** " + formatTimestamp(p.Envelope.SealedAt) + "\n")
	}
	if p.Envelope.ExpiresAt > 0 {
		b.WriteString("- **Expires At:** " + formatTimestamp(p.Envelope.ExpiresAt) + "\n")
	}
	if p.Kind == KindFunded {
		remaining := p.TotalDeposited - p.TotalPaid - p.TotalRefunded
		if remaining < 0 {
			remaining = 0
		}
		b.WriteString("- **Total Deposited:** " + formatUGNOT(p.TotalDeposited) + "\n")
		b.WriteString("- **Total Paid Out:** " + formatUGNOT(p.TotalPaid) + "\n")
		b.WriteString("- **Total Refunded:** " + formatUGNOT(p.TotalRefunded) + "\n")
		b.WriteString("- **Remaining in Escrow:** " + formatUGNOT(remaining) + "\n")
	}
	b.WriteString("\n")

	// Signers Table
	b.WriteString("## Signers (" + strconv.Itoa(p.Envelope.SignedCount()) + "/" + strconv.Itoa(len(p.Envelope.Signers)) + ")\n\n")
	signerRows := make([][]string, 0, len(p.Envelope.Signers))
	for _, s := range p.Envelope.Signers {
		signedText := "No"
		if s.Signed {
			signedText = "Yes"
		}
		signerRows = append(signerRows, []string{
			"[" + string(s.Address) + "](" + realmPath + ":user/" + string(s.Address) + ")",
			signedText,
			formatTimestamp(s.SignedAt),
		})
	}
	b.WriteString(renderTable([]string{"Address", "Signed", "Signed At"}, signerRows))
	b.WriteString("\n")

	// Retainer Stream Section
	if p.Kind == KindFunded && p.StreamAmount > 0 {
		b.WriteString("## Retainer Stream\n\n")
		if p.HasStream {
			vested := p.Stream.VestedAt(now)
			withdrawable := p.Stream.Withdrawable(now)
			b.WriteString("**Vesting Progress:** `" + renderProgressBar(vested, p.Stream.Total, progressBarWidth) + "`\n\n")
			b.WriteString("- **Total Stream:** " + formatUGNOT(p.Stream.Total) + "\n")
			b.WriteString("- **Vested Now:** " + formatUGNOT(vested) + "\n")
			b.WriteString("- **Withdrawn:** " + formatUGNOT(p.Stream.Withdrawn) + "\n")
			b.WriteString("- **Withdrawable Now:** " + formatUGNOT(withdrawable) + "\n")
			b.WriteString("- **Start At:** " + formatTimestamp(p.Stream.StartAt) + "\n")
			b.WriteString("- **Cliff At:** " + formatTimestamp(p.Stream.CliffAt) + "\n")
			b.WriteString("- **End At:** " + formatTimestamp(p.Stream.EndAt) + "\n")
			if p.Stream.Cancelled {
				b.WriteString("- **Stream Status:** Cancelled at " + formatTimestamp(p.Stream.CancelledAt) + "\n")
			}
			b.WriteString("\n")
		} else {
			b.WriteString("_Stream activates automatically once all required signers sign._\n\n")
			b.WriteString("- **Configured Amount:** " + formatUGNOT(p.StreamAmount) + "\n")
			b.WriteString("- **Configured Duration:** " + formatDuration(p.StreamDuration) + "\n")
			b.WriteString("- **Configured Cliff:** " + formatDuration(p.CliffDuration) + "\n\n")
		}
	}

	// Milestones Section
	if len(p.Milestones) > 0 {
		b.WriteString("## Milestones\n\n")
		msRows := make([][]string, 0, len(p.Milestones))
		for i, m := range p.Milestones {
			deliv := "—"
			if m.DeliverableHash != "" {
				deliv = "`" + shortHash(m.DeliverableHash) + "`"
			}
			claimStatus := "N/A"
			if m.Status == vesting.MilestoneDelivered {
				if m.CanOptimisticClaim(now) {
					claimStatus = "Claimable now"
				} else if now >= m.DeliveredAt {
					elapsed := now - m.DeliveredAt
					if m.ReviewWindow > elapsed {
						claimStatus = "In " + strconv.FormatInt(m.ReviewWindow-elapsed, 10) + "s"
					} else {
						claimStatus = "In 0s"
					}
				} else {
					wait := m.DeliveredAt - now
					if m.ReviewWindow > maxInt64-wait {
						claimStatus = "Pending review"
					} else {
						claimStatus = "In " + strconv.FormatInt(wait+m.ReviewWindow, 10) + "s"
					}
				}
			}
			reason := "—"
			if m.DisputeReason != "" {
				reason = escapeMD(m.DisputeReason)
			}
			msRows = append(msRows, []string{
				strconv.Itoa(i),
				escapeMD(m.Title),
				formatUGNOT(m.Amount),
				m.Status.String(),
				deliv,
				claimStatus,
				reason,
			})
		}
		b.WriteString(renderTable(
			[]string{"#", "Title", "Amount", "Status", "Deliverable Hash", "Optimistic Claim", "Dispute Reason"},
			msRows,
		))
		b.WriteString("\n")
	}

	// Contextual Interactive Actions
	renderPactActions(&b, p, idCanonical)

	b.WriteString("---\n\n")
	b.WriteString("API: [Pact JSON](" + realmPath + ":json/pact/" + idCanonical + ")\n")
	return b.String()
}

func renderPactActions(b *strings.Builder, p PactView, idStr string) {
	hasPendingMilestones := false
	for _, m := range p.Milestones {
		if m.Status == vesting.MilestoneDelivered || m.Status == vesting.MilestoneDisputed {
			hasPendingMilestones = true
			break
		}
	}

	switch p.Status {
	case PactPending:
		b.WriteString("## Actions\n\n")
		b.WriteString("Quick links: [Sign Pact](" + txLink("SignPact", "pactID", idStr) + ") · [Cancel Pact](" + txLink("CancelPact", "pactID", idStr) + ")\n\n")

		b.WriteString("### Sign Pact\n\n")
		b.WriteString("<gno-form exec=\"SignPact\">\n")
		b.WriteString("<gno-input name=\"pactID\" type=\"number\" value=\"" + idStr + "\" readonly=\"true\" />\n")
		b.WriteString("</gno-form>\n\n")

		b.WriteString("### Cancel Pact\n\n")
		b.WriteString("<gno-form exec=\"CancelPact\">\n")
		b.WriteString("<gno-input name=\"pactID\" type=\"number\" value=\"" + idStr + "\" readonly=\"true\" />\n")
		b.WriteString("</gno-form>\n\n")

	case PactActive:
		b.WriteString("## Actions\n\n")
		if p.HasStream && !p.Stream.Cancelled {
			b.WriteString("### Withdraw Vested Stream\n\n")
			b.WriteString("Quick link: [WithdrawStream](" + txLink("WithdrawStream", "pactID", idStr) + ")\n\n")
			b.WriteString("<gno-form exec=\"WithdrawStream\">\n")
			b.WriteString("<gno-input name=\"pactID\" type=\"number\" value=\"" + idStr + "\" readonly=\"true\" />\n")
			b.WriteString("</gno-form>\n\n")
		}

		if len(p.Milestones) > 0 {
			b.WriteString("### Deliver Milestone (Contractor)\n\n")
			b.WriteString("<gno-form exec=\"DeliverMilestone\">\n")
			b.WriteString("<gno-input name=\"pactID\" type=\"number\" value=\"" + idStr + "\" readonly=\"true\" />\n")
			b.WriteString("<gno-input name=\"milestoneIdx\" type=\"number\" placeholder=\"Milestone index (0-based)\" value=\"0\" required=\"true\" />\n")
			b.WriteString("<gno-input name=\"deliverableHash\" placeholder=\"64-char lowercase hex SHA-256 hash\" required=\"true\" />\n")
			b.WriteString("</gno-form>\n\n")

			renderMilestoneSettlementForms(b, p, idStr)
		}

		b.WriteString("### Cancel Active Pact\n\n")
		b.WriteString("Quick link: [CancelPact](" + txLink("CancelPact", "pactID", idStr) + ")\n\n")
		b.WriteString("<gno-form exec=\"CancelPact\">\n")
		b.WriteString("<gno-input name=\"pactID\" type=\"number\" value=\"" + idStr + "\" readonly=\"true\" />\n")
		b.WriteString("</gno-form>\n\n")

	case PactCancelled:
		if p.Kind == KindFunded && hasPendingMilestones {
			b.WriteString("## Remaining Milestone Settlement Actions\n\n")
			renderMilestoneSettlementForms(b, p, idStr)
		}
	}
}

func renderMilestoneSettlementForms(b *strings.Builder, p PactView, idStr string) {
	b.WriteString("### Approve Milestone (Client)\n\n")
	b.WriteString("<gno-form exec=\"ApproveMilestone\">\n")
	b.WriteString("<gno-input name=\"pactID\" type=\"number\" value=\"" + idStr + "\" readonly=\"true\" />\n")
	b.WriteString("<gno-input name=\"milestoneIdx\" type=\"number\" placeholder=\"Milestone index (0-based)\" value=\"0\" required=\"true\" />\n")
	b.WriteString("</gno-form>\n\n")

	b.WriteString("### Claim Milestone Optimistically (Contractor)\n\n")
	b.WriteString("<gno-form exec=\"ClaimMilestone\">\n")
	b.WriteString("<gno-input name=\"pactID\" type=\"number\" value=\"" + idStr + "\" readonly=\"true\" />\n")
	b.WriteString("<gno-input name=\"milestoneIdx\" type=\"number\" placeholder=\"Milestone index (0-based)\" value=\"0\" required=\"true\" />\n")
	b.WriteString("</gno-form>\n\n")

	b.WriteString("### Dispute Milestone (Client)\n\n")
	b.WriteString("<gno-form exec=\"DisputeMilestone\">\n")
	b.WriteString("<gno-input name=\"pactID\" type=\"number\" value=\"" + idStr + "\" readonly=\"true\" />\n")
	b.WriteString("<gno-input name=\"milestoneIdx\" type=\"number\" placeholder=\"Milestone index (0-based)\" value=\"0\" required=\"true\" />\n")
	b.WriteString("<gno-input name=\"reason\" placeholder=\"Dispute reason (max 280 bytes)\" required=\"true\" />\n")
	b.WriteString("</gno-form>\n\n")

	b.WriteString("### Refund Milestone (Contractor)\n\n")
	b.WriteString("<gno-form exec=\"RefundMilestone\">\n")
	b.WriteString("<gno-input name=\"pactID\" type=\"number\" value=\"" + idStr + "\" readonly=\"true\" />\n")
	b.WriteString("<gno-input name=\"milestoneIdx\" type=\"number\" placeholder=\"Milestone index (0-based)\" value=\"0\" required=\"true\" />\n")
	b.WriteString("</gno-form>\n\n")

	if p.Arbitrator != "" {
		b.WriteString("### Resolve Dispute (Arbitrator)\n\n")
		b.WriteString("<gno-form exec=\"ResolveDispute\">\n")
		b.WriteString("<gno-input name=\"pactID\" type=\"number\" value=\"" + idStr + "\" readonly=\"true\" />\n")
		b.WriteString("<gno-input name=\"milestoneIdx\" type=\"number\" placeholder=\"Milestone index (0-based)\" value=\"0\" required=\"true\" />\n")
		b.WriteString("<gno-select name=\"releaseToContractor\" value=\"true\" selected=\"true\" />\n")
		b.WriteString("<gno-select name=\"releaseToContractor\" value=\"false\" />\n")
		b.WriteString("</gno-form>\n\n")
	}
}

func renderVerifyPrompt() string {
	var b strings.Builder
	b.WriteString("# Document Hash Verifier\n\n")
	b.WriteString(renderNav() + "\n\n")
	b.WriteString("---\n\n")
	b.WriteString("Verify whether a document's SHA-256 digest has been sealed on-chain by Cautio.\n\n")
	b.WriteString("### How to Verify\n\n")
	b.WriteString("1. Compute the lowercase 64-character hex SHA-256 digest of your document locally (e.g. `sha256sum agreement.pdf`).\n")
	b.WriteString("2. Navigate to:\n\n")
	b.WriteString("```\n" + realmPath + ":verify/<64-hex-sha256>\n```\n\n")
	b.WriteString("Or query the JSON endpoint:\n\n")
	b.WriteString("```\n" + realmPath + ":json/verify/<64-hex-sha256>\n```\n")
	return b.String()
}

func renderVerifyHash(hash string) string {
	var b strings.Builder
	b.WriteString("# Document Hash Verification\n\n")
	b.WriteString(renderNav() + "\n\n")
	b.WriteString("---\n\n")

	if err := attest.ValidateSHA256(hash); err != nil {
		b.WriteString("**INVALID HASH** — `" + escapeCodeSpan(hash) + "`\n\n")
		b.WriteString("A valid SHA-256 digest must be exactly 64 lowercase hexadecimal characters (`0-9`, `a-f`).\n")
		return b.String()
	}

	b.WriteString("**Queried SHA-256:** `" + hash + "`\n\n")
	ids := VerifyHash(hash)
	if len(ids) == 0 {
		b.WriteString("### NOT FOUND — No sealed pact matches this SHA-256 digest\n\n")
		b.WriteString("No sealed agreement on Cautio currently attests to this document hash. ")
		b.WriteString("Note that pending (unsealed) pacts are not listed as verified until all required signers have signed.\n\n")
	} else {
		b.WriteString("### VERIFIED — Sealed on-chain\n\n")
		b.WriteString("Found **" + strconv.Itoa(len(ids)) + "** sealed pact(s) matching this SHA-256 digest:\n\n")
		rows := make([][]string, 0, len(ids))
		for _, id := range ids {
			p, ok := GetPact(id)
			if !ok {
				continue
			}
			idStr := strconv.FormatUint(p.ID, 10)
			rows = append(rows, []string{
				"[#" + idStr + "](" + realmPath + ":pact/" + idStr + ")",
				escapeMD(p.Envelope.Title),
				p.Kind.String(),
				strconv.Itoa(p.Envelope.SignedCount()) + "/" + strconv.Itoa(len(p.Envelope.Signers)),
				formatTimestamp(p.Envelope.SealedAt),
			})
		}
		b.WriteString(renderTable([]string{"Pact", "Title", "Kind", "Signers", "Sealed At"}, rows))
		b.WriteString("\n")
	}

	b.WriteString("---\n\n")
	b.WriteString("API: [Verify JSON](" + realmPath + ":json/verify/" + hash + ")\n")
	return b.String()
}

func renderUserPage(addrStr string) string {
	var b strings.Builder
	b.WriteString("# User Agreement History\n\n")
	b.WriteString(renderNav() + "\n\n")
	b.WriteString("---\n\n")

	addr := address(addrStr)
	if !addr.IsValid() {
		b.WriteString("**Invalid address** — `" + escapeCodeSpan(addrStr) + "`\n\n")
		b.WriteString("Please provide a valid Gno Bech32 address.\n")
		return b.String()
	}

	pacts := ListPactsByUser(addr, 0, userPactsLimit)

	var sealedCount int
	var fundedCount int
	for _, p := range pacts {
		if p.Envelope.Status == attest.StatusSealed {
			sealedCount++
		}
		if p.Kind == KindFunded {
			fundedCount++
		}
	}

	totalLabel := strconv.Itoa(len(pacts))
	if len(pacts) == userPactsLimit {
		totalLabel += " (showing latest " + strconv.Itoa(userPactsLimit) + ")"
	}

	b.WriteString("**Address:** `" + addrStr + "`\n\n")
	b.WriteString("**Total Pacts:** " + totalLabel + " · **Sealed:** " + strconv.Itoa(sealedCount) + " · **Funded:** " + strconv.Itoa(fundedCount) + "\n\n")

	if len(pacts) == 0 {
		b.WriteString("_No pacts found for this address._\n\n")
	} else {
		rows := make([][]string, 0, len(pacts))
		for _, p := range pacts {
			idStr := strconv.FormatUint(p.ID, 10)
			rows = append(rows, []string{
				"[#" + idStr + "](" + realmPath + ":pact/" + idStr + ")",
				escapeMD(p.Envelope.Title),
				userRoles(p, addr),
				p.Kind.String(),
				strings.ToUpper(p.Status.String()),
				formatTimestamp(p.CreatedAt),
			})
		}
		b.WriteString(renderTable([]string{"ID", "Title", "Role(s)", "Kind", "Status", "Created"}, rows))
		b.WriteString("\n")
	}

	b.WriteString("---\n\n")
	b.WriteString("API: [User JSON](" + realmPath + ":json/user/" + addrStr + ")\n")
	return b.String()
}

func renderNotFound(route string) string {
	var b strings.Builder
	b.WriteString("# 404 — Page Not Found\n\n")
	b.WriteString(renderNav() + "\n\n")
	b.WriteString("---\n\n")
	b.WriteString("The requested Cautio route `" + escapeCodeSpan(route) + "` does not exist.\n\n")
	b.WriteString("[Return to Dashboard](" + realmPath + ")\n")
	return b.String()
}

func userRoles(p PactView, addr address) string {
	var roles []string
	if p.Client == addr {
		roles = append(roles, "Client")
	}
	if p.Contractor == addr {
		roles = append(roles, "Contractor")
	}
	if p.Arbitrator == addr {
		roles = append(roles, "Arbitrator")
	}
	if p.Envelope.IsSigner(addr) && p.Client != addr && p.Contractor != addr {
		roles = append(roles, "Signer")
	}
	if len(roles) == 0 {
		return "Participant"
	}
	return strings.Join(roles, ", ")
}

// escapeMD neutralizes Markdown table delimiters, links, code spans, line breaks,
// and HTML/Gno tags in untrusted user-supplied text.
func escapeMD(s string) string {
	var b strings.Builder
	b.Grow(len(s))
	for i := 0; i < len(s); i++ {
		switch s[i] {
		case '\\':
			b.WriteString("\\\\")
		case '|':
			b.WriteString("\\|")
		case '<':
			b.WriteString("&lt;")
		case '>':
			b.WriteString("&gt;")
		case '`':
			b.WriteString("\\`")
		case '[':
			b.WriteString("\\[")
		case ']':
			b.WriteString("\\]")
		case '\r', '\n':
			b.WriteByte(' ')
		default:
			b.WriteByte(s[i])
		}
	}
	return b.String()
}

// escapeCodeSpan strips characters that break CommonMark inline code spans
// (backticks and newlines, since backslashes are literal inside code spans).
func escapeCodeSpan(s string) string {
	var b strings.Builder
	b.Grow(len(s))
	for i := 0; i < len(s); i++ {
		switch s[i] {
		case '`', '\r', '\n':
			b.WriteByte(' ')
		default:
			b.WriteByte(s[i])
		}
	}
	return b.String()
}

func renderTable(headers []string, rows [][]string) string {
	var b strings.Builder
	b.WriteString("| ")
	b.WriteString(strings.Join(headers, " | "))
	b.WriteString(" |\n|")
	for range headers {
		b.WriteString(" --- |")
	}
	b.WriteByte('\n')
	for _, row := range rows {
		b.WriteString("| ")
		b.WriteString(strings.Join(row, " | "))
		b.WriteString(" |\n")
	}
	return b.String()
}

// renderProgressBar renders a pure integer-math ASCII/Unicode progress bar.
func renderProgressBar(numerator, denominator int64, width int) string {
	if width <= 0 {
		width = progressBarWidth
	}
	var pct int64
	var filled int
	if denominator > 0 && numerator > 0 {
		if numerator >= denominator {
			pct = 100
			filled = width
		} else {
			if numerator > maxInt64/100 {
				denomDiv := denominator / 100
				if denomDiv > 0 {
					pct = numerator / denomDiv
				}
			} else {
				pct = (numerator * 100) / denominator
			}
			if pct > 100 {
				pct = 100
			}
			w64 := int64(width)
			if numerator > maxInt64/w64 {
				denomDiv := denominator / w64
				if denomDiv > 0 {
					filled = int(numerator / denomDiv)
				}
			} else {
				filled = int((numerator * w64) / denominator)
			}
			if filled > width {
				filled = width
			}
		}
	}
	return "[" + strings.Repeat("█", filled) + strings.Repeat("░", width-filled) + "] " + strconv.FormatInt(pct, 10) + "%"
}

func txLink(fn string, kv ...string) string {
	var b strings.Builder
	b.WriteString(realmPath)
	b.WriteString("$help&func=")
	b.WriteString(fn)
	for i := 0; i+1 < len(kv); i += 2 {
		b.WriteByte('&')
		b.WriteString(kv[i])
		b.WriteByte('=')
		b.WriteString(kv[i+1])
	}
	return b.String()
}

func formatUGNOT(amt int64) string {
	neg := amt < 0
	var uabs uint64
	if neg {
		uabs = uint64(-(amt + 1)) + 1
	} else {
		uabs = uint64(amt)
	}
	whole := uabs / ugnotPerGNOT
	frac := uabs % ugnotPerGNOT

	var gnot string
	if frac == 0 {
		gnot = strconv.FormatUint(whole, 10)
	} else {
		fracStr := strconv.FormatUint(frac, 10)
		if len(fracStr) < 6 {
			const zeros = "000000"
			fracStr = zeros[:6-len(fracStr)] + fracStr
		}
		fracStr = strings.TrimRight(fracStr, "0")
		gnot = strconv.FormatUint(whole, 10) + "." + fracStr
	}
	if neg {
		gnot = "-" + gnot
	}
	return strconv.FormatInt(amt, 10) + " ugnot (" + gnot + " GNOT)"
}

func formatTimestamp(ts int64) string {
	if ts <= 0 {
		return "—"
	}
	return time.Unix(ts, 0).UTC().Format("2006-01-02 15:04:05 UTC")
}

func formatDuration(sec int64) string {
	if sec <= 0 {
		return "0s"
	}
	s := strconv.FormatInt(sec, 10) + "s"
	if sec >= 86400 && sec%86400 == 0 {
		return s + " (" + strconv.FormatInt(sec/86400, 10) + "d)"
	}
	if sec >= 3600 && sec%3600 == 0 {
		return s + " (" + strconv.FormatInt(sec/3600, 10) + "h)"
	}
	if sec >= 60 && sec%60 == 0 {
		return s + " (" + strconv.FormatInt(sec/60, 10) + "m)"
	}
	return s
}

func shortHash(h string) string {
	if len(h) <= 16 {
		return h
	}
	return h[:8] + "..." + h[len(h)-8:]
}
