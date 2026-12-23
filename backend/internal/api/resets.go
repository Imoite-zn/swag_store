package api

import (
	"context"
	"crypto/rand"
	"errors"
	"fmt"
	"net/http"
	"strings"
	"time"

	"github.com/imoite-zn/swag_store/backend/internal/mail"
	"github.com/imoite-zn/swag_store/backend/internal/market"
	"github.com/imoite-zn/swag_store/backend/internal/store"
)

const resetLength = time.Hour

// sendsLinks is whether emails with links into the app can be sent.
func (s *Server) sendsLinks() bool { return s.opts.Mail != nil && s.opts.AppURL != "" }

// link opens a page of the app. The token is in the part of the address that
// browsers never send to a server, so it stays out of logs.
func (s *Server) link(page, token string) string {
	return strings.TrimRight(s.opts.AppURL, "/") + "/#/" + page + "?token=" + token
}

// forgotPassword emails a link for choosing a new password. The reply is the
// same, and as quick, whether or not the account exists.
func (s *Server) forgotPassword(w http.ResponseWriter, r *http.Request) error {
	var body struct {
		Email string `json:"email"`
	}
	if err := read(r, &body); err != nil {
		return err
	}
	email, err := market.NormalizeEmail(body.Email)
	if err != nil {
		return err
	}
	if !s.sendsLinks() {
		return statusError{http.StatusServiceUnavailable, "Password reset is not available yet. Contact Mezens for help."}
	}
	if !s.limiter.take("forgot "+s.callerIP(r), 20) || !s.limiter.take("forgot "+email, 5) {
		return errTooMany
	}
	s.inBackground(r, "password reset", func(ctx context.Context) error { return s.sendReset(ctx, email) })
	return done(w)
}

func (s *Server) sendReset(ctx context.Context, email string) error {
	u, err := s.store.UserByEmail(ctx, email)
	if errors.Is(err, store.ErrNotFound) {
		return nil
	}
	if err != nil {
		return err
	}
	t := rand.Text()
	if err := s.store.CreateReset(ctx, u, t, resetLength); err != nil {
		return err
	}
	return s.opts.Mail.Send(ctx, mail.Message{ID: "reset-" + rand.Text(), To: u.Email, Subject: "Choose a new Mezens password",
		Text: fmt.Sprintf("Open this link to choose a new password:\n%s\n\n"+
			"It works once, for the next hour. If you didn't ask for it, ignore this email and your password stays the same.\n", s.link("reset", t))})
}

// resetPassword sets the new password and signs in.
func (s *Server) resetPassword(w http.ResponseWriter, r *http.Request) error {
	var body struct {
		Token    string `json:"token"`
		Password string `json:"password"`
	}
	if err := read(r, &body); err != nil {
		return err
	}
	if !s.limiter.take("reset "+s.callerIP(r), 20) {
		return errTooMany
	}
	hash, err := hashPassword(body.Password)
	if err != nil {
		return err
	}
	u, err := s.store.ResetPassword(r.Context(), body.Token, hash)
	if errors.Is(err, store.ErrNotFound) {
		return statusError{http.StatusGone, "This link has expired or was already used. Ask for a new one."}
	}
	if err != nil {
		return err
	}
	return s.startSession(w, r, u, http.StatusOK)
}
