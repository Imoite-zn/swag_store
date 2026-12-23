package pay

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"net/http"
	"time"
)

// MPesaKeys belong to one paybill or till, from Safaricom's Daraja portal.
type MPesaKeys struct {
	ShortCode      string `json:"shortCode"`      // the paybill, or the till's store number
	Till           string `json:"till,omitempty"` // set for Buy Goods
	ConsumerKey    string `json:"consumerKey"`
	ConsumerSecret string `json:"consumerSecret"`
	Passkey        string `json:"passkey"`
}

// M-Pesa's limit for one payment, in shillings.
const MPesaMax = 250_000

var nairobi = time.FixedZone("EAT", 3*60*60)

func (c *Client) mpesaToken(ctx context.Context, k MPesaKeys) (string, error) {
	return c.cached(k.ConsumerKey, k.ConsumerSecret, func() (string, time.Duration, error) {
		var reply struct {
			AccessToken string `json:"access_token"`
		}
		basic := base64.StdEncoding.EncodeToString([]byte(k.ConsumerKey + ":" + k.ConsumerSecret))
		status, err := c.send(ctx, http.MethodGet, c.cfg.MPesaURL+"/oauth/v1/generate?grant_type=client_credentials",
			http.Header{"Authorization": {"Basic " + basic}}, nil, &reply)
		switch {
		case err != nil:
			return "", 0, err
		case status >= 500:
			return "", 0, fmt.Errorf("mpesa login: status %d", status)
		case reply.AccessToken == "":
			return "", 0, ErrKeys
		}
		return reply.AccessToken, 50 * time.Minute, nil // they last an hour
	})
}

// CheckMPesa confirms that Safaricom accepts the consumer key and secret. The
// passkey is only tested by a real payment.
func (c *Client) CheckMPesa(ctx context.Context, k MPesaKeys) error {
	_, err := c.mpesaToken(ctx, k)
	return err
}

func (k MPesaKeys) signed(now time.Time) (password, timestamp string) {
	timestamp = now.In(nairobi).Format("20060102150405")
	return base64.StdEncoding.EncodeToString([]byte(k.ShortCode + k.Passkey + timestamp)), timestamp
}

type darajaError struct {
	ErrorCode    string `json:"errorCode"`
	ErrorMessage string `json:"errorMessage"`
}

// StartMPesa asks the customer's phone for their PIN (an STK push).
func (c *Client) StartMPesa(ctx context.Context, k MPesaKeys, ch Charge) (Started, error) {
	if ch.Currency != "KES" || ch.AmountMinor < 100 || ch.AmountMinor/100 > MPesaMax {
		return Started{}, fmt.Errorf("mpesa can't take %s %d", ch.Currency, ch.AmountMinor)
	}
	t, err := c.mpesaToken(ctx, k)
	if err != nil {
		return Started{}, err
	}
	kind, receiver := "CustomerPayBillOnline", k.ShortCode
	if k.Till != "" {
		kind, receiver = "CustomerBuyGoodsOnline", k.Till
	}
	password, timestamp := k.signed(time.Now())
	var reply struct {
		darajaError
		CheckoutRequestID string
		ResponseCode      string
	}
	_, err = c.send(ctx, http.MethodPost, c.cfg.MPesaURL+"/mpesa/stkpush/v1/processrequest", bearer(t), map[string]any{
		"BusinessShortCode": k.ShortCode,
		"Password":          password,
		"Timestamp":         timestamp,
		"TransactionType":   kind,
		"Amount":            ch.AmountMinor / 100, // whole shillings only
		"PartyA":            ch.Phone,
		"PartyB":            receiver,
		"PhoneNumber":       ch.Phone,
		"CallBackURL":       c.cfg.PublicURL + "/v1/callbacks/mpesa/" + ch.Secret,
		"AccountReference":  cut(ch.Description, 12),
		"TransactionDesc":   cut(ch.Description, 13),
	}, &reply)
	if err != nil {
		return Started{}, err
	}
	if reply.ResponseCode != "0" || reply.CheckoutRequestID == "" {
		return Started{}, fmt.Errorf("mpesa push refused: %s %s", reply.ErrorCode, reply.ErrorMessage)
	}
	return Started{Ref: reply.CheckoutRequestID}, nil
}

// CheckMPesaPayment asks Safaricom how a payment went.
func (c *Client) CheckMPesaPayment(ctx context.Context, k MPesaKeys, ref string) (Result, error) {
	t, err := c.mpesaToken(ctx, k)
	if err != nil {
		return Result{}, err
	}
	password, timestamp := k.signed(time.Now())
	var reply struct {
		darajaError
		ResultCode any // a string here, but a number in callbacks
		ResultDesc string
	}
	status, err := c.send(ctx, http.MethodPost, c.cfg.MPesaURL+"/mpesa/stkpushquery/v1/query", bearer(t), map[string]any{
		"BusinessShortCode": k.ShortCode,
		"Password":          password,
		"Timestamp":         timestamp,
		"CheckoutRequestID": ref,
	}, &reply)
	if err != nil {
		return Result{}, err
	}
	if reply.ResultCode == nil {
		if reply.ErrorCode == "500.001.1001" { // still waiting for the PIN
			return Result{}, nil
		}
		return Result{}, fmt.Errorf("mpesa query: status %d %s %s", status, reply.ErrorCode, reply.ErrorMessage)
	}
	return mpesaResult(fmt.Sprint(reply.ResultCode)), nil
}

func mpesaResult(code string) Result {
	switch code {
	case "0":
		return Result{State: Paid}
	case "4999":
		return Result{State: Pending}
	case "1":
		return Result{State: Failed, Message: "There isn’t enough money in this M-Pesa account."}
	case "1032":
		return Result{State: Failed, Message: "The M-Pesa request was cancelled."}
	case "1019", "1037":
		return Result{State: Failed, Message: "The phone didn’t answer the M-Pesa request in time."}
	case "2001":
		return Result{State: Failed, Message: "The M-Pesa PIN was wrong."}
	}
	return Result{State: Failed, Message: "M-Pesa didn’t complete the payment."}
}

// MPesaCallback is what Safaricom sends when a payment ends.
type MPesaCallback struct {
	Ref         string
	AmountMinor int64
	Result      Result
}

func ReadMPesaCallback(raw []byte) (MPesaCallback, error) {
	var body struct {
		Body struct {
			StkCallback struct {
				CheckoutRequestID string
				ResultCode        any
				CallbackMetadata  struct {
					Item []struct {
						Name  string
						Value any
					}
				}
			} `json:"stkCallback"`
		}
	}
	if err := json.Unmarshal(raw, &body); err != nil {
		return MPesaCallback{}, err
	}
	in := body.Body.StkCallback
	if in.CheckoutRequestID == "" || in.ResultCode == nil {
		return MPesaCallback{}, fmt.Errorf("not an M-Pesa callback")
	}
	out := MPesaCallback{Ref: in.CheckoutRequestID, Result: mpesaResult(fmt.Sprint(in.ResultCode))}
	for _, item := range in.CallbackMetadata.Item {
		switch v := item.Value.(type) {
		case float64:
			if item.Name == "Amount" {
				out.AmountMinor = int64(v*100 + 0.5)
			}
		case string:
			if item.Name == "MpesaReceiptNumber" {
				out.Result.Receipt = v
			}
		}
	}
	return out, nil
}

func cut(s string, max int) string {
	if r := []rune(s); len(r) > max {
		return string(r[:max])
	}
	return s
}
