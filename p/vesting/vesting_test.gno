package vesting

import (
	"math"
	"strings"
	"testing"
)

const validSHA256 = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"

func TestNewStreamValidation(t *testing.T) {
	cases := []struct {
		name    string
		total   int64
		startAt int64
		cliffAt int64
		endAt   int64
		wantErr bool
	}{
		{"valid with default cliff", 1000, 100, 0, 200, false},
		{"valid with explicit cliff", 1000, 100, 150, 200, false},
		{"valid with cliff at end", 1000, 100, 200, 200, false},
		{"valid startAt zero", 1000, 0, 0, 100, false},
		{"zero total", 0, 100, 0, 200, true},
		{"negative total", -500, 100, 0, 200, true},
		{"negative startAt", 1000, -1, 0, 200, true},
		{"endAt equals startAt", 1000, 100, 0, 100, true},
		{"endAt before startAt", 1000, 100, 0, 50, true},
		{"cliff before startAt", 1000, 100, 50, 200, true},
		{"cliff after endAt", 1000, 100, 250, 200, true},
	}

	for _, tc := range cases {
		s, err := NewStream(tc.total, tc.startAt, tc.cliffAt, tc.endAt)
		if tc.wantErr {
			if err == nil {
				t.Errorf("%s: expected error, got nil", tc.name)
			}
			continue
		}
		if err != nil {
			t.Errorf("%s: unexpected error: %v", tc.name, err)
			continue
		}
		expectedCliff := tc.cliffAt
		if expectedCliff == 0 {
			expectedCliff = tc.startAt
		}
		if s.CliffAt != expectedCliff {
			t.Errorf("%s: cliffAt = %d, want %d", tc.name, s.CliffAt, expectedCliff)
		}
	}
}

func TestStreamCliffAndLinearVesting(t *testing.T) {
	// Total = 1000, start = 100, cliff = 125 (25% point), end = 200
	s, err := NewStream(1000, 100, 125, 200)
	if err != nil {
		t.Fatalf("NewStream failed: %v", err)
	}

	checks := []struct {
		now  int64
		want int64
	}{
		{0, 0},
		{100, 0},
		{124, 0},
		{125, 250},  // jumps to linear vested amount at cliff
		{150, 500},  // midpoint
		{175, 750},  // 75%
		{199, 990},  // just before end
		{200, 1000}, // at end
		{500, 1000}, // after end
	}

	for _, c := range checks {
		got := s.VestedAt(c.now)
		if got != c.want {
			t.Errorf("VestedAt(%d) = %d, want %d", c.now, got, c.want)
		}
	}
}

func TestStreamOverflowSafety(t *testing.T) {
	const (
		total    int64 = 1_000_000_000_000_000 // 1e15
		startAt  int64 = 1_700_000_000
		duration int64 = 31_536_000 // 1 year in seconds; total * duration > 3e22 >> MaxInt64
		endAt    int64 = startAt + duration
	)

	s, err := NewStream(total, startAt, 0, endAt)
	if err != nil {
		t.Fatalf("NewStream failed: %v", err)
	}

	// Exact half
	if got := s.VestedAt(startAt + duration/2); got != total/2 {
		t.Errorf("midpoint VestedAt = %d, want %d", got, total/2)
	}

	// Exact quarter
	if got := s.VestedAt(startAt + duration/4); got != total/4 {
		t.Errorf("quarter VestedAt = %d, want %d", got, total/4)
	}

	// 1 second before end: floor(1e15 * (duration-1) / duration)
	// = 1e15 - ceil(1e15 / 31536000) = 1_000_000_000_000_000 - 31_709_792 = 999_999_968_290_208
	wantNearEnd := int64(999_999_968_290_208)
	if got := s.VestedAt(endAt - 1); got != wantNearEnd {
		t.Errorf("endAt-1 VestedAt = %d, want %d", got, wantNearEnd)
	}

	// Near MaxInt64 total and large duration
	const hugeTotal int64 = 9_000_000_000_000_000_000 // 9e18
	const hugeDur int64 = 1_000_000_000               // 1e9
	sHuge, err := NewStream(hugeTotal, 10, 0, 10+hugeDur)
	if err != nil {
		t.Fatalf("NewStream huge failed: %v", err)
	}
	if got := sHuge.VestedAt(10 + hugeDur/3); got != 2_999_999_997_000_000_000 {
		// hugeDur/3 = 333_333_333 -> 9e18 * 333333333 / 1e9 = 9e9 * 333333333 = 2_999_999_997_000_000_000
		t.Errorf("huge VestedAt = %d, want %d", got, int64(2_999_999_997_000_000_000))
	}
}

