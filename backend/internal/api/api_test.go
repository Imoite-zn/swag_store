package api

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/imoite-zn/swag_store/backend/internal/market"
	"github.com/imoite-zn/swag_store/backend/internal/store"
)

type fixture struct {
	t     *testing.T
	store *store.Store
	http  *httptest.Server
	api   *Server
	banks *banks
	now   time.Time
}

// setup gives each test its own empty schema in the TEST_DATABASE_URL database.
func setup(t *testing.T) *fixture {
	t.Helper()
	t.Parallel()
	base := os.Getenv("TEST_DATABASE_URL")
	if base == "" {
		t.Skip("set TEST_DATABASE_URL to run the API tests")
	}
	ctx := context.Background()
	admin, err := pgx.Connect(ctx, base)
	if err != nil {
		t.Fatal(err)
	}
	schema := "test_" + strings.ToLower(rand.Text())
	if _, err := admin.Exec(ctx, "CREATE SCHEMA "+schema); err != nil {
		t.Fatal(err)
	}
	u, err := url.Parse(base)
	if err != nil {
		t.Fatal(err)
	}
	q := u.Query()
	q.Set("search_path", schema)
	u.RawQuery = q.Encode()
	st, err := store.Open(ctx, u.String(), time.UTC)
	if err != nil {
		t.Fatal(err)
	}
	f := &fixture{t: t, store: st, now: time.Date(2030, 6, 15, 12, 0, 0, 0, time.UTC)}
	st.SetClock(func() time.Time { return f.now })
	for range 2 { // running migrations twice must be harmless
		if err := st.Migrate(ctx); err != nil {
			t.Fatal(err)
		}
	}
	f.banks = newBanks(t)
	f.api = New(st, f.banks.options())
	f.http = httptest.NewServer(f.api)
	t.Cleanup(func() {
		f.http.Close()
		st.Close()
		admin.Exec(ctx, "DROP SCHEMA "+schema+" CASCADE")
		admin.Close(ctx)
	})
	return f
}

// call sends a request, checks the status, and returns the reply's text.
func (f *fixture) call(want int, method, path, token string, body any) string {
	f.t.Helper()
	raw, _ := json.Marshal(body)
	req, _ := http.NewRequest(method, f.http.URL+path, bytes.NewReader(raw))
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		f.t.Fatal(err)
	}
	defer res.Body.Close()
	var out bytes.Buffer
	out.ReadFrom(res.Body)
	if res.StatusCode != want {
		f.t.Fatalf("%s %s: got %d, want %d: %s", method, path, res.StatusCode, want, out.String())
	}
	return out.String()
}

func parse[T any](t *testing.T, text string) (v T) {
	t.Helper()
	if err := json.Unmarshal([]byte(text), &v); err != nil {
		t.Fatalf("%v in %s", err, text)
	}
	return v
}

func (f *fixture) signUp(email string) string {
	f.t.Helper()
	out := f.call(201, "POST", "/v1/auth/register", "", credentials{email, "correct horse"})
	return parse[map[string]string](f.t, out)["token"]
}

func (f *fixture) staff() string {
	f.t.Helper()
	token := f.signUp("staff@example.com")
	if err := f.store.MakeStaff(context.Background(), "staff@example.com"); err != nil {
		f.t.Fatal(err)
	}
	return token
}

func (f *fixture) catalog() market.Catalog {
	f.t.Helper()
	return parse[market.Catalog](f.t, f.call(200, "GET", "/v1/catalog", "", nil))
}

func (f *fixture) me(token string) account {
	f.t.Helper()
	return parse[account](f.t, f.call(200, "GET", "/v1/me", token, nil))
}

type fields = map[string]any

func with(base fields, changes fields) fields {
	out := fields{}
	for k, v := range base {
		out[k] = v
	}
	for k, v := range changes {
		out[k] = v
	}
	return out
}

var (
	shopForm = fields{"name": "Bean Co", "tagline": "Beans", "location": "Nakuru", "email": "bean@example.com",
		"certificate": fields{"body": "Kilimohai", "number": "ABC-12345", "expires": "2030-06-20"}}
	productForm = fields{"name": "Black beans", "description": "Dry beans", "ingredients": "Organic beans",
		"category": "pantry", "priceMinor": 35000, "unit": "1 kg", "art": "pouch", "color": "#5D9B3A", "diets": []string{"vegan"}}
)

