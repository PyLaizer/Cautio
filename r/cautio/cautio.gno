package cautio

import (
	"chain"
	"chain/banker"
	"chain/runtime/unsafe"
	"strconv"
	"strings"
	"time"

	"gno.land/p/cautio001/attest"
	"gno.land/p/cautio001/vesting"
)

const (
	ugnotDenom    = "ugnot"
	maxMilestones = 25
	maxInt64      = int64(^uint64(0) >> 1)
)

func requireCurrent(_ int, rlm realm) {
	if !rlm.IsCurrent() {
		panic("cautio: must be called as crossing function")
	}
}

func requireUserCall(_ int, rlm realm) {
	if !rlm.Previous().IsUserCall() {
		panic("cautio: direct user call required")
	}
}

func requireNoCoins() {
	if len(unsafe.OriginSend()) > 0 {
		panic("cautio: unexpected coins sent")
	}
}

func safeAddInt64(a, b int64) int64 {
	if a < 0 || b < 0 || a > maxInt64-b {
		panic("cautio: integer overflow")
	}
	return a + b
}

func sendUGNOT(to address, amount int64, rlm realm) {
	if amount <= 0 {
		return
	}
	b := banker.NewBanker(banker.BankerTypeRealmSend, rlm)
	b.SendCoins(rlm.Address(), to, chain.NewCoins(chain.NewCoin(ugnotDenom, amount)))
}

func mustGetMilestone(p *pact, idx int) *vesting.Milestone {
	if idx < 0 || idx >= len(p.milestones) {
		panic("cautio: milestone index out of range")
	}
	return p.milestones[idx]
}

func tryMarkCompleted(p *pact) {
	if p.status == PactActive && p.allSettled() {
		p.status = PactCompleted
		stats.ActiveFundedPacts--
		stats.CompletedPacts++
		chain.Emit("PactCompleted", "id", strconv.FormatUint(p.id, 10))
	}
}

func parseSignersCSV(signersCSV string) []address {
	trimmed := strings.TrimSpace(signersCSV)
	if trimmed == "" {
		panic("cautio: signersCSV cannot be empty")
	}
	parts := strings.SplitN(trimmed, ",", 52)
	signers := make([]address, 0, len(parts))
	for _, part := range parts {
		s := strings.TrimSpace(part)
		if s == "" {
			panic("cautio: empty signer address in signersCSV")
		}
		addr := address(s)
		if !addr.IsValid() {
			panic("cautio: invalid signer address")
		}
		signers = append(signers, addr)
	}
	return signers
}

func parseMilestones(titlesCSV, amountsCSV string, reviewWindowSec int64) ([]*vesting.Milestone, int64) {
	tTrim := strings.TrimSpace(titlesCSV)
	aTrim := strings.TrimSpace(amountsCSV)
	if tTrim == "" && aTrim == "" {
		return nil, 0
	}
	if tTrim == "" || aTrim == "" {
		panic("cautio: milestone titles and amounts must both be provided or both be empty")
	}

	titles := strings.Split(tTrim, ",")
	amounts := strings.Split(aTrim, ",")
	if len(titles) != len(amounts) {
		panic("cautio: milestone titles and amounts length mismatch")
	}
	if len(titles) > maxMilestones {
		panic("cautio: too many milestones (max 25)")
	}

	milestones := make([]*vesting.Milestone, 0, len(titles))
	var total int64
	for i := 0; i < len(titles); i++ {
		amtStr := strings.TrimSpace(amounts[i])
		amt, err := strconv.ParseInt(amtStr, 10, 64)
		if err != nil {
			panic("cautio: invalid milestone amount: " + amtStr)
		}
		m, err := vesting.NewMilestone(titles[i], amt, reviewWindowSec)
		if err != nil {
			panic(err.Error())
		}
		total = safeAddInt64(total, amt)
		milestones = append(milestones, m)
	}
	return milestones, total
}

// CreateSignOnlyPact creates a multi-party attestation pact with no escrowed funds.
func CreateSignOnlyPact(cur realm, title, docHash, signersCSV string, expiresInSec int64) uint64 {
	requireCurrent(0, cur)
	requireNoCoins()

	creator := cur.Previous().Address()
	now := time.Now().Unix()

	if expiresInSec < 0 {
		panic("cautio: expiresInSec cannot be negative")
	}
	var expiresAt int64
	if expiresInSec > 0 {
		expiresAt = safeAddInt64(now, expiresInSec)
	}

	signers := parseSignersCSV(signersCSV)
	env, err := attest.NewEnvelope(docHash, title, creator, signers, now, expiresAt)
	if err != nil {
		panic(err.Error())
	}

	id := nextPactID
	nextPactID++

	p := &pact{
		id:        id,
		kind:      KindSignOnly,
		status:    PactPending,
		client:    creator,
		envelope:  env,
		createdAt: now,
	}

	savePact(p)
	indexAddress(creator, id)
	for i := range env.Signers {
		indexAddress(env.Signers[i].Address, id)
	}
	stats.TotalPacts++

	chain.Emit(
		"PactCreated",
		"id", strconv.FormatUint(id, 10),
		"kind", p.kind.String(),
		"creator", string(creator),
		"doc_hash", docHash,
	)
	return id
}

