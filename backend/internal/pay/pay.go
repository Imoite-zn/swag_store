// Package pay takes payments through M-Pesa and Pesapal, straight into the
// account whose keys it is given.
package pay

import (
	"bytes"
	"context"
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"time"
)

const (
	MPesa   = "mpesa"
	Pesapal = "pesapal"
	Manual  = "manual" // recorded by staff
)

// ErrKeys means the provider did not accept the account's keys.
var ErrKeys = errors.New("the provider did not accept these keys")

// Charge is one payment to collect.
type Charge struct {
	ID          string // our reference, unique for each attempt
	Secret      string // identifies the payment in callback addresses
	AmountMinor int64
	Currency    string
	Phone       string // 2547XXXXXXXX
	Email       string
	Name        string
	Description string
}

// Started is a payment waiting for the customer.
type Started struct {
	Ref         string // the provider's reference
	RedirectURL string // where to send the customer, if they must go somewhere
}

type State int

const (
	Pending State = iota
	Paid
	Failed
)

type Result struct {
	State   State
	Receipt string
	Message string // why it failed, worded for the customer
}

// Config says where the providers are and how they can reach us.
type Config struct {
	PublicURL  string // https address of this API
	MPesaURL   string
	PesapalURL string
}

const (
	liveMPesa      = "https://api.safaricom.co.ke"
	sandboxMPesa   = "https://sandbox.safaricom.co.ke"
	livePesapal    = "https://pay.pesapal.com/v3"
	sandboxPesapal = "https://cybqa.pesapal.com/pesapalv3"
)

// NewConfig picks the providers' real systems or their test ones.
func NewConfig(publicURL string, live bool) Config {
	c := Config{strings.TrimRight(publicURL, "/"), sandboxMPesa, sandboxPesapal}
	if live {
		c.MPesaURL, c.PesapalURL = liveMPesa, livePesapal
	}
	return c
}

type Client struct {
	cfg  Config
	http *http.Client

	mu     sync.Mutex
	tokens map[[32]byte]token
}

type token struct {
	value   string
	expires time.Time
}

func New(cfg Config) *Client {
	return &Client{cfg: cfg, tokens: map[[32]byte]token{},
		http: &http.Client{
			Timeout: 12 * time.Second,
			// Requests carry keys, so never follow them somewhere else.
			CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
		}}
}

// cached returns a login token for these keys, fetching one when needed.
func (c *Client) cached(key, secret string, fetch func() (string, time.Duration, error)) (string, error) {
	id := sha256.Sum256([]byte(key + "\x00" + secret))
	c.mu.Lock()
	t := c.tokens[id]
	c.mu.Unlock()
	if time.Now().Before(t.expires) {
		return t.value, nil
	}
	value, life, err := fetch()
	if err != nil {
		return "", err
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	for k, old := range c.tokens {
		if time.Now().After(old.expires) {
			delete(c.tokens, k)
		}
	}
	c.tokens[id] = token{value, time.Now().Add(life)}
	return value, nil
}

// send makes a JSON request and returns the status and the reply.
func (c *Client) send(ctx context.Context, method, address string, header http.Header, body, into any) (int, error) {
	var reader io.Reader
	if body != nil {
		raw, err := json.Marshal(body)
		if err != nil {
			return 0, err
		}
		reader = bytes.NewReader(raw)
	}
	req, err := http.NewRequestWithContext(ctx, method, address, reader)
	if err != nil {
		return 0, err
	}
	for k, v := range header {
		req.Header[k] = v
	}
	req.Header.Set("Accept", "application/json")
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	res, err := c.http.Do(req)
	if err != nil {
		return 0, err
	}
	defer res.Body.Close()
	raw, err := io.ReadAll(io.LimitReader(res.Body, 1<<20))
	if err != nil {
		return res.StatusCode, err
	}
	if err := json.Unmarshal(raw, into); err != nil && res.StatusCode < 300 {
		return res.StatusCode, fmt.Errorf("unreadable reply from %s", req.URL.Host)
	}
	return res.StatusCode, nil
}

func bearer(t string) http.Header { return http.Header{"Authorization": {"Bearer " + t}} }

// decimals is how many digits a currency has after the point. Keep it in step
// with lib/models/money.dart.
func decimals(currency string) int {
	if currency == "UGX" || currency == "RWF" {
		return 0
	}
	return 2
}

// major writes an amount in whole units, such as 1250.50.
func major(minor int64, currency string) json.Number {
	if decimals(currency) == 0 {
		return json.Number(fmt.Sprint(minor))
	}
	return json.Number(fmt.Sprintf("%d.%02d", minor/100, minor%100))
}

func safeRedirect(address string) bool {
	u, err := url.Parse(address)
	return err == nil && u.Scheme == "https" && u.Host != ""
}

// Vault encrypts vendors' keys for storage.
type Vault struct{ aead cipher.AEAD }

// NewVault takes 32 random bytes in base64.
func NewVault(key string) (*Vault, error) {
	raw, err := base64.StdEncoding.DecodeString(key)
	if err != nil || len(raw) != 32 {
		return nil, errors.New("must be 32 random bytes in base64: openssl rand -base64 32")
	}
	block, err := aes.NewCipher(raw)
	if err != nil {
		return nil, err
	}
	aead, err := cipher.NewGCM(block)
	return &Vault{aead}, err
}

// Seal encrypts v. It can only be opened with the same owner, so one shop's
// keys can't be moved to another in the database.
func (v *Vault) Seal(owner string, value any) ([]byte, error) {
	raw, err := json.Marshal(value)
	if err != nil {
		return nil, err
	}
	nonce := make([]byte, v.aead.NonceSize())
	rand.Read(nonce)
	return v.aead.Seal(nonce, nonce, raw, []byte(owner)), nil
}

func (v *Vault) Open(owner string, sealed []byte, into any) error {
	n := v.aead.NonceSize()
	if len(sealed) < n {
		return errors.New("stored keys are damaged")
	}
	raw, err := v.aead.Open(nil, sealed[:n], sealed[n:], []byte(owner))
	if err != nil {
		return errors.New("stored keys can't be opened: was PAYMENTS_KEY changed?")
	}
	return json.Unmarshal(raw, into)
}
