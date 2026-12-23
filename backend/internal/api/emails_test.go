package api

import (
	"context"
	"errors"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/imoite-zn/swag_store/backend/internal/mail"
	"github.com/imoite-zn/swag_store/backend/internal/market"
)

// outbox keeps emails instead of sending them.
type outbox struct {
	mu    sync.Mutex
	sent  []mail.Message
	tries int
	down  bool
}

func (o *outbox) Send(_ context.Context, m mail.Message) error {
	o.mu.Lock()
	defer o.mu.Unlock()
	o.tries++
	if o.down {
		return errors.New("mail server down")
	}
	o.sent = append(o.sent, m)
	return nil
}

func TestShopsAreEmailedAboutPaidOrders(t *testing.T) {
	f := setup(t)
	vendor, shop, product := f.sellingShop(f.staff(), "v@example.com", "Bean Co")
	out := &outbox{}
	send := func() { mail.SendOrders(context.Background(), f.store, out, "") }
	buy := func() market.Order {
		o := parse[market.Order](t, f.call(201, "POST", "/v1/orders", "", orderForm(shop, product, 2, 100000)))
		f.call(201, "POST", "/v1/orders/"+o.ID+"/pay", "", fields{"method": "mpesa", "phone": "0712345678"})
		return o
	}

	first := buy()
	send()
	if out.tries != 0 {
		t.Fatal("emailed before the order was paid for")
	}
	f.answerPhone(200, 0, 1000)
	f.answerPhone(200, 0, 1000) // reported twice
	send()
	send()
	if len(out.sent) != 1 || out.sent[0].To != shop.Email || out.sent[0].ID != "order-"+first.ID ||
		!strings.Contains(out.sent[0].Text, "SJK4XYZ") {
		t.Fatalf("emails: %+v", out.sent)
	}

	// The vendor corrects the address, and the mail server goes down.
	f.call(422, "PATCH", "/v1/shop", vendor, fields{"email": "nope"})
	f.call(422, "PATCH", "/v1/shop", vendor, fields{})
	f.call(204, "PATCH", "/v1/shop", vendor, fields{"email": "Orders@Bean.example"})
	if s := f.me(vendor).Shop; s.Email != "orders@bean.example" || s.Currency != shop.Currency {
		t.Fatalf("shop: %+v", s)
	}
	buy()
	f.answerPhone(200, 0, 1000)
	out.down, out.tries = true, 0
	send()
	send()
	if out.tries != 1 {
		t.Fatalf("%d tries at once", out.tries)
	}
	out.down = false
	f.now = f.now.Add(61 * time.Second)
	send()
	if len(out.sent) != 2 || out.sent[1].To != "orders@bean.example" {
		t.Fatalf("emails after the server came back: %+v", out.sent)
	}

	// Nobody wants an email about an order from days ago.
	buy()
	f.answerPhone(200, 0, 1000)
	f.now = f.now.Add(49 * time.Hour)
	send()
	if len(out.sent) != 2 {
		t.Fatal("sent an old order email")
	}
}
