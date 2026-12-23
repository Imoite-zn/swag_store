// Package store keeps the marketplace in PostgreSQL.
package store

import (
	"context"
	"crypto/sha256"
	"embed"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/imoite-zn/swag_store/backend/internal/market"
)

var (
	ErrNotFound   = errors.New("not found")
	ErrEmailTaken = errors.New("email taken")
	ErrNameTaken  = errors.New("shop name taken")
	ErrHasShop    = errors.New("already has a shop")
	ErrShopClosed = errors.New("shop is not open")
	ErrPlanLimit  = errors.New("the shop's plan does not allow more")
)

//go:embed migrations/*.sql
var migrations embed.FS

//go:embed demo.json
var demoJSON []byte

type Store struct {
	db  *pgxpool.Pool
	loc *time.Location
	now func() time.Time
}

type User struct {
	ID           string
	Email        string
	PasswordHash string
	IsStaff      bool
}

// Open connects to the database. Certificates expire at midnight in loc.
func Open(ctx context.Context, url string, loc *time.Location) (*Store, error) {
	db, err := pgxpool.New(ctx, url)
	if err != nil {
		return nil, err
	}
	if err := db.Ping(ctx); err != nil {
		db.Close()
		return nil, err
	}
	return &Store{db: db, loc: loc, now: time.Now}, nil
}

func (s *Store) Close() { s.db.Close() }

func (s *Store) Ping(ctx context.Context) error { return s.db.Ping(ctx) }

// SetClock replaces the clock, for tests.
func (s *Store) SetClock(now func() time.Time) { s.now = now }

// Today is the current calendar day in the marketplace's time zone.
func (s *Store) Today() time.Time {
	y, m, d := s.now().In(s.loc).Date()
	return time.Date(y, m, d, 0, 0, 0, 0, time.UTC)
}

// StartOf is when a calendar day begins in the marketplace's time zone.
func (s *Store) StartOf(day time.Time) time.Time {
	y, m, d := day.Date()
	return time.Date(y, m, d, 0, 0, 0, 0, s.loc)
}

// Migrate applies the migrations that haven't run yet.
func (s *Store) Migrate(ctx context.Context) error {
	names, err := fs.Glob(migrations, "migrations/*.sql")
	if err != nil {
		return err
	}
	return pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		// Two servers starting together must not both migrate.
		if _, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock(7266378)`); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `CREATE TABLE IF NOT EXISTS schema_migrations (name text PRIMARY KEY)`); err != nil {
			return err
		}
		for _, name := range names {
			tag, err := tx.Exec(ctx, `INSERT INTO schema_migrations VALUES ($1) ON CONFLICT DO NOTHING`, name)
			if err != nil {
				return err
			}
			if tag.RowsAffected() == 0 {
				continue
			}
			sql, err := migrations.ReadFile(name)
			if err != nil {
				return err
			}
			if _, err := tx.Exec(ctx, string(sql)); err != nil {
				return fmt.Errorf("%s: %w", name, err)
			}
		}
		return nil
	})
}

// Seed loads the demo shops into an empty marketplace.
func (s *Store) Seed(ctx context.Context) error {
	var demo market.Catalog
	if err := json.Unmarshal(demoJSON, &demo); err != nil {
		return err
	}
	expires := s.Today().AddDate(1, 0, 0)
	return pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		var used bool
		if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT FROM shops)`).Scan(&used); err != nil {
			return err
		}
		if used {
			return errors.New("the marketplace already has shops, so demo data was not added")
		}
		for _, v := range demo.Shops {
			if _, err := tx.Exec(ctx, `
				INSERT INTO shops (id, name, tagline, location, contact_email, color, currency,
				                   cert_body, cert_number, cert_expires, status, plan, plan_from, plan_until)
				VALUES ($1, $2, $3, $4, 'demo@example.com', $5, $6, $7, $8, $9, 'approved', 'premier', $10, $9)`,
				v.ID, v.Name, v.Tagline, v.Location, v.Color, v.Currency,
				v.Certificate.Body, v.Certificate.Number, expires, s.Today()); err != nil {
				return err
			}
			if err := insertDelivery(ctx, tx, v.ID, v.Currency, v.Delivery); err != nil {
				return err
			}
		}
		for _, p := range demo.Products {
			if err := p.Check(); err != nil {
				return fmt.Errorf("%s: %w", p.Name, err)
			}
			if _, err := tx.Exec(ctx, `
				INSERT INTO products (id, shop_id, name, description, ingredients, category, price_minor,
				                      old_price_minor, currency, unit, art, color, diets, sponsored, status)
				VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, 'approved')`,
				p.ID, p.ShopID, p.Name, p.Description, p.Ingredients, p.Category, p.PriceMinor,
				p.OldPriceMinor, p.Currency, p.Unit, p.Art, p.Color, p.Diets, p.Sponsored); err != nil {
				return err
			}
		}
		for _, a := range demo.Ads {
			if err := a.Check(); err != nil {
				return fmt.Errorf("%s: %w", a.Headline, err)
			}
			if _, err := insertAd(ctx, tx, a); err != nil {
				return err
			}
		}
		return nil
	})
}

