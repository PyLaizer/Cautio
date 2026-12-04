package attest

import (
	"strconv"
	"strings"
	"testing"
)

const (
	validHash1 = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
	validHash2 = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"

	creatorAddr = address("g1creator00000000000000000000000000000001")
	aliceAddr   = address("g1alice0000000000000000000000000000000001")
	bobAddr     = address("g1bob000000000000000000000000000000000001")
	carolAddr   = address("g1carol0000000000000000000000000000000001")
)

func TestValidateSHA256(t *testing.T) {
	if err := ValidateSHA256(validHash1); err != nil {
		t.Fatalf("expected valid hash to pass, got error: %v", err)
	}
	if err := ValidateSHA256(validHash2); err != nil {
		t.Fatalf("expected valid hash2 to pass, got error: %v", err)
	}

	invalidCases := []struct {
		name string
		hash string
	}{
		{"empty", ""},
		{"too short", validHash1[:63]},
		{"too long", validHash1 + "a"},
		{"uppercase", strings.ToUpper(validHash1)},
		{"mixed case", "E3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"},
		{"non-hex char g", "g3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"},
		{"0x prefix", "0x" + validHash1[:62]},
		{"whitespace", " " + validHash1[:63]},
	}

	for _, tc := range invalidCases {
		err := ValidateSHA256(tc.hash)
		if err == nil {
			t.Errorf("case %q: expected error for invalid hash %q, got nil", tc.name, tc.hash)
		} else if !strings.HasPrefix(err.Error(), "attest: ") {
			t.Errorf("case %q: expected error prefixed with 'attest: ', got %q", tc.name, err.Error())
		}
	}
}

func TestStatusString(t *testing.T) {
	if StatusPending.String() != "PENDING" {
		t.Fatalf("unexpected StatusPending string: %s", StatusPending.String())
	}
	if StatusSealed.String() != "SEALED" {
		t.Fatalf("unexpected StatusSealed string: %s", StatusSealed.String())
	}
	if StatusCancelled.String() != "CANCELLED" {
		t.Fatalf("unexpected StatusCancelled string: %s", StatusCancelled.String())
	}
	if StatusExpired.String() != "EXPIRED" {
		t.Fatalf("unexpected StatusExpired string: %s", StatusExpired.String())
	}
}

