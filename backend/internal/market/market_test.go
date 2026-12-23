package market

import (
	"slices"
	"testing"
)

func TestProhibited(t *testing.T) {
	for in, want := range map[string][]string{
		"Organic beans":         nil,
		"Organic abhatta flour": nil, // contains "bha", but not as a word
		"BHT":                   {"bht"},
		"Beans, Sodium  Benzoate, sodium\nbenzoate, MSG": {"sodium benzoate", "msg"},
	} {
		if got := Prohibited(in); !slices.Equal(got, want) {
			t.Errorf("Prohibited(%q) = %v, want %v", in, got, want)
		}
	}
}

func TestNormalizeEmail(t *testing.T) {
	if got, err := NormalizeEmail("  Jo@Example.COM "); err != nil || got != "jo@example.com" {
		t.Errorf("got %q, %v", got, err)
	}
	for _, bad := range []string{"", "jo", "jo@example", "Jo <jo@example.com>", "a@b.c, d@e.f"} {
		if _, err := NormalizeEmail(bad); err == nil {
			t.Errorf("%q was accepted", bad)
		}
	}
}
