package api

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/imoite-zn/swag_store/backend/internal/market"
	"github.com/imoite-zn/swag_store/backend/internal/pay"
	"github.com/imoite-zn/swag_store/backend/internal/store"
)

// banks stands in for Safaricom and Pesapal.
type banks struct {
	t       *testing.T
	mu      sync.Mutex
	server  *httptest.Server
	push    fields // the last STK push
	pushKey string // the consumer key it was made with
	order   fields // the last Pesapal order
	query   string // what an STK query answers
	status  fields // what Pesapal says about a payment
	down    bool
}

func newBanks(t *testing.T) *banks {
	b := &banks{t: t, query: `{"errorCode":"500.001.1001","errorMessage":"The transaction is being processed"}`,
		status: fields{"status_code": 0}}
	b.server = httptest.NewServer(b)
	t.Cleanup(b.server.Close)
	return b
}

func (b *banks) options() Options {
	vault, err := pay.NewVault(base64.StdEncoding.EncodeToString(make([]byte, 32)))
	if err != nil {
		b.t.Fatal(err)
	}
	return Options{AllowedOrigins: []string{"*"}, Vault: vault,
		Payments: pay.New(pay.Config{PublicURL: "https://api.example.com", MPesaURL: b.server.URL + "/m", PesapalURL: b.server.URL + "/p"}),
		MPesa:    &pay.MPesaKeys{ShortCode: "600000", ConsumerKey: "mezens", ConsumerSecret: "s", Passkey: "pk"},
		Pesapal:  &pay.PesapalKeys{ConsumerKey: "mezens", ConsumerSecret: "s"}}
}

func (b *banks) set(change func()) { b.mu.Lock(); change(); b.mu.Unlock() }

func (b *banks) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	b.mu.Lock()
	defer b.mu.Unlock()
	raw, _ := io.ReadAll(r.Body)
	var body fields
	json.Unmarshal(raw, &body)
	bearer, _ := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer token-")
	if b.down && !strings.Contains(r.URL.Path, "generate") {
		w.WriteHeader(500)
		return
	}
	answer := func(v any) { json.NewEncoder(w).Encode(v) }
	switch r.URL.Path {
	case "/m/oauth/v1/generate":
		key, _, _ := r.BasicAuth()
		if key == "bad" {
			w.WriteHeader(400)
			return
		}
		answer(fields{"access_token": "token-" + key})
	case "/m/mpesa/stkpush/v1/processrequest":
		b.push, b.pushKey = body, bearer
		answer(fields{"ResponseCode": "0", "CheckoutRequestID": "ws_1"})
	case "/m/mpesa/stkpushquery/v1/query":
		if strings.Contains(b.query, "errorCode") {
			w.WriteHeader(500)
		}
		io.WriteString(w, b.query)
	case "/p/api/Auth/RequestToken":
		if body["consumer_key"] == "bad" {
			answer(fields{"token": nil, "error": fields{"code": "invalid_consumer_key_or_secret_provided"}})
			return
		}
		answer(fields{"token": "token-" + body["consumer_key"].(string), "error": nil})
	case "/p/api/URLSetup/RegisterIPN":
		answer(fields{"ipn_id": "ipn-" + bearer})
	case "/p/api/Transactions/SubmitOrderRequest":
		b.order = body
		answer(fields{"order_tracking_id": "track-1", "redirect_url": "https://pay.example.com/x"})
	case "/p/api/Transactions/GetTransactionStatus":
		answer(b.status)
	default:
		b.t.Errorf("unexpected call to %s", r.URL.Path)
	}
}

// answerPhone sends the callback Safaricom makes after a push.
func (f *fixture) answerPhone(want, code int, amount float64) {
	f.t.Helper()
	f.banks.mu.Lock()
	path := strings.TrimPrefix(f.banks.push["CallBackURL"].(string), "https://api.example.com")
	f.banks.mu.Unlock()
	cb := fields{"CheckoutRequestID": "ws_1", "ResultCode": code}
	if code == 0 {
		cb["CallbackMetadata"] = fields{"Item": []fields{{"Name": "Amount", "Value": amount},
			{"Name": "MpesaReceiptNumber", "Value": "SJK4XYZ"}, {"Name": "PhoneNumber", "Value": 254712345678}}}
	}
	f.call(want, "POST", path, "", fields{"Body": fields{"stkCallback": cb}})
}