func TestNewEnvelope(t *testing.T) {
	// Happy path with duplicate signers and surrounding whitespace in title
	env, err := NewEnvelope(
		validHash1,
		"  Master Services Agreement  ",
		creatorAddr,
		[]address{aliceAddr, bobAddr, aliceAddr, carolAddr, bobAddr},
		1000,
		2000,
	)
	if err != nil {
		t.Fatalf("unexpected error creating envelope: %v", err)
	}

	if env.DocHash != validHash1 {
		t.Errorf("DocHash mismatch: got %s", env.DocHash)
	}
	if env.Title != "Master Services Agreement" {
		t.Errorf("Title not trimmed: got %q", env.Title)
	}
	if env.Creator != creatorAddr {
		t.Errorf("Creator mismatch: got %s", env.Creator)
	}
	if env.Status != StatusPending {
		t.Errorf("expected StatusPending, got %s", env.Status)
	}
	if env.CreatedAt != 1000 || env.ExpiresAt != 2000 || env.SealedAt != 0 {
		t.Errorf("unexpected timestamps: created=%d expires=%d sealed=%d", env.CreatedAt, env.ExpiresAt, env.SealedAt)
	}
	if len(env.Signers) != 3 {
		t.Fatalf("expected 3 deduplicated signers, got %d", len(env.Signers))
	}
	if env.Signers[0].Address != aliceAddr || env.Signers[1].Address != bobAddr || env.Signers[2].Address != carolAddr {
		t.Errorf("signer order not preserved: %+v", env.Signers)
	}

	// No expiry (expiresAt == 0) is allowed
	envNoExp, err := NewEnvelope(validHash1, "NDA", creatorAddr, []address{aliceAddr}, 1000, 0)
	if err != nil {
		t.Fatalf("expected expiresAt=0 to succeed, got %v", err)
	}
	if envNoExp.ExpiresAt != 0 {
		t.Errorf("expected ExpiresAt=0, got %d", envNoExp.ExpiresAt)
	}

	// Exact 160-byte title is allowed
	title160 := strings.Repeat("a", 160)
	if _, err := NewEnvelope(validHash1, title160, creatorAddr, []address{aliceAddr}, 1000, 0); err != nil {
		t.Fatalf("expected 160-byte title to succeed, got %v", err)
	}

	// Invalid hash
	if _, err := NewEnvelope("badhash", "Title", creatorAddr, []address{aliceAddr}, 1000, 2000); err == nil {
		t.Error("expected error for invalid hash")
	}

	// Empty / whitespace title
	if _, err := NewEnvelope(validHash1, "   ", creatorAddr, []address{aliceAddr}, 1000, 2000); err == nil {
		t.Error("expected error for whitespace title")
	}

	// Overlong title (161 bytes)
	if _, err := NewEnvelope(validHash1, strings.Repeat("a", 161), creatorAddr, []address{aliceAddr}, 1000, 2000); err == nil {
		t.Error("expected error for >160-byte title")
	} else if !strings.Contains(err.Error(), "bytes") {
		t.Errorf("expected title length error to mention 'bytes', got %q", err.Error())
	}

	// Empty creator and whitespace-padded creator
	if _, err := NewEnvelope(validHash1, "Title", "", []address{aliceAddr}, 1000, 2000); err == nil {
		t.Error("expected error for empty creator")
	}
	if _, err := NewEnvelope(validHash1, "Title", address(" "+string(creatorAddr)), []address{aliceAddr}, 1000, 2000); err == nil {
		t.Error("expected error for leading whitespace in creator")
	}
	if _, err := NewEnvelope(validHash1, "Title", address(string(creatorAddr)+" "), []address{aliceAddr}, 1000, 2000); err == nil {
		t.Error("expected error for trailing whitespace in creator")
	}

	// Empty signers slice
	if _, err := NewEnvelope(validHash1, "Title", creatorAddr, nil, 1000, 2000); err == nil {
		t.Error("expected error for nil signers")
	}
	if _, err := NewEnvelope(validHash1, "Title", creatorAddr, []address{}, 1000, 2000); err == nil {
		t.Error("expected error for empty signers")
	}

	// Empty / whitespace-padded address inside signers
	if _, err := NewEnvelope(validHash1, "Title", creatorAddr, []address{aliceAddr, ""}, 1000, 2000); err == nil {
		t.Error("expected error for empty signer address")
	}
	if _, err := NewEnvelope(validHash1, "Title", creatorAddr, []address{address(" " + string(aliceAddr))}, 1000, 2000); err == nil {
		t.Error("expected error for leading whitespace in signer")
	}
	if _, err := NewEnvelope(validHash1, "Title", creatorAddr, []address{address(string(aliceAddr) + "\t")}, 1000, 2000); err == nil {
		t.Error("expected error for trailing whitespace in signer")
	}

	// Negative now
	if _, err := NewEnvelope(validHash1, "Title", creatorAddr, []address{aliceAddr}, -1, 2000); err == nil {
		t.Error("expected error when now < 0")
	}

	// Invalid expiry: equal to now, before now, negative
	if _, err := NewEnvelope(validHash1, "Title", creatorAddr, []address{aliceAddr}, 1000, 1000); err == nil {
		t.Error("expected error when expiresAt == now")
	}
	if _, err := NewEnvelope(validHash1, "Title", creatorAddr, []address{aliceAddr}, 1000, 999); err == nil {
		t.Error("expected error when expiresAt < now")
	}
	if _, err := NewEnvelope(validHash1, "Title", creatorAddr, []address{aliceAddr}, 1000, -1); err == nil {
		t.Error("expected error when expiresAt < 0")
	}
}

func TestMaxSignersCap(t *testing.T) {
	signers50 := make([]address, maxSigners)
	for i := 0; i < maxSigners; i++ {
		signers50[i] = address("g1signer" + strconv.Itoa(i))
	}
	env, err := NewEnvelope(validHash1, "50 Signers", creatorAddr, signers50, 1000, 0)
	if err != nil {
		t.Fatalf("expected exactly %d signers to succeed, got %v", maxSigners, err)
	}
	if len(env.Signers) != maxSigners {
		t.Fatalf("expected %d signers, got %d", maxSigners, len(env.Signers))
	}

	signers51 := append(signers50, address("g1signer50"))
	if _, err := NewEnvelope(validHash1, "51 Signers", creatorAddr, signers51, 1000, 0); err == nil {
		t.Fatalf("expected %d signers to be rejected", maxSigners+1)
	}
}

