package api

import (
	"context"
	"crypto/rand"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"time"

	"golang.org/x/crypto/bcrypt"

	"github.com/imoite-zn/swag_store/backend/internal/mail"
	"github.com/imoite-zn/swag_store/backend/internal/market"
	"github.com/imoite-zn/swag_store/backend/internal/store"
)

const confirmLength = 3 * 24 * time.Hour

var errUnconfirmed = statusError{http.StatusForbidden, "Confirm your email address first. We sent you a link."}

// mustConfirm is false when no emails can be sent, so that nobody gets stuck.
func (s *Server) mustConfirm(u store.User) bool { return s.sendsLinks() && !u.EmailConfirmed }

// confirmed lets only people with a confirmed address through.
func (s *Server) confirmed(h userHandler) userHandler {
	return func(w http.ResponseWriter, r *http.Request, u store.User) error {
		if s.mustConfirm(u) {
			return errUnconfirmed
		}
		return h(w, r, u)
	}
}

// sendConfirmation emails a confirmation link without making the caller wait.
func (s *Server) sendConfirmation(r *http.Request, u store.User) {
	if !s.mustConfirm(u) {
		return
	}
	s.inBackground(r, "email confirmation", func(ctx context.Context) error {
		t := rand.Text()
		if err := s.store.CreateConfirmation(ctx, u, t, confirmLength); err != nil {
			return err
		}
		return s.opts.Mail.Send(ctx, mail.Message{ID: "confirm-" + rand.Text(), To: u.Email, Subject: "Confirm your email for Mezens",
			Text: fmt.Sprintf("Open this link to confirm your email address:\n%s\n\n"+
				"It works for three days. If you didn't create a Mezens account, ignore this email and don't open the link.\n",
				s.link("confirm", t))})
	})
}

// resendConfirmation sends another link. With an email in the request, it first
// corrects the account's address, which needs the password.
func (s *Server) resendConfirmation(w http.ResponseWriter, r *http.Request, u store.User) error {
	var body struct {
		Email    string `json:"email"`
		Password string `json:"password"`
	}
	if err := read(r, &body); err != nil {
		return err
	}
	if !s.sendsLinks() {
		return statusError{http.StatusServiceUnavailable, "Emails are not available yet. Contact Mezens for help."}
	}
	if u.EmailConfirmed {
		return statusError{http.StatusConflict, "Your email address is already confirmed."}
	}
	if !s.limiter.take("confirm "+u.ID, 5) {
		return errTooMany
	}
	if body.Email != "" {
		email, err := market.NormalizeEmail(body.Email)
		if err != nil {
			return err
		}
		full, err := s.store.UserByEmail(r.Context(), u.Email)
		if err != nil {
			return orMissing(err)
		}
		if bcrypt.CompareHashAndPassword([]byte(full.PasswordHash), []byte(body.Password)) != nil {
			return market.Problem("That password is not right.")
		}
		err = s.store.CorrectEmail(r.Context(), u.ID, email)
		if errors.Is(err, store.ErrEmailTaken) {
			return statusError{http.StatusConflict, "There is already an account with this email. Sign in to that one instead."}
		}
		if err != nil {
			return orMissing(err)
		}
		u.Email = email
	}
	s.sendConfirmation(r, u)
	return done(w)
}

func (s *Server) confirmEmail(w http.ResponseWriter, r *http.Request) error {
	var body struct {
		Token string `json:"token"`
	}
	if err := read(r, &body); err != nil {
		return err
	}
	err := s.store.ConfirmEmail(r.Context(), body.Token)
	if errors.Is(err, store.ErrNotFound) {
		return statusError{http.StatusGone, "This link has expired or is for an old address. Sign in to get a new one."}
	}
	if err != nil {
		return err
	}
	return done(w)
}

// inBackground runs work that outlives the request, such as sending an email.
func (s *Server) inBackground(r *http.Request, what string, work func(context.Context) error) {
	ctx := context.WithoutCancel(r.Context())
	s.background.Go(func() {
		if err := work(ctx); err != nil {
			slog.Error(what+" not sent", "error", err)
		}
	})
}