// ---- Accounts ----

func (s *Store) CreateUser(ctx context.Context, email, passwordHash string) (User, error) {
	u := User{Email: email}
	err := s.db.QueryRow(ctx,
		`INSERT INTO users (email, password_hash) VALUES ($1, $2) RETURNING id`,
		email, passwordHash).Scan(&u.ID)
	if violates(err, "users_email_key") {
		return u, ErrEmailTaken
	}
	return u, err
}

func (s *Store) UserByEmail(ctx context.Context, email string) (User, error) {
	var u User
	err := s.db.QueryRow(ctx,
		`SELECT id, email, password_hash, is_staff FROM users WHERE email = $1`, email).
		Scan(&u.ID, &u.Email, &u.PasswordHash, &u.IsStaff)
	return u, notFound(err)
}

func (s *Store) MakeStaff(ctx context.Context, email string) error {
	return changed(s.db.Exec(ctx, `UPDATE users SET is_staff = true WHERE email = $1`, email))
}

func (s *Store) CreateSession(ctx context.Context, userID, token string, ttl time.Duration) error {
	// Signing in is a convenient moment to clear out this user's old sessions.
	_, err := s.db.Exec(ctx, `
		WITH old AS (DELETE FROM sessions WHERE user_id = $2 AND expires_at <= $4)
		INSERT INTO sessions (token_hash, user_id, expires_at) VALUES ($1, $2, $3)`,
		hash(token), userID, s.now().Add(ttl), s.now())
	return err
}

func (s *Store) UserBySession(ctx context.Context, token string) (User, error) {
	var u User
	err := s.db.QueryRow(ctx, `
		SELECT u.id, u.email, u.is_staff
		FROM sessions s JOIN users u ON u.id = s.user_id
		WHERE s.token_hash = $1 AND s.expires_at > $2`, hash(token), s.now()).
		Scan(&u.ID, &u.Email, &u.IsStaff)
	return u, notFound(err)
}

func (s *Store) DeleteSession(ctx context.Context, token string) error {
	_, err := s.db.Exec(ctx, `DELETE FROM sessions WHERE token_hash = $1`, hash(token))
	return err
}

func hash(token string) []byte {
	h := sha256.Sum256([]byte(token))
	return h[:]
}

// ---- Shops ----

// Queries using these take the current day as $1.
const (
	shopOpen    = `(s.status = 'approved' AND s.cert_expires >= $1::date AND coalesce(s.plan_until >= $1::date, false))`
	shopColumns = `s.id, s.name, s.tagline, s.location, s.contact_email, s.color, s.currency,
		s.cert_body, s.cert_number, s.cert_expires, s.status, s.plan, s.plan_until, ` + shopOpen + `,
		(SELECT coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'kind', d.kind, 'name', d.name,
			'details', d.details, 'feeMinor', d.fee_minor, 'freeOver', d.free_over, 'currency', d.currency)
			ORDER BY d.position), '[]')
		 FROM delivery_options d WHERE d.shop_id = s.id AND d.position < ` + deliveryLimit + `),
		ARRAY(SELECT m.method FROM payment_accounts m WHERE m.shop_id = s.id AND m.enabled ORDER BY m.method)`
	// Before choosing a plan, a vendor can set up as many as the top one has.
	deliveryLimit  = `coalesce((SELECT max_delivery FROM plans WHERE id = s.plan), (SELECT max(max_delivery) FROM plans))`
	productColumns = `p.id, p.shop_id, s.name, p.name, p.description, p.ingredients, p.category,
		p.price_minor, p.old_price_minor, p.currency, p.unit, p.art, p.color, p.diets, p.sponsored, p.status`
	// onSale is every product shoppers can see. A shop that moves to a smaller
	// plan keeps its oldest listings and promotions up to that plan's limits.
	onSale = `(
		SELECT p.id, p.shop_id, p.name, p.description, p.ingredients, p.category, p.price_minor,
		       p.old_price_minor, p.currency, p.unit, p.art, p.color, p.diets, p.status, p.created_at,
		       p.sponsored AND p.promoted <= l.max_promoted AS sponsored
		FROM (SELECT *, row_number() OVER w AS place, count(*) FILTER (WHERE sponsored) OVER w AS promoted
		      FROM products WHERE status = 'approved'
		      WINDOW w AS (PARTITION BY shop_id ORDER BY created_at, id)) p
		JOIN shops s ON s.id = p.shop_id JOIN plans l ON l.id = s.plan
		WHERE ` + shopOpen + ` AND p.place <= coalesce(l.max_products, p.place))`
)