var (
	mpesaForm = fields{"shortCode": "123456", "till": "654321", "consumerKey": "vendor-mpesa", "consumerSecret": "top-secret", "passkey": "pass-secret"}
	riderForm = fields{"kind": "rider", "name": "Rider", "details": "Nairobi", "feeMinor": 30000, "freeOver": 200000}
	pickup    = fields{"kind": "pickup", "name": "Collect", "details": "From the farm", "feeMinor": 0}
)

// sellingShop is an open shop with one product at KES 350, both ways to pay and
// two ways to deliver.
func (f *fixture) sellingShop(staff, email, name string) (token string, shop market.Shop, productID string) {
	f.t.Helper()
	token = f.openShop(staff, email, name)
	f.call(204, "POST", "/v1/shop/products", token, productForm)
	productID = f.me(token).Products[0].ID
	f.call(204, "POST", "/v1/review/products/"+productID, staff, fields{"approve": true})
	f.call(204, "PUT", "/v1/shop/payments/mpesa", token, mpesaForm)
	f.call(204, "PUT", "/v1/shop/payments/pesapal", token, fields{"consumerKey": "vendor-pesapal", "consumerSecret": "top-secret"})
	f.call(204, "PUT", "/v1/shop/delivery", token, fields{"options": []fields{riderForm, pickup}})
	return token, *f.me(token).Shop, productID
}

func orderForm(shop market.Shop, productID string, quantity int, total int64) fields {
	return fields{"shopId": shop.ID, "items": []fields{{"productId": productID, "quantity": quantity}},
		"deliveryId": shop.Delivery[0].ID, "name": "Ann Wanjiru", "phone": "0712 345 678", "email": "ann@example.com",
		"address": "Kilimani", "totalMinor": total}
}

func TestCheckoutWithMPesa(t *testing.T) {
	f := setup(t)
	staff := f.staff()
	vendor, shop, product := f.sellingShop(staff, "v@example.com", "Bean Co")

	// The server sets the prices: 2 x 350, and 300 for the rider.
	f.call(409, "POST", "/v1/orders", "", orderForm(shop, product, 2, 70000))
	o := parse[market.Order](t, f.call(201, "POST", "/v1/orders", "", orderForm(shop, product, 2, 100000)))
	if o.TotalMinor != 100000 || o.DeliveryMinor != 30000 || o.Status != "unpaid" || o.Items[0].Name != "Black beans" {
		t.Fatalf("order: %+v", o)
	}
	if out := f.call(200, "GET", "/v1/shop/orders", vendor, nil); strings.Contains(out, "Ann") {
		t.Error("the vendor sees an order nobody paid for")
	}

	f.call(422, "POST", "/v1/orders/"+o.ID+"/pay", "", fields{"method": "mpesa", "phone": "+1 555 0100 000"})
	p := parse[market.Payment](t, f.call(201, "POST", "/v1/orders/"+o.ID+"/pay", "", fields{"method": "mpesa", "phone": "0712 345 678"}))
	f.call(409, "POST", "/v1/orders/"+o.ID+"/pay", "", fields{"method": "mpesa", "phone": "0712 345 678"}) // one is waiting
	push := f.banks.push
	if f.banks.pushKey != "vendor-mpesa" || push["PartyB"] != "654321" || push["BusinessShortCode"] != "123456" ||
		push["TransactionType"] != "CustomerBuyGoodsOnline" || push["Amount"] != 1000.0 || push["PhoneNumber"] != "254712345678" {
		t.Fatalf("the money would not reach the vendor's till: %v with %s", push, f.banks.pushKey)
	}
	status := func() string {
		return parse[market.Payment](t, f.call(200, "GET", "/v1/payments/"+p.ID, "", nil)).Status
	}
	f.now = f.now.Add(5 * time.Second)
	if got := status(); got != "pending" {
		t.Fatalf("status %q before the PIN", got)
	}
	f.answerPhone(422, 0, 1) // the wrong amount
	if got := status(); got != "pending" {
		t.Fatalf("status %q after a callback for the wrong amount", got)
	}
	f.answerPhone(200, 0, 1000)
	f.answerPhone(200, 0, 1000) // sent twice
	if got := status(); got != "paid" {
		t.Fatalf("status %q", got)
	}
	o = parse[market.Order](t, f.call(200, "GET", "/v1/orders/"+o.ID, "", nil))
	if o.Status != "paid" || len(o.Payments) != 1 || o.Payments[0].Receipt != "SJK4XYZ" {
		t.Fatalf("order: %+v", o)
	}
	f.call(409, "POST", "/v1/orders/"+o.ID+"/pay", "", fields{"method": "mpesa", "phone": "0712 345 678"})

	rival := f.openShop(staff, "r@example.com", "Rival")
	f.call(409, "POST", "/v1/shop/orders/"+o.ID, rival, fields{"status": "sent"})
	f.call(204, "POST", "/v1/shop/orders/"+o.ID, vendor, fields{"status": "sent"})
	f.call(409, "POST", "/v1/shop/orders/"+o.ID, vendor, fields{"status": "sent"})
	f.call(204, "POST", "/v1/shop/orders/"+o.ID, vendor, fields{"status": "done"})
	f.call(422, "POST", "/v1/shop/orders/"+o.ID, vendor, fields{"status": "paid"})
}

