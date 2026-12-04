package attest

import (
	"errors"
	"strings"
)

const (
	maxTitleBytes = 160
	maxSigners    = 50
)

// Status represents the lifecycle state of an attestation envelope.
type Status string

const (
	StatusPending   Status = "PENDING"
	StatusSealed    Status = "SEALED"
	StatusCancelled Status = "CANCELLED"
	StatusExpired   Status = "EXPIRED"
)

// String returns the string representation of Status.
func (s Status) String() string {
	return string(s)
}

// SignerRecord tracks an individual signer's participation in an envelope.
type SignerRecord struct {
	Address  address
	Signed   bool
	SignedAt int64
}

// Envelope represents a multi-party document attestation agreement.
type Envelope struct {
	DocHash   string
	Title     string
	Creator   address
	Signers   []SignerRecord
	CreatedAt int64
	ExpiresAt int64
	SealedAt  int64
	Status    Status
}

// ValidateSHA256 strictly validates that hash is a 64-character lowercase
// hexadecimal SHA-256 digest (characters '0'-'9' and 'a'-'f').
func ValidateSHA256(hash string) error {
	if len(hash) != 64 {
		return errors.New("attest: invalid SHA-256 hash: must be 64 hex characters")
	}
	for i := 0; i < len(hash); i++ {
		c := hash[i]
		isDigit := c >= '0' && c <= '9'
		isLowerHex := c >= 'a' && c <= 'f'
		if !isDigit && !isLowerHex {
			return errors.New("attest: invalid SHA-256 hash: must contain only lowercase hex characters (0-9, a-f)")
		}
	}
	return nil
}

func validateAddress(addr address, role string) error {
	raw := string(addr)
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return errors.New("attest: " + role + " address cannot be empty")
	}
	if raw != trimmed {
		return errors.New("attest: " + role + " address cannot have leading or trailing whitespace")
	}
	return nil
}

// NewEnvelope creates and validates a new pending attestation envelope.
func NewEnvelope(docHash, title string, creator address, signers []address, now, expiresAt int64) (*Envelope, error) {
	if err := ValidateSHA256(docHash); err != nil {
		return nil, err
	}

	trimmedTitle := strings.TrimSpace(title)
	if len(trimmedTitle) == 0 {
		return nil, errors.New("attest: title cannot be empty")
	}
	if len(trimmedTitle) > maxTitleBytes {
		return nil, errors.New("attest: title exceeds maximum length of 160 bytes")
	}

	if err := validateAddress(creator, "creator"); err != nil {
		return nil, err
	}

	if len(signers) == 0 {
		return nil, errors.New("attest: at least one signer is required")
	}
	if len(signers) > maxSigners {
		return nil, errors.New("attest: signers exceed maximum limit of 50")
	}

	if now < 0 {
		return nil, errors.New("attest: now cannot be negative")
	}
	if expiresAt < 0 {
		return nil, errors.New("attest: expiresAt cannot be negative")
	}
	if expiresAt > 0 && expiresAt <= now {
		return nil, errors.New("attest: expiresAt must be in the future")
	}

	seen := make(map[address]bool, len(signers))
	records := make([]SignerRecord, 0, len(signers))
	for _, s := range signers {
		if err := validateAddress(s, "signer"); err != nil {
			return nil, err
		}
		if seen[s] {
			continue
		}
		seen[s] = true
		records = append(records, SignerRecord{
			Address:  s,
			Signed:   false,
			SignedAt: 0,
		})
	}

	return &Envelope{
		DocHash:   docHash,
		Title:     trimmedTitle,
		Creator:   creator,
		Signers:   records,
		CreatedAt: now,
		ExpiresAt: expiresAt,
		SealedAt:  0,
		Status:    StatusPending,
	}, nil
}