// openShop signs up a vendor, has their shop approved and records a year's
// stall fee.
func (f *fixture) openShop(staff, email, name string) string {
	f.t.Helper()
	token := f.signUp(email)
	f.call(204, "PUT", "/v1/shop", token, with(shopForm, fields{"name": name}))
	id := f.me(token).Shop.ID
	f.call(204, "POST", "/v1/review/shops/"+id, staff, fields{"approve": true})
	f.payStall(staff, id, "growth")
	return token
}

func (f *fixture) payStall(staff, shopID, plan string) {
	f.t.Helper()
	f.call(204, "POST", "/v1/review/payments", staff, fields{"shopId": shopID, "plan": plan, "reference": "BANK-1"})
}

func TestSellingNeedsBothApprovals(t *testing.T) {
	f := setup(t)
	staff, vendor := f.staff(), f.signUp("Vendor@Example.com")

	f.call(204, "PUT", "/v1/shop", vendor, shopForm)
	shop := f.me(vendor).Shop
	if shop.Status != "pending" || shop.Open || shop.Currency != "KES" {
		t.Fatalf("new shop: %+v", shop)
	}
	f.call(409, "POST", "/v1/shop/products", vendor, productForm)
	f.call(409, "PUT", "/v1/shop", vendor, with(shopForm, fields{"name": "Second"}))

	f.call(204, "POST", "/v1/review/shops/"+shop.ID, staff, fields{"approve": true})
	f.call(409, "POST", "/v1/review/shops/"+shop.ID, staff, fields{"approve": false}) // already decided
	f.call(409, "POST", "/v1/shop/products", vendor, productForm)                     // no stall fee yet
	f.payStall(staff, shop.ID, "starter")
	// Fields a vendor must not control are ignored.
	f.call(204, "POST", "/v1/shop/products", vendor, with(productForm, fields{"status": "approved", "sponsored": true}))
	if n := len(f.catalog().Products); n != 0 {
		t.Fatalf("%d products on sale before review", n)
	}
	queue := parse[struct{ Products []market.Product }](t, f.call(200, "GET", "/v1/review", staff, nil))
	f.call(204, "POST", "/v1/review/products/"+queue.Products[0].ID, staff, fields{"approve": true})

	c := f.catalog()
	if len(c.Products) != 1 || c.Products[0].Currency != "KES" || c.Products[0].Sponsored || c.Products[0].ShopName != "Bean Co" {
		t.Fatalf("catalog: %+v", c.Products)
	}
	if strings.Contains(f.call(200, "GET", "/v1/catalog", "", nil), "bean@example.com") {
		t.Error("the public catalog shows the vendor's email")
	}
}

func TestCurrency(t *testing.T) {
	f := setup(t)
	vendor := f.openShop(f.staff(), "v@example.com", "Bean Co")
	f.call(204, "POST", "/v1/shop/products", vendor, productForm)
	f.call(204, "PATCH", "/v1/shop", vendor, fields{"currency": "USD"})
	f.call(204, "POST", "/v1/shop/products", vendor, productForm)
	f.call(204, "POST", "/v1/shop/products", vendor, with(productForm, fields{"currency": "UGX"}))
	f.call(422, "PATCH", "/v1/shop", vendor, fields{"currency": "XXX"})
	f.call(422, "POST", "/v1/shop/products", vendor, with(productForm, fields{"currency": "XXX"}))
	var got []string
	for _, p := range f.me(vendor).Products {
		got = append(got, p.Currency)
	}
	if strings.Join(got, " ") != "KES USD UGX" {
		t.Errorf("currencies: %v", got)
	}
}