func TestStreamPartialWithdrawalsAndConservation(t *testing.T) {
	s, err := NewStream(1000, 100, 120, 200)
	if err != nil {
		t.Fatalf("NewStream failed: %v", err)
	}

	// Before cliff -> nothing withdrawable
	if _, err := s.Withdraw(119); err == nil {
		t.Fatal("expected error withdrawing before cliff")
	}

	// At cliff (120) -> 200
	amt1, err := s.Withdraw(120)
	if err != nil || amt1 != 200 {
		t.Fatalf("Withdraw(120) = (%d, %v), want (200, nil)", amt1, err)
	}

	// Same timestamp again -> nothing withdrawable
	if _, err := s.Withdraw(120); err == nil {
		t.Fatal("expected error withdrawing twice at same timestamp")
	}

	// At 155 -> vested 550, delta 350
	amt2, err := s.Withdraw(155)
	if err != nil || amt2 != 350 {
		t.Fatalf("Withdraw(155) = (%d, %v), want (350, nil)", amt2, err)
	}

	// At 250 (after end) -> remaining 450
	amt3, err := s.Withdraw(250)
	if err != nil || amt3 != 450 {
		t.Fatalf("Withdraw(250) = (%d, %v), want (450, nil)", amt3, err)
	}

	if amt1+amt2+amt3 != s.Total || s.Withdrawn != s.Total {
		t.Fatalf("conservation failed: sum=%d withdrawn=%d total=%d", amt1+amt2+amt3, s.Withdrawn, s.Total)
	}

	// Further withdrawal rejected
	if _, err := s.Withdraw(300); err == nil {
		t.Fatal("expected error after full withdrawal")
	}
}

func TestStreamCancelScenarios(t *testing.T) {
	// 1. Cancel before start
	s1, _ := NewStream(1000, 100, 120, 200)
	toRec, toPayer, err := s1.Cancel(50)
	if err != nil {
		t.Fatalf("cancel before start failed: %v", err)
	}
	if toRec != 0 || toPayer != 1000 || s1.CancelledAt != 100 {
		t.Errorf("cancel before start: got (%d, %d, cancelledAt=%d), want (0, 1000, 100)", toRec, toPayer, s1.CancelledAt)
	}
	// After cancel, VestedAt remains 0 even past end
	if v := s1.VestedAt(300); v != 0 {
		t.Errorf("VestedAt after early cancel = %d, want 0", v)
	}
	// Double cancel rejected
	if _, _, err := s1.Cancel(150); err == nil {
		t.Error("expected error on double cancel")
	}

	// 2. Cancel after start, before cliff
	s2, _ := NewStream(1000, 100, 150, 200)
	toRec, toPayer, err = s2.Cancel(130)
	if err != nil {
		t.Fatalf("cancel before cliff failed: %v", err)
	}
	if toRec != 0 || toPayer != 1000 || s2.CancelledAt != 130 {
		t.Errorf("cancel before cliff: got (%d, %d, cancelledAt=%d), want (0, 1000, 130)", toRec, toPayer, s2.CancelledAt)
	}
	if v := s2.VestedAt(250); v != 0 {
		t.Errorf("VestedAt after pre-cliff cancel = %d, want 0", v)
	}

	// 3. Cancel mid-stream after partial withdrawal
	s3, _ := NewStream(1000, 100, 120, 200)
	withdrawn, err := s3.Withdraw(140) // 400
	if err != nil || withdrawn != 400 {
		t.Fatalf("Withdraw(140) = (%d, %v), want (400, nil)", withdrawn, err)
	}
	toRec, toPayer, err = s3.Cancel(170) // vested 700 -> toRec 300, toPayer 300
	if err != nil {
		t.Fatalf("cancel mid-stream failed: %v", err)
	}
	if toRec != 300 || toPayer != 300 {
		t.Errorf("cancel mid-stream: got (%d, %d), want (300, 300)", toRec, toPayer)
	}
	if withdrawn+toRec+toPayer != s3.Total {
		t.Errorf("conservation failed: %d + %d + %d != %d", withdrawn, toRec, toPayer, s3.Total)
	}
	if s3.Withdrawable(250) != 0 {
		t.Errorf("withdrawable after cancel = %d, want 0", s3.Withdrawable(250))
	}

	// 4. Cancel after end
	s4, _ := NewStream(1000, 100, 120, 200)
	toRec, toPayer, err = s4.Cancel(500)
	if err != nil {
		t.Fatalf("cancel after end failed: %v", err)
	}
	if toRec != 1000 || toPayer != 0 || s4.CancelledAt != 200 {
		t.Errorf("cancel after end: got (%d, %d, cancelledAt=%d), want (1000, 0, 200)", toRec, toPayer, s4.CancelledAt)
	}
}