// CreateFundedPact creates a 2-party escrowed pact funded by exact ugnot sent in OriginSend.
// It supports stream-only, milestones-only, or combined stream + milestones agreements.
func CreateFundedPact(
	cur realm,
	title, docHash string,
	contractor, arbitrator address,
	streamAmount, streamDurationSec, cliffSec int64,
	milestoneTitlesCSV, milestoneAmountsCSV string,
	reviewWindowSec, signDeadlineSec int64,
) uint64 {
	requireCurrent(0, cur)
	requireUserCall(0, cur)

	client := cur.Previous().Address()
	now := time.Now().Unix()

	if !contractor.IsValid() {
		panic("cautio: invalid contractor address")
	}
	if contractor == client {
		panic("cautio: contractor cannot be the same as client")
	}
	if arbitrator != "" {
		if !arbitrator.IsValid() {
			panic("cautio: invalid arbitrator address")
		}
		if arbitrator == client || arbitrator == contractor {
			panic("cautio: arbitrator must be distinct from client and contractor")
		}
	}

	if reviewWindowSec < 0 {
		panic("cautio: reviewWindowSec cannot be negative")
	}
	if signDeadlineSec < 0 {
		panic("cautio: signDeadlineSec cannot be negative")
	}
	var expiresAt int64
	if signDeadlineSec > 0 {
		expiresAt = safeAddInt64(now, signDeadlineSec)
	}

	if streamAmount < 0 {
		panic("cautio: streamAmount cannot be negative")
	}
	if streamAmount > 0 {
		if streamDurationSec <= 0 {
			panic("cautio: streamDurationSec must be positive when streamAmount > 0")
		}
		if cliffSec < 0 || cliffSec > streamDurationSec {
			panic("cautio: cliffSec must be between 0 and streamDurationSec")
		}
		baseTime := now
		if expiresAt > 0 {
			baseTime = expiresAt
		}
		_ = safeAddInt64(baseTime, streamDurationSec)
	} else {
		if streamDurationSec != 0 || cliffSec != 0 {
			panic("cautio: streamDurationSec and cliffSec must be 0 when streamAmount is 0")
		}
	}

	milestones, milestoneTotal := parseMilestones(milestoneTitlesCSV, milestoneAmountsCSV, reviewWindowSec)
	totalRequired := safeAddInt64(streamAmount, milestoneTotal)
	if totalRequired <= 0 {
		panic("cautio: funded pact must have positive stream or milestone amount")
	}

	sent := unsafe.OriginSend()
	if len(sent) != 1 || sent[0].Denom != ugnotDenom || sent[0].Amount != totalRequired {
		panic("cautio: must send exact totalRequired in ugnot")
	}

	env, err := attest.NewEnvelope(docHash, title, client, []address{client, contractor}, now, expiresAt)
	if err != nil {
		panic(err.Error())
	}
	if _, err := env.Sign(client, now); err != nil {
		panic(err.Error())
	}

	id := nextPactID
	nextPactID++

	p := &pact{
		id:             id,
		kind:           KindFunded,
		status:         PactPending,
		client:         client,
		contractor:     contractor,
		arbitrator:     arbitrator,
		envelope:       env,
		streamAmount:   streamAmount,
		streamDuration: streamDurationSec,
		cliffDuration:  cliffSec,
		milestones:     milestones,
		totalDeposited: totalRequired,
		createdAt:      now,
	}

	savePact(p)
	indexAddress(client, id)
	indexAddress(contractor, id)
	indexAddress(arbitrator, id)

	stats.TotalPacts++
	stats.TotalEscrowed += totalRequired

	chain.Emit(
		"PactCreated",
		"id", strconv.FormatUint(id, 10),
		"kind", p.kind.String(),
		"client", string(client),
		"contractor", string(contractor),
		"deposited", strconv.FormatInt(totalRequired, 10),
		"doc_hash", docHash,
	)
	return id
}

