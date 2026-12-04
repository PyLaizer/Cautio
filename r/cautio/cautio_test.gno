package cautio

import (
	"chain"
	"chain/banker"
	"testing"

	"gno.land/p/cautio001/attest"
	"gno.land/p/cautio001/vesting"
	"gno.land/p/nt/avl/v0"
)

const (
	docHash1     = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
	docHash2     = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
	deliverHash1 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
	deliverHash2 = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
	deliverHash3 = "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"
	deliverHash4 = "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd"
)

var (
	pkgAddr        = chain.PackageAddress("gno.land/r/cautio001/cautio")
	clientAddr     = chain.PackageAddress("cautio_client")
	contractorAddr = chain.PackageAddress("cautio_contractor")
	arbitratorAddr = chain.PackageAddress("cautio_arbitrator")
	outsiderAddr   = chain.PackageAddress("cautio_outsider")
	signer3Addr    = chain.PackageAddress("cautio_signer3")
)

func resetState() {
	pactsByID = avl.NewTree()
	pactsByAddress = avl.NewTree()
	pactsByHash = avl.NewTree()
	nextPactID = 1
	stats = ProtocolStats{}
}

func ugnotBalance(addr address) int64 {
	b := banker.NewReadonlyBanker()
	return b.GetCoin(addr, ugnotDenom)
}

func fundAndSetOriginSend(amt int64) {
	coins := chain.NewCoins(chain.NewCoin(ugnotDenom, amt))
	testing.IssueCoins(pkgAddr, coins)
	testing.SetOriginSend(coins)
}

func clearOriginSend() {
	testing.SetOriginSend(chain.Coins{})
}

func assertPanics(t *testing.T, name string, fn func()) {
	t.Helper()
	r := revive(fn)
	if r == nil {
		t.Fatalf("%s: expected panic, but did not panic", name)
	}
}

func TestSignOnlyPactLifecycleAndQueries(cur realm, t *testing.T) {
	resetState()

	testing.SetRealm(testing.NewUserRealm(clientAddr))
	signersCSV := string(clientAddr) + ", " + string(contractorAddr) + ", " + string(signer3Addr)
	id := CreateSignOnlyPact(cross(cur), "Mutual NDA", docHash1, signersCSV, 3600)
	if id != 1 {
		t.Fatalf("expected pact ID 1, got %d", id)
	}

	if IsSealed(id) {
		t.Fatal("expected pact not to be sealed before all signatures")
	}
	if got := VerifyHash(docHash1); len(got) != 0 {
		t.Fatalf("expected 0 verified hashes before sealing, got %d", len(got))
	}

	view, ok := GetPact(id)
	if !ok {
		t.Fatal("expected GetPact to find pact 1")
	}
	if view.Kind != KindSignOnly || view.Status != PactPending {
		t.Fatalf("unexpected kind/status: %s/%s", view.Kind.String(), view.Status.String())
	}

	// Mutating PactView copy must not mutate internal state
	view.Envelope.Signers[0].Signed = true
	view2, _ := GetPact(id)
	if view2.Envelope.Signers[0].Signed {
		t.Fatal("PactView mutation leaked into internal state")
	}

	// Outsider cannot sign
	testing.SetRealm(testing.NewUserRealm(outsiderAddr))
	assertPanics(t, "outsider sign", func() {
		SignPact(cross(cur), id)
	})

	// All three signers sign
	testing.SetRealm(testing.NewUserRealm(clientAddr))
	SignPact(cross(cur), id)
	if IsSealed(id) {
		t.Fatal("should not be sealed after 1/3 signatures")
	}

	// Duplicate signature panics
	assertPanics(t, "duplicate sign", func() {
		SignPact(cross(cur), id)
	})

	testing.SetRealm(testing.NewUserRealm(contractorAddr))
	SignPact(cross(cur), id)
	if IsSealed(id) {
		t.Fatal("should not be sealed after 2/3 signatures")
	}

	testing.SetRealm(testing.NewUserRealm(signer3Addr))
	SignPact(cross(cur), id)

	if !IsSealed(id) {
		t.Fatal("expected pact to be sealed after 3/3 signatures")
	}
	verified := VerifyHash(docHash1)
	if len(verified) != 1 || verified[0] != id {
		t.Fatalf("expected VerifyHash to return [%d], got %v", id, verified)
	}

	view, _ = GetPact(id)
	if view.Status != PactCompleted {
		t.Fatalf("expected PactCompleted, got %s", view.Status.String())
	}

	// ListPactsByUser and ListRecentPacts
	bySigner3 := ListPactsByUser(signer3Addr, 0, 10)
	if len(bySigner3) != 1 || bySigner3[0].ID != id {
		t.Fatalf("expected 1 pact for signer3, got %d", len(bySigner3))
	}
	recent := ListRecentPacts(0, 10)
	if len(recent) != 1 || recent[0].ID != id {
		t.Fatalf("expected 1 recent pact, got %d", len(recent))
	}

	st := GetStats()
	if st.TotalPacts != 1 || st.SealedPacts != 1 || st.CompletedPacts != 1 || st.ActiveFundedPacts != 0 {
		t.Fatalf("unexpected stats: %+v", st)
	}
}