func TestStreamClone(t *testing.T) {
	s, _ := NewStream(1000, 100, 120, 200)
	cp := s.Clone()
	s.Withdrawn = 500
	if cp.Withdrawn != 0 {
		t.Errorf("Clone was mutated: got Withdrawn=%d, want 0", cp.Withdrawn)
	}
}

func TestNewMilestoneValidation(t *testing.T) {
	longTitle := strings.Repeat("a", 161)
	maxTitle := strings.Repeat("a", 160)

	cases := []struct {
		name         string
		title        string
		amount       int64
		reviewWindow int64
		wantErr      bool
	}{
		{"valid", "  Design Spec  ", 5000, 86400, false},
		{"max length title", maxTitle, 5000, 86400, false},
		{"empty title", "   ", 5000, 86400, true},
		{"title too long", longTitle, 5000, 86400, true},
		{"zero amount", "M1", 0, 86400, true},
		{"negative amount", "M1", -10, 86400, true},
		{"zero review window", "M1", 5000, 0, true},
		{"negative review window", "M1", 5000, -1, true},
	}

	for _, tc := range cases {
		m, err := NewMilestone(tc.title, tc.amount, tc.reviewWindow)
		if tc.wantErr {
			if err == nil {
				t.Errorf("%s: expected error, got nil", tc.name)
			}
			continue
		}
		if err != nil {
			t.Errorf("%s: unexpected error: %v", tc.name, err)
			continue
		}
		if m.Status != MilestoneOpen {
			t.Errorf("%s: status = %v, want open", tc.name, m.Status)
		}
		if m.Title != strings.TrimSpace(tc.title) {
			t.Errorf("%s: title = %q, want %q", tc.name, m.Title, strings.TrimSpace(tc.title))
		}
	}
}

func TestMilestoneStatusString(t *testing.T) {
	cases := []struct {
		s    MilestoneStatus
		want string
	}{
		{MilestoneOpen, "open"},
		{MilestoneDelivered, "delivered"},
		{MilestoneDisputed, "disputed"},
		{MilestoneReleased, "released"},
		{MilestoneRefunded, "refunded"},
		{MilestoneStatus(99), "unknown"},
	}
	for _, tc := range cases {
		if got := tc.s.String(); got != tc.want {
			t.Errorf("Status(%d).String() = %q, want %q", tc.s, got, tc.want)
		}
	}
}

func TestMilestoneDeliverAndOptimisticClaim(t *testing.T) {
	m, err := NewMilestone("MVP", 2500, 1000)
	if err != nil {
		t.Fatalf("NewMilestone failed: %v", err)
	}

	// Invalid hashes rejected
	badHashes := []string{
		"",
		"abc",
		strings.Repeat("A", 64), // uppercase rejected
		strings.Repeat("g", 64), // non-hex rejected
		validSHA256 + "0",       // 65 chars rejected
	}
	for _, h := range badHashes {
		if err := m.Deliver(h, 500); err == nil {
			t.Errorf("expected error for invalid hash %q", h)
		}
	}

	// Valid delivery
	if err := m.Deliver(validSHA256, 500); err != nil {
		t.Fatalf("Deliver failed: %v", err)
	}
	if m.Status != MilestoneDelivered || m.DeliveredAt != 500 || m.DeliverableHash != validSHA256 {
		t.Fatalf("unexpected milestone state after Deliver: %+v", m)
	}

	// Re-deliver from delivered rejected
	if err := m.Deliver(validSHA256, 600); err == nil {
		t.Error("expected error delivering already-delivered milestone")
	}

	// Refund from delivered rejected
	if _, err := m.Refund(); err == nil {
		t.Error("expected error refunding delivered milestone")
	}

	// Optimistic claim before review window elapses
	if m.CanOptimisticClaim(1499) {
		t.Error("CanOptimisticClaim should be false before review window ends")
	}
	if _, err := m.ClaimOptimistic(1499); err == nil {
		t.Error("expected error claiming optimistically before review window ends")
	}

	// Optimistic claim exactly at review window boundary
	if !m.CanOptimisticClaim(1500) {
		t.Error("CanOptimisticClaim should be true at DeliveredAt + ReviewWindow")
	}
	amt, err := m.ClaimOptimistic(1500)
	if err != nil || amt != 2500 {
		t.Fatalf("ClaimOptimistic(1500) = (%d, %v), want (2500, nil)", amt, err)
	}
	if m.Status != MilestoneReleased {
		t.Errorf("status = %v, want released", m.Status)
	}

	// Further transitions from released rejected
	if _, err := m.Approve(); err == nil {
		t.Error("expected error approving already released milestone")
	}
	if _, err := m.Refund(); err == nil {
		t.Error("expected error refunding released milestone")
	}
	if _, err := m.ClaimOptimistic(2000); err == nil {
		t.Error("expected error claiming already released milestone")
	}
}