func TestRefusesBadInput(t *testing.T) {
	f := setup(t)
	vendor := f.openShop(f.staff(), "v@example.com", "Bean Co")
	for _, bad := range []fields{
		{"ingredients": "Beans, Sodium Benzoate"}, {"ingredients": " "}, {"name": ""}, {"priceMinor": 0},
		{"priceMinor": -5}, {"category": "shoes"}, {"art": "shoe"}, {"color": "red"}, {"diets": []string{"keto"}},
		{"name": strings.Repeat("x", 81)}, {"oldPriceMinor": 1}, {"name": "nul\x00byte"},
	} {
		f.call(422, "POST", "/v1/shop/products", vendor, with(productForm, bad))
	}
	f.call(400, "POST", "/v1/shop/products", vendor, with(productForm, fields{"priceMinor": 1.5}))
	f.call(413, "POST", "/v1/shop/products", vendor, with(productForm, fields{"name": strings.Repeat("x", maxBody)}))
	if n := len(f.me(vendor).Products); n != 0 {
		t.Errorf("%d bad products saved", n)
	}

	other := f.signUp("o@example.com")
	expired := fields{"body": "Kilimohai", "number": "ABC-12345", "expires": "2030-06-14"}
	f.call(422, "PUT", "/v1/shop", other, with(shopForm, fields{"name": "Other", "certificate": expired}))
	f.call(409, "PUT", "/v1/shop", other, with(shopForm, fields{"name": "bean co"}))
	lastDay := fields{"body": "Kilimohai", "number": "ABC-12345", "expires": "2030-06-15"}
	f.call(204, "PUT", "/v1/shop", other, with(shopForm, fields{"name": "Other", "certificate": lastDay}))
}

func TestPermissions(t *testing.T) {
	f := setup(t)
	staff := f.staff()
	vendor := f.openShop(staff, "v@example.com", "Bean Co")
	rival := f.openShop(staff, "r@example.com", "Rival")
	f.call(204, "POST", "/v1/shop/products", vendor, productForm)
	id := f.me(vendor).Products[0].ID

	f.call(404, "DELETE", "/v1/shop/products/"+id, rival, nil)
	f.call(404, "DELETE", "/v1/shop/products/not-a-uuid", vendor, nil)
	for _, path := range []string{"/v1/review", "/v1/ads"} {
		f.call(401, "GET", path, "", nil)
		f.call(403, "GET", path, vendor, nil)
	}
	f.call(403, "POST", "/v1/review/products/"+id, vendor, fields{"approve": true})
	f.call(422, "POST", "/v1/review/products/"+id, staff, fields{})
	f.call(204, "DELETE", "/v1/shop/products/"+id, vendor, nil)
	f.call(404, "GET", "/v1/nothing", "", nil)
}

func TestSessions(t *testing.T) {
	f := setup(t)
	token := f.signUp("a@example.com")
	f.call(409, "POST", "/v1/auth/register", "", credentials{"A@example.com", "another password"})
	f.call(422, "POST", "/v1/auth/register", "", credentials{"b@example.com", "short"})
	f.call(401, "GET", "/v1/me", "made-up", nil)

	f.call(200, "POST", "/v1/auth/login", "", credentials{"A@Example.com ", "correct horse"})
	f.call(204, "POST", "/v1/auth/logout", token, nil)
	f.call(401, "GET", "/v1/me", token, nil)

	out := f.call(200, "POST", "/v1/auth/login", "", credentials{"a@example.com", "correct horse"})
	token = parse[map[string]string](t, out)["token"]
	f.now = f.now.Add(sessionLength + time.Second)
	f.call(401, "GET", "/v1/me", token, nil)

	unknown := f.call(401, "POST", "/v1/auth/login", "", credentials{"nobody@example.com", "correct horse"})
	for range 10 {
		if got := f.call(401, "POST", "/v1/auth/login", "", credentials{"a@example.com", "wrong"}); got != unknown {
			t.Fatal("the reply reveals which emails have accounts")
		}
	}
	f.call(429, "POST", "/v1/auth/login", "", credentials{"a@example.com", "correct horse"})
}