func TestFundedPactValidationAndSecurityGuards(cur realm, t *testing.T) {
	resetState()

	// Non-EOA (CodeRealm) rejected on CreateFundedPact
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/other/caller"))
	testing.SetOriginSend(chain.NewCoins(chain.NewCoin(ugnotDenom, 1000)))
	assertPanics(t, "code realm CreateFundedPact", func() {
		CreateFundedPact(cross(cur), "Bad", docHash1, contractorAddr, "", 1000, 100, 0, "", "", 0, 0)
	})
	clearOriginSend()

	testing.SetRealm(testing.NewUserRealm(clientAddr))

	// Wrong OriginSend amount
	testing.SetOriginSend(chain.NewCoins(chain.NewCoin(ugnotDenom, 999)))
	assertPanics(t, "wrong amount", func() {
		CreateFundedPact(cross(cur), "Bad", docHash1, contractorAddr, "", 1000, 100, 0, "", "", 0, 0)
	})

	// Wrong denom
	testing.SetOriginSend(chain.NewCoins(chain.NewCoin("uatom", 1000)))
	assertPanics(t, "wrong denom", func() {
		CreateFundedPact(cross(cur), "Bad", docHash1, contractorAddr, "", 1000, 100, 0, "", "", 0, 0)
	})

	// Contractor == client
	testing.SetOriginSend(chain.NewCoins(chain.NewCoin(ugnotDenom, 1000)))
	assertPanics(t, "contractor equals client", func() {
		CreateFundedPact(cross(cur), "Bad", docHash1, clientAddr, "", 1000, 100, 0, "", "", 0, 0)
	})

	// Arbitrator == contractor
	assertPanics(t, "arbitrator equals contractor", func() {
		CreateFundedPact(cross(cur), "Bad", docHash1, contractorAddr, contractorAddr, 1000, 100, 0, "", "", 0, 0)
	})

	// Zero total (neither stream nor milestones)
	clearOriginSend()
	assertPanics(t, "zero total", func() {
		CreateFundedPact(cross(cur), "Bad", docHash1, contractorAddr, "", 0, 0, 0, "", "", 0, 0)
	})
}

