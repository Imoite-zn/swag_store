package store

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/imoite-zn/swag_store/backend/internal/market"
)

var (
	ErrWaiting = errors.New("a payment is already waiting")
	ErrSettled = errors.New("already paid")
)

// ---- Plans ----

const planColumns = `l.id, l.name, l.price_minor, l.max_products, l.max_delivery, l.max_promoted, l.banner_weeks, l.rank`

func plans(ctx context.Context, q querier) ([]market.Plan, error) {
	return list(ctx, q, pgx.RowToStructByPos[market.Plan], `SELECT `+planColumns+` FROM plans l ORDER BY l.rank`)
}

func adPrices(ctx context.Context, q querier) (map[string]int64, error) {
	rows, err := q.Query(ctx, `SELECT placement, week_minor FROM ad_prices`)
	if err != nil {
		return nil, err
	}
	prices := map[string]int64{}
	var placement string
	var price int64
	_, err = pgx.ForEachRow(rows, []any{&placement, &price}, func() error {
		prices[placement] = price
		return nil
	})
	return prices, err
}

// Renewals open this many days before a plan ends.
const renewalWindow = 60

// stall is what a shop's plan looks like today.
type stall struct {
	shopID      string
	plan        *string
	rank        int
	from, until *time.Time
	paid        int64
	price       int64 // of the current plan
}

func (v stall) current(today time.Time) bool { return v.until != nil && !v.until.Before(today) }

func days(from, to time.Time) int64 { return int64(to.Sub(from).Hours()/24) + 1 }

// credit is the unused part of what was paid for the current plan, in whole
// shillings.
func (v stall) credit(today time.Time) int64 {
	if !v.current(today) || v.paid == 0 {
		return 0
	}
	return v.paid * days(today, *v.until) / days(*v.from, *v.until) / 100 * 100
}

func loadStall(ctx context.Context, q querier, where string, arg any) (stall, error) {
	var v stall
	err := q.QueryRow(ctx, `
		SELECT s.id, s.plan, coalesce(l.rank, 0), s.plan_from, s.plan_until, s.plan_paid, coalesce(l.price_minor, 0)
		FROM shops s LEFT JOIN plans l ON l.id = s.plan
		WHERE `+where, arg).
		Scan(&v.shopID, &v.plan, &v.rank, &v.from, &v.until, &v.paid, &v.price)
	return v, notFound(err)
}

// price is what moving this shop to plan p costs today, or false if it can't
// move now: it is too early to renew, or p is smaller than the current plan.
func (v stall) priceOf(p market.Plan, today time.Time) (int64, bool) {
	if !v.current(today) {
		return p.PriceMinor, true
	}
	if p.Rank == v.rank {
		return p.PriceMinor, days(today, *v.until) <= renewalWindow
	}
	// A plan with a bigger credit than its price would leave nothing to pay.
	return max(p.PriceMinor-v.credit(today), 100), p.Rank > v.rank
}

// PlanPrices is what each plan the shop can choose now would cost it.
func (s *Store) PlanPrices(ctx context.Context, shopID string) (map[string]int64, error) {
	prices := map[string]int64{}
	v, err := loadStall(ctx, s.db, `s.status = 'approved' AND s.id = $1`, shopID)
	if errors.Is(err, ErrNotFound) { // not approved yet
		return prices, nil
	}
	if err != nil {
		return nil, err
	}
	all, err := plans(ctx, s.db)
	for _, p := range all {
		if price, ok := v.priceOf(p, s.Today()); ok {
			prices[p.ID] = price
		}
	}
	return prices, err
}