func TestMultiPartySignAndSeal(t *testing.T) {
	env, err := NewEnvelope(validHash1, "Partnership Deed", creatorAddr, []address{aliceAddr, bobAddr}, 1000, 5000)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}

	if !env.IsSigner(aliceAddr) || !env.IsSigner(bobAddr) || env.IsSigner(carolAddr) {
		t.Fatal("IsSigner check failed")
	}
	if env.SignedCount() != 0 {
		t.Fatalf("expected SignedCount=0, got %d", env.SignedCount())
	}

	// Negative now rejected
	if sealed, err := env.Sign(aliceAddr, -5); err == nil || sealed {
		t.Fatalf("expected negative now to fail, got sealed=%v err=%v", sealed, err)
	}

	// Unauthorized signer rejected
	if sealed, err := env.Sign(carolAddr, 1100); err == nil || sealed {
		t.Fatalf("expected unauthorized signer to fail, got sealed=%v err=%v", sealed, err)
	}

	// Alice signs (partial)
	sealed, err := env.Sign(aliceAddr, 1200)
	if err != nil {
		t.Fatalf("alice sign failed: %v", err)
	}
	if sealed {
		t.Fatal("envelope should not be sealed after 1 of 2 signatures")
	}
	if env.Status != StatusPending {
		t.Fatalf("expected StatusPending, got %s", env.Status)
	}
	if env.SignedCount() != 1 || !env.HasSigned(aliceAddr) || env.HasSigned(bobAddr) {
		t.Fatal("unexpected signed state after alice signed")
	}
	if env.Signers[0].SignedAt != 1200 {
		t.Errorf("expected alice SignedAt=1200, got %d", env.Signers[0].SignedAt)
	}

	// Alice double-sign rejected
	if sealed, err := env.Sign(aliceAddr, 1300); err == nil || sealed {
		t.Fatalf("expected double-sign to fail, got sealed=%v err=%v", sealed, err)
	}

	// Bob signs (completes and seals)
	sealed, err = env.Sign(bobAddr, 1500)
	if err != nil {
		t.Fatalf("bob sign failed: %v", err)
	}
	if !sealed {
		t.Fatal("expected newlySealed=true on final signature")
	}
	if env.Status != StatusSealed {
		t.Fatalf("expected StatusSealed, got %s", env.Status)
	}
	if env.SealedAt != 1500 {
		t.Errorf("expected SealedAt=1500, got %d", env.SealedAt)
	}
	if env.SignedCount() != 2 || !env.HasSigned(bobAddr) {
		t.Fatal("unexpected signed state after sealing")
	}

	// Signing an already sealed envelope fails
	if sealed, err := env.Sign(aliceAddr, 1600); err == nil || sealed {
		t.Fatalf("expected signing sealed envelope to fail, got sealed=%v err=%v", sealed, err)
	}
}

func TestExpirationBehavior(t *testing.T) {
	env, err := NewEnvelope(validHash1, "Expiring NDA", creatorAddr, []address{aliceAddr, bobAddr}, 1000, 2000)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}

	// At exact boundary now == ExpiresAt, NOT expired yet
	if env.IsExpired(2000) {
		t.Fatal("expected IsExpired(2000) to be false at exact boundary")
	}
	if _, err := env.Sign(aliceAddr, 2000); err != nil {
		t.Fatalf("expected signing at exact ExpiresAt boundary to succeed, got %v", err)
	}

	// After boundary now > ExpiresAt, IsExpired is true
	if !env.IsExpired(2001) {
		t.Fatal("expected IsExpired(2001) to be true")
	}

	// Signing after expiry transitions status to StatusExpired and returns error
	sealed, err := env.Sign(bobAddr, 2001)
	if err == nil || sealed {
		t.Fatalf("expected signing after expiry to fail, got sealed=%v err=%v", sealed, err)
	}
	if env.Status != StatusExpired {
		t.Fatalf("expected StatusExpired, got %s", env.Status)
	}
	if !env.IsExpired(1500) {
		t.Fatal("once transitioned to StatusExpired, IsExpired should always return true")
	}

	// Sealed envelope does not become expired after ExpiresAt
	env2, err := NewEnvelope(validHash1, "Quick Sign", creatorAddr, []address{aliceAddr}, 1000, 2000)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if _, err := env2.Sign(aliceAddr, 1500); err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if env2.IsExpired(9999) {
		t.Fatal("sealed envelope must not report expired")
	}
}