// SignPact records the caller's signature on a pending pact.
// When the final required signature is recorded, sign-only pacts complete and
// funded pacts become active (starting any configured vesting stream at now).
func SignPact(cur realm, pactID uint64) {
	requireCurrent(0, cur)
	requireNoCoins()

	caller := cur.Previous().Address()
	now := time.Now().Unix()
	p := mustGetPact(pactID)

	if p.status != PactPending {
		panic("cautio: pact is not pending")
	}

	newlySealed, err := p.envelope.Sign(caller, now)
	if err != nil {
		panic(err.Error())
	}

	idStr := strconv.FormatUint(p.id, 10)
	chain.Emit("PactSigned", "id", idStr, "signer", string(caller))

	if newlySealed {
		indexHash(p.envelope.DocHash, p.id)
		stats.SealedPacts++
		if p.kind == KindSignOnly {
			p.status = PactCompleted
			stats.CompletedPacts++
		} else {
			p.status = PactActive
			stats.ActiveFundedPacts++
			if p.streamAmount > 0 {
				cliffAt := safeAddInt64(now, p.cliffDuration)
				endAt := safeAddInt64(now, p.streamDuration)
				s, err := vesting.NewStream(p.streamAmount, now, cliffAt, endAt)
				if err != nil {
					panic(err.Error())
				}
				p.stream = s
			}
		}
		chain.Emit("PactSealed", "id", idStr, "kind", p.kind.String(), "status", p.status.String())
	}
}

// WithdrawStream withdraws vested stream funds to the contractor.
func WithdrawStream(cur realm, pactID uint64) int64 {
	requireCurrent(0, cur)
	requireUserCall(0, cur)
	requireNoCoins()

	caller := cur.Previous().Address()
	p := mustGetPact(pactID)

	if p.kind != KindFunded || p.status != PactActive {
		panic("cautio: pact is not an active funded pact")
	}
	if caller != p.contractor {
		panic("cautio: only contractor can withdraw stream")
	}
	if p.stream == nil {
		panic("cautio: pact has no stream")
	}

	now := time.Now().Unix()
	amt, err := p.stream.Withdraw(now)
	if err != nil {
		panic(err.Error())
	}

	// Effects before interactions
	p.totalPaid += amt
	stats.TotalPaidOut += amt
	stats.TotalEscrowed -= amt
	tryMarkCompleted(p)

	sendUGNOT(p.contractor, amt, cur)

	chain.Emit(
		"StreamWithdrawn",
		"id", strconv.FormatUint(p.id, 10),
		"contractor", string(p.contractor),
		"amount", strconv.FormatInt(amt, 10),
	)
	return amt
}

// DeliverMilestone submits a SHA-256 deliverable hash for an open milestone.
func DeliverMilestone(cur realm, pactID uint64, milestoneIdx int, deliverableHash string) {
	requireCurrent(0, cur)
	requireNoCoins()

	caller := cur.Previous().Address()
	p := mustGetPact(pactID)

	if p.kind != KindFunded || p.status != PactActive {
		panic("cautio: pact is not an active funded pact")
	}
	if caller != p.contractor {
		panic("cautio: only contractor can deliver milestone")
	}

	m := mustGetMilestone(p, milestoneIdx)
	now := time.Now().Unix()
	if err := m.Deliver(deliverableHash, now); err != nil {
		panic(err.Error())
	}

	chain.Emit(
		"MilestoneDelivered",
		"id", strconv.FormatUint(p.id, 10),
		"milestone", strconv.Itoa(milestoneIdx),
		"deliverable_hash", deliverableHash,
	)
}

// ApproveMilestone releases a milestone's escrowed funds to the contractor.
// Allowed while active, or while cancelled if the milestone was already delivered or disputed.
func ApproveMilestone(cur realm, pactID uint64, milestoneIdx int) int64 {
	requireCurrent(0, cur)
	requireUserCall(0, cur)
	requireNoCoins()

	caller := cur.Previous().Address()
	p := mustGetPact(pactID)

	if p.kind != KindFunded {
		panic("cautio: pact is not a funded pact")
	}
	if caller != p.client {
		panic("cautio: only client can approve milestone")
	}

	m := mustGetMilestone(p, milestoneIdx)
	if p.status != PactActive {
		if !(p.status == PactCancelled && (m.Status == vesting.MilestoneDelivered || m.Status == vesting.MilestoneDisputed)) {
			panic("cautio: pact is not active")
		}
	}

	amt, err := m.Approve()
	if err != nil {
		panic(err.Error())
	}

	// Effects before interactions
	p.totalPaid += amt
	stats.TotalPaidOut += amt
	stats.TotalEscrowed -= amt
	tryMarkCompleted(p)

	sendUGNOT(p.contractor, amt, cur)

	chain.Emit(
		"MilestoneApproved",
		"id", strconv.FormatUint(p.id, 10),
		"milestone", strconv.Itoa(milestoneIdx),
		"amount", strconv.FormatInt(amt, 10),
	)
	return amt
}