// applyPlan starts, renews or upgrades a shop's plan once it is paid for.
func (s *Store) applyPlan(ctx context.Context, tx pgx.Tx, shopID, planID string, amount int64) error {
	v, err := loadStall(ctx, tx, `s.id = $1 FOR UPDATE OF s`, shopID)
	if err != nil {
		return err
	}
	p, err := one(ctx, tx, pgx.RowToStructByPos[market.Plan], `SELECT `+planColumns+` FROM plans l WHERE l.id = $1`, planID)
	if err != nil {
		return err
	}
	today := s.Today()
	from, until, paid, plan := today, today.AddDate(1, 0, -1), amount+v.credit(today), planID
	switch {
	case v.current(today) && p.Rank == v.rank:
		from, until, paid = *v.from, v.until.AddDate(1, 0, 0), v.paid+amount
	case v.current(today) && p.Rank < v.rank:
		// Two plans were being paid for at once and the bigger one landed
		// first. Turn this money into more days of the bigger one.
		from, until, paid = *v.from, v.until.AddDate(0, 0, int(amount*365/v.price)), v.paid+amount
		plan = *v.plan
	}
	_, err = tx.Exec(ctx, `UPDATE shops SET plan = $2, plan_from = $3, plan_until = $4, plan_paid = $5 WHERE id = $1`,
		shopID, plan, from, until, paid)
	return err
}

// ---- Ad bookings ----

// BannerWeeksLeft is how much of the plan's banner allowance a shop has left.
// Weeks booked count for a year.
func (s *Store) BannerWeeksLeft(ctx context.Context, userID string) (int, error) {
	return s.bannerWeeksLeft(ctx, s.db, userID)
}

func (s *Store) bannerWeeksLeft(ctx context.Context, q querier, userID string) (weeks int, err error) {
	err = q.QueryRow(ctx, `
		SELECT greatest(0, l.banner_weeks - coalesce((
			SELECT sum(a.weeks) FROM ads a
			WHERE a.shop_id = s.id AND a.owner_id = s.owner_id AND a.price_minor = 0
			  AND a.status <> 'rejected' AND a.created_at > $3), 0))
		FROM shops s JOIN plans l ON l.id = s.plan
		WHERE s.owner_id = $2 AND `+shopOpen, s.Today(), userID, s.now().AddDate(-1, 0, 0)).Scan(&weeks)
	if errors.Is(err, pgx.ErrNoRows) {
		return 0, nil
	}
	return weeks, err
}

// BookAd sends an ad for review. A shop's own ad is free while its plan has
// enough banner weeks left; anything else is priced by the week.
func (s *Store) BookAd(ctx context.Context, userID string, a market.Ad) error {
	return pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		var price int64
		if err := tx.QueryRow(ctx, `SELECT week_minor FROM ad_prices WHERE placement = $1`, a.Placement).Scan(&price); err != nil {
			return err
		}
		price *= int64(*a.Weeks)
		if a.ShopID != nil {
			err := tx.QueryRow(ctx, `SELECT s.name FROM shops s WHERE s.owner_id = $2 AND s.id = $3 AND `+shopOpen+` FOR UPDATE`,
				s.Today(), userID, *a.ShopID).Scan(&a.Advertiser)
			if errors.Is(err, pgx.ErrNoRows) {
				return ErrShopClosed
			}
			if err != nil {
				return err
			}
			left, err := s.bannerWeeksLeft(ctx, tx, userID)
			if err != nil {
				return err
			}
			if left >= *a.Weeks {
				price = 0
			}
		}
		_, err := tx.Exec(ctx, `
			INSERT INTO ads (owner_id, placement, advertiser, headline, body, cta, background, art,
			                 shop_id, url, starts_at, weeks, price_minor, status, created_at)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, 'pending', $14)`,
			userID, a.Placement, a.Advertiser, a.Headline, a.Body, a.CTA, a.Background, a.Art,
			a.ShopID, a.URL, a.StartsAt, *a.Weeks, price, s.now())
		return err
	})
}

func (s *Store) AdsOf(ctx context.Context, userID string) ([]market.Ad, error) {
	return list(ctx, s.db, scanAd, `SELECT `+adColumns+` FROM ads a WHERE a.owner_id = $1 ORDER BY a.created_at DESC, a.id`, userID)
}

