package store

import (
	"context"
	"time"

	"github.com/imoite-zn/swag_store/backend/internal/market"
)

// Emails about orders older than this are no longer worth sending.
const emailLife = 48 * time.Hour

// NextOrderEmail takes the next order whose shop hasn't been told about it yet,
// and the shop's address. Each time it is taken, the next try moves further
// away, so a failed one needs no follow-up and two servers never take the same
// one. It fails with ErrNotFound when nothing is due.
func (s *Store) NextOrderEmail(ctx context.Context) (o market.Order, to string, err error) {
	var id string
	err = notFound(s.db.QueryRow(ctx, `
		UPDATE order_emails SET attempts = attempts + 1,
			next_try = $1::timestamptz + least(interval '1 minute' * 2 ^ attempts, interval '6 hours')
		WHERE order_id = (
			SELECT order_id FROM order_emails
			WHERE sent_at IS NULL AND next_try <= $1 AND created_at > $2
			ORDER BY next_try LIMIT 1 FOR UPDATE SKIP LOCKED)
		RETURNING order_id`, s.now(), s.now().Add(-emailLife)).Scan(&id))
	if err != nil {
		return o, "", err
	}
	if o, err = s.Order(ctx, id); err != nil {
		return o, "", err
	}
	err = s.db.QueryRow(ctx, `SELECT contact_email FROM shops WHERE id = $1`, o.ShopID).Scan(&to)
	return o, to, err
}

func (s *Store) OrderEmailSent(ctx context.Context, orderID string) error {
	return changed(s.db.Exec(ctx, `UPDATE order_emails SET sent_at = $2 WHERE order_id = $1`, orderID, s.now()))
}

// UpdateShop changes the currency new listings start with, where order emails
// go, or both. Existing products keep the currency they were priced in.
func (s *Store) UpdateShop(ctx context.Context, userID string, currency, email *string) error {
	return changed(s.db.Exec(ctx, `UPDATE shops SET currency = coalesce($2, currency), contact_email = coalesce($3, contact_email)
		WHERE owner_id = $1`, userID, currency, email))
}
