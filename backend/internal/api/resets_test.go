package api

import (
	"strings"
	"testing"
	"time"
)

func TestPasswordReset(t *testing.T) {
	f := setup(t)
	out := &outbox{}
	f.api.opts.Mail, f.api.opts.AppURL = out, "https://mezens.example/"
	old := f.signUp("a@example.com")
	other := f.signUp("b@example.com")
	f.api.Wait()
	out.sent, out.tries = nil, 0 // forget the confirmation emails
	ask := func(email string) {
		f.call(204, "POST", "/v1/auth/forgot", "", fields{"email": email})
		f.api.Wait()
	}
	newToken := func() string {
		ask(" A@example.com")
		m := out.sent[len(out.sent)-1]
		_, rest, ok := strings.Cut(m.Text, "https://mezens.example/#/reset?token=")
		if !ok || m.To != "a@example.com" {
			t.Fatalf("email: %+v", m)
		}
		return strings.Fields(rest)[0]
	}
	reset := func(want int, token, password string) string {
		return f.call(want, "POST", "/v1/auth/reset", "", fields{"token": token, "password": password})
	}

	ask("nobody@example.com") // the same reply, but no email
	if out.tries != 0 {
		t.Fatal("emailed someone without an account")
	}
	f.call(422, "POST", "/v1/auth/forgot", "", fields{"email": "nope"})

	late := newToken()
	f.now = f.now.Add(resetLength)
	reset(410, late, "a new password")
	reset(410, "", "a new password")

	first, second := newToken(), newToken()
	reset(422, first, "short") // doesn't use up the link
	session := parse[map[string]string](t, reset(200, first, "a new password"))["token"]
	if f.me(session).Email != "a@example.com" {
		t.Fatal("signed in as someone else")
	}
	reset(410, first, "another password")
	reset(410, second, "another password")
	f.call(401, "GET", "/v1/me", old, nil)
	f.call(200, "GET", "/v1/me", other, nil)
	f.call(401, "POST", "/v1/auth/login", "", credentials{"a@example.com", "correct horse"})
	f.call(200, "POST", "/v1/auth/login", "", credentials{"a@example.com", "a new password"})
	f.call(200, "POST", "/v1/auth/login", "", credentials{"b@example.com", "correct horse"})

	f.now = f.now.Add(time.Minute)
	newToken()
	newToken()
	f.call(429, "POST", "/v1/auth/forgot", "", fields{"email": "a@example.com"})
}

func TestPasswordResetNeedsEmail(t *testing.T) {
	f := setup(t)
	f.call(503, "POST", "/v1/auth/forgot", "", fields{"email": "a@example.com"})
}