// CancelAd withdraws a booking that nobody has paid for.
func (s *Store) CancelAd(ctx context.Context, userID, id string) error {
	return changed(s.db.Exec(ctx, `
		DELETE FROM ads WHERE id = $2 AND owner_id = $1 AND paid_at IS NULL
		AND NOT EXISTS (SELECT FROM payments WHERE ad_id = $2 AND status = 'pending')`, userID, id))
}

// ReviewAd approves or refuses a booking. One that costs nothing starts at once.
func (s *Store) ReviewAd(ctx context.Context, staffID, id string, approve bool) error {
	return pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		var price int64
		if err := tx.QueryRow(ctx, `UPDATE ads SET status = $2 WHERE id = $1 AND status = 'pending' RETURNING price_minor`,
			id, decision(approve)).Scan(&price); err != nil {
			return notFound(err)
		}
		if approve && price == 0 {
			return s.startAd(ctx, tx, id)
		}
		return nil
	})
}

// startAd runs a paid ad for its full time, from the day asked for or from now
// if that has passed.
func (s *Store) startAd(ctx context.Context, tx pgx.Tx, id string) error {
	return changed(tx.Exec(ctx, `
		UPDATE ads SET paid_at = $2, starts_at = greatest(starts_at, $2),
		               ends_at = greatest(starts_at, $2) + weeks * interval '7 days'
		WHERE id = $1 AND paid_at IS NULL`, id, s.now()))
}

// ---- Payments ----

// Payment is a payment with what the server needs to follow it up.
type Payment struct {
	market.Payment
	Secret string
	Ref    string
	Phone  string
	// ShopID is whose account the money goes to. Nil is Mezens's own.
	ShopID    *string
	CreatedAt time.Time
}

// Bill is something waiting to be paid for: set one of the ids.
type Bill struct {
	OrderID, AdID, PlanShopID, Plan *string
	Subject                         string
	AmountMinor                     int64
	Currency                        string
}

func (s *Store) OrderBill(ctx context.Context, orderID string) (Bill, market.Order, error) {
	o, err := s.Order(ctx, orderID)
	if err != nil {
		return Bill{}, o, err
	}
	if o.Status != "unpaid" {
		return Bill{}, o, ErrSettled
	}
	if s.now().Sub(o.CreatedAt) > 24*time.Hour {
		return Bill{}, o, ErrPriceChanged
	}
	return Bill{OrderID: &o.ID, Subject: fmt.Sprintf("Order %d from %s", o.Number, o.ShopName),
		AmountMinor: o.TotalMinor, Currency: o.Currency}, o, nil
}

// PlanBill prices a plan for a shop, found by its owner or, for staff, its id.
func (s *Store) PlanBill(ctx context.Context, ownerID, shopID, planID string) (Bill, error) {
	where, arg := `s.status = 'approved' AND s.owner_id = $1`, ownerID
	if shopID != "" {
		where, arg = `s.status = 'approved' AND s.id = $1`, shopID
	}
	v, err := loadStall(ctx, s.db, where, arg)
	if err != nil {
		return Bill{}, err
	}
	all, err := plans(ctx, s.db)
	if err != nil {
		return Bill{}, err
	}
	for _, p := range all {
		if p.ID == planID {
			price, ok := v.priceOf(p, s.Today())
			if !ok {
				return Bill{}, market.Problem("You can renew in the last 60 days of your plan. To move to a smaller plan, wait until this one ends.")
			}
			return Bill{PlanShopID: &v.shopID, Plan: &p.ID, Subject: "Mezens " + p.Name + " stall, one year",
				AmountMinor: price, Currency: market.DefaultCurrency}, nil
		}
	}
	return Bill{}, market.Problem("Choose a plan.")
}

