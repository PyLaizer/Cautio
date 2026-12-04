package vesting

import (
	"errors"
	"strings"
)

const (
	maxTitleLen         = 160
	maxDisputeReasonLen = 280
	sha256HexLen        = 64
)

// Stream models a deterministic linear vesting schedule with an optional cliff
// and clean cancellation semantics. All timestamps are Unix seconds and all
// amounts are integer base units (e.g. ugnot).
type Stream struct {
	Total       int64
	Withdrawn   int64
	StartAt     int64
	CliffAt     int64
	EndAt       int64
	Cancelled   bool
	CancelledAt int64
}

// NewStream validates parameters and constructs a new linear vesting Stream.
// If cliffAt is 0, it defaults to startAt (no cliff).
func NewStream(total, startAt, cliffAt, endAt int64) (*Stream, error) {
	if total <= 0 {
		return nil, errors.New("vesting: total must be positive")
	}
	if startAt < 0 {
		return nil, errors.New("vesting: startAt must be non-negative")
	}
	if endAt <= startAt {
		return nil, errors.New("vesting: endAt must be greater than startAt")
	}
	if cliffAt == 0 {
		cliffAt = startAt
	}
	if cliffAt < startAt || cliffAt > endAt {
		return nil, errors.New("vesting: cliffAt must be between startAt and endAt")
	}

	return &Stream{
		Total:   total,
		StartAt: startAt,
		CliffAt: cliffAt,
		EndAt:   endAt,
	}, nil
}

// VestedAt returns the cumulative vested amount at timestamp now using
// overflow-safe exact integer arithmetic.
func (s *Stream) VestedAt(now int64) int64 {
	if s == nil {
		return 0
	}
	eff := now
	if s.Cancelled && eff > s.CancelledAt {
		eff = s.CancelledAt
	}
	if eff < s.CliffAt {
		return 0
	}
	if eff >= s.EndAt {
		return s.Total
	}
	elapsed := eff - s.StartAt
	duration := s.EndAt - s.StartAt
	if elapsed <= 0 || duration <= 0 {
		return 0
	}
	return mulDivInt64(s.Total, elapsed, duration)
}

// Withdrawable returns the amount currently available to withdraw at timestamp now.
func (s *Stream) Withdrawable(now int64) int64 {
	if s == nil {
		return 0
	}
	vested := s.VestedAt(now)
	if vested <= s.Withdrawn {
		return 0
	}
	return vested - s.Withdrawn
}

// Withdraw advances Withdrawn by the withdrawable amount at timestamp now and
// returns the withdrawn amount.
func (s *Stream) Withdraw(now int64) (int64, error) {
	if s == nil {
		return 0, errors.New("vesting: nil stream")
	}
	amt := s.Withdrawable(now)
	if amt <= 0 {
		return 0, errors.New("vesting: nothing withdrawable")
	}
	s.Withdrawn += amt
	return amt, nil
}

// Cancel terminates the stream at timestamp now (clamped to [StartAt, EndAt]),
// settling the remaining vested amount to the recipient and the unvested amount
// to the payer while strictly conserving funds:
// alreadyWithdrawn + toRecipient + toPayer == Total.
func (s *Stream) Cancel(now int64) (toRecipient int64, toPayer int64, err error) {
	if s == nil {
		return 0, 0, errors.New("vesting: nil stream")
	}
	if s.Cancelled {
		return 0, 0, errors.New("vesting: stream already cancelled")
	}

	eff := now
	if eff < s.StartAt {
		eff = s.StartAt
	}
	if eff > s.EndAt {
		eff = s.EndAt
	}
	s.Cancelled = true
	s.CancelledAt = eff

	vested := s.VestedAt(eff)
	if vested >= s.Withdrawn {
		toRecipient = vested - s.Withdrawn
		s.Withdrawn = vested
		toPayer = s.Total - vested
	} else {
		toRecipient = 0
		toPayer = s.Total - s.Withdrawn
	}
	return toRecipient, toPayer, nil
}

// Clone returns a value copy of the Stream.
func (s *Stream) Clone() Stream {
	if s == nil {
		return Stream{}
	}
	return *s
}

// mulDivInt64 computes floor((a * b) / d) using exact 128-bit unsigned
// arithmetic without floating point or int64 overflow.
// Precondition: a > 0, 0 < b < d, d > 0 (all fit in positive int64).
func mulDivInt64(a, b, d int64) int64 {
	const mask32 = (uint64(1) << 32) - 1

	ua := uint64(a)
	ub := uint64(b)
	ud := uint64(d)

	aHi, aLo := ua>>32, ua&mask32
	bHi, bLo := ub>>32, ub&mask32

	p0 := aLo * bLo
	p1 := aLo * bHi
	p2 := aHi * bLo
	p3 := aHi * bHi

	mid := (p0 >> 32) + (p1 & mask32) + (p2 & mask32)
	lo := (p0 & mask32) | (mid << 32)
	hi := p3 + (p1 >> 32) + (p2 >> 32) + (mid >> 32)

	// Binary long division of 128-bit (hi, lo) by ud.
	// Since ub < ud <= MaxInt64 < 2^63, hi < ud and rem < ud <= 2^63 - 1
	// holds at every step, so (rem << 1) | bit never overflows uint64.
	rem := hi
	var quo uint64
	for i := 63; i >= 0; i-- {
		rem = (rem << 1) | ((lo >> uint(i)) & 1)
		quo <<= 1
		if rem >= ud {
			rem -= ud
			quo |= 1
		}
	}
	return int64(quo)
}

// MilestoneStatus represents the lifecycle state of a Milestone.
type MilestoneStatus uint8

