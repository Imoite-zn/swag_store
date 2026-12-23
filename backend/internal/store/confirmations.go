package store

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"
)

// CreateConfirmation saves a token that confirms one address of one user.
func (s *Store) CreateConfirmation(ctx context.Context, u User, token string, ttl time.Duration) error {
	_, err := s.db.Exec(ctx, `
		WITH old AS (DELETE FROM email_confirmations WHERE expires_at <= $5)
		INSERT INTO email_confirmations (token_hash, user_id, email, expires_at) VALUES ($1, $2, $3, $4)`,
		hash(token), u.ID, u.Email, s.now().Add(ttl), s.now())
	return err
}

// ConfirmEmail fails with ErrNotFound if the token is wrong or too old, or the
// user has changed their address since.
func (s *Store) ConfirmEmail(ctx context.Context, token string) error {
	return changed(s.db.Exec(ctx, `
		UPDATE users u SET email_confirmed_at = coalesce(u.email_confirmed_at, $2)
		FROM email_confirmations c
		WHERE c.token_hash = $1 AND c.expires_at > $2 AND u.id = c.user_id AND u.email = c.email`,
		hash(token), s.now()))
}

// CorrectEmail changes an address that was never confirmed. Links already sent
// to the old one stop working, because it may be a stranger's.
func (s *Store) CorrectEmail(ctx context.Context, userID, email string) error {
	return pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		err := changed(tx.Exec(ctx, `UPDATE users SET email = $2 WHERE id = $1 AND email_confirmed_at IS NULL`, userID, email))
		if violates(err, "users_email_key") {
			return ErrEmailTaken
		}
		if err != nil {
			return err
		}
		_, err = tx.Exec(ctx, `DELETE FROM password_resets WHERE user_id = $1`, userID)
		return err
	})
}