func TestExpiryHidesAShopUntilItsRenewed(t *testing.T) {
	f := setup(t)
	staff := f.staff()
	vendor := f.openShop(staff, "v@example.com", "Bean Co")
	f.call(204, "POST", "/v1/shop/products", vendor, productForm)
	me := f.me(vendor)
	f.call(204, "POST", "/v1/review/products/"+me.Products[0].ID, staff, fields{"approve": true})
	f.call(201, "POST", "/v1/ads", staff, adForm(fields{"shopId": me.Shop.ID}))

	f.now = time.Date(2030, 6, 20, 23, 0, 0, 0, time.UTC) // last valid day
	if c := f.catalog(); len(c.Shops) != 1 || len(c.Products) != 1 || len(c.Ads) != 1 {
		t.Fatalf("hidden too early: %+v", c)
	}
	f.now = f.now.Add(2 * time.Hour)
	if c := f.catalog(); len(c.Shops)+len(c.Products)+len(c.Ads) != 0 {
		t.Fatalf("still on sale after expiry: %+v", c)
	}
	f.call(409, "POST", "/v1/shop/products", vendor, productForm)

	renewed := fields{"body": "Kilimohai", "number": "ABC-67890", "expires": "2031-06-20"}
	f.call(204, "PUT", "/v1/shop", vendor, with(shopForm, fields{"certificate": renewed}))
	if len(f.catalog().Shops) != 0 {
		t.Fatal("a renewal must be reviewed first")
	}
	f.call(204, "POST", "/v1/review/shops/"+me.Shop.ID, staff, fields{"approve": true})
	if c := f.catalog(); len(c.Shops) != 1 || len(c.Products) != 1 {
		t.Fatalf("not back on sale: %+v", c)
	}
}

func TestRejectedShopCanApplyAgain(t *testing.T) {
	f := setup(t)
	staff, vendor := f.staff(), f.signUp("v@example.com")
	f.call(204, "PUT", "/v1/shop", vendor, shopForm)
	f.call(204, "POST", "/v1/review/shops/"+f.me(vendor).Shop.ID, staff, fields{"approve": false})
	f.call(204, "PUT", "/v1/shop", vendor, shopForm)
	if got := f.me(vendor).Shop.Status; got != "pending" {
		t.Errorf("status %q", got)
	}
}

func adForm(changes fields) fields {
	return with(fields{"placement": "hero", "advertiser": "Bean Co", "headline": "Beans", "body": "Good beans",
		"cta": "Shop", "background": "#0B5D3B", "art": []fields{{"kind": "pouch", "color": "#5D9B3A"}}}, changes)
}

func TestAdsRunBetweenTheirDates(t *testing.T) {
	f := setup(t)
	staff := f.staff()
	f.call(422, "POST", "/v1/ads", staff, adForm(nil))                      // links nowhere
	f.call(422, "POST", "/v1/ads", staff, adForm(fields{"shopId": "nope"})) // not an id
	f.call(422, "POST", "/v1/ads", staff, adForm(fields{"shopId": "00000000-0000-0000-0000-000000000000"}))
	out := f.call(201, "POST", "/v1/ads", staff, adForm(fields{"category": "pantry",
		"startsAt": "2030-07-01T00:00:00Z", "endsAt": "2030-07-08T00:00:00Z"}))
	for day, want := range map[int]int{-1: 0, 1: 1, 8: 0} {
		f.now = time.Date(2030, 7, day, 0, 0, 0, 0, time.UTC)
		if got := len(f.catalog().Ads); got != want {
			t.Errorf("July %d: %d ads, want %d", day, got, want)
		}
	}
	f.now = time.Date(2030, 7, 2, 0, 0, 0, 0, time.UTC)
	f.call(204, "DELETE", "/v1/ads/"+parse[map[string]string](t, out)["id"], staff, nil)
	if len(f.catalog().Ads) != 0 {
		t.Error("removed ad still runs")
	}
}

func TestSeed(t *testing.T) {
	f := setup(t)
	if err := f.store.Seed(context.Background()); err != nil {
		t.Fatal(err)
	}
	if c := f.catalog(); len(c.Shops) != 5 || len(c.Products) != 20 || len(c.Ads) != 6 {
		t.Errorf("%d shops, %d products, %d ads", len(c.Shops), len(c.Products), len(c.Ads))
	}
	if f.store.Seed(context.Background()) == nil {
		t.Error("seeding twice should be refused")
	}
}