func TestFullFundedPactLifecycleAndConservationOfFunds(cur realm, t *testing.T) {
	resetState()

	// Total deposit = 1000 (stream) + 400 + 300 + 200 + 100 (4 milestones) = 2000 ugnot
	const (
		streamAmt   int64 = 1000
		ms0Amt      int64 = 400 // approved by client
		ms1Amt      int64 = 300 // optimistically claimed after review window
		ms2Amt      int64 = 200 // disputed -> arbitrator releases to contractor
		ms3Amt      int64 = 100 // disputed -> arbitrator refunds to client
		totalDep    int64 = 2000
		streamDur   int64 = 100
		cliffDur    int64 = 20
		reviewWin   int64 = 50
		signDeadSec int64 = 1000
	)

	clientStart := ugnotBalance(clientAddr)
	contractorStart := ugnotBalance(contractorAddr)
	realmStart := ugnotBalance(pkgAddr)

	testing.SetRealm(testing.NewUserRealm(clientAddr))
	fundAndSetOriginSend(totalDep)
	id := CreateFundedPact(
		cross(cur),
		"Full-Stack Audit & Build",
		docHash2,
		contractorAddr,
		arbitratorAddr,
		streamAmt, streamDur, cliffDur,
		"Spec, Prototype, Audit, Docs",
		"400, 300, 200, 100",
		reviewWin,
		signDeadSec,
	)
	clearOriginSend()

	// Verify initial state
	view, ok := GetPact(id)
	if !ok || view.Status != PactPending || view.TotalDeposited != totalDep {
		t.Fatalf("unexpected initial funded pact: %+v", view)
	}
	if !view.Envelope.HasSigned(clientAddr) || view.Envelope.HasSigned(contractorAddr) {
		t.Fatal("expected client signed and contractor unsigned")
	}

	// Contractor signs -> seals and activates pact
	testing.SetRealm(testing.NewUserRealm(contractorAddr))
	SignPact(cross(cur), id)

	if !IsSealed(id) {
		t.Fatal("expected funded pact to be sealed")
	}
	view, _ = GetPact(id)
	if view.Status != PactActive || !view.HasStream {
		t.Fatalf("expected active funded pact with stream, got status=%s hasStream=%v", view.Status.String(), view.HasStream)
	}

	// Before cliff (skip 1 height = 5s < 20s cliff), WithdrawStream panics
	testing.SkipHeights(1)
	testing.SetRealm(testing.NewUserRealm(contractorAddr))
	assertPanics(t, "withdraw before cliff", func() {
		WithdrawStream(cross(cur), id)
	})

	// Non-EOA WithdrawStream rejected
	testing.SkipHeights(10) // +50s => total 55s elapsed (>= 20s cliff)
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/other/caller"))
	assertPanics(t, "code realm WithdrawStream", func() {
		WithdrawStream(cross(cur), id)
	})

	// Outsider WithdrawStream rejected
	testing.SetRealm(testing.NewUserRealm(outsiderAddr))
	assertPanics(t, "outsider WithdrawStream", func() {
		WithdrawStream(cross(cur), id)
	})

	// Contractor withdraws partial stream
	testing.SetRealm(testing.NewUserRealm(contractorAddr))
	w1 := WithdrawStream(cross(cur), id)
	if w1 <= 0 || w1 >= streamAmt {
		t.Fatalf("expected partial stream withdrawal in (0, %d), got %d", streamAmt, w1)
	}

	// Milestone 0: contractor delivers, client approves
	DeliverMilestone(cross(cur), id, 0, deliverHash1)
	testing.SetRealm(testing.NewUserRealm(clientAddr))
	paid0 := ApproveMilestone(cross(cur), id, 0)
	if paid0 != ms0Amt {
		t.Fatalf("expected paid0=%d, got %d", ms0Amt, paid0)
	}

	// Milestone 1: contractor delivers, cannot claim before review window, claims after
	testing.SetRealm(testing.NewUserRealm(contractorAddr))
	DeliverMilestone(cross(cur), id, 1, deliverHash2)
	assertPanics(t, "early optimistic claim", func() {
		ClaimMilestone(cross(cur), id, 1)
	})
	testing.SkipHeights(12) // +60s > 50s review window (and pushes stream past 100s end)
	testing.SetRealm(testing.NewUserRealm(contractorAddr))
	paid1 := ClaimMilestone(cross(cur), id, 1)
	if paid1 != ms1Amt {
		t.Fatalf("expected paid1=%d, got %d", ms1Amt, paid1)
	}

	// Withdraw remaining stream (now 100% vested)
	w2 := WithdrawStream(cross(cur), id)
	if w1+w2 != streamAmt {
		t.Fatalf("expected total stream withdrawn=%d, got %d", streamAmt, w1+w2)
	}

	// Milestone 2: deliver -> dispute -> arbitrator releases to contractor
	DeliverMilestone(cross(cur), id, 2, deliverHash3)
	testing.SetRealm(testing.NewUserRealm(clientAddr))
	DisputeMilestone(cross(cur), id, 2, "missing edge case coverage")

	// Outsider cannot resolve dispute
	testing.SetRealm(testing.NewUserRealm(outsiderAddr))
	assertPanics(t, "outsider ResolveDispute", func() {
		ResolveDispute(cross(cur), id, 2, true)
	})

	testing.SetRealm(testing.NewUserRealm(arbitratorAddr))
	paid2 := ResolveDispute(cross(cur), id, 2, true)
	if paid2 != ms2Amt {
		t.Fatalf("expected paid2=%d, got %d", ms2Amt, paid2)
	}

	// Milestone 3: deliver -> dispute -> arbitrator refunds to client
	testing.SetRealm(testing.NewUserRealm(contractorAddr))
	DeliverMilestone(cross(cur), id, 3, deliverHash4)
	testing.SetRealm(testing.NewUserRealm(clientAddr))
	DisputeMilestone(cross(cur), id, 3, "docs incomplete")

	testing.SetRealm(testing.NewUserRealm(arbitratorAddr))
	ref3 := ResolveDispute(cross(cur), id, 3, false)
	if ref3 != ms3Amt {
		t.Fatalf("expected ref3=%d, got %d", ms3Amt, ref3)
	}

	// Pact should now be PactCompleted
	view, _ = GetPact(id)
	if view.Status != PactCompleted {
		t.Fatalf("expected PactCompleted after all funds settled, got %s", view.Status.String())
	}

	// Strict conservation of funds via real banker balances!
	expectedPaid := streamAmt + ms0Amt + ms1Amt + ms2Amt
	expectedRefund := ms3Amt

	if view.TotalPaid != expectedPaid || view.TotalRefunded != expectedRefund {
		t.Fatalf("view accounting mismatch: paid=%d refund=%d", view.TotalPaid, view.TotalRefunded)
	}
	if ugnotBalance(contractorAddr)-contractorStart != expectedPaid {
		t.Fatalf("contractor banker delta=%d, want %d", ugnotBalance(contractorAddr)-contractorStart, expectedPaid)
	}
	if ugnotBalance(clientAddr)-clientStart != expectedRefund {
		t.Fatalf("client banker delta=%d, want %d", ugnotBalance(clientAddr)-clientStart, expectedRefund)
	}
	if ugnotBalance(pkgAddr) != realmStart {
		t.Fatalf("realm leaked funds: start=%d end=%d", realmStart, ugnotBalance(pkgAddr))
	}

	st := GetStats()
	if st.TotalEscrowed != 0 || st.TotalPaidOut != expectedPaid || st.TotalRefunded != expectedRefund || st.ActiveFundedPacts != 0 || st.CompletedPacts != 1 {
		t.Fatalf("unexpected final stats: %+v", st)
	}
}

