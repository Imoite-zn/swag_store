package api

import (
	"context"
	"crypto/rand"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"slices"
	"sync"
	"time"

	"github.com/imoite-zn/swag_store/backend/internal/market"
	"github.com/imoite-zn/swag_store/backend/internal/pay"
	"github.com/imoite-zn/swag_store/backend/internal/store"
)

var (
	errPaymentsOff = statusError{http.StatusServiceUnavailable, "Online payments are not switched on yet."}
	errWaiting     = statusError{http.StatusConflict, "A payment request was just sent. Answer it on your phone, or wait two minutes and try again."}
	errSettled     = statusError{http.StatusConflict, "This is already paid for."}
)

func unreachable(err error) error {
	slog.Error("payment provider", "error", err)
	return statusError{http.StatusBadGateway, "The payment service didn’t respond properly. Try again in a few minutes."}
}

// minCheckGap keeps an impatient app from flooding a provider with questions.
const minCheckGap = 4 * time.Second

func newSecret() string { return rand.Text() + rand.Text() }

// ownMethods are the ways to pay Mezens itself.
func (s *Server) ownMethods() []string {
	m := []string{}
	if s.opts.Payments != nil && s.opts.MPesa != nil {
		m = append(m, pay.MPesa)
	}
	if s.opts.Payments != nil && s.opts.Pesapal != nil {
		m = append(m, pay.Pesapal)
	}
	return m
}

// ownIPN remembers Mezens's Pesapal registration while the server runs.
type ownIPN struct {
	mu sync.Mutex
	id string
}

func (s *Server) mpesaKeys(ctx context.Context, shopID *string) (k pay.MPesaKeys, on bool, err error) {
	if shopID == nil {
		if s.opts.MPesa == nil {
			return k, false, nil
		}
		return *s.opts.MPesa, true, nil
	}
	on, err = s.shopKeys(ctx, *shopID, pay.MPesa, &k)
	return k, on, err
}

func (s *Server) pesapalKeys(ctx context.Context, shopID *string) (k pay.PesapalKeys, on bool, err error) {
	if shopID != nil {
		on, err = s.shopKeys(ctx, *shopID, pay.Pesapal, &k)
		return k, on, err
	}
	if s.opts.Pesapal == nil {
		return k, false, nil
	}
	k = *s.opts.Pesapal
	s.ownIPN.mu.Lock()
	defer s.ownIPN.mu.Unlock()
	if s.ownIPN.id == "" {
		if s.ownIPN.id, err = s.opts.Payments.RegisterPesapal(ctx, k); err != nil {
			return k, false, err
		}
	}
	k.IPN = s.ownIPN.id
	return k, true, nil
}

func (s *Server) shopKeys(ctx context.Context, shopID, method string, into any) (on bool, err error) {
	sealed, on, err := s.store.PaymentKeys(ctx, shopID, method)
	if errors.Is(err, store.ErrNotFound) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	return on, s.opts.Vault.Open(vaultOwner(shopID, method), sealed, into)
}

type payForm struct {
	Method string `json:"method"`
	Phone  string `json:"phone"`
	Plan   string `json:"plan"`
}

type customer struct{ name, email, phone string }