// ClaimMilestone lets the contractor optimistically claim a delivered milestone
// once its review window has elapsed without dispute.
func ClaimMilestone(cur realm, pactID uint64, milestoneIdx int) int64 {
	requireCurrent(0, cur)
	requireUserCall(0, cur)
	requireNoCoins()

	caller := cur.Previous().Address()
	p := mustGetPact(pactID)

	if p.kind != KindFunded {
		panic("cautio: pact is not a funded pact")
	}
	if p.status != PactActive && p.status != PactCancelled {
		panic("cautio: pact is not active or cancelled")
	}
	if caller != p.contractor {
		panic("cautio: only contractor can claim milestone")
	}

	m := mustGetMilestone(p, milestoneIdx)
	now := time.Now().Unix()
	amt, err := m.ClaimOptimistic(now)
	if err != nil {
		panic(err.Error())
	}

	// Effects before interactions
	p.totalPaid += amt
	stats.TotalPaidOut += amt
	stats.TotalEscrowed -= amt
	tryMarkCompleted(p)

	sendUGNOT(p.contractor, amt, cur)

	chain.Emit(
		"MilestoneClaimed",
		"id", strconv.FormatUint(p.id, 10),
		"milestone", strconv.Itoa(milestoneIdx),
		"amount", strconv.FormatInt(amt, 10),
	)
	return amt
}

// DisputeMilestone pauses optimistic release on a delivered milestone during its review window.
func DisputeMilestone(cur realm, pactID uint64, milestoneIdx int, reason string) {
	requireCurrent(0, cur)
	requireNoCoins()

	caller := cur.Previous().Address()
	p := mustGetPact(pactID)

	if p.kind != KindFunded {
		panic("cautio: pact is not a funded pact")
	}
	if p.status != PactActive && p.status != PactCancelled {
		panic("cautio: pact is not active or cancelled")
	}
	if caller != p.client {
		panic("cautio: only client can dispute milestone")
	}

	m := mustGetMilestone(p, milestoneIdx)
	now := time.Now().Unix()
	if err := m.Dispute(reason, now); err != nil {
		panic(err.Error())
	}

	chain.Emit(
		"MilestoneDisputed",
		"id", strconv.FormatUint(p.id, 10),
		"milestone", strconv.Itoa(milestoneIdx),
	)
}

// RefundMilestone lets the contractor voluntarily refund an open or disputed milestone to the client.
func RefundMilestone(cur realm, pactID uint64, milestoneIdx int) int64 {
	requireCurrent(0, cur)
	requireUserCall(0, cur)
	requireNoCoins()

	caller := cur.Previous().Address()
	p := mustGetPact(pactID)

	if p.kind != KindFunded {
		panic("cautio: pact is not a funded pact")
	}
	if p.status != PactActive && p.status != PactCancelled {
		panic("cautio: pact is not active or cancelled")
	}
	if caller != p.contractor {
		panic("cautio: only contractor can refund milestone")
	}

	m := mustGetMilestone(p, milestoneIdx)
	amt, err := m.Refund()
	if err != nil {
		panic(err.Error())
	}

	// Effects before interactions
	p.totalRefunded += amt
	stats.TotalRefunded += amt
	stats.TotalEscrowed -= amt
	tryMarkCompleted(p)

	sendUGNOT(p.client, amt, cur)

	chain.Emit(
		"MilestoneRefunded",
		"id", strconv.FormatUint(p.id, 10),
		"milestone", strconv.Itoa(milestoneIdx),
		"amount", strconv.FormatInt(amt, 10),
	)
	return amt
}

