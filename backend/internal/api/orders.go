package api

import (
	"errors"
	"net/http"
	"slices"
	"strings"

	"github.com/imoite-zn/swag_store/backend/internal/market"
	"github.com/imoite-zn/swag_store/backend/internal/pay"
	"github.com/imoite-zn/swag_store/backend/internal/store"
)

// ---- Shoppers ----

func (s *Server) placeOrder(w http.ResponseWriter, r *http.Request) error {
	var o market.Order
	if err := read(r, &o); err != nil {
		return err
	}
	if err := o.Check(); err != nil {
		return err
	}
	ids := []string{o.ShopID, o.DeliveryID}
	for _, item := range o.Items {
		ids = append(ids, item.ProductID)
	}
	for _, id := range ids {
		if !uuidPattern.MatchString(id) {
			return market.Problem("Choose how to get your order.")
		}
	}
	if s.opts.Payments == nil {
		return errPaymentsOff
	}
	if !s.limiter.take("order "+s.callerIP(r), 60) {
		return errTooMany
	}
	id, err := s.store.PlaceOrder(r.Context(), o)
	switch {
	case errors.Is(err, store.ErrNotFound):
		return statusError{http.StatusConflict, "This shop is closed at the moment."}
	case errors.Is(err, store.ErrNoPayment):
		return statusError{http.StatusConflict, "This shop can’t take online payments for this order yet."}
	case errors.Is(err, store.ErrPriceChanged):
		return statusError{http.StatusConflict, "A price has changed. Check the new total and try again."}
	case err != nil:
		return err
	}
	placed, err := s.store.Order(r.Context(), id)
	if err != nil {
		return err
	}
	return reply(w, http.StatusCreated, placed)
}

func (s *Server) order(w http.ResponseWriter, r *http.Request) error {
	id, err := pathID(r)
	if err != nil {
		return err
	}
	o, err := s.store.Order(r.Context(), id)
	if err != nil {
		return orMissing(err)
	}
	return reply(w, http.StatusOK, o)
}

// ---- Vendors ----

func (s *Server) promote(w http.ResponseWriter, r *http.Request, u store.User) error {
	id, err := pathID(r)
	if err != nil {
		return err
	}
	var body struct {
		Sponsored bool `json:"sponsored"`
	}
	if err := read(r, &body); err != nil {
		return err
	}
	err = s.store.Promote(r.Context(), u.ID, id, body.Sponsored)
	if errors.Is(err, store.ErrPlanLimit) {
		return statusError{http.StatusConflict, "Your stall plan has no promotions left. Stop another one or move to a bigger plan."}
	}
	if err != nil {
		return orMissing(err)
	}
	return done(w)
}

func (s *Server) setDelivery(w http.ResponseWriter, r *http.Request, u store.User) error {
	var body struct {
		Options []market.Delivery `json:"options"`
	}
	if err := read(r, &body); err != nil {
		return err
	}
	err := s.store.SetDelivery(r.Context(), u.ID, body.Options)
	if errors.Is(err, store.ErrPlanLimit) {
		return statusError{http.StatusConflict, "Your stall plan doesn’t allow that many delivery options."}
	}
	if err != nil {
		return orMissing(err)
	}
	return done(w)
}

func (s *Server) shopOrders(w http.ResponseWriter, r *http.Request, u store.User) error {
	orders, err := s.store.OrdersOf(r.Context(), u.ID)
	if err != nil {
		return err
	}
	return reply(w, http.StatusOK, map[string]any{"orders": orders})
}

func (s *Server) moveOrder(w http.ResponseWriter, r *http.Request, u store.User) error {
	id, err := pathID(r)
	if err != nil {
		return err
	}
	var body struct {
		Status string `json:"status"`
	}
	if err := read(r, &body); err != nil {
		return err
	}
	if !slices.Contains([]string{"sent", "done", "cancelled"}, body.Status) {
		return market.Problem("Choose what happened to the order.")
	}
	if err := s.store.MoveOrder(r.Context(), u.ID, id, body.Status); errors.Is(err, store.ErrNotFound) {
		return statusError{http.StatusConflict, "This order has already moved on. Refresh to see it."}
	} else if err != nil {
		return err
	}
	return done(w)
}

// ---- Vendors' payment keys ----

func method(r *http.Request) (string, error) {
	m := r.PathValue("method")
	if m != pay.MPesa && m != pay.Pesapal {
		return "", errMissing
	}
	return m, nil
}

// vaultOwner ties encrypted keys to one shop and method.
func vaultOwner(shopID, method string) string { return shopID + " " + method }