const (
	MilestoneOpen MilestoneStatus = iota
	MilestoneDelivered
	MilestoneDisputed
	MilestoneReleased
	MilestoneRefunded
)

// String returns the canonical lowercase name of the MilestoneStatus.
func (ms MilestoneStatus) String() string {
	switch ms {
	case MilestoneOpen:
		return "open"
	case MilestoneDelivered:
		return "delivered"
	case MilestoneDisputed:
		return "disputed"
	case MilestoneReleased:
		return "released"
	case MilestoneRefunded:
		return "refunded"
	default:
		return "unknown"
	}
}

// Milestone models an escrow milestone with deliverable hash submission,
// optimistic release after a review window, dispute handling, and refund.
type Milestone struct {
	Title           string
	Amount          int64
	ReviewWindow    int64
	DeliverableHash string
	DeliveredAt     int64
	DisputeReason   string
	Status          MilestoneStatus
}

// NewMilestone validates parameters and creates a new Milestone in MilestoneOpen state.
func NewMilestone(title string, amount, reviewWindow int64) (*Milestone, error) {
	trimmed := strings.TrimSpace(title)
	if trimmed == "" {
		return nil, errors.New("vesting: milestone title must not be empty")
	}
	if len(trimmed) > maxTitleLen {
		return nil, errors.New("vesting: milestone title exceeds 160 bytes")
	}
	if amount <= 0 {
		return nil, errors.New("vesting: milestone amount must be positive")
	}
	if reviewWindow <= 0 {
		return nil, errors.New("vesting: milestone reviewWindow must be positive")
	}

	return &Milestone{
		Title:        trimmed,
		Amount:       amount,
		ReviewWindow: reviewWindow,
		Status:       MilestoneOpen,
	}, nil
}

// Deliver records a 64-character lowercase hex SHA-256 deliverable hash and
// transitions the milestone strictly from MilestoneOpen to MilestoneDelivered.
func (m *Milestone) Deliver(deliverableHash string, now int64) error {
	if m == nil {
		return errors.New("vesting: nil milestone")
	}
	if m.Status != MilestoneOpen {
		return errors.New("vesting: milestone can only be delivered from open state")
	}
	if !isLowerHexSHA256(deliverableHash) {
		return errors.New("vesting: deliverableHash must be a 64-char lowercase hex SHA-256 digest")
	}
	if now < 0 {
		return errors.New("vesting: now must be non-negative")
	}

	m.DeliverableHash = deliverableHash
	m.DeliveredAt = now
	m.Status = MilestoneDelivered
	return nil
}

// Approve releases the milestone funds. Allowed from MilestoneOpen,
// MilestoneDelivered, or MilestoneDisputed.
func (m *Milestone) Approve() (int64, error) {
	if m == nil {
		return 0, errors.New("vesting: nil milestone")
	}
	switch m.Status {
	case MilestoneOpen, MilestoneDelivered, MilestoneDisputed:
		m.Status = MilestoneReleased
		return m.Amount, nil
	default:
		return 0, errors.New("vesting: milestone cannot be approved from current state")
	}
}

// CanOptimisticClaim reports whether the milestone is delivered and its review
// window has elapsed at timestamp now.
func (m *Milestone) CanOptimisticClaim(now int64) bool {
	if m == nil || m.Status != MilestoneDelivered || now < m.DeliveredAt {
		return false
	}
	return now-m.DeliveredAt >= m.ReviewWindow
}

// ClaimOptimistic releases the milestone funds once the review window has
// elapsed without dispute.
func (m *Milestone) ClaimOptimistic(now int64) (int64, error) {
	if !m.CanOptimisticClaim(now) {
		return 0, errors.New("vesting: optimistic claim not available")
	}
	m.Status = MilestoneReleased
	return m.Amount, nil
}

// Dispute pauses optimistic release during the active review window with a
// non-empty reason (at most 280 bytes).
func (m *Milestone) Dispute(reason string, now int64) error {
	if m == nil {
		return errors.New("vesting: nil milestone")
	}
	if m.Status != MilestoneDelivered {
		return errors.New("vesting: milestone can only be disputed from delivered state")
	}
	if now < 0 {
		return errors.New("vesting: now must be non-negative")
	}
	if now >= m.DeliveredAt && now-m.DeliveredAt >= m.ReviewWindow {
		return errors.New("vesting: review window has already elapsed")
	}
	trimmed := strings.TrimSpace(reason)
	if trimmed == "" {
		return errors.New("vesting: dispute reason must not be empty")
	}
	if len(trimmed) > maxDisputeReasonLen {
		return errors.New("vesting: dispute reason exceeds 280 bytes")
	}

	m.DisputeReason = trimmed
	m.Status = MilestoneDisputed
	return nil
}

// Refund returns the milestone funds to the payer. Allowed only from
// MilestoneOpen or MilestoneDisputed.
func (m *Milestone) Refund() (int64, error) {
	if m == nil {
		return 0, errors.New("vesting: nil milestone")
	}
	switch m.Status {
	case MilestoneOpen, MilestoneDisputed:
		m.Status = MilestoneRefunded
		return m.Amount, nil
	default:
		return 0, errors.New("vesting: milestone cannot be refunded from current state")
	}
}

// Clone returns a value copy of the Milestone.
func (m *Milestone) Clone() Milestone {
	if m == nil {
		return Milestone{}
	}
	return *m
}

func isLowerHexSHA256(s string) bool {
	if len(s) != sha256HexLen {
		return false
	}
	for i := 0; i < len(s); i++ {
		c := s[i]
		isDigit := c >= '0' && c <= '9'
		isLowerHex := c >= 'a' && c <= 'f'
		if !isDigit && !isLowerHex {
			return false
		}
	}
	return true
}
