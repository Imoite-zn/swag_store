// Package market holds the marketplace's types and rules.
package market

import (
	"encoding/json"
	"fmt"
	"net/mail"
	"regexp"
	"slices"
	"strings"
	"time"
	"unicode/utf8"
)

const DefaultCurrency = "KES"

// Values the app also knows by name. Keep them in step with the enums in
// lib/models and the lists in lib/models/money.dart and vendor.dart.
var (
	Currencies = []string{"KES", "UGX", "TZS", "RWF", "ETB", "NGN", "GHS", "ZAR", "USD", "EUR", "GBP"}
	Categories = []string{"freshProduce", "pantry", "dairyEggs", "drinks", "wellness", "bodyCare", "baby"}
	Diets      = []string{"vegan", "glutenFree", "dairyFree", "noAddedSugar", "raw"}
	Arts       = []string{"apple", "avocado", "greens", "carrot", "berries", "bottle", "jar", "pouch", "carton", "eggs", "tube"}
	Placements = []string{"hero", "side", "inline"}

	CertifyingBodies = []string{"USDA Organic", "EU Organic", "Soil Association", "Ecocert",
		"COSMOS Organic", "Kilimohai", "Other accredited body"}
)

// prohibitedTerms can't appear in a certified-organic ingredient list.
var prohibitedTerms = []string{
	"acesulfame", "artificial", "aspartame", "bha", "bht", "formaldehyde",
	"genetically modified", "glyphosate", "high fructose corn syrup",
	"monosodium glutamate", "msg", "paraben", "parabens", "methylparaben",
	"propylparaben", "phthalate", "phthalates", "potassium sorbate",
	"sodium benzoate", "sodium laureth sulfate", "sodium lauryl sulfate",
	"sucralose", "synthetic", "tartrazine",
}

var (
	prohibited = regexp.MustCompile(`(?i)\b(` + strings.Join(prohibitedTerms, "|") + `)\b`)
	hexColor   = regexp.MustCompile(`^#[0-9A-Fa-f]{6}$`)
)

// maxPrice keeps basket totals well inside what a browser can add exactly.
const maxPrice = 1_000_000_000_00

// Problem is a mistake in what the caller sent, worded for them to read.
type Problem string

func (p Problem) Error() string { return string(p) }

// Date is a calendar day, written as 2006-01-02 in JSON.
type Date struct{ time.Time }

func (d Date) MarshalJSON() ([]byte, error) { return json.Marshal(d.Format(time.DateOnly)) }

func (d *Date) UnmarshalJSON(b []byte) error {
	var s string
	if err := json.Unmarshal(b, &s); err != nil {
		return err
	}
	t, err := time.Parse(time.DateOnly, s)
	d.Time = t
	return err
}

type Certificate struct {
	Body    string `json:"body"`
	Number  string `json:"number"`
	Expires Date   `json:"expires"`
}

type Shop struct {
	ID          string      `json:"id"`
	Name        string      `json:"name"`
	Tagline     string      `json:"tagline"`
	Location    string      `json:"location"`
	Email       string      `json:"email,omitempty"` // for the owner and staff only
	Color       string      `json:"color"`
	Currency    string      `json:"currency"`
	Certificate Certificate `json:"certificate"`
	Status      string      `json:"status"`
	// Plan is the stall plan last paid for. For the owner and staff only.
	Plan      *string `json:"plan"`
	PlanUntil *Date   `json:"planUntil"` // the last day it covers
	// Open is true when the shop is approved and its certificate and plan are
	// both current.
	Open     bool       `json:"open"`
	Delivery []Delivery `json:"delivery"`
	Payments []string   `json:"payments"` // the ways to pay the vendor has switched on
}

type Product struct {
	ID            string   `json:"id"`
	ShopID        string   `json:"shopId"`
	ShopName      string   `json:"shopName"`
	Name          string   `json:"name"`
	Description   string   `json:"description"`
	Ingredients   string   `json:"ingredients"`
	Category      string   `json:"category"`
	PriceMinor    int64    `json:"priceMinor"`
	OldPriceMinor *int64   `json:"oldPriceMinor"`
	Currency      string   `json:"currency"`
	Unit          string   `json:"unit"`
	Art           string   `json:"art"`
	Color         string   `json:"color"`
	Diets         []string `json:"diets"`
	Sponsored     bool     `json:"sponsored"`
	Status        string   `json:"status"`
}

type AdArt struct {
	Kind  string `json:"kind"`
	Color string `json:"color"`
}

type Ad struct {
	ID         string     `json:"id"`
	Placement  string     `json:"placement"`
	Advertiser string     `json:"advertiser"`
	Headline   string     `json:"headline"`
	Body       string     `json:"body"`
	CTA        string     `json:"cta"`
	Background string     `json:"background"`
	Art        []AdArt    `json:"art"`
	ShopID     *string    `json:"shopId"`
	Category   *string    `json:"category"`
	URL        *string    `json:"url"` // an outside business's website
	StartsAt   *time.Time `json:"startsAt"`
	EndsAt     *time.Time `json:"endsAt"`
	Status     string     `json:"status"`
	Weeks      *int       `json:"weeks"`
	PriceMinor int64      `json:"priceMinor"` // KES; 0 is included in a plan
	Paid       bool       `json:"paid"`
}

type Catalog struct {
	Shops    []Shop    `json:"shops"`
	Products []Product `json:"products"`
	Ads      []Ad      `json:"ads"`

	Plans    []Plan           `json:"plans"`
	AdPrices map[string]int64 `json:"adPrices"` // KES a week, by placement
	// Payments are the ways to pay Mezens itself, for plans and ads.
	Payments []string `json:"payments"`
}