func (s *Server) setPaymentKeys(w http.ResponseWriter, r *http.Request, u store.User) error {
	m, err := method(r)
	if err != nil {
		return err
	}
	if s.opts.Payments == nil {
		return errPaymentsOff
	}
	var k pay.MPesaKeys // Pesapal's form uses two of the same fields
	if err := read(r, &k); err != nil {
		return err
	}
	for _, field := range []*string{&k.ShortCode, &k.Till, &k.ConsumerKey, &k.ConsumerSecret, &k.Passkey} {
		if *field = strings.TrimSpace(*field); len(*field) > 300 {
			return market.Problem("One of these keys is too long. Copy it again.")
		}
	}
	if k.ConsumerKey == "" || k.ConsumerSecret == "" {
		return market.Problem("Enter the consumer key and consumer secret.")
	}
	if m == pay.MPesa {
		if !digits(k.ShortCode) || (k.Till != "" && !digits(k.Till)) {
			return market.Problem("Enter the paybill or till number, using digits only.")
		}
		if k.Passkey == "" {
			return market.Problem("Enter the passkey from Safaricom.")
		}
	}
	shop, err := s.store.ShopOf(r.Context(), u.ID)
	if err != nil {
		return orMissing(err)
	}
	if !s.limiter.take("keys "+u.ID, 20) {
		return errTooMany
	}

	var keys any = k
	label := "Paybill " + k.ShortCode
	if k.Till != "" {
		label = "Till " + k.Till
	}
	if m == pay.MPesa {
		err = s.opts.Payments.CheckMPesa(r.Context(), k)
	} else {
		pk := pay.PesapalKeys{ConsumerKey: k.ConsumerKey, ConsumerSecret: k.ConsumerSecret}
		pk.IPN, err = s.opts.Payments.RegisterPesapal(r.Context(), pk)
		keys, label = pk, "Key ending "+k.ConsumerKey[max(0, len(k.ConsumerKey)-4):]
	}
	if errors.Is(err, pay.ErrKeys) {
		return market.Problem("These keys were not accepted. Check them and try again.")
	}
	if err != nil {
		return unreachable(err)
	}
	sealed, err := s.opts.Vault.Seal(vaultOwner(shop.ID, m), keys)
	if err != nil {
		return err
	}
	if err := s.store.SetPaymentAccount(r.Context(), shop.ID, m, label, sealed); err != nil {
		return err
	}
	return done(w)
}

func digits(s string) bool {
	return len(s) >= 4 && len(s) <= 10 && strings.Trim(s, "0123456789") == ""
}

func (s *Server) switchPayments(w http.ResponseWriter, r *http.Request, u store.User) error {
	m, err := method(r)
	if err != nil {
		return err
	}
	var body struct {
		Enabled bool `json:"enabled"`
	}
	if err := read(r, &body); err != nil {
		return err
	}
	if err := s.store.EnablePaymentAccount(r.Context(), u.ID, m, body.Enabled); err != nil {
		return orMissing(err)
	}
	return done(w)
}

func (s *Server) removePaymentKeys(w http.ResponseWriter, r *http.Request, u store.User) error {
	m, err := method(r)
	if err != nil {
		return err
	}
	if err := s.store.RemovePaymentAccount(r.Context(), u.ID, m); err != nil {
		return orMissing(err)
	}
	return done(w)
}

// ---- Ads ----

func (s *Server) bookAd(w http.ResponseWriter, r *http.Request, u store.User) error {
	var body struct {
		market.Ad
		StartsOn market.Date `json:"startsOn"`
	}
	if err := read(r, &body); err != nil {
		return err
	}
	a := body.Ad
	if a.Category != nil {
		return market.Problem("Link the ad to your shop or your website.")
	}
	if a.ShopID != nil && !uuidPattern.MatchString(*a.ShopID) {
		return errMissing
	}
	a.StartsAt, a.EndsAt = nil, nil
	if err := a.Check(); err != nil {
		return err
	}
	if a.Weeks == nil || *a.Weeks < 1 || *a.Weeks > market.MaxAdWeeks {
		return market.Problem("Book between 1 and 12 weeks.")
	}
	today := s.store.Today()
	if body.StartsOn.Before(today) || body.StartsOn.After(today.AddDate(0, 6, 0)) {
		return market.Problem("Choose a start date in the next six months.")
	}
	start := s.store.StartOf(body.StartsOn.Time)
	a.StartsAt = &start
	if !s.limiter.take("book "+u.ID, 20) {
		return errTooMany
	}
	err := s.store.BookAd(r.Context(), u.ID, a)
	if errors.Is(err, store.ErrShopClosed) {
		return statusError{http.StatusConflict, "Your shop must be open before you can advertise it."}
	}
	if err != nil {
		return err
	}
	return done(w)
}

func (s *Server) cancelAd(w http.ResponseWriter, r *http.Request, u store.User) error {
	id, err := pathID(r)
	if err != nil {
		return err
	}
	if err := s.store.CancelAd(r.Context(), u.ID, id); errors.Is(err, store.ErrNotFound) {
		return statusError{http.StatusConflict, "This booking is paid for or has a payment under way, so it can’t be cancelled."}
	} else if err != nil {
		return err
	}
	return done(w)
}

// ---- Staff ----

// recordPayment notes money that reached Mezens another way, such as by bank
// transfer, and starts what it was for.
func (s *Server) recordPayment(w http.ResponseWriter, r *http.Request, u store.User) error {
	var body struct {
		ShopID    string `json:"shopId"`
		Plan      string `json:"plan"`
		AdID      string `json:"adId"`
		Reference string `json:"reference"`
	}
	if err := read(r, &body); err != nil {
		return err
	}
	body.Reference = strings.TrimSpace(body.Reference)
	if body.Reference == "" || len(body.Reference) > 60 {
		return market.Problem("Enter the payment’s reference, such as the M-Pesa code.")
	}
	id := body.ShopID + body.AdID // exactly one of them
	if !uuidPattern.MatchString(id) {
		return errMissing
	}
	var bill store.Bill
	var err error
	if body.AdID != "" {
		bill, err = s.store.AdBill(r.Context(), nil, body.AdID)
	} else {
		bill, err = s.store.PlanBill(r.Context(), "", body.ShopID, body.Plan)
	}
	if err != nil {
		return orMissing(err)
	}
	p, err := s.store.NewPayment(r.Context(), bill, pay.Manual, "", newSecret())
	if errors.Is(err, store.ErrWaiting) {
		return errWaiting
	}
	if err != nil {
		return err
	}
	if err := s.store.CompletePayment(r.Context(), p.ID, body.Reference); err != nil {
		return err
	}
	return done(w)
}

func (s *Server) income(w http.ResponseWriter, r *http.Request, _ store.User) error {
	in, err := s.store.Income(r.Context())
	if err != nil {
		return err
	}
	return reply(w, http.StatusOK, in)
}
