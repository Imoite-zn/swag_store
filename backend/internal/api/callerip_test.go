package api

import (
	"net/http/httptest"
	"testing"
)

func TestCallerIP(t *testing.T) {
	r := httptest.NewRequest("GET", "/", nil)
	r.RemoteAddr = "10.0.0.1:1234"
	r.Header.Set("X-Forwarded-For", "6.6.6.6, 2.2.2.2")
	for _, test := range []struct {
		opts   Options
		header string
		want   string
	}{
		{Options{}, "3.3.3.3", "10.0.0.1"}, // nothing the caller sends is believed
		{Options{TrustProxy: true}, "3.3.3.3", "2.2.2.2"},
		{Options{ClientIPHeader: "CF-Connecting-IP"}, "3.3.3.3", "3.3.3.3"},
		{Options{ClientIPHeader: "CF-Connecting-IP"}, "", "10.0.0.1"},
	} {
		r.Header.Set("CF-Connecting-IP", test.header)
		if got := (&Server{opts: test.opts}).callerIP(r); got != test.want {
			t.Errorf("%+v: got %s, want %s", test.opts, got, test.want)
		}
	}
}
