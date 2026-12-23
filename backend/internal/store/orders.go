package store

import (
	"context"
	"errors"
	"slices"

	"github.com/jackc/pgx/v5"

	"github.com/imoite-zn/swag_store/backend/internal/market"
)

var (
	ErrPriceChanged = errors.New("the total has changed")
	ErrNoPayment    = errors.New("the shop can't take payments")
)

// ---- Delivery ----

// SetDelivery replaces the shop's delivery options, priced in its currency.
func (s *Store) SetDelivery(ctx context.Context, userID string, options []market.Delivery) error {
	return pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		var shopID, currency string
		var limit int
		err := tx.QueryRow(ctx, `SELECT s.id, s.currency, `+deliveryLimit+` FROM shops s WHERE s.owner_id = $1 FOR UPDATE`,
			userID).Scan(&shopID, &currency, &limit)
		if err != nil {
			return notFound(err)
		}
		if len(options) > limit {
			return ErrPlanLimit
		}
		if _, err := tx.Exec(ctx, `DELETE FROM delivery_options WHERE shop_id = $1`, shopID); err != nil {
			return err
		}
		return insertDelivery(ctx, tx, shopID, currency, options)
	})
}

func insertDelivery(ctx context.Context, q querier, shopID, currency string, options []market.Delivery) error {
	for i, d := range options {
		if err := d.Check(); err != nil {
			return err
		}
		if _, err := q.Exec(ctx, `
			INSERT INTO delivery_options (shop_id, position, kind, name, details, fee_minor, free_over, currency)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`,
			shopID, i, d.Kind, d.Name, d.Details, d.FeeMinor, d.FreeOver, currency); err != nil {
			return err
		}
	}
	return nil
}

// ---- Orders ----

// PlaceOrder prices a checked order from the shop's current listings and saves
// it unpaid. It fails with ErrPriceChanged if the total isn't the one the
// customer saw.
func (s *Store) PlaceOrder(ctx context.Context, o market.Order) (id string, err error) {
	err = pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		today := s.Today()
		shop, err := one(ctx, tx, scanShop, `SELECT `+shopColumns+` FROM shops s WHERE s.id = $2 AND `+shopOpen, today, o.ShopID)
		if err != nil {
			return err
		}
		ids := make([]string, len(o.Items))
		for i, item := range o.Items {
			ids[i] = item.ProductID
		}
		products, err := list(ctx, tx, scanProduct, `SELECT `+productColumns+` FROM `+onSale+` p JOIN shops s ON s.id = p.shop_id
			WHERE p.shop_id = $2 AND p.id = ANY($3)`, today, o.ShopID, ids)
		if err != nil {
			return err
		}
		if len(products) != len(o.Items) {
			return market.Problem("Something in your basket is no longer on sale. Check it and try again.")
		}
		expected := o.TotalMinor
		o.Currency, o.SubtotalMinor = products[0].Currency, 0
		for i := range o.Items {
			item := &o.Items[i]
			p := products[slices.IndexFunc(products, func(p market.Product) bool { return p.ID == item.ProductID })]
			if p.Currency != o.Currency {
				return market.Problem("Pay for products in different currencies separately.")
			}
			item.Name, item.Unit, item.PriceMinor = p.Name, p.Unit, p.PriceMinor
			o.SubtotalMinor += p.PriceMinor * int64(item.Quantity)
		}
		way := slices.IndexFunc(shop.Delivery, func(d market.Delivery) bool { return d.ID == o.DeliveryID && d.Currency == o.Currency })
		if way < 0 {
			return market.Problem("Choose how to get your order.")
		}
		d := shop.Delivery[way]
		o.DeliveryKind, o.DeliveryName, o.DeliveryMinor = d.Kind, d.Name, d.Fee(o.SubtotalMinor)
		if err := o.CheckAddress(); err != nil {
			return err
		}
		if len(shop.Payments) == 0 || (o.Currency != "KES" && !slices.Contains(shop.Payments, "pesapal")) {
			return ErrNoPayment
		}
		if o.SubtotalMinor+o.DeliveryMinor != expected {
			return ErrPriceChanged
		}
		if err := tx.QueryRow(ctx, `
			INSERT INTO orders (shop_id, name, phone, email, address, note, delivery_kind, delivery_name,
			                    currency, subtotal_minor, delivery_minor, created_at)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12) RETURNING id`,
			o.ShopID, o.Name, o.Phone, o.Email, o.Address, o.Note, o.DeliveryKind, o.DeliveryName,
			o.Currency, o.SubtotalMinor, o.DeliveryMinor, s.now()).Scan(&id); err != nil {
			return err
		}
		for i, item := range o.Items {
			if _, err := tx.Exec(ctx, `
				INSERT INTO order_items (order_id, position, name, unit, price_minor, quantity)
				VALUES ($1, $2, $3, $4, $5, $6)`, id, i, item.Name, item.Unit, item.PriceMinor, item.Quantity); err != nil {
				return err
			}
		}
		return nil
	})
	return id, err
}