// text trims *s and checks its length.
func text(label string, s *string, max int) error {
	*s = strings.TrimSpace(*s)
	switch {
	case *s == "":
		return Problem(label + " is required.")
	case utf8.RuneCountInString(*s) > max:
		return Problem(fmt.Sprintf("%s must be %d characters or fewer.", label, max))
	case strings.ContainsRune(*s, 0):
		return Problem(label + " contains characters that can't be saved.")
	}
	return nil
}

func oneOf(label, value string, allowed []string) error {
	if !slices.Contains(allowed, value) {
		return Problem("Choose a valid " + label + ".")
	}
	return nil
}

func color(value string) error {
	if !hexColor.MatchString(value) {
		return Problem("Choose a valid colour.")
	}
	return nil
}

func first(errs ...error) error {
	for _, err := range errs {
		if err != nil {
			return err
		}
	}
	return nil
}

// NormalizeEmail returns the address in the form it's stored in.
func NormalizeEmail(s string) (string, error) {
	s = strings.ToLower(strings.TrimSpace(s))
	a, err := mail.ParseAddress(s)
	if err != nil || a.Address != s || len(s) > 254 ||
		!strings.Contains(s[strings.LastIndex(s, "@"):], ".") {
		return "", Problem("Enter an email address like name@example.com.")
	}
	return s, nil
}

func ValidCurrency(c string) error { return oneOf("currency", c, Currencies) }

// Check tidies a shop application and reports the first problem with it.
func (s *Shop) Check(today time.Time) error {
	if s.Currency == "" {
		s.Currency = DefaultCurrency
	}
	if s.Color == "" {
		s.Color = "#0B5D3B"
	}
	email, emailErr := NormalizeEmail(s.Email)
	s.Email = email
	if err := first(
		text("Shop name", &s.Name, 60),
		text("Description", &s.Tagline, 120),
		text("Location", &s.Location, 120),
		emailErr,
		ValidCurrency(s.Currency),
		color(s.Color),
		oneOf("certifying body", s.Certificate.Body, CertifyingBodies),
		text("Certificate number", &s.Certificate.Number, 80),
	); err != nil {
		return err
	}
	if utf8.RuneCountInString(s.Certificate.Number) < 5 {
		return Problem("Enter the full certificate number.")
	}
	if s.Certificate.Expires.Before(today) {
		return Problem("This certificate has expired. Renew it before opening a shop.")
	}
	return nil
}

// Prohibited lists the banned terms found in an ingredient list.
func Prohibited(ingredients string) []string {
	var found []string
	for _, term := range prohibited.FindAllString(strings.Join(strings.Fields(ingredients), " "), -1) {
		if term = strings.ToLower(term); !slices.Contains(found, term) {
			found = append(found, term)
		}
	}
	return found
}

// Check tidies a listing and reports the first problem with it. An empty
// currency is left for the store to fill in from the shop.
func (p *Product) Check() error {
	if err := first(
		text("Product name", &p.Name, 80),
		text("Description", &p.Description, 1000),
		text("Ingredient list", &p.Ingredients, 2000),
		text("Size or weight", &p.Unit, 40),
		oneOf("category", p.Category, Categories),
		oneOf("picture", p.Art, Arts),
		color(p.Color),
	); err != nil {
		return err
	}
	if p.Currency != "" {
		if err := ValidCurrency(p.Currency); err != nil {
			return err
		}
	}
	if p.PriceMinor <= 0 {
		return Problem("Enter a price above zero.")
	}
	if p.PriceMinor > maxPrice {
		return Problem("That price is too high.")
	}
	if p.OldPriceMinor != nil && (*p.OldPriceMinor <= p.PriceMinor || *p.OldPriceMinor > maxPrice) {
		return Problem("The old price must be higher than the new one.")
	}
	slices.Sort(p.Diets)
	p.Diets = slices.Compact(p.Diets)
	if p.Diets == nil {
		p.Diets = []string{}
	}
	for _, d := range p.Diets {
		if err := oneOf("diet", d, Diets); err != nil {
			return err
		}
	}
	if found := Prohibited(p.Ingredients); len(found) > 0 {
		return Problem("Not allowed in organic products: " + strings.Join(found, ", ") + ".")
	}
	return nil
}

// Check tidies an ad and reports the first problem with it.
func (a *Ad) Check() error {
	if err := first(
		oneOf("placement", a.Placement, Placements),
		text("Advertiser", &a.Advertiser, 60),
		text("Headline", &a.Headline, 60),
		text("Body", &a.Body, 120),
		text("Button text", &a.CTA, 24),
		color(a.Background),
	); err != nil {
		return err
	}
	links := 0
	for _, link := range []*string{a.ShopID, a.Category, a.URL} {
		if link != nil {
			links++
		}
	}
	if links != 1 {
		return Problem("Link the ad to one shop, category or website.")
	}
	if a.URL != nil {
		if err := website(a.URL); err != nil {
			return err
		}
	}
	if a.Category != nil {
		if err := oneOf("category", *a.Category, Categories); err != nil {
			return err
		}
	}
	if len(a.Art) < 1 || len(a.Art) > 3 {
		return Problem("Choose between one and three pictures.")
	}
	for _, art := range a.Art {
		if err := first(oneOf("picture", art.Kind, Arts), color(art.Color)); err != nil {
			return err
		}
	}
	if a.StartsAt != nil && a.EndsAt != nil && !a.EndsAt.After(*a.StartsAt) {
		return Problem("The ad must end after it starts.")
	}
	return nil
}