func TestCancelPendingAndExpiredFundedPacts(cur realm, t *testing.T) {
	resetState()

	// 1) Client cancels pending funded pact before expiry
	clientStart := ugnotBalance(clientAddr)
	realmStart := ugnotBalance(pkgAddr)

	testing.SetRealm(testing.NewUserRealm(clientAddr))
	fundAndSetOriginSend(500)
	id1 := CreateFundedPact(cross(cur), "Pending Cancel", docHash1, contractorAddr, "", 500, 100, 0, "", "", 0, 1000)
	clearOriginSend()

	// Contractor cannot cancel non-expired pending pact
	testing.SetRealm(testing.NewUserRealm(contractorAddr))
	assertPanics(t, "contractor cancel non-expired pending", func() {
		CancelPact(cross(cur), id1)
	})

	// Client cancels -> 100% refunded
	testing.SetRealm(testing.NewUserRealm(clientAddr))
	CancelPact(cross(cur), id1)

	v1, _ := GetPact(id1)
	if v1.Status != PactCancelled || v1.TotalRefunded != 500 {
		t.Fatalf("unexpected v1 after cancel: status=%s refunded=%d", v1.Status.String(), v1.TotalRefunded)
	}
	if ugnotBalance(clientAddr)-clientStart != 500 || ugnotBalance(pkgAddr) != realmStart {
		t.Fatal("conservation of funds violated on pending cancel")
	}

	// 2) Anyone (e.g. outsider) cancels expired pending funded pact
	clientStart2 := ugnotBalance(clientAddr)
	testing.SetRealm(testing.NewUserRealm(clientAddr))
	fundAndSetOriginSend(750)
	id2 := CreateFundedPact(cross(cur), "Expiring Pact", docHash2, contractorAddr, "", 0, 0, 0, "M1", "750", 60, 10)
	clearOriginSend()

	testing.SkipHeights(5) // +25s > 10s deadline
	testing.SetRealm(testing.NewUserRealm(outsiderAddr))
	CancelPact(cross(cur), id2)

	v2, _ := GetPact(id2)
	if v2.Status != PactExpired || v2.Envelope.Status != attest.StatusExpired || v2.TotalRefunded != 750 {
		t.Fatalf("unexpected v2 after expiry cancel: status=%s env=%s refunded=%d", v2.Status.String(), v2.Envelope.Status, v2.TotalRefunded)
	}
	if ugnotBalance(clientAddr)-clientStart2 != 750 || ugnotBalance(pkgAddr) != realmStart {
		t.Fatal("conservation of funds violated on expired cancel")
	}
}