func TestCancelBehavior(t *testing.T) {
	// Cancel pending envelope succeeds
	env, err := NewEnvelope(validHash1, "Draft Contract", creatorAddr, []address{aliceAddr}, 1000, 2000)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	// Negative now rejected
	if err := env.Cancel(-1); err == nil {
		t.Fatal("expected cancel with negative now to fail")
	}
	if env.Status != StatusPending {
		t.Fatalf("status should remain pending after negative now, got %s", env.Status)
	}
	if err := env.Cancel(1500); err != nil {
		t.Fatalf("expected cancel to succeed, got %v", err)
	}
	if env.Status != StatusCancelled {
		t.Fatalf("expected StatusCancelled, got %s", env.Status)
	}
	// Cancelling again fails
	if err := env.Cancel(1600); err == nil {
		t.Fatal("expected second cancel to fail")
	}
	// Signing cancelled envelope fails
	if _, err := env.Sign(aliceAddr, 1600); err == nil {
		t.Fatal("expected signing cancelled envelope to fail")
	}

	// Cannot cancel sealed envelope
	envSealed, err := NewEnvelope(validHash1, "Final Contract", creatorAddr, []address{aliceAddr}, 1000, 2000)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if _, err := envSealed.Sign(aliceAddr, 1200); err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if err := envSealed.Cancel(1300); err == nil {
		t.Fatal("expected cancelling sealed envelope to fail")
	}
	if envSealed.Status != StatusSealed {
		t.Fatalf("sealed status should remain unchanged, got %s", envSealed.Status)
	}

	// Cannot cancel expired envelope (transitions to StatusExpired)
	envExp, err := NewEnvelope(validHash1, "Expired Contract", creatorAddr, []address{aliceAddr}, 1000, 2000)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if err := envExp.Cancel(2001); err == nil {
		t.Fatal("expected cancelling expired envelope to fail")
	}
	if envExp.Status != StatusExpired {
		t.Fatalf("expected StatusExpired after expired cancel attempt, got %s", envExp.Status)
	}
}

func TestVerify(t *testing.T) {
	env, err := NewEnvelope(validHash1, "Certificate", creatorAddr, []address{aliceAddr}, 1000, 0)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}

	// Unsealed envelope must not verify
	if env.Verify(validHash1) {
		t.Fatal("pending envelope must not verify")
	}

	// Seal the envelope
	if _, err := env.Sign(aliceAddr, 1100); err != nil {
		t.Fatalf("unexpected sign error: %v", err)
	}

	// Sealed with matching hash verifies
	if !env.Verify(validHash1) {
		t.Fatal("sealed envelope should verify with matching hash")
	}
	// Sealed with wrong hash fails
	if env.Verify(validHash2) {
		t.Fatal("sealed envelope must not verify with wrong hash")
	}

	// Cancelled envelope does not verify
	envCancel, _ := NewEnvelope(validHash1, "Cancelled", creatorAddr, []address{aliceAddr}, 1000, 0)
	_ = envCancel.Cancel(1100)
	if envCancel.Verify(validHash1) {
		t.Fatal("cancelled envelope must not verify")
	}
}

func TestCloneImmutability(t *testing.T) {
	env, err := NewEnvelope(validHash1, "Board Resolution", creatorAddr, []address{aliceAddr, bobAddr}, 1000, 5000)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if _, err := env.Sign(aliceAddr, 1200); err != nil {
		t.Fatalf("unexpected error: %v", err)
	}

	cloned := env.Clone()

	// Mutate clone fields and Signers slice
	cloned.Title = "Tampered Title"
	cloned.Status = StatusSealed
	cloned.Signers[0].Signed = false
	cloned.Signers[0].SignedAt = 9999
	cloned.Signers[1].Address = carolAddr
	cloned.Signers[1].Signed = true

	// Verify original is completely unaffected
	if env.Title != "Board Resolution" {
		t.Errorf("original Title mutated: got %q", env.Title)
	}
	if env.Status != StatusPending {
		t.Errorf("original Status mutated: got %s", env.Status)
	}
	if !env.Signers[0].Signed || env.Signers[0].SignedAt != 1200 {
		t.Errorf("original Signers[0] mutated: %+v", env.Signers[0])
	}
	if env.Signers[1].Address != bobAddr || env.Signers[1].Signed {
		t.Errorf("original Signers[1] mutated: %+v", env.Signers[1])
	}
}

func TestNilReceivers(t *testing.T) {
	var env *Envelope

	if sealed, err := env.Sign(aliceAddr, 1000); err == nil || sealed {
		t.Errorf("nil.Sign: expected error, got sealed=%v err=%v", sealed, err)
	}
	if err := env.Cancel(1000); err == nil {
		t.Error("nil.Cancel: expected error, got nil")
	}
	if env.IsExpired(1000) {
		t.Error("nil.IsExpired: expected false")
	}
	if env.SignedCount() != 0 {
		t.Errorf("nil.SignedCount: expected 0, got %d", env.SignedCount())
	}
	if env.HasSigned(aliceAddr) {
		t.Error("nil.HasSigned: expected false")
	}
	if env.IsSigner(aliceAddr) {
		t.Error("nil.IsSigner: expected false")
	}
	if env.Verify(validHash1) {
		t.Error("nil.Verify: expected false")
	}
	cloned := env.Clone()
	if cloned.DocHash != "" || len(cloned.Signers) != 0 || cloned.Status != "" {
		t.Errorf("nil.Clone: expected zero Envelope, got %+v", cloned)
	}
}
