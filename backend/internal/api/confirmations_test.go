package api

import (
	"strings"
	"testing"
	"time"
)

func TestConfirmingAnEmailAddress(t *testing.T) {
	f := setup(t)
	out := &outbox{}
	f.api.opts.Mail, f.api.opts.AppURL = out, "https://mezens.example"
	link := func(to, page string) string {
		f.api.Wait()
		m := out.sent[len(out.sent)-1]
		_, rest, ok := strings.Cut(m.Text, "https://mezens.example/#/"+page+"?token=")
		if !ok || m.To != to {
			t.Fatalf("email: %+v", m)
		}
		return strings.Fields(rest)[0]
	}
	resend := func(want int, token string, body fields) { f.call(want, "POST", "/v1/auth/confirm/send", token, body) }
	confirm := func(want int, token string) {
		f.call(want, "POST", "/v1/auth/confirm", "", fields{"token": token})
	}

	// A mistyped address can't open a shop or book ads.
	vendor := f.signUp("vendro@example.com")
	typo := link("vendro@example.com", "confirm")
	if !f.me(vendor).MustConfirmEmail {
		t.Fatal("not asked to confirm")
	}
	f.call(403, "PUT", "/v1/shop", vendor, shopForm)
	f.call(403, "POST", "/v1/ads/bookings", vendor, bookingForm(nil))

	// Whoever owns the mistyped address loses their links once it's corrected.
	f.call(204, "POST", "/v1/auth/forgot", "", fields{"email": "vendro@example.com"})
	stolen := link("vendro@example.com", "reset")
	f.signUp("taken@example.com")
	resend(422, vendor, fields{"email": "vendor@example.com", "password": "wrong"})
	resend(409, vendor, fields{"email": "taken@example.com", "password": "correct horse"})
	resend(204, vendor, fields{"email": " Vendor@example.com", "password": "correct horse"})
	right := link("vendor@example.com", "confirm")
	confirm(410, typo)
	f.call(410, "POST", "/v1/auth/reset", "", fields{"token": stolen, "password": "a new password"})

	confirm(410, "made-up")
	confirm(204, right)
	confirm(204, right) // opened twice
	if a := f.me(vendor); a.MustConfirmEmail || a.Email != "vendor@example.com" {
		t.Fatalf("account: %+v", a)
	}
	f.call(204, "PUT", "/v1/shop", vendor, shopForm)
	resend(409, vendor, fields{"email": "other@example.com", "password": "correct horse"})

	// Links run out, and using a reset link proves the address too.
	f.signUp("late@example.com")
	late := link("late@example.com", "confirm")
	f.now = f.now.Add(confirmLength)
	confirm(410, late)
	f.call(204, "POST", "/v1/auth/forgot", "", fields{"email": "late@example.com"})
	reset := f.call(200, "POST", "/v1/auth/reset", "", fields{"token": link("late@example.com", "reset"), "password": "a new password"})
	if f.me(parse[map[string]string](t, reset)["token"]).MustConfirmEmail {
		t.Fatal("asked to confirm after a reset")
	}

	f.now = f.now.Add(time.Minute)
	fresh := f.signUp("fresh@example.com")
	for range 5 {
		resend(204, fresh, fields{})
	}
	resend(429, fresh, fields{})
	f.api.Wait()
}