func TestAPaymentWithoutACallbackIsFollowedUp(t *testing.T) {
	f := setup(t)
	_, shop, product := f.sellingShop(f.staff(), "v@example.com", "Bean Co")
	o := parse[market.Order](t, f.call(201, "POST", "/v1/orders", "", orderForm(shop, product, 2, 100000)))
	pay := func() market.Payment {
		return parse[market.Payment](t, f.call(201, "POST", "/v1/orders/"+o.ID+"/pay", "", fields{"method": "mpesa", "phone": "0712345678"}))
	}
	first := pay()
	f.banks.set(func() { f.banks.query = `{"ResultCode":"1032","ResultDesc":"Request cancelled by user"}` })
	f.now = f.now.Add(5 * time.Second)
	got := parse[market.Payment](t, f.call(200, "GET", "/v1/payments/"+first.ID, "", nil))
	if got.Status != "failed" || !strings.Contains(got.Message, "cancelled") {
		t.Fatalf("payment: %+v", got)
	}
	// The customer tries again, pays, and closes the app.
	pay()
	f.banks.set(func() { f.banks.query = `{"ResultCode":"0"}` })
	f.now = f.now.Add(2 * time.Minute)
	f.api.CheckPayments(context.Background())
	if o = parse[market.Order](t, f.call(200, "GET", "/v1/orders/"+o.ID, "", nil)); o.Status != "paid" {
		t.Fatalf("order: %+v", o)
	}
	f.answerPhone(200, 0, 1000) // the callback turns up late with the receipt
	if o = parse[market.Order](t, f.call(200, "GET", "/v1/orders/"+o.ID, "", nil)); o.Payments[0].Receipt != "SJK4XYZ" {
		t.Errorf("receipt: %+v", o.Payments)
	}
}

func TestCheckoutWithPesapal(t *testing.T) {
	f := setup(t)
	_, shop, product := f.sellingShop(f.staff(), "v@example.com", "Bean Co")
	// 6 x 350 is over 2,000, so the rider is free.
	o := parse[market.Order](t, f.call(201, "POST", "/v1/orders", "", orderForm(shop, product, 6, 210000)))
	f.banks.set(func() { f.banks.down = true })
	f.call(502, "POST", "/v1/orders/"+o.ID+"/pay", "", fields{"method": "pesapal"})
	f.banks.set(func() { f.banks.down = false })
	p := parse[market.Payment](t, f.call(201, "POST", "/v1/orders/"+o.ID+"/pay", "", fields{"method": "pesapal"}))
	sent := f.banks.order
	if p.RedirectURL != "https://pay.example.com/x" || sent["amount"] != 2100.0 || sent["currency"] != "KES" ||
		sent["notification_id"] != "ipn-vendor-pesapal" || sent["id"] != p.ID {
		t.Fatalf("payment %+v from order %v", p, sent)
	}
	notify := func() {
		f.now = f.now.Add(5 * time.Second)
		f.call(200, "POST", "/v1/callbacks/pesapal", "", fields{"OrderNotificationType": "IPNCHANGE",
			"OrderTrackingId": "track-1", "OrderMerchantReference": p.ID})
	}
	status := func() string {
		return parse[market.Order](t, f.call(200, "GET", "/v1/orders/"+o.ID, "", nil)).Status
	}
	notify() // anyone can send this, so it proves nothing
	if got := status(); got != "unpaid" {
		t.Fatalf("a bare notification made the order %q", got)
	}
	paid := fields{"status_code": 1, "amount": 21, "currency": "KES", "merchant_reference": p.ID, "confirmation_code": "PP1"}
	f.banks.set(func() { f.banks.status = paid })
	notify()
	if got := status(); got != "unpaid" {
		t.Fatalf("KES 21 made the order %q", got)
	}
	f.banks.set(func() { f.banks.status = with(paid, fields{"amount": 2100.00}) })
	notify()
	if got := status(); got != "paid" {
		t.Fatalf("status %q", got)
	}
	f.call(404, "POST", "/v1/callbacks/pesapal", "", fields{"OrderMerchantReference": "nope"})
	f.call(200, "GET", "/v1/callbacks/pesapal/done", "", nil)
}

