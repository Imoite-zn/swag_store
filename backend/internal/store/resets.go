package store

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"
)

// CreateReset saves a token that can set a new password once, unless the user's
// address has just changed.
func (s *Store) CreateReset(ctx context.Context, u User, token string, ttl time.Duration) error {
	_, err := s.db.Exec(ctx, `
		WITH old AS (DELETE FROM password_resets WHERE expires_at <= $4)
		INSERT INTO password_resets (token_hash, user_id, expires_at)
		SELECT $1, id, $3 FROM users WHERE id = $2 AND email = $5`,
		hash(token), u.ID, s.now().Add(ttl), s.now(), u.Email)
	return err
}

// ResetPassword uses up a token. It also ends every session and any other reset
// link, in case someone else has got into the account. The link came by email,
// so using it confirms the address. It fails with
// ErrNotFound if the token is wrong, used or too old.
func (s *Store) ResetPassword(ctx context.Context, token, passwordHash string) (u User, err error) {
	err = pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		if err := tx.QueryRow(ctx, `
			WITH used AS (DELETE FROM password_resets WHERE token_hash = $1 AND expires_at > $2 RETURNING user_id)
			UPDATE users u SET password_hash = $3, email_confirmed_at = coalesce(u.email_confirmed_at, $2) FROM used WHERE u.id = used.user_id
			RETURNING u.id, u.email, u.is_staff`, hash(token), s.now(), passwordHash).
			Scan(&u.ID, &u.Email, &u.IsStaff); err != nil {
			return notFound(err)
		}
		if _, err := tx.Exec(ctx, `DELETE FROM password_resets WHERE user_id = $1`, u.ID); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, `DELETE FROM sessions WHERE user_id = $1`, u.ID)
		return err
	})
	return u, err
}