// startPayment asks a provider to collect a bill and replies with the payment
// for the app to follow.
func (s *Server) startPayment(w http.ResponseWriter, r *http.Request, b store.Bill, shopID *string, form payForm, c customer) error {
	if s.opts.Payments == nil {
		return errPaymentsOff
	}
	if !slices.Contains([]string{pay.MPesa, pay.Pesapal}, form.Method) {
		return market.Problem("Choose how to pay.")
	}
	phone := c.phone
	if form.Method == pay.MPesa {
		var err error
		if phone, err = market.MPesaPhone(form.Phone); err != nil {
			return err
		}
		if b.Currency != "KES" {
			return market.Problem("M-Pesa can only be used for prices in KES.")
		}
		b.AmountMinor = b.AmountMinor / 100 * 100 // it takes whole shillings, so drop the cents
		if b.AmountMinor < 100 || b.AmountMinor/100 > pay.MPesaMax {
			return market.Problem("M-Pesa can only take KES 1 to KES 250,000 at a time.")
		}
		// Nobody should be able to pester a phone with payment requests.
		if !s.limiter.take("prompt "+phone, 8) {
			return errTooMany
		}
	}
	if !s.limiter.take("pay "+s.callerIP(r), 60) {
		return errTooMany
	}

	// Finish even if the customer's connection drops, so that the provider's
	// reference is always saved.
	ctx := context.WithoutCancel(r.Context())
	var start func(pay.Charge) (pay.Started, error)
	var on bool
	var err error
	if form.Method == pay.MPesa {
		var k pay.MPesaKeys
		k, on, err = s.mpesaKeys(ctx, shopID)
		start = func(ch pay.Charge) (pay.Started, error) { return s.opts.Payments.StartMPesa(ctx, k, ch) }
	} else {
		var k pay.PesapalKeys
		k, on, err = s.pesapalKeys(ctx, shopID)
		start = func(ch pay.Charge) (pay.Started, error) { return s.opts.Payments.StartPesapal(ctx, k, ch) }
	}
	if err != nil {
		return unreachable(err)
	}
	if !on {
		return statusError{http.StatusConflict, "This way to pay is not available here. Choose another."}
	}

	p, err := s.store.NewPayment(ctx, b, form.Method, phone, newSecret())
	if errors.Is(err, store.ErrWaiting) {
		return errWaiting
	}
	if err != nil {
		return err
	}
	started, err := start(pay.Charge{ID: p.ID, Secret: p.Secret, AmountMinor: p.AmountMinor, Currency: p.Currency,
		Phone: phone, Email: c.email, Name: c.name, Description: p.Subject})
	if err != nil {
		if err := s.store.FailPayment(ctx, p.ID, "The payment didn’t start."); err != nil {
			return err
		}
		return unreachable(err)
	}
	if err := s.store.SetPaymentRef(ctx, p.ID, started.Ref); err != nil {
		return err
	}
	p.RedirectURL = started.RedirectURL
	return reply(w, http.StatusCreated, p.Payment)
}

func (s *Server) payForOrder(w http.ResponseWriter, r *http.Request) error {
	id, err := pathID(r)
	if err != nil {
		return err
	}
	var form payForm
	if err := read(r, &form); err != nil {
		return err
	}
	b, o, err := s.store.OrderBill(r.Context(), id)
	switch {
	case errors.Is(err, store.ErrSettled):
		return errSettled
	case errors.Is(err, store.ErrPriceChanged):
		return statusError{http.StatusConflict, "This order is more than a day old. Order again from the basket."}
	case err != nil:
		return orMissing(err)
	}
	return s.startPayment(w, r, b, &o.ShopID, form, customer{o.Name, o.Email, o.Phone})
}

func (s *Server) payForPlan(w http.ResponseWriter, r *http.Request, u store.User) error {
	var form payForm
	if err := read(r, &form); err != nil {
		return err
	}
	b, err := s.store.PlanBill(r.Context(), u.ID, "", form.Plan)
	if errors.Is(err, store.ErrNotFound) {
		return statusError{http.StatusConflict, "Your shop must be approved before you pay for a stall."}
	}
	if err != nil {
		return err
	}
	return s.startPayment(w, r, b, nil, form, customer{email: u.Email})
}

func (s *Server) payForAd(w http.ResponseWriter, r *http.Request, u store.User) error {
	id, err := pathID(r)
	if err != nil {
		return err
	}
	var form payForm
	if err := read(r, &form); err != nil {
		return err
	}
	b, err := s.store.AdBill(r.Context(), &u.ID, id)
	if errors.Is(err, store.ErrNotFound) {
		return statusError{http.StatusConflict, "This ad is not waiting for payment."}
	}
	if err != nil {
		return err
	}
	return s.startPayment(w, r, b, nil, form, customer{email: u.Email})
}

// ---- Following up ----

// payment lets the app wait for a payment to finish. Its id is known only to
// the person paying.
func (s *Server) payment(w http.ResponseWriter, r *http.Request) error {
	id, err := pathID(r)
	if err != nil {
		return err
	}
	p, err := s.store.PaymentBy(r.Context(), "id", id)
	if err != nil {
		return orMissing(err)
	}
	if p.Status == "pending" {
		if err := s.check(r.Context(), p); err != nil {
			slog.Warn("payment not checked", "payment", p.ID, "error", err)
		}
		if p, err = s.store.PaymentBy(r.Context(), "id", id); err != nil {
			return err
		}
	}
	return reply(w, http.StatusOK, p.Payment)
}