const orderColumns = `o.id, o.number, o.shop_id, s.name, o.name, o.phone, o.email, o.address, o.note,
	o.delivery_kind, o.delivery_name, o.currency, o.subtotal_minor, o.delivery_minor, o.status, o.created_at,
	(SELECT coalesce(jsonb_agg(jsonb_build_object('name', i.name, 'unit', i.unit, 'priceMinor', i.price_minor,
		'quantity', i.quantity) ORDER BY i.position), '[]') FROM order_items i WHERE i.order_id = o.id),
	(SELECT coalesce(jsonb_agg(jsonb_build_object('method', p.method, 'receipt', p.receipt,
		'amountMinor', p.amount_minor) ORDER BY p.paid_at), '[]')
	 FROM payments p WHERE p.order_id = o.id AND p.status = 'paid')`

func scanOrder(row pgx.CollectableRow) (market.Order, error) {
	var o market.Order
	err := row.Scan(&o.ID, &o.Number, &o.ShopID, &o.ShopName, &o.Name, &o.Phone, &o.Email, &o.Address, &o.Note,
		&o.DeliveryKind, &o.DeliveryName, &o.Currency, &o.SubtotalMinor, &o.DeliveryMinor, &o.Status, &o.CreatedAt,
		&o.Items, &o.Payments)
	o.TotalMinor = o.SubtotalMinor + o.DeliveryMinor
	return o, err
}

// Order finds an order by its id, which only the customer and the shop know.
func (s *Store) Order(ctx context.Context, id string) (market.Order, error) {
	return one(ctx, s.db, scanOrder, `SELECT `+orderColumns+` FROM orders o JOIN shops s ON s.id = o.shop_id WHERE o.id = $1`, id)
}

// OrdersOf lists the shop's latest paid orders.
func (s *Store) OrdersOf(ctx context.Context, userID string) ([]market.Order, error) {
	return list(ctx, s.db, scanOrder, `SELECT `+orderColumns+` FROM orders o JOIN shops s ON s.id = o.shop_id
		WHERE s.owner_id = $1 AND o.status <> 'unpaid' ORDER BY o.created_at DESC LIMIT 200`, userID)
}

// MoveOrder records progress on a paid order.
func (s *Store) MoveOrder(ctx context.Context, userID, id, status string) error {
	from := map[string][]string{"sent": {"paid"}, "done": {"paid", "sent"}, "cancelled": {"paid", "sent"}}[status]
	return changed(s.db.Exec(ctx, `
		UPDATE orders o SET status = $3 FROM shops s
		WHERE o.id = $2 AND s.id = o.shop_id AND s.owner_id = $1 AND o.status = ANY($4)`, userID, id, status, from))
}

// ---- Vendors' payment accounts ----

type PaymentAccount struct {
	Method  string `json:"method"`
	Label   string `json:"label"`
	Enabled bool   `json:"enabled"`
}

func (s *Store) PaymentAccounts(ctx context.Context, userID string) ([]PaymentAccount, error) {
	return list(ctx, s.db, pgx.RowToStructByPos[PaymentAccount], `
		SELECT a.method, a.label, a.enabled FROM payment_accounts a JOIN shops s ON s.id = a.shop_id
		WHERE s.owner_id = $1 ORDER BY a.method`, userID)
}

// SetPaymentAccount saves already encrypted keys and switches the method on.
func (s *Store) SetPaymentAccount(ctx context.Context, shopID, method, label string, sealed []byte) error {
	_, err := s.db.Exec(ctx, `
		INSERT INTO payment_accounts (shop_id, method, label, credentials) VALUES ($1, $2, $3, $4)
		ON CONFLICT (shop_id, method) DO UPDATE SET label = $3, credentials = $4, enabled = true`,
		shopID, method, label, sealed)
	return err
}

func (s *Store) EnablePaymentAccount(ctx context.Context, userID, method string, on bool) error {
	return changed(s.db.Exec(ctx, `
		UPDATE payment_accounts a SET enabled = $3 FROM shops s
		WHERE s.id = a.shop_id AND s.owner_id = $1 AND a.method = $2`, userID, method, on))
}

func (s *Store) RemovePaymentAccount(ctx context.Context, userID, method string) error {
	return changed(s.db.Exec(ctx, `
		DELETE FROM payment_accounts a USING shops s
		WHERE s.id = a.shop_id AND s.owner_id = $1 AND a.method = $2`, userID, method))
}

// PaymentKeys returns a shop's encrypted keys. Switched-off ones are included
// so that a payment already under way can still be checked.
func (s *Store) PaymentKeys(ctx context.Context, shopID, method string) (sealed []byte, enabled bool, err error) {
	err = s.db.QueryRow(ctx, `SELECT credentials, enabled FROM payment_accounts WHERE shop_id = $1 AND method = $2`,
		shopID, method).Scan(&sealed, &enabled)
	return sealed, enabled, notFound(err)
}

func one[T any](ctx context.Context, q querier, scan pgx.RowToFunc[T], sql string, args ...any) (T, error) {
	rows, err := q.Query(ctx, sql, args...)
	if err != nil {
		var zero T
		return zero, err
	}
	v, err := pgx.CollectExactlyOneRow(rows, scan)
	return v, notFound(err)
}
