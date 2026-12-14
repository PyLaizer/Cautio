package cautio

import (
	"strconv"
	"strings"
	"time"

	"gno.land/p/cautio001/attest"
)

const hexDigits = "0123456789abcdef"

func renderJSON(clean string) string {
	switch {
	case clean == "json/stats":
		return renderJSONStats()
	case strings.HasPrefix(clean, "json/pact/"):
		return renderJSONPact(strings.TrimPrefix(clean, "json/pact/"))
	case strings.HasPrefix(clean, "json/verify/"):
		return renderJSONVerify(strings.TrimPrefix(clean, "json/verify/"))
	case strings.HasPrefix(clean, "json/user/"):
		return renderJSONUser(strings.TrimPrefix(clean, "json/user/"))
	default:
		return jsonError("unknown json route: " + clean)
	}
}

func renderJSONStats() string {
	st := GetStats()
	var b strings.Builder
	b.WriteByte('{')
	b.WriteString(`"totalPacts":`)
	b.WriteString(strconv.FormatUint(st.TotalPacts, 10))
	b.WriteString(`,"sealedPacts":`)
	b.WriteString(strconv.FormatUint(st.SealedPacts, 10))
	b.WriteString(`,"activeFundedPacts":`)
	b.WriteString(strconv.FormatUint(st.ActiveFundedPacts, 10))
	b.WriteString(`,"completedPacts":`)
	b.WriteString(strconv.FormatUint(st.CompletedPacts, 10))
	b.WriteString(`,"totalEscrowed":`)
	b.WriteString(strconv.FormatInt(st.TotalEscrowed, 10))
	b.WriteString(`,"totalPaidOut":`)
	b.WriteString(strconv.FormatInt(st.TotalPaidOut, 10))
	b.WriteString(`,"totalRefunded":`)
	b.WriteString(strconv.FormatInt(st.TotalRefunded, 10))
	b.WriteByte('}')
	return b.String()
}

func renderJSONPact(idStr string) string {
	id, err := strconv.ParseUint(idStr, 10, 64)
	if err != nil || id == 0 {
		return jsonError("invalid pact id")
	}
	p, ok := GetPact(id)
	if !ok {
		return jsonError("pact not found")
	}
	now := time.Now().Unix()
	var b strings.Builder
	writePactJSON(&b, p, now)
	return b.String()
}

func renderJSONVerify(hash string) string {
	valid := attest.ValidateSHA256(hash) == nil
	var ids []uint64
	if valid {
		ids = VerifyHash(hash)
	}

	var b strings.Builder
	b.WriteString(`{"hash":`)
	writeJSONString(&b, hash)
	b.WriteString(`,"valid":`)
	b.WriteString(strconv.FormatBool(valid))
	b.WriteString(`,"verified":`)
	b.WriteString(strconv.FormatBool(len(ids) > 0))
	b.WriteString(`,"pactIds":[`)
	for i, id := range ids {
		if i > 0 {
			b.WriteByte(',')
		}
		b.WriteString(strconv.FormatUint(id, 10))
	}
	b.WriteString("]}")
	return b.String()
}

func renderJSONUser(addrStr string) string {
	addr := address(addrStr)
	if !addr.IsValid() {
		return jsonError("invalid address")
	}
	pacts := ListPactsByUser(addr, 0, userPactsLimit)
	now := time.Now().Unix()

	var b strings.Builder
	b.WriteString(`{"address":`)
	writeJSONString(&b, addrStr)
	b.WriteString(`,"count":`)
	b.WriteString(strconv.Itoa(len(pacts)))
	b.WriteString(`,"pacts":[`)
	for i, p := range pacts {
		if i > 0 {
			b.WriteByte(',')
		}
		writePactJSON(&b, p, now)
	}
	b.WriteString("]}")
	return b.String()
}