func TestOnlyWhatTheVendorSwitchedOnCanBeUsed(t *testing.T) {
	f := setup(t)
	vendor, shop, product := f.sellingShop(f.staff(), "v@example.com", "Bean Co")
	o := parse[market.Order](t, f.call(201, "POST", "/v1/orders", "", orderForm(shop, product, 1, 65000)))
	if got := f.catalog().Shops[0]; strings.Join(got.Payments, " ") != "mpesa pesapal" || got.Plan != nil {
		t.Fatalf("shop: %+v", got)
	}

	f.call(204, "PATCH", "/v1/shop/payments/mpesa", vendor, fields{"enabled": false})
	f.call(409, "POST", "/v1/orders/"+o.ID+"/pay", "", fields{"method": "mpesa", "phone": "0712345678"})
	f.call(204, "DELETE", "/v1/shop/payments/pesapal", vendor, nil)
	f.call(409, "POST", "/v1/orders/"+o.ID+"/pay", "", fields{"method": "pesapal"})
	f.call(409, "POST", "/v1/orders", "", orderForm(shop, product, 1, 65000))

	f.call(422, "PUT", "/v1/shop/payments/mpesa", vendor, with(mpesaForm, fields{"consumerKey": "bad"}))
	f.call(422, "PUT", "/v1/shop/payments/mpesa", vendor, with(mpesaForm, fields{"till": "12ab"}))
	f.call(422, "PUT", "/v1/shop/payments/pesapal", vendor, fields{"consumerKey": "bad", "consumerSecret": "x"})
	f.call(404, "PUT", "/v1/shop/payments/cash", vendor, mpesaForm)

	// The keys never leave the server, and are not readable in the database.
	out := f.call(200, "GET", "/v1/me", vendor, nil) + f.call(200, "GET", "/v1/catalog", "", nil)
	sealed, _, err := f.store.PaymentKeys(context.Background(), shop.ID, "mpesa")
	if err != nil {
		t.Fatal(err)
	}
	if all := out + string(sealed); strings.Contains(all, "secret") || strings.Contains(all, "vendor-mpesa") {
		t.Error("payment keys are exposed")
	}
	var k pay.MPesaKeys
	if f.api.opts.Vault.Open(vaultOwner("another shop", "mpesa"), sealed, &k) == nil {
		t.Error("one shop's keys open for another")
	}
}