func scanShop(row pgx.CollectableRow) (market.Shop, error) {
	var v market.Shop
	c := &v.Certificate
	var until *time.Time
	err := row.Scan(&v.ID, &v.Name, &v.Tagline, &v.Location, &v.Email, &v.Color, &v.Currency,
		&c.Body, &c.Number, &c.Expires.Time, &v.Status, &v.Plan, &until, &v.Open, &v.Delivery, &v.Payments)
	if until != nil {
		v.PlanUntil = &market.Date{Time: *until}
	}
	return v, err
}

func scanProduct(row pgx.CollectableRow) (market.Product, error) {
	var p market.Product
	err := row.Scan(&p.ID, &p.ShopID, &p.ShopName, &p.Name, &p.Description, &p.Ingredients, &p.Category,
		&p.PriceMinor, &p.OldPriceMinor, &p.Currency, &p.Unit, &p.Art, &p.Color, &p.Diets, &p.Sponsored, &p.Status)
	return p, err
}

type querier interface {
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
	Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error)
}

func list[T any](ctx context.Context, q querier, scan pgx.RowToFunc[T], sql string, args ...any) ([]T, error) {
	rows, err := q.Query(ctx, sql, args...)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, scan)
}

// Catalog returns everything shoppers can see, from one consistent snapshot.
func (s *Store) Catalog(ctx context.Context) (c market.Catalog, err error) {
	opts := pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly}
	err = pgx.BeginTxFunc(ctx, s.db, opts, func(tx pgx.Tx) error {
		today := s.Today()
		if c.Shops, err = list(ctx, tx, scanShop,
			`SELECT `+shopColumns+` FROM shops s WHERE `+shopOpen+` ORDER BY s.created_at, s.id`, today); err != nil {
			return err
		}
		for i := range c.Shops {
			c.Shops[i].Email, c.Shops[i].Plan, c.Shops[i].PlanUntil = "", nil, nil
		}
		if c.Products, err = list(ctx, tx, scanProduct,
			`SELECT `+productColumns+` FROM `+onSale+` p JOIN shops s ON s.id = p.shop_id
			 ORDER BY p.created_at, p.id`, today); err != nil {
			return err
		}
		if c.Plans, err = plans(ctx, tx); err != nil {
			return err
		}
		if c.AdPrices, err = adPrices(ctx, tx); err != nil {
			return err
		}
		c.Ads, err = list(ctx, tx, scanAd,
			`SELECT `+adColumns+` FROM ads a LEFT JOIN shops s ON s.id = a.shop_id
			 WHERE a.status = 'approved' AND a.paid_at IS NOT NULL AND (a.shop_id IS NULL OR `+shopOpen+`)
			   AND (a.starts_at IS NULL OR a.starts_at <= $2) AND (a.ends_at IS NULL OR a.ends_at > $2)
			 ORDER BY a.created_at, a.id`, today, s.now())
		return err
	})
	return c, err
}

func (s *Store) ShopOf(ctx context.Context, userID string) (market.Shop, error) {
	rows, err := s.db.Query(ctx,
		`SELECT `+shopColumns+` FROM shops s WHERE s.owner_id = $2`, s.Today(), userID)
	if err != nil {
		return market.Shop{}, err
	}
	v, err := pgx.CollectExactlyOneRow(rows, scanShop)
	return v, notFound(err)
}

// ApplyForShop sends a shop for review. An owner can apply again after being
// turned down, or to renew an expired certificate.
func (s *Store) ApplyForShop(ctx context.Context, userID string, v market.Shop) error {
	tag, err := s.db.Exec(ctx, `
		INSERT INTO shops AS s (owner_id, name, tagline, location, contact_email, color, currency,
		                        cert_body, cert_number, cert_expires)
		VALUES ($2, $3, $4, $5, $6, $7, $8, $9, $10, $11)
		ON CONFLICT (owner_id) DO UPDATE SET
			name = excluded.name, tagline = excluded.tagline, location = excluded.location,
			contact_email = excluded.contact_email, currency = excluded.currency,
			cert_body = excluded.cert_body, cert_number = excluded.cert_number,
			cert_expires = excluded.cert_expires,
			status = 'pending', reviewed_by = NULL, reviewed_at = NULL
		WHERE s.status = 'rejected' OR s.cert_expires < $1::date`,
		s.Today(), userID, v.Name, v.Tagline, v.Location, v.Email, v.Color, v.Currency,
		v.Certificate.Body, v.Certificate.Number, v.Certificate.Expires.Time)
	if violates(err, "shops_name") {
		return ErrNameTaken
	}
	if err == nil && tag.RowsAffected() == 0 {
		return ErrHasShop
	}
	return err
}

