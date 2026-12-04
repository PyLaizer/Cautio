package cautio

import (
	"gno.land/p/cautio001/attest"
	"gno.land/p/cautio001/vesting"
)

// PactKind distinguishes attestation-only pacts from escrowed funded pacts.
type PactKind uint8

const (
	KindSignOnly PactKind = iota
	KindFunded
)

// String returns the canonical lowercase name of the PactKind.
func (k PactKind) String() string {
	switch k {
	case KindSignOnly:
		return "sign_only"
	case KindFunded:
		return "funded"
	default:
		return "unknown"
	}
}

// PactStatus represents the top-level lifecycle state of a pact.
type PactStatus uint8

const (
	PactPending PactStatus = iota
	PactActive
	PactCompleted
	PactCancelled
	PactExpired
)

// String returns the canonical lowercase name of the PactStatus.
func (s PactStatus) String() string {
	switch s {
	case PactPending:
		return "pending"
	case PactActive:
		return "active"
	case PactCompleted:
		return "completed"
	case PactCancelled:
		return "cancelled"
	case PactExpired:
		return "expired"
	default:
		return "unknown"
	}
}

// pact is the internal mutable state of a Cautio pact. Never exported directly.
type pact struct {
	id             uint64
	kind           PactKind
	status         PactStatus
	client         address
	contractor     address
	arbitrator     address
	envelope       *attest.Envelope
	streamAmount   int64
	streamDuration int64
	cliffDuration  int64
	stream         *vesting.Stream
	milestones     []*vesting.Milestone
	totalDeposited int64
	totalPaid      int64
	totalRefunded  int64
	createdAt      int64
}

// PactView is an immutable value-only snapshot of a pact returned by queries.
type PactView struct {
	ID             uint64
	Kind           PactKind
	Status         PactStatus
	Client         address
	Contractor     address
	Arbitrator     address
	Envelope       attest.Envelope
	StreamAmount   int64
	StreamDuration int64
	CliffDuration  int64
	HasStream      bool
	Stream         vesting.Stream
	Milestones     []vesting.Milestone
	TotalDeposited int64
	TotalPaid      int64
	TotalRefunded  int64
	CreatedAt      int64
}

// ProtocolStats tracks aggregate protocol counters and escrowed value in ugnot.
type ProtocolStats struct {
	TotalPacts        uint64
	SealedPacts       uint64
	ActiveFundedPacts uint64
	CompletedPacts    uint64
	TotalEscrowed     int64
	TotalPaidOut      int64
	TotalRefunded     int64
}

func (p *pact) toView() PactView {
	if p == nil {
		return PactView{}
	}

	var envCopy attest.Envelope
	if p.envelope != nil {
		envCopy = p.envelope.Clone()
	}

	var streamCopy vesting.Stream
	hasStream := p.stream != nil
	if hasStream {
		streamCopy = p.stream.Clone()
	}

	var msCopy []vesting.Milestone
	if len(p.milestones) > 0 {
		msCopy = make([]vesting.Milestone, len(p.milestones))
		for i, m := range p.milestones {
			msCopy[i] = m.Clone()
		}
	}

	return PactView{
		ID:             p.id,
		Kind:           p.kind,
		Status:         p.status,
		Client:         p.client,
		Contractor:     p.contractor,
		Arbitrator:     p.arbitrator,
		Envelope:       envCopy,
		StreamAmount:   p.streamAmount,
		StreamDuration: p.streamDuration,
		CliffDuration:  p.cliffDuration,
		HasStream:      hasStream,
		Stream:         streamCopy,
		Milestones:     msCopy,
		TotalDeposited: p.totalDeposited,
		TotalPaid:      p.totalPaid,
		TotalRefunded:  p.totalRefunded,
		CreatedAt:      p.createdAt,
	}
}

func (p *pact) allSettled() bool {
	if p.stream != nil && !p.stream.Cancelled && p.stream.Withdrawn < p.stream.Total {
		return false
	}
	for _, m := range p.milestones {
		if m.Status != vesting.MilestoneReleased && m.Status != vesting.MilestoneRefunded {
			return false
		}
	}
	return true
}