func writePactJSON(b *strings.Builder, p PactView, now int64) {
	var vestedNow, withdrawableNow int64
	if p.HasStream {
		vestedNow = p.Stream.VestedAt(now)
		withdrawableNow = p.Stream.Withdrawable(now)
	}

	b.WriteByte('{')
	b.WriteString(`"id":`)
	b.WriteString(strconv.FormatUint(p.ID, 10))
	b.WriteString(`,"kind":`)
	writeJSONString(b, p.Kind.String())
	b.WriteString(`,"status":`)
	writeJSONString(b, p.Status.String())
	b.WriteString(`,"title":`)
	writeJSONString(b, p.Envelope.Title)
	b.WriteString(`,"docHash":`)
	writeJSONString(b, p.Envelope.DocHash)
	b.WriteString(`,"envelopeStatus":`)
	writeJSONString(b, p.Envelope.Status.String())
	b.WriteString(`,"sealed":`)
	b.WriteString(strconv.FormatBool(p.Envelope.Status == attest.StatusSealed))
	b.WriteString(`,"client":`)
	writeJSONString(b, string(p.Client))
	b.WriteString(`,"contractor":`)
	writeJSONString(b, string(p.Contractor))
	b.WriteString(`,"arbitrator":`)
	writeJSONString(b, string(p.Arbitrator))
	b.WriteString(`,"createdAt":`)
	b.WriteString(strconv.FormatInt(p.CreatedAt, 10))
	b.WriteString(`,"expiresAt":`)
	b.WriteString(strconv.FormatInt(p.Envelope.ExpiresAt, 10))
	b.WriteString(`,"sealedAt":`)
	b.WriteString(strconv.FormatInt(p.Envelope.SealedAt, 10))
	b.WriteString(`,"totalDeposited":`)
	b.WriteString(strconv.FormatInt(p.TotalDeposited, 10))
	b.WriteString(`,"totalPaid":`)
	b.WriteString(strconv.FormatInt(p.TotalPaid, 10))
	b.WriteString(`,"totalRefunded":`)
	b.WriteString(strconv.FormatInt(p.TotalRefunded, 10))
	b.WriteString(`,"streamAmount":`)
	b.WriteString(strconv.FormatInt(p.StreamAmount, 10))
	b.WriteString(`,"streamDuration":`)
	b.WriteString(strconv.FormatInt(p.StreamDuration, 10))
	b.WriteString(`,"cliffDuration":`)
	b.WriteString(strconv.FormatInt(p.CliffDuration, 10))
	b.WriteString(`,"hasStream":`)
	b.WriteString(strconv.FormatBool(p.HasStream))
	b.WriteString(`,"vestedNow":`)
	b.WriteString(strconv.FormatInt(vestedNow, 10))
	b.WriteString(`,"withdrawableNow":`)
	b.WriteString(strconv.FormatInt(withdrawableNow, 10))

	if p.HasStream {
		b.WriteString(`,"stream":{"total":`)
		b.WriteString(strconv.FormatInt(p.Stream.Total, 10))
		b.WriteString(`,"withdrawn":`)
		b.WriteString(strconv.FormatInt(p.Stream.Withdrawn, 10))
		b.WriteString(`,"startAt":`)
		b.WriteString(strconv.FormatInt(p.Stream.StartAt, 10))
		b.WriteString(`,"cliffAt":`)
		b.WriteString(strconv.FormatInt(p.Stream.CliffAt, 10))
		b.WriteString(`,"endAt":`)
		b.WriteString(strconv.FormatInt(p.Stream.EndAt, 10))
		b.WriteString(`,"cancelled":`)
		b.WriteString(strconv.FormatBool(p.Stream.Cancelled))
		b.WriteString(`,"cancelledAt":`)
		b.WriteString(strconv.FormatInt(p.Stream.CancelledAt, 10))
		b.WriteByte('}')
	} else {
		b.WriteString(`,"stream":null`)
	}

	b.WriteString(`,"signers":[`)
	for i, s := range p.Envelope.Signers {
		if i > 0 {
			b.WriteByte(',')
		}
		b.WriteString(`{"address":`)
		writeJSONString(b, string(s.Address))
		b.WriteString(`,"signed":`)
		b.WriteString(strconv.FormatBool(s.Signed))
		b.WriteString(`,"signedAt":`)
		b.WriteString(strconv.FormatInt(s.SignedAt, 10))
		b.WriteByte('}')
	}
	b.WriteByte(']')

	b.WriteString(`,"milestones":[`)
	for i, m := range p.Milestones {
		if i > 0 {
			b.WriteByte(',')
		}
		b.WriteString(`{"index":`)
		b.WriteString(strconv.Itoa(i))
		b.WriteString(`,"title":`)
		writeJSONString(b, m.Title)
		b.WriteString(`,"amount":`)
		b.WriteString(strconv.FormatInt(m.Amount, 10))
		b.WriteString(`,"reviewWindow":`)
		b.WriteString(strconv.FormatInt(m.ReviewWindow, 10))
		b.WriteString(`,"deliverableHash":`)
		writeJSONString(b, m.DeliverableHash)
		b.WriteString(`,"deliveredAt":`)
		b.WriteString(strconv.FormatInt(m.DeliveredAt, 10))
		b.WriteString(`,"disputeReason":`)
		writeJSONString(b, m.DisputeReason)
		b.WriteString(`,"status":`)
		writeJSONString(b, m.Status.String())
		b.WriteString(`,"canOptimisticClaim":`)
		b.WriteString(strconv.FormatBool(m.CanOptimisticClaim(now)))
		b.WriteByte('}')
	}
	b.WriteByte(']')

	b.WriteString(`,"now":`)
	b.WriteString(strconv.FormatInt(now, 10))
	b.WriteByte('}')
}

func jsonError(msg string) string {
	var b strings.Builder
	b.WriteString(`{"error":`)
	writeJSONString(&b, msg)
	b.WriteByte('}')
	return b.String()
}

// writeJSONString writes an RFC 8259 compliant quoted JSON string.
func writeJSONString(b *strings.Builder, s string) {
	b.WriteByte('"')
	for i := 0; i < len(s); i++ {
		c := s[i]
		switch c {
		case '"':
			b.WriteString(`\"`)
		case '\\':
			b.WriteString(`\\`)
		case '\b':
			b.WriteString(`\b`)
		case '\f':
			b.WriteString(`\f`)
		case '\n':
			b.WriteString(`\n`)
		case '\r':
			b.WriteString(`\r`)
		case '\t':
			b.WriteString(`\t`)
		default:
			if c < 0x20 {
				b.WriteString(`\u00`)
				b.WriteByte(hexDigits[c>>4])
				b.WriteByte(hexDigits[c&0x0f])
			} else {
				b.WriteByte(c)
			}
		}
	}
	b.WriteByte('"')
}