func TestMilestoneDisputeApproveAndRefund(t *testing.T) {
	// Path A: Deliver -> Dispute -> Approve
	m1, _ := NewMilestone("Audit", 4000, 1000)
	if err := m1.Dispute("too early", 100); err == nil {
		t.Error("expected error disputing open milestone")
	}
	if err := m1.Deliver(validSHA256, 1000); err != nil {
		t.Fatalf("Deliver failed: %v", err)
	}

	// Empty or overly long reason rejected
	if err := m1.Dispute("   ", 1500); err == nil {
		t.Error("expected error for empty dispute reason")
	}
	if err := m1.Dispute(strings.Repeat("x", 281), 1500); err == nil {
		t.Error("expected error for dispute reason > 280 chars")
	}

	// Dispute at or after review window rejected
	if err := m1.Dispute("late", 2000); err == nil {
		t.Error("expected error disputing at review window boundary")
	}
	if err := m1.Dispute("late", 2500); err == nil {
		t.Error("expected error disputing after review window")
	}

	// Valid dispute before review window ends
	if err := m1.Dispute("  missing test report  ", 1999); err != nil {
		t.Fatalf("Dispute failed: %v", err)
	}
	if m1.Status != MilestoneDisputed || m1.DisputeReason != "missing test report" {
		t.Fatalf("unexpected state after Dispute: %+v", m1)
	}

	// Optimistic claim blocked while disputed
	if m1.CanOptimisticClaim(5000) {
		t.Error("CanOptimisticClaim must be false when disputed")
	}
	if _, err := m1.ClaimOptimistic(5000); err == nil {
		t.Error("ClaimOptimistic must fail when disputed")
	}

	// Approve from disputed succeeds
	amt, err := m1.Approve()
	if err != nil || amt != 4000 || m1.Status != MilestoneReleased {
		t.Fatalf("Approve from disputed = (%d, %v, status=%v), want (4000, nil, released)", amt, err, m1.Status)
	}

	// Path B: Deliver -> Dispute -> Refund
	m2, _ := NewMilestone("Frontend", 3000, 1000)
	_ = m2.Deliver(validSHA256, 100)
	if err := m2.Dispute("broken build", 500); err != nil {
		t.Fatalf("Dispute failed: %v", err)
	}
	amt, err = m2.Refund()
	if err != nil || amt != 3000 || m2.Status != MilestoneRefunded {
		t.Fatalf("Refund from disputed = (%d, %v, status=%v), want (3000, nil, refunded)", amt, err, m2.Status)
	}
	if _, err := m2.Approve(); err == nil {
		t.Error("expected error approving refunded milestone")
	}
	if _, err := m2.Refund(); err == nil {
		t.Error("expected error refunding already refunded milestone")
	}

	// Path C: Approve directly from Open, and Refund directly from Open
	m3, _ := NewMilestone("Direct Approve", 1500, 500)
	amt, err = m3.Approve()
	if err != nil || amt != 1500 || m3.Status != MilestoneReleased {
		t.Fatalf("Approve from open = (%d, %v, status=%v), want (1500, nil, released)", amt, err, m3.Status)
	}

	m4, _ := NewMilestone("Direct Refund", 1500, 500)
	amt, err = m4.Refund()
	if err != nil || amt != 1500 || m4.Status != MilestoneRefunded {
		t.Fatalf("Refund from open = (%d, %v, status=%v), want (1500, nil, refunded)", amt, err, m4.Status)
	}
}

