package cautio

import (
	"strings"
	"testing"
)

func assertContains(t *testing.T, name, got, want string) {
	t.Helper()
	if !strings.Contains(got, want) {
		t.Fatalf("%s: expected output to contain %q, got:\n%s", name, want, got)
	}
}

func assertNotContains(t *testing.T, name, got, forbidden string) {
	t.Helper()
	if strings.Contains(got, forbidden) {
		t.Fatalf("%s: expected output NOT to contain %q, got:\n%s", name, forbidden, got)
	}
}

func TestRenderStaticAndEmptyRoutes(t *testing.T) {
	resetState()

	// Empty dashboard with various path forms
	for _, path := range []string{"", "/", "/?tab=recent"} {
		out := Render(path)
		assertContains(t, "empty dashboard "+path, out, "# Cautio")
		assertContains(t, "empty dashboard "+path, out, "<gno-columns>")
		assertContains(t, "empty dashboard "+path, out, "No pacts created yet")
		assertContains(t, "empty dashboard "+path, out, ":new")
		assertContains(t, "empty dashboard "+path, out, ":verify")
	}

	// New pact page
	newOut := Render("new")
	assertContains(t, "new page", newOut, `<gno-form exec="CreateSignOnlyPact">`)
	assertContains(t, "new page", newOut, `<gno-form exec="CreateFundedPact">`)
	assertContains(t, "new page", newOut, `name="signersCSV"`)
	assertContains(t, "new page", newOut, `name="milestoneAmountsCSV"`)
	assertContains(t, "new page", newOut, "ugnot")

	// Verify prompt page
	verOut := Render("verify")
	assertContains(t, "verify prompt", verOut, "Document Hash Verifier")
	assertContains(t, "verify prompt", verOut, ":verify/<64-hex-sha256>")

	// Unknown route -> 404
	notFound := Render("does/not/exist")
	assertContains(t, "unknown route", notFound, "404")
	assertContains(t, "unknown route", notFound, "Return to Dashboard")

	// Invalid / nonexistent pact ID -> 404
	assertContains(t, "invalid pact id", Render("pact/abc"), "404")
	assertContains(t, "missing pact id", Render("pact/999"), "404")
}

