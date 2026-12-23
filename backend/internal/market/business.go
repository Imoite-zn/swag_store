package market

import (
	"fmt"
	"net/url"
	"regexp"
	"strings"
	"time"
)

// Plan is a stall plan, paid for a year at a time.
type Plan struct {
	ID          string `json:"id"`
	Name        string `json:"name"`
	PriceMinor  int64  `json:"priceMinor"`  // KES
	MaxProducts *int   `json:"maxProducts"` // nil is no limit
	MaxDelivery int    `json:"maxDelivery"`
	MaxPromoted int    `json:"maxPromoted"`
	BannerWeeks int    `json:"bannerWeeks"` // home page banner weeks included each year
	Rank        int    `json:"-"`
}

var DeliveryKinds = []string{"pickup", "rider", "courier"}

// Delivery is one way a shop gets orders to people.
type Delivery struct {
	ID       string `json:"id"`
	Kind     string `json:"kind"`
	Name     string `json:"name"`
	Details  string `json:"details"` // where it covers and how long it takes
	FeeMinor int64  `json:"feeMinor"`
	FreeOver *int64 `json:"freeOver"` // free when the goods come to at least this
	Currency string `json:"currency"`
}

// Fee is what this option costs for goods worth subtotal.
func (d Delivery) Fee(subtotal int64) int64 {
	if d.FreeOver != nil && subtotal >= *d.FreeOver {
		return 0
	}
	return d.FeeMinor
}

func (d *Delivery) Check() error {
	if err := first(
		oneOf("delivery method", d.Kind, DeliveryKinds),
		text("Delivery name", &d.Name, 40),
		text("Delivery details", &d.Details, 140),
	); err != nil {
		return err
	}
	if d.FeeMinor < 0 || d.FeeMinor > maxPrice {
		return Problem("Enter a delivery fee of zero or more.")
	}
	if d.FreeOver != nil && (*d.FreeOver <= 0 || *d.FreeOver > maxPrice) {
		return Problem("Enter a free delivery amount above zero, or leave it empty.")
	}
	return nil
}

type OrderItem struct {
	ProductID  string `json:"productId,omitempty"` // when placing the order
	Name       string `json:"name"`
	Unit       string `json:"unit"`
	PriceMinor int64  `json:"priceMinor"`
	Quantity   int    `json:"quantity"`
}

type Order struct {
	ID            string      `json:"id"`
	Number        int64       `json:"number"`
	ShopID        string      `json:"shopId"`
	ShopName      string      `json:"shopName"`
	Items         []OrderItem `json:"items"`
	Name          string      `json:"name"`
	Phone         string      `json:"phone"`
	Email         string      `json:"email"`
	Address       string      `json:"address"`
	Note          string      `json:"note"`
	DeliveryID    string      `json:"deliveryId,omitempty"` // when placing the order
	DeliveryKind  string      `json:"deliveryKind"`
	DeliveryName  string      `json:"deliveryName"`
	Currency      string      `json:"currency"`
	SubtotalMinor int64       `json:"subtotalMinor"`
	DeliveryMinor int64       `json:"deliveryMinor"`
	TotalMinor    int64       `json:"totalMinor"`
	Status        string      `json:"status"`
	CreatedAt     time.Time   `json:"createdAt"`
	// Payments that arrived. Two mean the customer paid twice.
	Payments []Receipt `json:"payments"`
}

type Receipt struct {
	Method      string `json:"method"`
	Receipt     string `json:"receipt"`
	AmountMinor int64  `json:"amountMinor"`
}

const (
	maxLines    = 100
	maxQuantity = 99
)

// Check tidies an order and reports the first problem with it. Prices are
// always worked out by the store.
func (o *Order) Check() error {
	o.Note = strings.TrimSpace(o.Note)
	if o.Note != "" {
		if err := text("Note", &o.Note, 300); err != nil {
			return err
		}
	}
	if o.Email = strings.TrimSpace(o.Email); o.Email != "" {
		var err error
		if o.Email, err = NormalizeEmail(o.Email); err != nil {
			return err
		}
	}
	if err := text("Name", &o.Name, 80); err != nil {
		return err
	}
	phone, err := contactPhone(o.Phone)
	if err != nil {
		return err
	}
	o.Phone = phone
	if len(o.Items) == 0 || len(o.Items) > maxLines {
		return Problem("Your basket is empty or too big for one order.")
	}
	seen := map[string]bool{}
	for _, item := range o.Items {
		if item.Quantity < 1 || item.Quantity > maxQuantity || seen[item.ProductID] {
			return Problem(fmt.Sprintf("Choose between 1 and %d of each product.", maxQuantity))
		}
		seen[item.ProductID] = true
	}
	return nil
}

// CheckAddress needs an address unless the customer is collecting.
func (o *Order) CheckAddress() error {
	if o.DeliveryKind == "pickup" {
		o.Address = ""
		return nil
	}
	return text("Delivery address", &o.Address, 300)
}

var (
	phoneNoise = strings.NewReplacer(" ", "", "-", "", "(", "", ")", "", ".", "")
	anyPhone   = regexp.MustCompile(`^\+?\d{9,15}$`)
	mpesaPhone = regexp.MustCompile(`^(?:\+?254|0)([17]\d{8})$`)
)

func contactPhone(s string) (string, error) {
	s = phoneNoise.Replace(strings.TrimSpace(s))
	if !anyPhone.MatchString(s) {
		return "", Problem("Enter a phone number, such as 0712 345 678.")
	}
	return s, nil
}

// MPesaPhone returns a Kenyan mobile number the way Safaricom wants it.
func MPesaPhone(s string) (string, error) {
	m := mpesaPhone.FindStringSubmatch(phoneNoise.Replace(strings.TrimSpace(s)))
	if m == nil {
		return "", Problem("Enter the M-Pesa number, such as 0712 345 678.")
	}
	return "254" + m[1], nil
}

// Payment is one attempt to pay for an order, a stall plan or an ad.
type Payment struct {
	ID          string     `json:"id"`
	Subject     string     `json:"subject"`
	Method      string     `json:"method"`
	AmountMinor int64      `json:"amountMinor"`
	Currency    string     `json:"currency"`
	Status      string     `json:"status"`
	Message     string     `json:"message"`
	Receipt     string     `json:"receipt"`
	RedirectURL string     `json:"redirectUrl,omitempty"`
	PaidAt      *time.Time `json:"paidAt"`
}

const MaxAdWeeks = 12

func website(address *string) error {
	*address = strings.TrimSpace(*address)
	u, err := url.Parse(*address)
	if err != nil || u.Scheme != "https" || u.User != nil || !strings.Contains(u.Hostname(), ".") || len(*address) > 500 {
		return Problem("Enter a website address that starts with https://")
	}
	return nil
}