func TestMilestoneClone(t *testing.T) {
	m, _ := NewMilestone("Cloneable", 1000, 600)
	cp := m.Clone()
	m.Status = MilestoneReleased
	if cp.Status != MilestoneOpen {
		t.Errorf("Clone was mutated: got status=%v, want open", cp.Status)
	}
}

func TestStreamCancelAtZeroTimestamp(t *testing.T) {
	s, err := NewStream(1000, 0, 0, 100)
	if err != nil {
		t.Fatalf("NewStream failed: %v", err)
	}
	toRec, toPayer, err := s.Cancel(0)
	if err != nil {
		t.Fatalf("Cancel(0) failed: %v", err)
	}
	if !s.Cancelled || s.CancelledAt != 0 || toRec != 0 || toPayer != 1000 {
		t.Fatalf("unexpected Cancel(0) result: cancelled=%v at=%d toRec=%d toPayer=%d", s.Cancelled, s.CancelledAt, toRec, toPayer)
	}
	if v := s.VestedAt(100); v != 0 {
		t.Errorf("VestedAt(100) after Cancel(0) = %d, want 0", v)
	}
	if _, err := s.Withdraw(100); err == nil {
		t.Error("expected Withdraw(100) to fail after Cancel(0)")
	}
	if _, _, err := s.Cancel(100); err == nil {
		t.Error("expected second Cancel(100) to fail after Cancel(0)")
	}
}

func TestMilestoneReviewWindowOverflowAndNegativeNow(t *testing.T) {
	m, err := NewMilestone("Overflow Window", 1000, math.MaxInt64-100)
	if err != nil {
		t.Fatalf("NewMilestone failed: %v", err)
	}
	// DeliveredAt + ReviewWindow would overflow int64 if computed via addition.
	if err := m.Deliver(validSHA256, 1000); err != nil {
		t.Fatalf("Deliver failed: %v", err)
	}
	if m.CanOptimisticClaim(2000) {
		t.Error("CanOptimisticClaim(2000) should be false when review window has not elapsed")
	}
	if _, err := m.ClaimOptimistic(2000); err == nil {
		t.Error("ClaimOptimistic(2000) should fail when review window has not elapsed")
	}
	if err := m.Dispute("negative now", -1); err == nil {
		t.Error("Dispute with negative now should fail")
	}
	if err := m.Dispute("incomplete deliverable", 2000); err != nil {
		t.Errorf("Dispute(2000) should succeed when review window overflows int64: %v", err)
	}
}

func TestNilReceivers(t *testing.T) {
	var s *Stream
	if v := s.VestedAt(100); v != 0 {
		t.Errorf("nil Stream.VestedAt = %d, want 0", v)
	}
	if w := s.Withdrawable(100); w != 0 {
		t.Errorf("nil Stream.Withdrawable = %d, want 0", w)
	}
	if _, err := s.Withdraw(100); err == nil {
		t.Error("nil Stream.Withdraw expected error")
	}
	if _, _, err := s.Cancel(100); err == nil {
		t.Error("nil Stream.Cancel expected error")
	}
	if cp := s.Clone(); cp != (Stream{}) {
		t.Errorf("nil Stream.Clone = %+v, want zero Stream", cp)
	}

	var m *Milestone
	if err := m.Deliver(validSHA256, 100); err == nil {
		t.Error("nil Milestone.Deliver expected error")
	}
	if _, err := m.Approve(); err == nil {
		t.Error("nil Milestone.Approve expected error")
	}
	if m.CanOptimisticClaim(100) {
		t.Error("nil Milestone.CanOptimisticClaim = true, want false")
	}
	if _, err := m.ClaimOptimistic(100); err == nil {
		t.Error("nil Milestone.ClaimOptimistic expected error")
	}
	if err := m.Dispute("reason", 100); err == nil {
		t.Error("nil Milestone.Dispute expected error")
	}
	if _, err := m.Refund(); err == nil {
		t.Error("nil Milestone.Refund expected error")
	}
	if cp := m.Clone(); cp != (Milestone{}) {
		t.Errorf("nil Milestone.Clone = %+v, want zero Milestone", cp)
	}
}
