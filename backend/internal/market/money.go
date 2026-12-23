package market

import (
	"fmt"
	"strconv"
)

// Decimals is how many digits a currency has after the point. Keep it in step
// with lib/models/money.dart.
func Decimals(currency string) int {
	switch currency {
	case "UGX", "RWF":
		return 0
	}
	return 2
}

// Money writes an amount the way the app does: KES 1,250 or USD 3.50.
func Money(minor int64, currency string) string {
	whole, cents := minor, int64(0)
	if Decimals(currency) == 2 {
		whole, cents = minor/100, minor%100
	}
	digits := strconv.FormatInt(whole, 10)
	for i := len(digits) - 3; i > 0; i -= 3 {
		digits = digits[:i] + "," + digits[i:]
	}
	if cents > 0 {
		digits += fmt.Sprintf(".%02d", cents)
	}
	return currency + " " + digits
}