func TestOrdersAreChecked(t *testing.T) {
	f := setup(t)
	staff := f.staff()
	vendor, shop, product := f.sellingShop(staff, "v@example.com", "Bean Co")
	_, other, _ := f.sellingShop(staff, "o@example.com", "Other")
	good := orderForm(shop, product, 1, 65000)
	for _, bad := range []fields{
		{"items": []fields{}}, {"items": []fields{{"productId": product, "quantity": -1}}},
		{"items": []fields{{"productId": product, "quantity": 1}, {"productId": product, "quantity": 1}}},
		{"deliveryId": other.Delivery[0].ID}, {"address": " "}, {"phone": "12"}, {"name": ""}, {"email": "x"},
		{"shopId": other.ID, "deliveryId": other.Delivery[0].ID}, // someone else's product
	} {
		f.call(422, "POST", "/v1/orders", "", with(good, bad))
	}
	f.call(201, "POST", "/v1/orders", "", with(good, fields{"deliveryId": shop.Delivery[1].ID, "address": "", "totalMinor": 35000}))
	f.call(204, "DELETE", "/v1/shop/products/"+product, vendor, nil)
	f.call(422, "POST", "/v1/orders", "", good)
	f.now = f.now.AddDate(0, 0, 10) // the certificate has run out
	f.call(409, "POST", "/v1/orders", "", with(good, fields{"shopId": other.ID}))
}

func TestDeliveryOptions(t *testing.T) {
	f := setup(t)
	vendor := f.openShop(f.staff(), "v@example.com", "Bean Co")
	set := func(want, n int, change fields) {
		options := make([]fields, n)
		for i := range options {
			options[i] = with(riderForm, change)
		}
		f.call(want, "PUT", "/v1/shop/delivery", vendor, fields{"options": options})
	}
	set(204, 5, nil)
	set(409, 6, nil) // Growth allows five
	for _, bad := range []fields{{"kind": "drone"}, {"feeMinor": -1}, {"freeOver": 0}, {"name": ""}} {
		set(422, 1, bad)
	}
	if n := len(f.me(vendor).Shop.Delivery); n != 5 {
		t.Errorf("%d options after refused changes", n)
	}
}

// logIn starts a new session, for tests that jump further than one lasts.
func (f *fixture) logIn(email string) string {
	f.t.Helper()
	return parse[map[string]string](f.t, f.call(200, "POST", "/v1/auth/login", "", credentials{email, "correct horse"}))["token"]
}

