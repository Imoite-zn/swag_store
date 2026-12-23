package mail

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"strings"

	"github.com/imoite-zn/swag_store/backend/internal/market"
	"github.com/imoite-zn/swag_store/backend/internal/store"
)

// SendOrders tells shops about every newly paid order. One that can't be sent
// is tried again later. A failure ends this round, because the mail server is
// probably down for the others too.
func SendOrders(ctx context.Context, st *store.Store, sender Sender, appURL string) {
	for ctx.Err() == nil {
		o, to, err := st.NextOrderEmail(ctx)
		if errors.Is(err, store.ErrNotFound) {
			return
		}
		if err != nil {
			slog.Error("find order emails", "error", err)
			return
		}
		if err := sender.Send(ctx, OrderMessage(o, to, appURL)); err != nil {
			slog.Warn("order email not sent", "order", o.Number, "error", err)
			return
		}
		if err := st.OrderEmailSent(ctx, o.ID); err != nil {
			slog.Error("record order email", "order", o.Number, "error", err)
		}
	}
}

// OrderMessage tells a shop what to prepare, who for and how to deliver it.
// appURL is the app's web address, or empty.
func OrderMessage(o market.Order, to, appURL string) Message {
	money := func(minor int64) string { return market.Money(minor, o.Currency) }
	var b strings.Builder
	line := func(format string, args ...any) { fmt.Fprintf(&b, format+"\n", args...) }

	line("%s has a new order, and it is paid for.\n", o.ShopName)
	line("ORDER %d", o.Number)
	for _, i := range o.Items {
		line("%d x %s, %s: %s", i.Quantity, i.Name, i.Unit, money(i.PriceMinor*int64(i.Quantity)))
	}
	delivery := "free"
	if o.DeliveryMinor > 0 {
		delivery = money(o.DeliveryMinor)
	}
	line("%s: %s", o.DeliveryName, delivery)
	line("Total: %s", money(o.TotalMinor))
	for _, p := range o.Payments {
		method := map[string]string{"mpesa": "M-Pesa", "pesapal": "Pesapal"}[p.Method]
		if p.Receipt != "" {
			method += ", receipt " + p.Receipt
		}
		line("Paid %s with %s", money(p.AmountMinor), method)
	}

	line("\nCUSTOMER")
	line("%s\n%s", o.Name, o.Phone)
	if o.Email != "" {
		line("%s", o.Email)
	}
	if o.DeliveryKind == "pickup" {
		line("Collecting in person")
	} else {
		line("Deliver to: %s", o.Address)
	}
	if o.Note != "" {
		line("Note: %s", o.Note)
	}

	if appURL != "" {
		line("\nUpdate the order here:\n%s/#/sell/orders", strings.TrimRight(appURL, "/"))
	} else {
		line("\nUpdate the order in the Mezens app, under Sell, then Orders.")
	}
	return Message{ID: "order-" + o.ID, To: to, ReplyTo: o.Email,
		Subject: fmt.Sprintf("New order %d, %s", o.Number, money(o.TotalMinor)), Text: b.String()}
}