// Sign records a signature from signer at timestamp now.
// Returns newlySealed=true if this signature completes the envelope.
// If the envelope is pending and has expired (ExpiresAt > 0 && now > ExpiresAt),
// Sign marks Status = StatusExpired before returning an error.
func (e *Envelope) Sign(signer address, now int64) (bool, error) {
	if e == nil {
		return false, errors.New("attest: envelope is nil")
	}
	if now < 0 {
		return false, errors.New("attest: now cannot be negative")
	}
	if e.Status != StatusPending {
		return false, errors.New("attest: envelope is not pending")
	}
	if e.ExpiresAt > 0 && now > e.ExpiresAt {
		e.Status = StatusExpired
		return false, errors.New("attest: envelope has expired")
	}

	idx := -1
	signedCount := 0
	for i := range e.Signers {
		if e.Signers[i].Signed {
			signedCount++
		}
		if e.Signers[i].Address == signer {
			idx = i
		}
	}
	if idx == -1 {
		return false, errors.New("attest: address is not an authorized signer")
	}
	if e.Signers[idx].Signed {
		return false, errors.New("attest: signer has already signed")
	}

	e.Signers[idx].Signed = true
	e.Signers[idx].SignedAt = now
	signedCount++

	if signedCount == len(e.Signers) {
		e.Status = StatusSealed
		e.SealedAt = now
		return true, nil
	}
	return false, nil
}

// Cancel transitions a pending envelope to StatusCancelled.
// If the envelope is pending and has expired (ExpiresAt > 0 && now > ExpiresAt),
// Cancel marks Status = StatusExpired before returning an error.
func (e *Envelope) Cancel(now int64) error {
	if e == nil {
		return errors.New("attest: envelope is nil")
	}
	if now < 0 {
		return errors.New("attest: now cannot be negative")
	}
	if e.Status != StatusPending {
		return errors.New("attest: only pending envelopes can be cancelled")
	}
	if e.ExpiresAt > 0 && now > e.ExpiresAt {
		e.Status = StatusExpired
		return errors.New("attest: cannot cancel an expired envelope")
	}
	e.Status = StatusCancelled
	return nil
}

// IsExpired reports whether the envelope is expired as of timestamp now.
func (e *Envelope) IsExpired(now int64) bool {
	if e == nil {
		return false
	}
	if e.Status == StatusExpired {
		return true
	}
	if e.Status == StatusPending && e.ExpiresAt > 0 && now > e.ExpiresAt {
		return true
	}
	return false
}

// SignedCount returns the number of signers who have signed the envelope.
func (e *Envelope) SignedCount() int {
	if e == nil {
		return 0
	}
	count := 0
	for i := range e.Signers {
		if e.Signers[i].Signed {
			count++
		}
	}
	return count
}

// HasSigned reports whether addr is a signer who has already signed.
func (e *Envelope) HasSigned(addr address) bool {
	if e == nil {
		return false
	}
	for i := range e.Signers {
		if e.Signers[i].Address == addr {
			return e.Signers[i].Signed
		}
	}
	return false
}

// IsSigner reports whether addr is listed as a signer on the envelope.
func (e *Envelope) IsSigner(addr address) bool {
	if e == nil {
		return false
	}
	for i := range e.Signers {
		if e.Signers[i].Address == addr {
			return true
		}
	}
	return false
}

// Verify returns true if and only if the envelope is sealed and matches docHash.
func (e *Envelope) Verify(docHash string) bool {
	if e == nil {
		return false
	}
	return e.Status == StatusSealed && e.DocHash == docHash
}

// Clone returns a deep value copy of the envelope with an independent Signers slice.
func (e *Envelope) Clone() Envelope {
	if e == nil {
		return Envelope{}
	}
	signersCopy := make([]SignerRecord, len(e.Signers))
	copy(signersCopy, e.Signers)
	return Envelope{
		DocHash:   e.DocHash,
		Title:     e.Title,
		Creator:   e.Creator,
		Signers:   signersCopy,
		CreatedAt: e.CreatedAt,
		ExpiresAt: e.ExpiresAt,
		SealedAt:  e.SealedAt,
		Status:    e.Status,
	}
}