func TestStallPlans(t *testing.T) {
	f := setup(t)
	staff, vendor := f.staff(), f.signUp("v@example.com")
	longCert := fields{"body": "Kilimohai", "number": "ABC-12345", "expires": "2040-01-01"}
	f.call(204, "PUT", "/v1/shop", vendor, with(shopForm, fields{"certificate": longCert}))
	starter := fields{"plan": "starter", "method": "mpesa", "phone": "0712345678"}
	f.call(409, "POST", "/v1/shop/plan", vendor, starter) // pay only once approved
	id := f.me(vendor).Shop.ID
	f.call(204, "POST", "/v1/review/shops/"+id, staff, fields{"approve": true})
	if f.me(vendor).Shop.Open {
		t.Fatal("open without a stall fee")
	}
	f.call(422, "POST", "/v1/shop/plan", vendor, with(starter, fields{"plan": "free"}))
	f.call(201, "POST", "/v1/shop/plan", vendor, starter)
	if f.banks.pushKey != "mezens" || f.banks.push["Amount"] != 6000.0 || f.banks.push["PartyB"] != "600000" {
		t.Fatalf("stall fee push: %v with %s", f.banks.push, f.banks.pushKey)
	}
	f.answerPhone(200, 0, 6000)
	until := func() string { return f.me(vendor).Shop.PlanUntil.Format(time.DateOnly) }
	if me := f.me(vendor); !me.Shop.Open || *me.Shop.Plan != "starter" || until() != "2031-06-14" {
		t.Fatalf("after paying: %+v", me.Shop)
	}

	// Starter's limits.
	add := func(want, n int) {
		for range n {
			f.call(want, "POST", "/v1/shop/products", vendor, productForm)
		}
	}
	add(204, 20)
	add(409, 1)
	products := f.me(vendor).Products
	for _, p := range products {
		f.call(204, "POST", "/v1/review/products/"+p.ID, staff, fields{"approve": true})
	}
	promote := func(want, i int) {
		f.call(want, "PATCH", "/v1/shop/products/"+products[i].ID, vendor, fields{"sponsored": true})
	}
	promote(409, 0)

	// Halfway through, the unused half comes off a bigger plan.
	f.call(422, "POST", "/v1/shop/plan", vendor, starter) // too early to renew
	f.now = time.Date(2030, 12, 14, 12, 0, 0, 0, time.UTC)
	staff, vendor = f.logIn("staff@example.com"), f.logIn("v@example.com")
	prices := f.me(vendor).PlanPrices
	if prices["growth"] != 1500000-300800 || prices["premier"] != 4000000-300800 || len(prices) != 2 {
		t.Fatalf("upgrade prices: %v", prices)
	}
	f.call(201, "POST", "/v1/shop/plan", vendor, with(starter, fields{"plan": "growth"}))
	f.answerPhone(200, 0, 11992)
	if *f.me(vendor).Shop.Plan != "growth" || until() != "2031-12-13" {
		t.Fatalf("after upgrading: %+v", f.me(vendor).Shop)
	}
	for i := range 3 {
		promote(204, i)
	}
	promote(409, 3)
	promote(204, 0) // already on
	add(204, 1)
	extra := f.me(vendor).Products[20]
	f.call(204, "POST", "/v1/review/products/"+extra.ID, staff, fields{"approve": true})

	// Renewing early adds a year to the end.
	f.now = time.Date(2031, 12, 1, 0, 0, 0, 0, time.UTC)
	staff, vendor = f.logIn("staff@example.com"), f.logIn("v@example.com")
	if prices := f.me(vendor).PlanPrices; prices["growth"] != 1500000 || prices["starter"] != 0 {
		t.Fatalf("renewal prices: %v", prices)
	}
	f.call(422, "POST", "/v1/shop/plan", vendor, starter) // smaller
	f.payStall(staff, id, "growth")
	if until() != "2032-12-13" {
		t.Fatalf("renewed until %s", until())
	}

	// When it runs out the shop is hidden. On a smaller plan, only what fits
	// goes back on sale.
	if len(f.catalog().Products) != 21 {
		t.Fatal("not all on sale")
	}
	f.now = time.Date(2032, 12, 14, 0, 0, 0, 0, time.UTC)
	if c := f.catalog(); len(c.Shops)+len(c.Products) != 0 {
		t.Fatal("still open after the plan ended")
	}
	staff, vendor = f.logIn("staff@example.com"), f.logIn("v@example.com")
	f.payStall(staff, id, "starter")
	c := f.catalog()
	if len(c.Products) != 20 {
		t.Errorf("%d products on sale with Starter", len(c.Products))
	}
	for _, p := range c.Products {
		if p.Sponsored || p.ID == extra.ID {
			t.Errorf("%+v doesn't fit Starter", p)
		}
	}
	in := parse[store.Income](t, f.call(200, "GET", "/v1/income", staff, nil))
	if in.StallMinor != 600000 || len(in.Payments) != 4 {
		t.Errorf("income: %+v", in)
	}
	f.call(403, "GET", "/v1/income", vendor, nil)
	f.call(403, "POST", "/v1/review/payments", vendor, fields{"shopId": id, "plan": "premier", "reference": "x"})
}

func bookingForm(changes fields) fields {
	return with(adForm(fields{"weeks": 2, "startsOn": "2030-06-20", "advertiser": "Solar Ltd"}), changes)
}