// AdBill is for an approved ad. Staff pass no owner.
func (s *Store) AdBill(ctx context.Context, ownerID *string, id string) (Bill, error) {
	b := Bill{AdID: &id, Currency: market.DefaultCurrency}
	var weeks int
	err := s.db.QueryRow(ctx, `SELECT price_minor, weeks FROM ads WHERE id = $1 AND status = 'approved'
		AND paid_at IS NULL AND ($2::uuid IS NULL OR owner_id = $2)`, id, ownerID).Scan(&b.AmountMinor, &weeks)
	b.Subject = fmt.Sprintf("Mezens banner, weeks: %d", weeks)
	return b, notFound(err)
}

const paymentColumns = `p.id, p.subject, p.method, p.amount_minor, p.currency, p.status, p.message, p.receipt, p.paid_at,
	p.secret, p.provider_ref, p.phone, o.shop_id, p.created_at`
const paymentTables = ` FROM payments p LEFT JOIN orders o ON o.id = p.order_id `

func scanPayment(row pgx.CollectableRow) (Payment, error) {
	var p Payment
	err := row.Scan(&p.ID, &p.Subject, &p.Method, &p.AmountMinor, &p.Currency, &p.Status, &p.Message, &p.Receipt, &p.PaidAt,
		&p.Secret, &p.Ref, &p.Phone, &p.ShopID, &p.CreatedAt)
	return p, err
}

// A phone shows an M-Pesa request for about a minute, so a second one sooner
// than this could charge the customer twice.
const promptLife = 90 * time.Second

