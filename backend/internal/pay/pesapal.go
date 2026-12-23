package pay

import (
	"context"
	"encoding/json"
	"fmt"
	"math"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/imoite-zn/swag_store/backend/internal/market"
)

// PesapalKeys belong to one Pesapal merchant account.
type PesapalKeys struct {
	ConsumerKey    string `json:"consumerKey"`
	ConsumerSecret string `json:"consumerSecret"`
	// IPN is Pesapal's id for the address it notifies. RegisterPesapal gets it.
	IPN string `json:"ipn,omitempty"`
}

// problem is Pesapal's error object. Some replies send null or an empty one.
type problem struct {
	Code    string `json:"code"`
	Message string `json:"message"`
}

func (c *Client) pesapalToken(ctx context.Context, k PesapalKeys) (string, error) {
	return c.cached(k.ConsumerKey, k.ConsumerSecret, func() (string, time.Duration, error) {
		var reply struct {
			Token string `json:"token"`
		}
		status, err := c.send(ctx, http.MethodPost, c.cfg.PesapalURL+"/api/Auth/RequestToken", nil,
			map[string]string{"consumer_key": k.ConsumerKey, "consumer_secret": k.ConsumerSecret}, &reply)
		switch {
		case err != nil:
			return "", 0, err
		case status >= 500:
			return "", 0, fmt.Errorf("pesapal login: status %d", status)
		case reply.Token == "":
			return "", 0, ErrKeys
		}
		return reply.Token, 4 * time.Minute, nil // they last five
	})
}

// RegisterPesapal checks the keys and tells Pesapal where to report payments.
func (c *Client) RegisterPesapal(ctx context.Context, k PesapalKeys) (ipn string, err error) {
	t, err := c.pesapalToken(ctx, k)
	if err != nil {
		return "", err
	}
	var reply struct {
		IPN   string   `json:"ipn_id"`
		Error *problem `json:"error"`
	}
	status, err := c.send(ctx, http.MethodPost, c.cfg.PesapalURL+"/api/URLSetup/RegisterIPN", bearer(t),
		map[string]string{"url": c.cfg.PublicURL + "/v1/callbacks/pesapal", "ipn_notification_type": "POST"}, &reply)
	if err != nil {
		return "", err
	}
	if reply.IPN == "" {
		return "", fmt.Errorf("pesapal registration: status %d %v", status, reply.Error)
	}
	return reply.IPN, nil
}

// StartPesapal opens a payment page for the customer.
func (c *Client) StartPesapal(ctx context.Context, k PesapalKeys, ch Charge) (Started, error) {
	t, err := c.pesapalToken(ctx, k)
	if err != nil {
		return Started{}, err
	}
	first, last, _ := strings.Cut(ch.Name, " ")
	address := map[string]string{"first_name": first, "last_name": strings.TrimSpace(last)}
	if ch.Email != "" {
		address["email_address"] = ch.Email
	}
	if ch.Phone != "" {
		address["phone_number"] = ch.Phone
	}
	var reply struct {
		TrackingID  string   `json:"order_tracking_id"`
		RedirectURL string   `json:"redirect_url"`
		Error       *problem `json:"error"`
	}
	status, err := c.send(ctx, http.MethodPost, c.cfg.PesapalURL+"/api/Transactions/SubmitOrderRequest", bearer(t), map[string]any{
		"id":              ch.ID,
		"currency":        ch.Currency,
		"amount":          major(ch.AmountMinor, ch.Currency),
		"description":     cut(ch.Description, 100),
		"callback_url":    c.cfg.PublicURL + "/v1/callbacks/pesapal/done",
		"notification_id": k.IPN,
		"billing_address": address,
	}, &reply)
	if err != nil {
		return Started{}, err
	}
	if reply.TrackingID == "" || !safeRedirect(reply.RedirectURL) {
		return Started{}, fmt.Errorf("pesapal order refused: status %d %v", status, reply.Error)
	}
	return Started{Ref: reply.TrackingID, RedirectURL: reply.RedirectURL}, nil
}

// CheckPesapal asks Pesapal how a payment went, and that it was for the right
// payment and amount.
func (c *Client) CheckPesapal(ctx context.Context, k PesapalKeys, ch Charge, ref string) (Result, error) {
	t, err := c.pesapalToken(ctx, k)
	if err != nil {
		return Result{}, err
	}
	var reply struct {
		StatusCode *int        `json:"status_code"`
		Amount     json.Number `json:"amount"`
		Currency   string      `json:"currency"`
		Reference  string      `json:"merchant_reference"`
		Receipt    string      `json:"confirmation_code"`
	}
	status, err := c.send(ctx, http.MethodGet, c.cfg.PesapalURL+"/api/Transactions/GetTransactionStatus?orderTrackingId="+
		url.QueryEscape(ref), bearer(t), nil, &reply)
	if err != nil {
		return Result{}, err
	}
	if status >= 300 || reply.StatusCode == nil {
		return Result{}, fmt.Errorf("pesapal status: status %d", status)
	}
	switch *reply.StatusCode {
	case 1:
		paid, err := reply.Amount.Float64()
		scale := math.Pow10(market.Decimals(ch.Currency))
		if err != nil || int64(math.Round(paid*scale)) != ch.AmountMinor || reply.Currency != ch.Currency || reply.Reference != ch.ID {
			return Result{}, fmt.Errorf("pesapal reports %s %s for %s, which doesn't match the payment",
				reply.Currency, reply.Amount, reply.Reference)
		}
		return Result{State: Paid, Receipt: reply.Receipt}, nil
	case 2:
		return Result{State: Failed, Message: "Pesapal says the payment failed."}, nil
	case 3:
		return Result{State: Failed, Message: "The payment was reversed."}, nil
	}
	return Result{}, nil // not paid yet
}