func TestCancelActivePactProtectsDeliveredWorkAndMutualRefund(cur realm, t *testing.T) {
	resetState()

	// Stream: 1000 over 100s (no cliff)
	// Milestones: M0=300 (delivered before cancel), M1=400 (open -> refunded on cancel), M2=200 (mutual refund before cancel)
	// Total deposit = 1900
	clientStart := ugnotBalance(clientAddr)
	contractorStart := ugnotBalance(contractorAddr)
	realmStart := ugnotBalance(pkgAddr)

	testing.SetRealm(testing.NewUserRealm(clientAddr))
	fundAndSetOriginSend(1900)
	id := CreateFundedPact(
		cross(cur),
		"Protected Delivery Pact",
		docHash1,
		contractorAddr,
		"",
		1000, 100, 0,
		"DeliveredWork, UnstartedWork, MutualRefund",
		"300, 400, 200",
		30,
		1000,
	)
	clearOriginSend()

	// Contractor signs
	testing.SetRealm(testing.NewUserRealm(contractorAddr))
	SignPact(cross(cur), id)

	// Contractor voluntarily refunds M2 (200 -> client)
	ref2 := RefundMilestone(cross(cur), id, 2)
	if ref2 != 200 {
		t.Fatalf("expected ref2=200, got %d", ref2)
	}

	// Contractor delivers M0
	DeliverMilestone(cross(cur), id, 0, deliverHash1)

	// Advance 4 heights (~20s, within 30s review window, partial stream vested)
	testing.SkipHeights(4)

	// Client cancels active pact:
	// - stream settles partial to contractor + unvested to client
	// - M1 (open, 400) refunded to client
	// - M0 (delivered, 300) MUST remain protected (NOT refunded)!
	testing.SetRealm(testing.NewUserRealm(clientAddr))
	CancelPact(cross(cur), id)

	v, _ := GetPact(id)
	if v.Status != PactCancelled {
		t.Fatalf("expected PactCancelled, got %s", v.Status.String())
	}
	if v.Milestones[0].Status != vesting.MilestoneDelivered {
		t.Fatalf("expected M0 to stay MilestoneDelivered after cancel, got %s", v.Milestones[0].Status.String())
	}
	if v.Milestones[1].Status != vesting.MilestoneRefunded {
		t.Fatalf("expected M1 to be MilestoneRefunded after cancel, got %s", v.Milestones[1].Status.String())
	}

	// Advance past M0 review window -> contractor optimistically claims M0 even though pact is PactCancelled!
	testing.SkipHeights(8) // +40s > 30s review window
	testing.SetRealm(testing.NewUserRealm(contractorAddr))
	claimed0 := ClaimMilestone(cross(cur), id, 0)
	if claimed0 != 300 {
		t.Fatalf("expected claimed0=300, got %d", claimed0)
	}

	// Verify exact conservation of funds: contractorDelta + clientDelta == 1900 and realmDelta == 0
	contractorDelta := ugnotBalance(contractorAddr) - contractorStart
	clientDelta := ugnotBalance(clientAddr) - clientStart
	if contractorDelta+clientDelta != 1900 {
		t.Fatalf("conservation violated: contractor=%d + client=%d != 1900", contractorDelta, clientDelta)
	}
	if ugnotBalance(pkgAddr) != realmStart {
		t.Fatalf("realm balance leaked: start=%d end=%d", realmStart, ugnotBalance(pkgAddr))
	}

	st := GetStats()
	if st.TotalEscrowed != 0 || st.TotalPaidOut != contractorDelta || st.TotalRefunded != clientDelta || st.ActiveFundedPacts != 0 {
		t.Fatalf("unexpected stats after cancel+claim: %+v", st)
	}
}

