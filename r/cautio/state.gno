package cautio

import (
	"strconv"

	"gno.land/p/cautio001/attest"
	"gno.land/p/nt/avl/v0"
)

const (
	paddedIDWidth = 20
	maxPageLimit  = 100
)

var (
	pactsByID      = avl.NewTree() // "<20-digit-id>" -> *pact
	pactsByAddress = avl.NewTree() // "<addr>:<20-digit-id>" -> uint64
	pactsByHash    = avl.NewTree() // "<docHash>:<20-digit-id>" -> uint64
	nextPactID     uint64 = 1
	stats          ProtocolStats
)

func formatPactID(id uint64) string {
	s := strconv.FormatUint(id, 10)
	if len(s) >= paddedIDWidth {
		return s
	}
	const zeros = "00000000000000000000"
	return zeros[:paddedIDWidth-len(s)] + s
}

func getPactByID(id uint64) *pact {
	if id == 0 {
		return nil
	}
	v := pactsByID.Get(formatPactID(id))
	if v == nil {
		return nil
	}
	return v.(*pact)
}

func mustGetPact(id uint64) *pact {
	p := getPactByID(id)
	if p == nil {
		panic("cautio: pact not found")
	}
	return p
}

func savePact(p *pact) {
	pactsByID.Set(formatPactID(p.id), p)
}

func indexAddress(addr address, id uint64) {
	if addr == "" {
		return
	}
	pactsByAddress.Set(string(addr)+":"+formatPactID(id), id)
}

func indexHash(docHash string, id uint64) {
	if docHash == "" {
		return
	}
	pactsByHash.Set(docHash+":"+formatPactID(id), id)
}

// GetPact returns a value copy of the pact with the given ID.
func GetPact(pactID uint64) (PactView, bool) {
	p := getPactByID(pactID)
	if p == nil {
		return PactView{}, false
	}
	return p.toView(), true
}

// VerifyHash returns the IDs of all sealed pacts matching the given SHA-256 document hash.
func VerifyHash(docHash string) []uint64 {
	if docHash == "" {
		return nil
	}
	start := docHash + ":"
	end := docHash + ";" // ';' is ASCII ':' + 1

	var ids []uint64
	pactsByHash.Iterate(start, end, func(_ string, value any) bool {
		id := value.(uint64)
		p := getPactByID(id)
		if p != nil && p.envelope != nil && p.envelope.Verify(docHash) {
			ids = append(ids, id)
		}
		return false
	})
	return ids
}

// IsSealed reports whether the pact with pactID exists and its attestation envelope is sealed.
func IsSealed(pactID uint64) bool {
	p := getPactByID(pactID)
	return p != nil && p.envelope != nil && p.envelope.Status == attest.StatusSealed
}

// ListPactsByUser returns value snapshots of pacts involving addr, ordered newest-first.
func ListPactsByUser(addr address, offset, limit int) []PactView {
	if addr == "" || limit <= 0 {
		return nil
	}
	if offset < 0 {
		offset = 0
	}
	if limit > maxPageLimit {
		limit = maxPageLimit
	}

	start := string(addr) + ":"
	end := string(addr) + ";"

	var result []PactView
	skipped := 0
	pactsByAddress.ReverseIterate(start, end, func(_ string, value any) bool {
		if skipped < offset {
			skipped++
			return false
		}
		id := value.(uint64)
		if p := getPactByID(id); p != nil {
			result = append(result, p.toView())
		}
		return len(result) >= limit
	})
	return result
}

// ListRecentPacts returns value snapshots of the most recently created pacts.
func ListRecentPacts(offset, limit int) []PactView {
	if limit <= 0 {
		return nil
	}
	if offset < 0 {
		offset = 0
	}
	if limit > maxPageLimit {
		limit = maxPageLimit
	}

	var result []PactView
	pactsByID.ReverseIterateByOffset(offset, limit, func(_ string, value any) bool {
		p := value.(*pact)
		result = append(result, p.toView())
		return false
	})
	return result
}

// GetStats returns a value copy of the current protocol statistics.
func GetStats() ProtocolStats {
	return stats
}