// NewPayment records an attempt before the provider hears about it.
func (s *Store) NewPayment(ctx context.Context, b Bill, method, phone, secret string) (Payment, error) {
	var id string
	err := pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		// Two taps on Pay must not both get through.
		for _, subject := range []*string{b.OrderID, b.AdID, b.PlanShopID} {
			if subject != nil {
				if _, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended($1, 0))`, *subject); err != nil {
					return err
				}
			}
		}
		var waiting bool
		if err := tx.QueryRow(ctx, `
			SELECT EXISTS (SELECT FROM payments WHERE status = 'pending' AND method = 'mpesa' AND created_at > $4
			AND (order_id = $1 OR ad_id = $2 OR plan_shop_id = $3))`,
			b.OrderID, b.AdID, b.PlanShopID, s.now().Add(-promptLife)).Scan(&waiting); err != nil {
			return err
		}
		if waiting {
			return ErrWaiting
		}
		return tx.QueryRow(ctx, `
			INSERT INTO payments (order_id, ad_id, plan_shop_id, plan, subject, method, amount_minor, currency,
			                      phone, secret, created_at, checked_at)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $11) RETURNING id`,
			b.OrderID, b.AdID, b.PlanShopID, b.Plan, b.Subject, method, b.AmountMinor, b.Currency,
			phone, secret, s.now()).Scan(&id)
	})
	if err != nil {
		return Payment{}, err
	}
	return s.PaymentBy(ctx, "id", id)
}

// PaymentBy finds a payment by its id or its secret.
func (s *Store) PaymentBy(ctx context.Context, column, value string) (Payment, error) {
	return one(ctx, s.db, scanPayment, `SELECT `+paymentColumns+paymentTables+`WHERE p.`+pgx.Identifier{column}.Sanitize()+` = $1`, value)
}

// SetPaymentRef saves the provider's reference for a payment.
func (s *Store) SetPaymentRef(ctx context.Context, id, ref string) error {
	return changed(s.db.Exec(ctx, `UPDATE payments SET provider_ref = $2 WHERE id = $1`, id, ref))
}

// ClaimCheck reports whether the caller should ask the provider about a payment
// now, so that many requests at once lead to one question.
func (s *Store) ClaimCheck(ctx context.Context, id string, gap time.Duration) (bool, error) {
	tag, err := s.db.Exec(ctx, `
		UPDATE payments SET checked_at = $2
		WHERE id = $1 AND status <> 'paid' AND provider_ref <> '' AND checked_at <= $3`, id, s.now(), s.now().Add(-gap))
	return tag.RowsAffected() == 1, err
}

// Unsettled lists payments nobody has checked for a while, and gives up on
// those over a day old.
func (s *Store) Unsettled(ctx context.Context) ([]Payment, error) {
	if _, err := s.db.Exec(ctx, `UPDATE payments SET status = 'failed', message = 'This payment was not completed.'
		WHERE status = 'pending' AND created_at < $1`, s.now().Add(-24*time.Hour)); err != nil {
		return nil, err
	}
	return list(ctx, s.db, scanPayment, `SELECT `+paymentColumns+paymentTables+`
		WHERE p.status = 'pending' AND p.provider_ref <> '' AND p.checked_at < $1 ORDER BY p.checked_at LIMIT 50`,
		s.now().Add(-time.Minute))
}

// FailPayment records that an attempt came to nothing.
func (s *Store) FailPayment(ctx context.Context, id, message string) error {
	_, err := s.db.Exec(ctx, `UPDATE payments SET status = 'failed', message = $2 WHERE id = $1 AND status = 'pending'`, id, message)
	return err
}

// CompletePayment records that the money arrived and delivers what it was for.
// Providers may report the same payment several times, or report success after
// a failure; only the first success counts.
func (s *Store) CompletePayment(ctx context.Context, id, receipt string) error {
	return pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		var orderID, adID, shopID, plan *string
		var amount int64
		err := tx.QueryRow(ctx, `
			UPDATE payments SET status = 'paid', message = '', receipt = $2, paid_at = $3
			WHERE id = $1 AND status <> 'paid' RETURNING order_id, ad_id, plan_shop_id, plan, amount_minor`,
			id, receipt, s.now()).Scan(&orderID, &adID, &shopID, &plan, &amount)
		if errors.Is(err, pgx.ErrNoRows) {
			// Already done. M-Pesa's receipt number can arrive second.
			_, err := tx.Exec(ctx, `UPDATE payments SET receipt = $2 WHERE id = $1 AND receipt = ''`, id, receipt)
			return err
		}
		switch {
		case err != nil:
			return err
		case orderID != nil:
			_, err = tx.Exec(ctx, `
				WITH newly AS (UPDATE orders SET status = 'paid', paid_at = $2 WHERE id = $1 AND status = 'unpaid' RETURNING id)
				INSERT INTO order_emails (order_id, created_at, next_try) SELECT id, $2, $2 FROM newly`, *orderID, s.now())
		case adID != nil:
			if err = s.startAd(ctx, tx, *adID); errors.Is(err, ErrNotFound) {
				err = nil // paid for twice; staff see both payments
			}
		case shopID != nil:
			err = s.applyPlan(ctx, tx, *shopID, *plan, amount)
		}
		return err
	})
}

// Income is what Mezens itself has been paid.
type Income struct {
	StallMinor int64            `json:"stallMinor"` // KES, in the last 365 days
	AdsMinor   int64            `json:"adsMinor"`
	Payments   []market.Payment `json:"payments"` // the latest
}

func (s *Store) Income(ctx context.Context) (Income, error) {
	in := Income{Payments: []market.Payment{}}
	if err := s.db.QueryRow(ctx, `
		SELECT coalesce(sum(amount_minor) FILTER (WHERE plan IS NOT NULL), 0)::bigint,
		       coalesce(sum(amount_minor) FILTER (WHERE plan IS NULL), 0)::bigint
		FROM payments WHERE order_id IS NULL AND status = 'paid' AND paid_at > $1`,
		s.now().AddDate(0, 0, -365)).Scan(&in.StallMinor, &in.AdsMinor); err != nil {
		return in, err
	}
	latest, err := list(ctx, s.db, scanPayment, `SELECT `+paymentColumns+paymentTables+`
		WHERE p.order_id IS NULL AND p.status = 'paid' ORDER BY p.paid_at DESC LIMIT 100`)
	for _, p := range latest {
		in.Payments = append(in.Payments, p.Payment)
	}
	return in, err
}