// ResolveDispute lets the designated arbitrator settle a disputed milestone to either party.
func ResolveDispute(cur realm, pactID uint64, milestoneIdx int, releaseToContractor bool) int64 {
	requireCurrent(0, cur)
	requireUserCall(0, cur)
	requireNoCoins()

	caller := cur.Previous().Address()
	p := mustGetPact(pactID)

	if p.kind != KindFunded {
		panic("cautio: pact is not a funded pact")
	}
	if p.status != PactActive && p.status != PactCancelled {
		panic("cautio: pact is not active or cancelled")
	}
	if p.arbitrator == "" {
		panic("cautio: pact has no arbitrator")
	}
	if caller != p.arbitrator {
		panic("cautio: only arbitrator can resolve dispute")
	}

	m := mustGetMilestone(p, milestoneIdx)
	if m.Status != vesting.MilestoneDisputed {
		panic("cautio: milestone is not disputed")
	}

	var (
		amt       int64
		recipient address
		err       error
	)
	if releaseToContractor {
		amt, err = m.Approve()
		if err != nil {
			panic(err.Error())
		}
		p.totalPaid += amt
		stats.TotalPaidOut += amt
		stats.TotalEscrowed -= amt
		recipient = p.contractor
	} else {
		amt, err = m.Refund()
		if err != nil {
			panic(err.Error())
		}
		p.totalRefunded += amt
		stats.TotalRefunded += amt
		stats.TotalEscrowed -= amt
		recipient = p.client
	}
	tryMarkCompleted(p)

	sendUGNOT(recipient, amt, cur)

	chain.Emit(
		"DisputeResolved",
		"id", strconv.FormatUint(p.id, 10),
		"milestone", strconv.Itoa(milestoneIdx),
		"release_to_contractor", strconv.FormatBool(releaseToContractor),
		"amount", strconv.FormatInt(amt, 10),
	)
	return amt
}

// CancelPact cancels a pending pact (refunding 100% of escrowed funds if funded)
// or terminates an active funded pact (settling vested stream funds and refunding
// open milestones while preserving delivered/disputed milestones for settlement).
func CancelPact(cur realm, pactID uint64) {
	requireCurrent(0, cur)
	requireNoCoins()

	caller := cur.Previous().Address()
	now := time.Now().Unix()
	p := mustGetPact(pactID)
	if p.kind == KindFunded {
		requireUserCall(0, cur)
	}
	idStr := strconv.FormatUint(p.id, 10)

	switch p.status {
	case PactPending:
		expired := p.envelope.IsExpired(now)
		if !expired && caller != p.client {
			panic("cautio: only client can cancel non-expired pending pact")
		}

		if expired {
			p.envelope.Status = attest.StatusExpired
			p.status = PactExpired
		} else {
			if err := p.envelope.Cancel(now); err != nil {
				panic(err.Error())
			}
			p.status = PactCancelled
		}

		var refund int64
		if p.kind == KindFunded && p.totalDeposited > 0 {
			refund = p.totalDeposited
			for _, m := range p.milestones {
				if m.Status == vesting.MilestoneOpen {
					if _, err := m.Refund(); err != nil {
						panic(err.Error())
					}
				}
			}
			p.totalRefunded += refund
			stats.TotalRefunded += refund
			stats.TotalEscrowed -= refund
		}

		sendUGNOT(p.client, refund, cur)

		if expired {
			chain.Emit("PactExpired", "id", idStr, "refunded", strconv.FormatInt(refund, 10))
		} else {
			chain.Emit("PactCancelled", "id", idStr, "by", string(caller), "refunded", strconv.FormatInt(refund, 10))
		}

	case PactActive:
		if p.kind != KindFunded {
			panic("cautio: sign-only pact cannot be cancelled after sealing")
		}
		if caller != p.client && caller != p.contractor {
			panic("cautio: only client or contractor can cancel active pact")
		}

		var toContractor, toClient int64
		if p.stream != nil && !p.stream.Cancelled {
			sc, sp, err := p.stream.Cancel(now)
			if err != nil {
				panic(err.Error())
			}
			toContractor += sc
			toClient += sp
		}

		for _, m := range p.milestones {
			if m.Status == vesting.MilestoneOpen {
				amt, err := m.Refund()
				if err != nil {
					panic(err.Error())
				}
				toClient += amt
			}
		}

		// Effects before interactions
		p.totalPaid += toContractor
		p.totalRefunded += toClient
		stats.TotalPaidOut += toContractor
		stats.TotalRefunded += toClient
		stats.TotalEscrowed -= (toContractor + toClient)
		stats.ActiveFundedPacts--

		if p.totalPaid == p.totalDeposited {
			p.status = PactCompleted
			stats.CompletedPacts++
		} else {
			p.status = PactCancelled
		}

		sendUGNOT(p.contractor, toContractor, cur)
		sendUGNOT(p.client, toClient, cur)

		if p.status == PactCompleted {
			chain.Emit(
				"PactCompleted",
				"id", idStr,
				"by", string(caller),
				"paid", strconv.FormatInt(toContractor, 10),
			)
		} else {
			chain.Emit(
				"PactCancelled",
				"id", idStr,
				"by", string(caller),
				"paid", strconv.FormatInt(toContractor, 10),
				"refunded", strconv.FormatInt(toClient, 10),
			)
		}

	default:
		panic("cautio: pact cannot be cancelled in current state")
	}
}