func TestRenderDashboardAndPactDetails(cur realm, t *testing.T) {
	resetState()

	// 1. Create a sign-only pact (pending first)
	testing.SetRealm(testing.NewUserRealm(clientAddr))
	clearOriginSend()
	signOnlyID := CreateSignOnlyPact(
		cross(cur),
		"Board Resolution",
		docHash1,
		string(clientAddr)+","+string(contractorAddr),
		3600,
	)

	// Pending sign-only detail should show SignPact & CancelPact forms and PENDING badge
	pendingDetail := Render("pact/1")
	assertContains(t, "pending detail", pendingDetail, "Pact #1 — Board Resolution")
	assertContains(t, "pending detail", pendingDetail, "PENDING")
	assertContains(t, "pending detail", pendingDetail, `<gno-form exec="SignPact">`)
	assertContains(t, "pending detail", pendingDetail, `<gno-form exec="CancelPact">`)
	assertNotContains(t, "pending detail", pendingDetail, "SEALED & VERIFIED")

	// Seal the sign-only pact
	SignPact(cross(cur), signOnlyID)
	testing.SetRealm(testing.NewUserRealm(contractorAddr))
	SignPact(cross(cur), signOnlyID)

	sealedDetail := Render("pact/1")
	assertContains(t, "sealed detail", sealedDetail, "SEALED & VERIFIED")
	assertContains(t, "sealed detail", sealedDetail, "COMPLETED")
	assertContains(t, "sealed detail", sealedDetail, "Signers (2/2)")
	assertNotContains(t, "sealed detail", sealedDetail, `<gno-form exec="SignPact">`)

	// 2. Create a funded pact with stream + 2 milestones + arbitrator
	testing.SetRealm(testing.NewUserRealm(clientAddr))
	fundAndSetOriginSend(1_500_000)
	fundedID := CreateFundedPact(
		cross(cur),
		"Core Protocol Retainer",
		docHash2,
		contractorAddr,
		arbitratorAddr,
		1_000_000, // stream
		1000,      // duration
		0,         // cliff
		"Design Spec,Mainnet Audit",
		"200000,300000",
		100, // reviewWindow
		3600,
	)
	clearOriginSend()

	// Pending funded pact shows configured stream before sealing
	pendingFunded := Render("pact/2")
	assertContains(t, "pending funded", pendingFunded, "1000000 ugnot (1 GNOT)")
	assertContains(t, "pending funded", pendingFunded, "Stream activates automatically")

	// Contractor signs -> funded pact activates
	testing.SetRealm(testing.NewUserRealm(contractorAddr))
	SignPact(cross(cur), fundedID)

	// Advance time to 50% of stream duration
	testing.SkipHeights(100) // 500 seconds (5s/block)

	// Contractor delivers milestone 0
	DeliverMilestone(cross(cur), fundedID, 0, deliverHash1)

	// Client disputes milestone 0
	testing.SetRealm(testing.NewUserRealm(clientAddr))
	DisputeMilestone(cross(cur), fundedID, 0, "Missing benchmark appendix")

	activeDetail := Render("pact/2")
	assertContains(t, "active detail", activeDetail, "SEALED & VERIFIED")
	assertContains(t, "active detail", activeDetail, "ACTIVE")
	assertContains(t, "active detail", activeDetail, "50%")
	assertContains(t, "active detail", activeDetail, "██████████░░░░░░░░░░")
	assertContains(t, "active detail", activeDetail, "Design Spec")
	assertContains(t, "active detail", activeDetail, "Mainnet Audit")
	assertContains(t, "active detail", activeDetail, "aaaaaaaa...aaaaaaaa")
	assertContains(t, "active detail", activeDetail, "Missing benchmark appendix")
	assertContains(t, "active detail", activeDetail, `<gno-form exec="WithdrawStream">`)
	assertContains(t, "active detail", activeDetail, `<gno-form exec="DeliverMilestone">`)
	assertContains(t, "active detail", activeDetail, `<gno-form exec="ApproveMilestone">`)
	assertContains(t, "active detail", activeDetail, `<gno-form exec="ClaimMilestone">`)
	assertContains(t, "active detail", activeDetail, `<gno-form exec="DisputeMilestone">`)
	assertContains(t, "active detail", activeDetail, `<gno-form exec="RefundMilestone">`)
	assertContains(t, "active detail", activeDetail, `<gno-form exec="ResolveDispute">`)
	assertContains(t, "active detail", activeDetail, ":json/pact/2")

	// Populated Dashboard
	dash := Render("/")
	assertContains(t, "dashboard", dash, "Core Protocol Retainer")
	assertContains(t, "dashboard", dash, "Board Resolution")
	assertContains(t, "dashboard", dash, "1500000 ugnot (1.5 GNOT)")
	assertContains(t, "dashboard", dash, ":pact/2")
	assertContains(t, "dashboard", dash, ":pact/1")
}