// SetCurrency changes the currency new listings start with. Existing products
// keep the currency they were priced in.
func (s *Store) SetCurrency(ctx context.Context, userID, currency string) error {
	return changed(s.db.Exec(ctx, `UPDATE shops SET currency = $2 WHERE owner_id = $1`, userID, currency))
}

func (s *Store) ProductsOf(ctx context.Context, userID string) ([]market.Product, error) {
	return list(ctx, s.db, scanProduct,
		`SELECT `+productColumns+` FROM products p JOIN shops s ON s.id = p.shop_id
		 WHERE s.owner_id = $1 ORDER BY p.created_at, p.id`, userID)
}

// AddProduct sends a listing for review, if the user's shop is open and its
// plan has room.
func (s *Store) AddProduct(ctx context.Context, userID string, p market.Product) error {
	return pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		// The lock stops two requests both taking the last place.
		var shopID, currency string
		var open, room bool
		err := tx.QueryRow(ctx, `SELECT s.id, s.currency, `+shopOpen+` FROM shops s WHERE s.owner_id = $2 FOR UPDATE`,
			s.Today(), userID).Scan(&shopID, &currency, &open)
		if err != nil && !errors.Is(err, pgx.ErrNoRows) {
			return err
		}
		if !open {
			return ErrShopClosed
		}
		if err := tx.QueryRow(ctx, `
			SELECT count(p.id) < coalesce(l.max_products, count(p.id) + 1)
			FROM shops s JOIN plans l ON l.id = s.plan
			LEFT JOIN products p ON p.shop_id = s.id AND p.status <> 'rejected'
			WHERE s.id = $1 GROUP BY l.id`, shopID).Scan(&room); err != nil {
			return err
		}
		if !room {
			return ErrPlanLimit
		}
		if p.Currency == "" {
			p.Currency = currency
		}
		_, err = tx.Exec(ctx, `
			INSERT INTO products (shop_id, name, description, ingredients, category, price_minor,
			                      old_price_minor, currency, unit, art, color, diets)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12)`,
			shopID, p.Name, p.Description, p.Ingredients, p.Category, p.PriceMinor,
			p.OldPriceMinor, p.Currency, p.Unit, p.Art, p.Color, p.Diets)
		return err
	})
}

// Promote switches a product's promotion on or off.
func (s *Store) Promote(ctx context.Context, userID, productID string, on bool) error {
	return pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		var shopID string
		if err := tx.QueryRow(ctx, `SELECT id FROM shops WHERE owner_id = $1 FOR UPDATE`, userID).Scan(&shopID); err != nil {
			return notFound(err)
		}
		if on {
			var room bool
			if err := tx.QueryRow(ctx, `
				SELECT coalesce((SELECT max_promoted FROM plans l JOIN shops s ON s.plan = l.id WHERE s.id = $1), 0) >
				       (SELECT count(*) FROM products WHERE shop_id = $1 AND sponsored AND status <> 'rejected' AND id <> $2)`,
				shopID, productID).Scan(&room); err != nil {
				return err
			}
			if !room {
				return ErrPlanLimit
			}
		}
		return changed(tx.Exec(ctx, `UPDATE products SET sponsored = $3 WHERE id = $2 AND shop_id = $1`, shopID, productID, on))
	})
}

func (s *Store) RemoveProduct(ctx context.Context, userID, productID string) error {
	return changed(s.db.Exec(ctx, `
		DELETE FROM products p USING shops s
		WHERE p.id = $2 AND s.id = p.shop_id AND s.owner_id = $1`, userID, productID))
}

// ---- Review ----

// Queue is the work waiting for staff.
type Queue struct {
	Shops    []market.Shop    `json:"shops"`
	Products []market.Product `json:"products"`
	Ads      []market.Ad      `json:"ads"`
	// Approved, but not paid for yet.
	UnpaidShops []market.Shop `json:"unpaidShops"`
	UnpaidAds   []market.Ad   `json:"unpaidAds"`
}