func TestEdgeCasesNonEOAAndPagination(cur realm, t *testing.T) {
	resetState()

	// 1) Sign-only pending cancel by client
	testing.SetRealm(testing.NewUserRealm(clientAddr))
	soID := CreateSignOnlyPact(cross(cur), "Cancelable SignOnly", docHash1, string(clientAddr)+","+string(contractorAddr), 3600)
	CancelPact(cross(cur), soID)
	vSO, _ := GetPact(soID)
	if vSO.Status != PactCancelled || vSO.Envelope.Status != attest.StatusCancelled {
		t.Fatalf("expected cancelled sign-only pact, got %s/%s", vSO.Status.String(), vSO.Envelope.Status)
	}

	// 2) Two sealed pacts sharing docHash2 -> VerifyHash returns both
	s1 := CreateSignOnlyPact(cross(cur), "Doc2 Copy A", docHash2, string(clientAddr), 0)
	SignPact(cross(cur), s1)
	s2 := CreateSignOnlyPact(cross(cur), "Doc2 Copy B", docHash2, string(clientAddr), 0)
	SignPact(cross(cur), s2)
	ids := VerifyHash(docHash2)
	if len(ids) != 2 || ids[0] != s1 || ids[1] != s2 {
		t.Fatalf("expected VerifyHash [%d %d], got %v", s1, s2, ids)
	}

	// 3) Funded milestones-only pact without arbitrator -> test non-EOA and unauthorized guards
	fundAndSetOriginSend(600)
	fID := CreateFundedPact(cross(cur), "Milestones Only", docHash1, contractorAddr, "", 0, 0, 0, "M0,M1", "300,300", 20, 1000)
	clearOriginSend()

	testing.SetRealm(testing.NewUserRealm(contractorAddr))
	SignPact(cross(cur), fID)

	// Unauthorized DeliverMilestone (client cannot deliver)
	testing.SetRealm(testing.NewUserRealm(clientAddr))
	assertPanics(t, "client DeliverMilestone", func() {
		DeliverMilestone(cross(cur), fID, 0, deliverHash1)
	})

	// Contractor delivers M0
	testing.SetRealm(testing.NewUserRealm(contractorAddr))
	DeliverMilestone(cross(cur), fID, 0, deliverHash1)

	// Non-EOA rejections on ApproveMilestone, ClaimMilestone, RefundMilestone, CancelPact
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/other/caller"))
	assertPanics(t, "code realm ApproveMilestone", func() { ApproveMilestone(cross(cur), fID, 0) })
	assertPanics(t, "code realm ClaimMilestone", func() { ClaimMilestone(cross(cur), fID, 0) })
	assertPanics(t, "code realm RefundMilestone", func() { RefundMilestone(cross(cur), fID, 1) })
	assertPanics(t, "code realm CancelPact", func() { CancelPact(cross(cur), fID) })

	// Client disputes M0; ResolveDispute panics because no arbitrator was set
	testing.SetRealm(testing.NewUserRealm(clientAddr))
	DisputeMilestone(cross(cur), fID, 0, "needs revision")
	testing.SetRealm(testing.NewUserRealm(arbitratorAddr))
	assertPanics(t, "ResolveDispute without arbitrator", func() {
		ResolveDispute(cross(cur), fID, 0, true)
	})

	// Client can still approve disputed M0 even after cancelling active pact
	testing.SetRealm(testing.NewUserRealm(clientAddr))
	CancelPact(cross(cur), fID) // refunds M1 (open, 300), leaves M0 (disputed, 300) intact
	approved := ApproveMilestone(cross(cur), fID, 0)
	if approved != 300 {
		t.Fatalf("expected approved=300 on cancelled pact disputed milestone, got %d", approved)
	}

	// 4) Pagination & newest-first ordering
	page1 := ListRecentPacts(0, 2)
	page2 := ListRecentPacts(2, 2)
	if len(page1) != 2 || page1[0].ID != fID || page1[1].ID != s2 {
		t.Fatalf("unexpected ListRecentPacts page1: %+v", page1)
	}
	if len(page2) != 2 || page2[0].ID != s1 || page2[1].ID != soID {
		t.Fatalf("unexpected ListRecentPacts page2: %+v", page2)
	}
	userPage := ListPactsByUser(clientAddr, 1, 2)
	if len(userPage) != 2 || userPage[0].ID != s2 || userPage[1].ID != s1 {
		t.Fatalf("unexpected ListPactsByUser(offset=1,limit=2): %+v", userPage)
	}
}