func TestRenderVerifyAndUserRoutes(cur realm, t *testing.T) {
	resetState()

	testing.SetRealm(testing.NewUserRealm(clientAddr))
	clearOriginSend()
	id := CreateSignOnlyPact(
		cross(cur),
		"NDA Agreement",
		docHash1,
		string(clientAddr)+","+string(signer3Addr),
		0,
	)

	// Before sealing, verify returns NOT FOUND
	unsealedVer := Render("verify/" + docHash1)
	assertContains(t, "unsealed verify", unsealedVer, "NOT FOUND")

	// Seal it
	SignPact(cross(cur), id)
	testing.SetRealm(testing.NewUserRealm(signer3Addr))
	SignPact(cross(cur), id)

	// Now verify returns VERIFIED
	sealedVer := Render("verify/" + docHash1)
	assertContains(t, "sealed verify", sealedVer, "VERIFIED — Sealed on-chain")
	assertContains(t, "sealed verify", sealedVer, "NDA Agreement")
	assertContains(t, "sealed verify", sealedVer, ":pact/1")

	// Invalid hash format
	badVer := Render("verify/NOT-A-VALID-HASH")
	assertContains(t, "invalid verify", badVer, "INVALID HASH")

	// User pages
	clientPage := Render("user/" + string(clientAddr))
	assertContains(t, "client user page", clientPage, "NDA Agreement")
	assertContains(t, "client user page", clientPage, "Client")

	signerPage := Render("user/" + string(signer3Addr))
	assertContains(t, "signer user page", signerPage, "NDA Agreement")
	assertContains(t, "signer user page", signerPage, "Signer")

	emptyUser := Render("user/" + string(outsiderAddr))
	assertContains(t, "empty user page", emptyUser, "No pacts found for this address")
}

func TestRenderJSONRoutes(cur realm, t *testing.T) {
	resetState()

	// Empty stats
	statsEmpty := Render("json/stats")
	assertContains(t, "json stats empty", statsEmpty, `"totalPacts":0`)
	assertContains(t, "json stats empty", statsEmpty, `"totalEscrowed":0`)

	// Create and activate a funded pact
	testing.SetRealm(testing.NewUserRealm(clientAddr))
	fundAndSetOriginSend(500_000)
	id := CreateFundedPact(
		cross(cur),
		"API Spec",
		docHash2,
		contractorAddr,
		"",
		300_000,
		600,
		0,
		"M1",
		"200000",
		50,
		0,
	)
	clearOriginSend()

	testing.SetRealm(testing.NewUserRealm(contractorAddr))
	SignPact(cross(cur), id)
	testing.SkipHeights(60) // 300s -> 50% vested (150_000)
	DeliverMilestone(cross(cur), id, 0, deliverHash2)
	testing.SkipHeights(20) // +100s > 50s reviewWindow -> optimistic claimable

	// json/stats
	statsJSON := Render("json/stats")
	assertContains(t, "json stats", statsJSON, `"totalPacts":1`)
	assertContains(t, "json stats", statsJSON, `"sealedPacts":1`)
	assertContains(t, "json stats", statsJSON, `"activeFundedPacts":1`)
	assertContains(t, "json stats", statsJSON, `"totalEscrowed":500000`)

	// json/pact/1
	pactJSON := Render("json/pact/1")
	assertContains(t, "json pact", pactJSON, `"id":1`)
	assertContains(t, "json pact", pactJSON, `"kind":"funded"`)
	assertContains(t, "json pact", pactJSON, `"status":"active"`)
	assertContains(t, "json pact", pactJSON, `"sealed":true`)
	assertContains(t, "json pact", pactJSON, `"vestedNow":200000`)
	assertContains(t, "json pact", pactJSON, `"withdrawableNow":200000`)
	assertContains(t, "json pact", pactJSON, `"canOptimisticClaim":true`)
	assertContains(t, "json pact", pactJSON, `"deliverableHash":"`+deliverHash2+`"`)
	assertContains(t, "json pact", pactJSON, `"now":`)

	// json/verify/<hash>
	verOK := Render("json/verify/" + docHash2)
	assertContains(t, "json verify ok", verOK, `"valid":true`)
	assertContains(t, "json verify ok", verOK, `"verified":true`)
	assertContains(t, "json verify ok", verOK, `"pactIds":[1]`)

	verMiss := Render("json/verify/" + docHash1)
	assertContains(t, "json verify miss", verMiss, `"valid":true`)
	assertContains(t, "json verify miss", verMiss, `"verified":false`)
	assertContains(t, "json verify miss", verMiss, `"pactIds":[]`)

	verBad := Render("json/verify/xyz")
	assertContains(t, "json verify bad", verBad, `"valid":false`)
	assertContains(t, "json verify bad", verBad, `"verified":false`)

	// json/user/<addr>
	userJSON := Render("json/user/" + string(contractorAddr))
	assertContains(t, "json user", userJSON, `"count":1`)
	assertContains(t, "json user", userJSON, `"title":"API Spec"`)

	// Error JSON responses
	assertContains(t, "json unknown", Render("json/unknown"), `{"error":`)
	assertContains(t, "json bad id", Render("json/pact/notanumber"), `{"error":"invalid pact id"}`)
	assertContains(t, "json missing id", Render("json/pact/404"), `{"error":"pact not found"}`)
}