func (s *Store) Queue(ctx context.Context) (q Queue, err error) {
	today := s.Today()
	if q.Shops, err = list(ctx, s.db, scanShop,
		`SELECT `+shopColumns+` FROM shops s WHERE s.status = 'pending' ORDER BY s.created_at`, today); err != nil {
		return q, err
	}
	if q.Products, err = list(ctx, s.db, scanProduct,
		`SELECT `+productColumns+` FROM products p JOIN shops s ON s.id = p.shop_id
		 WHERE p.status = 'pending' ORDER BY p.created_at`); err != nil {
		return q, err
	}
	if q.Ads, err = list(ctx, s.db, scanAd,
		`SELECT `+adColumns+` FROM ads a WHERE a.status = 'pending' ORDER BY a.created_at`); err != nil {
		return q, err
	}
	if q.UnpaidShops, err = list(ctx, s.db, scanShop,
		`SELECT `+shopColumns+` FROM shops s WHERE s.status = 'approved'
		 AND coalesce(s.plan_until < $1::date, true) ORDER BY s.created_at`, today); err != nil {
		return q, err
	}
	q.UnpaidAds, err = list(ctx, s.db, scanAd,
		`SELECT `+adColumns+` FROM ads a WHERE a.status = 'approved' AND a.paid_at IS NULL ORDER BY a.created_at`)
	return q, err
}

func decision(approve bool) string {
	if approve {
		return "approved"
	}
	return "rejected"
}

// ReviewShop records a decision. It returns ErrNotFound if the shop isn't
// waiting for one, for example because a colleague got there first.
func (s *Store) ReviewShop(ctx context.Context, staffID, id string, approve bool) error {
	return changed(s.db.Exec(ctx, `
		UPDATE shops SET status = $3, reviewed_by = $1, reviewed_at = now()
		WHERE id = $2 AND status = 'pending'`, staffID, id, decision(approve)))
}

func (s *Store) ReviewProduct(ctx context.Context, staffID, id string, approve bool) error {
	return changed(s.db.Exec(ctx, `
		UPDATE products SET status = $3, reviewed_by = $1, reviewed_at = now()
		WHERE id = $2 AND status = 'pending'`, staffID, id, decision(approve)))
}

// ---- Ads ----

const adColumns = `a.id, a.placement, a.advertiser, a.headline, a.body, a.cta, a.background, a.art,
	a.shop_id, a.category, a.url, a.starts_at, a.ends_at, a.status, a.weeks, a.price_minor, a.paid_at IS NOT NULL`

func scanAd(row pgx.CollectableRow) (market.Ad, error) {
	var a market.Ad
	err := row.Scan(&a.ID, &a.Placement, &a.Advertiser, &a.Headline, &a.Body, &a.CTA, &a.Background, &a.Art,
		&a.ShopID, &a.Category, &a.URL, &a.StartsAt, &a.EndsAt, &a.Status, &a.Weeks, &a.PriceMinor, &a.Paid)
	return a, err
}

// insertAd adds an ad that staff arranged, so it needs no review or payment.
func insertAd(ctx context.Context, q querier, a market.Ad) (id string, err error) {
	err = q.QueryRow(ctx, `
		INSERT INTO ads (placement, advertiser, headline, body, cta, background, art,
		                 shop_id, category, url, starts_at, ends_at, paid_at)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, now()) RETURNING id`,
		a.Placement, a.Advertiser, a.Headline, a.Body, a.CTA, a.Background, a.Art,
		a.ShopID, a.Category, a.URL, a.StartsAt, a.EndsAt).Scan(&id)
	if violates(err, "ads_shop_id_fkey") {
		return "", market.Problem("That shop does not exist.")
	}
	return id, err
}

func (s *Store) AddAd(ctx context.Context, a market.Ad) (string, error) {
	return insertAd(ctx, s.db, a)
}

// Ads lists every ad, including ones that have ended or not started.
func (s *Store) Ads(ctx context.Context) ([]market.Ad, error) {
	return list(ctx, s.db, scanAd, `SELECT `+adColumns+` FROM ads a ORDER BY a.created_at, a.id`)
}

func (s *Store) RemoveAd(ctx context.Context, id string) error {
	return changed(s.db.Exec(ctx, `DELETE FROM ads WHERE id = $1`, id))
}

// ---- Helpers ----

func notFound(err error) error {
	if errors.Is(err, pgx.ErrNoRows) {
		return ErrNotFound
	}
	return err
}

func changed(tag pgconn.CommandTag, err error) error {
	if err == nil && tag.RowsAffected() == 0 {
		return ErrNotFound
	}
	return err
}

func violates(err error, constraint string) bool {
	var pg *pgconn.PgError
	return errors.As(err, &pg) && pg.ConstraintName == constraint
}