func TestHardeningRegressions(cur realm, t *testing.T) {
	resetState()

	// 1) Invalid / prefix-injected addresses rejected
	testing.SetRealm(testing.NewUserRealm(clientAddr))
	assertPanics(t, "invalid signer in CSV", func() {
		CreateSignOnlyPact(cross(cur), "Inject", docHash1, "g1fake:injected", 0)
	})
	assertPanics(t, "invalid contractor", func() {
		testing.SetOriginSend(chain.NewCoins(chain.NewCoin(ugnotDenom, 100)))
		CreateFundedPact(cross(cur), "Bad", docHash1, address("g1fake:injected"), "", 100, 50, 0, "", "", 0, 0)
	})
	assertPanics(t, "invalid arbitrator", func() {
		testing.SetOriginSend(chain.NewCoins(chain.NewCoin(ugnotDenom, 100)))
		CreateFundedPact(cross(cur), "Bad", docHash1, contractorAddr, address("not_a_valid_addr"), 100, 50, 0, "", "", 0, 0)
	})
	clearOriginSend()

	// 2) Multi-denom OriginSend rejected on CreateFundedPact
	testing.SetOriginSend(chain.NewCoins(chain.NewCoin("uatom", 1), chain.NewCoin(ugnotDenom, 100)))
	assertPanics(t, "multi-denom OriginSend", func() {
		CreateFundedPact(cross(cur), "MultiDenom", docHash1, contractorAddr, "", 100, 50, 0, "", "", 0, 0)
	})
	clearOriginSend()

	// 3) Negative reviewWindowSec rejected even on stream-only pact
	testing.SetOriginSend(chain.NewCoins(chain.NewCoin(ugnotDenom, 100)))
	assertPanics(t, "negative reviewWindowSec on stream-only", func() {
		CreateFundedPact(cross(cur), "NegReview", docHash1, contractorAddr, "", 100, 50, 0, "", "", -1, 0)
	})

	// 4) Stream duration overflow fail-fast (with and without signDeadlineSec)
	assertPanics(t, "stream duration overflow (no deadline)", func() {
		CreateFundedPact(cross(cur), "Overflow1", docHash1, contractorAddr, "", 100, maxInt64, 0, "", "", 0, 0)
	})
	assertPanics(t, "stream duration overflow (with deadline)", func() {
		CreateFundedPact(cross(cur), "Overflow2", docHash1, contractorAddr, "", 100, maxInt64-100, 0, "", "", 0, 1000)
	})
	clearOriginSend()

	// 5) Unexpected coins sent on non-payable crossing functions
	oneCoin := chain.NewCoins(chain.NewCoin(ugnotDenom, 1))
	testing.SetOriginSend(oneCoin)
	assertPanics(t, "coins on CreateSignOnlyPact", func() {
		CreateSignOnlyPact(cross(cur), "NoCoins", docHash1, string(clientAddr), 0)
	})
	clearOriginSend()

	// Create pending funded pact with stream + milestone + arbitrator to test non-payable & pending rejections
	fundAndSetOriginSend(500)
	fID := CreateFundedPact(cross(cur), "GuardPact", docHash1, contractorAddr, arbitratorAddr, 300, 20, 0, "M0", "200", 10, 1000)
	clearOriginSend()

	// pactsByHash must NOT be indexed while pending
	if pactsByHash.Size() != 0 {
		t.Fatalf("expected pactsByHash.Size()==0 while pending, got %d", pactsByHash.Size())
	}

	// Milestone actions rejected on pending pact
	testing.SetRealm(testing.NewUserRealm(contractorAddr))
	assertPanics(t, "DeliverMilestone on pending", func() { DeliverMilestone(cross(cur), fID, 0, deliverHash1) })
	assertPanics(t, "ClaimMilestone on pending", func() { ClaimMilestone(cross(cur), fID, 0) })
	assertPanics(t, "RefundMilestone on pending", func() { RefundMilestone(cross(cur), fID, 0) })
	testing.SetRealm(testing.NewUserRealm(clientAddr))
	assertPanics(t, "ApproveMilestone on pending", func() { ApproveMilestone(cross(cur), fID, 0) })
	assertPanics(t, "DisputeMilestone on pending", func() { DisputeMilestone(cross(cur), fID, 0, "r") })
	testing.SetRealm(testing.NewUserRealm(arbitratorAddr))
	assertPanics(t, "ResolveDispute on pending", func() { ResolveDispute(cross(cur), fID, 0, true) })

	// Coins rejected on SignPact
	testing.SetRealm(testing.NewUserRealm(contractorAddr))
	testing.SetOriginSend(oneCoin)
	assertPanics(t, "coins on SignPact", func() { SignPact(cross(cur), fID) })
	clearOriginSend()

	// Seal fID -> pactsByHash now has 1 entry
	SignPact(cross(cur), fID)
	if pactsByHash.Size() != 1 {
		t.Fatalf("expected pactsByHash.Size()==1 after seal, got %d", pactsByHash.Size())
	}

	// Coins rejected on WithdrawStream, DeliverMilestone, ApproveMilestone, ClaimMilestone, DisputeMilestone, RefundMilestone, ResolveDispute, CancelPact
	testing.SkipHeights(6) // +30s -> stream 100% vested
	testing.SetRealm(testing.NewUserRealm(contractorAddr))
	testing.SetOriginSend(oneCoin)
	assertPanics(t, "coins on WithdrawStream", func() { WithdrawStream(cross(cur), fID) })
	assertPanics(t, "coins on DeliverMilestone", func() { DeliverMilestone(cross(cur), fID, 0, deliverHash1) })
	assertPanics(t, "coins on ClaimMilestone", func() { ClaimMilestone(cross(cur), fID, 0) })
	assertPanics(t, "coins on RefundMilestone", func() { RefundMilestone(cross(cur), fID, 0) })
	assertPanics(t, "coins on CancelPact", func() { CancelPact(cross(cur), fID) })
	testing.SetRealm(testing.NewUserRealm(clientAddr))
	assertPanics(t, "coins on ApproveMilestone", func() { ApproveMilestone(cross(cur), fID, 0) })
	assertPanics(t, "coins on DisputeMilestone", func() { DisputeMilestone(cross(cur), fID, 0, "r") })
	testing.SetRealm(testing.NewUserRealm(arbitratorAddr))
	assertPanics(t, "coins on ResolveDispute", func() { ResolveDispute(cross(cur), fID, 0, true) })
	clearOriginSend()

	// 6) CancelPact on 100%-vested active pact (all milestones released) -> PactCompleted
	testing.SetRealm(testing.NewUserRealm(contractorAddr))
	DeliverMilestone(cross(cur), fID, 0, deliverHash1)
	testing.SetRealm(testing.NewUserRealm(clientAddr))
	ApproveMilestone(cross(cur), fID, 0) // releases 200; stream 300 is 100% vested but not yet withdrawn

	contractorBefore := ugnotBalance(contractorAddr)
	CancelPact(cross(cur), fID)
	vF, _ := GetPact(fID)
	if vF.Status != PactCompleted || vF.TotalPaid != 500 || vF.TotalRefunded != 0 {
		t.Fatalf("expected PactCompleted with 500 paid / 0 refunded, got status=%s paid=%d ref=%d", vF.Status.String(), vF.TotalPaid, vF.TotalRefunded)
	}
	if ugnotBalance(contractorAddr)-contractorBefore != 300 {
		t.Fatalf("expected contractor to receive remaining 300 stream, got %d", ugnotBalance(contractorAddr)-contractorBefore)
	}
	if st := GetStats(); st.CompletedPacts != 1 || st.ActiveFundedPacts != 0 || st.TotalEscrowed != 0 {
		t.Fatalf("unexpected stats after 100%%-vested CancelPact: %+v", st)
	}

	// 7) Code realm can create AND cancel its own pending sign-only pact, and double-cancel panics
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/dao/governor"))
	daoID := CreateSignOnlyPact(cross(cur), "DAO Resolution", docHash2, string(clientAddr), 3600)
	CancelPact(cross(cur), daoID)
	vDAO, _ := GetPact(daoID)
	if vDAO.Status != PactCancelled {
		t.Fatalf("expected DAO sign-only pact cancelled, got %s", vDAO.Status.String())
	}
	assertPanics(t, "double cancel on cancelled pact", func() {
		CancelPact(cross(cur), daoID)
	})

	// 8) Expired funded pact: milestone actions & double-cancel rejected
	testing.SetRealm(testing.NewUserRealm(clientAddr))
	fundAndSetOriginSend(100)
	expID := CreateFundedPact(cross(cur), "ExpPact", docHash2, contractorAddr, arbitratorAddr, 0, 0, 0, "M0", "100", 10, 5)
	clearOriginSend()
	testing.SkipHeights(3) // +15s > 5s deadline
	testing.SetRealm(testing.NewUserRealm(outsiderAddr))
	CancelPact(cross(cur), expID)
	assertPanics(t, "double cancel on expired pact", func() {
		CancelPact(cross(cur), expID)
	})
	testing.SetRealm(testing.NewUserRealm(contractorAddr))
	assertPanics(t, "DeliverMilestone on expired", func() { DeliverMilestone(cross(cur), expID, 0, deliverHash1) })
	testing.SetRealm(testing.NewUserRealm(clientAddr))
	assertPanics(t, "ApproveMilestone on expired", func() { ApproveMilestone(cross(cur), expID, 0) })

	// 9) Pagination bounds
	if got := ListRecentPacts(0, 0); got != nil {
		t.Fatalf("expected nil for limit=0, got %d", len(got))
	}
	if got := ListRecentPacts(0, -5); got != nil {
		t.Fatalf("expected nil for limit<0, got %d", len(got))
	}
	if got := ListRecentPacts(-10, 2); len(got) != 2 {
		t.Fatalf("expected offset<0 clamped to 0 returning 2 items, got %d", len(got))
	}
	if got := ListPactsByUser("", 0, 10); got != nil {
		t.Fatalf("expected nil for empty addr, got %d", len(got))
	}
	if got := ListPactsByUser(clientAddr, 0, 0); got != nil {
		t.Fatalf("expected nil for user limit=0, got %d", len(got))
	}
	if got := ListPactsByUser(clientAddr, -5, 2); len(got) != 2 {
		t.Fatalf("expected user offset<0 clamped to 0 returning 2 items, got %d", len(got))
	}
}