func TestRenderInjectionAndEscaping(cur realm, t *testing.T) {
	resetState()

	evilTitle := "Evil | Title \"quoted\" \\path\n<gno-form exec=\"Evil\">[link]`code`"
	evilReason := "Bad | delivery \"x\" \\\n<gno-form exec=\"Steal\">"

	testing.SetRealm(testing.NewUserRealm(clientAddr))
	fundAndSetOriginSend(100_000)
	id := CreateFundedPact(
		cross(cur),
		evilTitle,
		docHash1,
		contractorAddr,
		arbitratorAddr,
		0, 0, 0,
		"M | <script>",
		"100000",
		100,
		0,
	)
	clearOriginSend()

	testing.SetRealm(testing.NewUserRealm(contractorAddr))
	SignPact(cross(cur), id)
	DeliverMilestone(cross(cur), id, 0, deliverHash1)

	testing.SetRealm(testing.NewUserRealm(clientAddr))
	DisputeMilestone(cross(cur), id, 0, evilReason)

	// Markdown dashboard & detail must neutralize <gno-form>, |, newlines, [, ], `
	dash := Render("/")
	assertNotContains(t, "dashboard no raw gno-form injection", dash, `<gno-form exec="Evil">`)
	assertContains(t, "dashboard escaped tag", dash, `&lt;gno-form exec="Evil"&gt;`)
	assertContains(t, "dashboard escaped pipe", dash, `Evil \| Title`)

	detail := Render("pact/1")
	assertNotContains(t, "detail no raw gno-form injection in title", detail, `<gno-form exec="Evil">`)
	assertNotContains(t, "detail no raw gno-form injection in reason", detail, `<gno-form exec="Steal">`)
	assertNotContains(t, "detail no raw script tag", detail, `<script>`)
	assertContains(t, "detail escaped reason tag", detail, `&lt;gno-form exec="Steal"&gt;`)
	assertContains(t, "detail escaped milestone tag", detail, `M \| &lt;script&gt;`)

	// JSON output must properly escape quotes, backslashes, and newlines
	pactJSON := Render("json/pact/1")
	assertContains(t, "json escaped title quotes", pactJSON, `\"quoted\"`)
	assertContains(t, "json escaped title backslash", pactJSON, `\\path\n`)
	assertContains(t, "json escaped reason quotes", pactJSON, `\"x\" \\\n`)
	assertNotContains(t, "json no raw newline", pactJSON, "\n")
}