func TestOutsideBusinessesPayForAds(t *testing.T) {
	f := setup(t)
	staff, buyer := f.staff(), f.signUp("solar@example.com")
	site := fields{"url": "https://solar.example.com/offer"}
	for _, bad := range []fields{
		{"url": "javascript:alert(1)"}, {"url": "http://solar.example.com"}, {"category": "pantry"}, {},
		with(site, fields{"weeks": 0}), with(site, fields{"weeks": 13}), with(site, fields{"startsOn": "2030-06-01"}),
	} {
		f.call(422, "POST", "/v1/ads/bookings", buyer, bookingForm(bad))
	}
	f.call(409, "POST", "/v1/ads/bookings", buyer, bookingForm(fields{"shopId": "00000000-0000-0000-0000-000000000000"}))
	f.call(401, "POST", "/v1/ads/bookings", "", bookingForm(site))
	// The price and status can't be chosen by the buyer.
	f.call(204, "POST", "/v1/ads/bookings", buyer, bookingForm(with(site, fields{"priceMinor": 1, "status": "approved", "paid": true})))
	ad := f.me(buyer).Ads[0]
	if ad.PriceMinor != 600000 || ad.Status != "pending" || ad.Paid {
		t.Fatalf("booking: %+v", ad)
	}
	form := fields{"method": "mpesa", "phone": "0112345678"}
	f.call(409, "POST", "/v1/ads/bookings/"+ad.ID+"/pay", buyer, form) // not approved yet
	f.call(204, "POST", "/v1/review/ads/"+ad.ID, staff, fields{"approve": true})
	f.call(409, "POST", "/v1/ads/bookings/"+ad.ID+"/pay", f.signUp("x@example.com"), form)

	// They pay two days after the start they asked for, and still get two weeks.
	f.now = time.Date(2030, 6, 22, 0, 0, 0, 0, time.UTC)
	if len(f.catalog().Ads) != 0 {
		t.Fatal("running before it's paid for")
	}
	f.call(201, "POST", "/v1/ads/bookings/"+ad.ID+"/pay", buyer, form)
	f.call(409, "DELETE", "/v1/ads/bookings/"+ad.ID, buyer, nil)
	f.answerPhone(200, 0, 6000)
	for day, want := range map[int]int{23: 1, 35: 1, 36: 0} {
		f.now = time.Date(2030, 6, day, 1, 0, 0, 0, time.UTC)
		if got := len(f.catalog().Ads); got != want {
			t.Errorf("June %d: %d ads, want %d", day, got, want)
		}
	}
	if in := parse[store.Income](t, f.call(200, "GET", "/v1/income", staff, nil)); in.AdsMinor != 600000 || in.StallMinor != 0 {
		t.Errorf("income: %+v", in)
	}
}

func TestPremierIncludesBanners(t *testing.T) {
	f := setup(t)
	staff := f.staff()
	vendor := f.openShop(staff, "v@example.com", "Bean Co")
	id := f.me(vendor).Shop.ID
	own := bookingForm(fields{"shopId": id, "startsOn": "2030-06-15"})
	f.call(204, "POST", "/v1/ads/bookings", vendor, own)
	if ad := f.me(vendor).Ads[0]; ad.PriceMinor != 600000 || ad.Advertiser != "Bean Co" {
		t.Fatalf("Growth has no included banners: %+v", ad)
	}
	f.call(204, "DELETE", "/v1/ads/bookings/"+f.me(vendor).Ads[0].ID, vendor, nil)

	f.payStall(staff, id, "premier")
	if n := f.me(vendor).BannerWeeks; n != 4 {
		t.Fatalf("%d weeks included", n)
	}
	for range 3 {
		f.now = f.now.Add(time.Second)
		f.call(204, "POST", "/v1/ads/bookings", vendor, own)
	}
	ads := f.me(vendor).Ads // newest first
	if ads[2].PriceMinor != 0 || ads[1].PriceMinor != 0 || ads[0].PriceMinor != 600000 || f.me(vendor).BannerWeeks != 0 {
		t.Fatalf("ads: %+v", ads)
	}
	f.call(204, "POST", "/v1/review/ads/"+ads[2].ID, staff, fields{"approve": true})
	if len(f.catalog().Ads) != 1 {
		t.Error("an included banner should run once approved")
	}
	f.call(204, "POST", "/v1/review/ads/"+ads[1].ID, staff, fields{"approve": false})
	if n := f.me(vendor).BannerWeeks; n != 2 {
		t.Errorf("a refused banner should give its weeks back: %d left", n)
	}
	// Staff can record a payment made another way.
	f.call(204, "POST", "/v1/review/ads/"+ads[0].ID, staff, fields{"approve": true})
	f.call(204, "POST", "/v1/review/payments", staff, fields{"adId": ads[0].ID, "reference": "BANK-7"})
	if len(f.catalog().Ads) != 2 {
		t.Error("the paid banner isn't running")
	}
}

func TestStoreWithoutPaymentSettings(t *testing.T) {
	f := setup(t)
	_, shop, product := f.sellingShop(f.staff(), "v@example.com", "Bean Co")
	f.api.opts = Options{}
	if c := f.catalog(); len(c.Payments) != 0 || len(c.Shops[0].Payments) != 0 || len(c.Plans) != 3 || c.AdPrices["hero"] != 300000 {
		t.Errorf("catalog: %+v", c)
	}
	f.call(503, "POST", "/v1/orders", "", orderForm(shop, product, 1, 65000))
}
