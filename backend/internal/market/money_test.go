package market

import "testing"

func TestMoney(t *testing.T) {
	for _, c := range []struct {
		minor    int64
		currency string
		want     string
	}{
		{100, "KES", "KES 1"}, {99900, "KES", "KES 999"}, {125000, "KES", "KES 1,250"},
		{123456705, "KES", "KES 1,234,567.05"}, {5000, "UGX", "UGX 5,000"}, {50, "USD", "USD 0.50"},
	} {
		if got := Money(c.minor, c.currency); got != c.want {
			t.Errorf("Money(%d, %s) = %q, want %q", c.minor, c.currency, got, c.want)
		}
	}
}