// check asks the provider how a payment is going and records the answer.
func (s *Server) check(ctx context.Context, p store.Payment) error {
	if s.opts.Payments == nil || p.Status == "paid" {
		return nil
	}
	claimed, err := s.store.ClaimCheck(ctx, p.ID, minCheckGap)
	if err != nil || !claimed {
		return err
	}
	var result pay.Result
	switch p.Method {
	case pay.MPesa:
		k, _, err := s.mpesaKeys(ctx, p.ShopID)
		if err != nil {
			return err
		}
		if result, err = s.opts.Payments.CheckMPesaPayment(ctx, k, p.Ref); err != nil {
			return err
		}
	case pay.Pesapal:
		k, _, err := s.pesapalKeys(ctx, p.ShopID)
		if err != nil {
			return err
		}
		ch := pay.Charge{ID: p.ID, AmountMinor: p.AmountMinor, Currency: p.Currency}
		if result, err = s.opts.Payments.CheckPesapal(ctx, k, ch, p.Ref); err != nil {
			return err
		}
	}
	return s.settle(ctx, p, result)
}

func (s *Server) settle(ctx context.Context, p store.Payment, result pay.Result) error {
	switch result.State {
	case pay.Paid:
		return s.store.CompletePayment(ctx, p.ID, result.Receipt)
	case pay.Failed:
		return s.store.FailPayment(ctx, p.ID, result.Message)
	}
	return nil
}

// CheckPayments follows up payments whose customers have left and whose
// callbacks never came. Run it every minute.
func (s *Server) CheckPayments(ctx context.Context) {
	waiting, err := s.store.Unsettled(ctx)
	if err != nil {
		slog.Error("list unsettled payments", "error", err)
	}
	for _, p := range waiting {
		if err := s.check(ctx, p); err != nil {
			slog.Warn("payment not checked", "payment", p.ID, "error", err)
		}
	}
}

// mpesaCallback is called by Safaricom when a payment ends. The secret in the
// address shows that it comes from them.
func (s *Server) mpesaCallback(w http.ResponseWriter, r *http.Request) error {
	raw, err := io.ReadAll(r.Body)
	if err != nil {
		return err
	}
	cb, err := pay.ReadMPesaCallback(raw)
	if err != nil {
		return statusError{http.StatusBadRequest, "The request could not be read."}
	}
	p, err := s.store.PaymentBy(r.Context(), "secret", r.PathValue("secret"))
	if err != nil {
		return orMissing(err)
	}
	wrongRef := p.Ref != "" && p.Ref != cb.Ref
	wrongAmount := cb.Result.State == pay.Paid && cb.AmountMinor != p.AmountMinor
	if p.Method != pay.MPesa || wrongRef || wrongAmount {
		slog.Error("mpesa callback does not match the payment", "payment", p.ID, "amount", cb.AmountMinor)
		return statusError{http.StatusUnprocessableEntity, "This does not match the payment."}
	}
	if err := s.settle(r.Context(), p, cb.Result); err != nil {
		return err
	}
	return reply(w, http.StatusOK, map[string]any{"ResultCode": 0, "ResultDesc": "Accepted"})
}

// pesapalCallback only says that something changed. Anyone could send it, so
// the answer always comes from asking Pesapal.
func (s *Server) pesapalCallback(w http.ResponseWriter, r *http.Request) error {
	var in struct {
		OrderNotificationType  string
		OrderTrackingId        string
		OrderMerchantReference string
	}
	if r.Method == http.MethodPost {
		if err := read(r, &in); err != nil {
			return err
		}
	} else {
		q := r.URL.Query()
		in.OrderNotificationType, in.OrderTrackingId, in.OrderMerchantReference =
			q.Get("OrderNotificationType"), q.Get("OrderTrackingId"), q.Get("OrderMerchantReference")
	}
	if !uuidPattern.MatchString(in.OrderMerchantReference) {
		return errNotFound
	}
	p, err := s.store.PaymentBy(r.Context(), "id", in.OrderMerchantReference)
	if err != nil {
		return orMissing(err)
	}
	status := http.StatusOK
	if err := s.check(r.Context(), p); err != nil {
		slog.Warn("payment not checked", "payment", p.ID, "error", err)
		status = http.StatusInternalServerError
	}
	return reply(w, http.StatusOK, map[string]any{
		"orderNotificationType":  in.OrderNotificationType,
		"orderTrackingId":        in.OrderTrackingId,
		"orderMerchantReference": in.OrderMerchantReference,
		"status":                 status,
	})
}

// pesapalDone is where Pesapal's payment page ends up. The app is waiting in
// the tab or window the customer came from.
func (s *Server) pesapalDone(w http.ResponseWriter, _ *http.Request) error {
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.Header().Set("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'")
	_, err := io.WriteString(w, `<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Mezens</title>
<body style="font:18px/1.5 system-ui,sans-serif;max-width:32rem;margin:20vh auto;padding:0 1.5rem;color:#17301f">
<h1 style="color:#0b5d3b">Back to Mezens</h1>
<p>You can close this page. Mezens will show whether your payment went through.</p></body></html>`)
	return err
}