func TestRenderHardeningRegressions(cur realm, t *testing.T) {
	// 1. renderProgressBar edge cases
	if got := renderProgressBar(50, 0, 10); got != "[░░░░░░░░░░] 0%" {
		t.Fatalf("denominator==0: got %q", got)
	}
	if got := renderProgressBar(-10, 100, 10); got != "[░░░░░░░░░░] 0%" {
		t.Fatalf("negative numerator: got %q", got)
	}
	if got := renderProgressBar(200, 100, 10); got != "[██████████] 100%" {
		t.Fatalf("numerator>denominator: got %q", got)
	}
	if got := renderProgressBar(maxInt64, maxInt64, 10); got != "[██████████] 100%" {
		t.Fatalf("maxInt64/maxInt64: got %q", got)
	}
	if got := renderProgressBar(maxInt64/2, maxInt64, 10); got != "[█████░░░░░] 50%" {
		t.Fatalf("maxInt64 half: got %q", got)
	}

	// 2. formatUGNOT edge cases (0, negative, MinInt64, sub-GNOT padding)
	const minInt64 = -maxInt64 - 1
	if got := formatUGNOT(0); got != "0 ugnot (0 GNOT)" {
		t.Fatalf("formatUGNOT(0): got %q", got)
	}
	if got := formatUGNOT(500); got != "500 ugnot (0.0005 GNOT)" {
		t.Fatalf("formatUGNOT(500): got %q", got)
	}
	if got := formatUGNOT(-1_250_000); got != "-1250000 ugnot (-1.25 GNOT)" {
		t.Fatalf("formatUGNOT(-1250000): got %q", got)
	}
	if got := formatUGNOT(minInt64); got != "-9223372036854775808 ugnot (-9223372036854.775808 GNOT)" {
		t.Fatalf("formatUGNOT(MinInt64): got %q", got)
	}

	// 3. writeJSONString control characters (\x00, \x1f, \t, \r, \b, \f)
	var jb strings.Builder
	writeJSONString(&jb, "\x00\x1f\t\r\b\f")
	if got := jb.String(); got != `"\u0000\u001f\t\r\b\f"` {
		t.Fatalf("writeJSONString control chars: got %q", got)
	}

	// 4. Route injection: invalid user address, backtick breakout in verify & 404
	userInject := Render("user/g1abc) https://evil.com")
	assertContains(t, "invalid user addr", userInject, "Invalid address")
	assertNotContains(t, "invalid user no json link", userInject, "User JSON")

	userJSONBad := Render("json/user/g1abc) https://evil.com")
	assertContains(t, "invalid user json", userJSONBad, `{"error":"invalid address"}`)

	verifyBreakout := Render("verify/abc`<gno-form exec=\"Evil\">`")
	assertContains(t, "verify breakout invalid", verifyBreakout, "INVALID HASH")
	assertNotContains(t, "verify breakout no inner backtick", verifyBreakout, "abc`<gno-form")

	notFoundBreakout := Render("bad`route\n<gno-form exec=\"Evil\">`")
	assertContains(t, "404 breakout", notFoundBreakout, "404")
	assertNotContains(t, "404 breakout no inner backtick", notFoundBreakout, "bad`route")

	// 5. Huge reviewWindowSec countdown must not overflow to "In 0s",
	//    and PactCancelled with delivered milestone renders remaining settlement actions.
	resetState()
	testing.SetRealm(testing.NewUserRealm(clientAddr))
	fundAndSetOriginSend(100_000)
	id := CreateFundedPact(
		cross(cur),
		"Long Review Pact",
		docHash1,
		contractorAddr,
		arbitratorAddr,
		0, 0, 0,
		"M0",
		"100000",
		maxInt64-10, // huge reviewWindow that would overflow DeliveredAt + ReviewWindow
		0,
	)
	clearOriginSend()

	testing.SetRealm(testing.NewUserRealm(contractorAddr))
	SignPact(cross(cur), id)
	DeliverMilestone(cross(cur), id, 0, deliverHash1)

	activeOut := Render("pact/1")
	assertNotContains(t, "huge reviewWindow no overflow to 0s", activeOut, "In 0s")
	assertContains(t, "huge reviewWindow positive countdown", activeOut, "In 9223372036854775797s")

	// Cancel active pact while M0 is delivered -> M0 stays delivered, settlement actions rendered
	testing.SetRealm(testing.NewUserRealm(clientAddr))
	CancelPact(cross(cur), id)

	cancelledOut := Render("pact/1")
	assertContains(t, "cancelled settlement header", cancelledOut, "Remaining Milestone Settlement Actions")
	assertContains(t, "cancelled approve form", cancelledOut, `<gno-form exec="ApproveMilestone">`)
	assertContains(t, "cancelled claim form", cancelledOut, `<gno-form exec="ClaimMilestone">`)
	assertContains(t, "cancelled resolve selected", cancelledOut, `value="true" selected="true"`)
}
