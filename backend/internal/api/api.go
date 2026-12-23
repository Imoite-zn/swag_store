// Package api serves the marketplace over HTTP as JSON.
package api

import (
	"context"
	"crypto/rand"
	"encoding/json"
	"errors"
	"log/slog"
	"net"
	"net/http"
	"regexp"
	"slices"
	"strings"
	"sync"
	"time"
	"unicode/utf8"

	"golang.org/x/crypto/bcrypt"

	"github.com/imoite-zn/swag_store/backend/internal/mail"
	"github.com/imoite-zn/swag_store/backend/internal/market"
	"github.com/imoite-zn/swag_store/backend/internal/pay"
	"github.com/imoite-zn/swag_store/backend/internal/store"
)

const (
	sessionLength = 30 * 24 * time.Hour
	maxBody       = 64 << 10
)

type Options struct {
	// AllowedOrigins are the sites whose pages may call the API. "*" allows
	// any, which is safe here because requests never rely on cookies.
	AllowedOrigins []string
	// TrustProxy reads the caller's address from X-Forwarded-For. Turn it on
	// only behind a proxy that sets that header.
	TrustProxy bool
	// ClientIPHeader names a header that holds only the caller's address, such
	// as CF-Connecting-IP. It is used first. Set it only when every request
	// passes a proxy that overwrites that header.
	ClientIPHeader string

	// Payments takes money. Without it, checkout is switched off.
	Payments *pay.Client
	// Vault encrypts vendors' payment keys. Needed whenever Payments is set.
	Vault *pay.Vault
	// MPesa and Pesapal are Mezens's own keys, for stall plans and ads. Either
	// can be nil.
	MPesa   *pay.MPesaKeys
	Pesapal *pay.PesapalKeys

	// Mail and AppURL, the web app's address, are for emails with links.
	// Without both, password reset is switched off and nobody is asked to
	// confirm their email address.
	Mail   mail.Sender
	AppURL string
}

type Server struct {
	http.Handler
	store   *store.Store
	opts    Options
	limiter *limiter
	ownIPN  ownIPN

	background sync.WaitGroup // emails being sent
}

// Wait returns once no emails are being sent.
func (s *Server) Wait() { s.background.Wait() }

type handler func(w http.ResponseWriter, r *http.Request) error
type userHandler func(w http.ResponseWriter, r *http.Request, u store.User) error

// statusError is an error with a message meant for the person using the app.
type statusError struct {
	status  int
	message string
}

func (e statusError) Error() string { return e.message }

var (
	errSignIn   = statusError{http.StatusUnauthorized, "Sign in to continue."}
	errStaff    = statusError{http.StatusForbidden, "Only staff can do this."}
	errMissing  = statusError{http.StatusNotFound, "That no longer exists."}
	errReviewed = statusError{http.StatusConflict, "This is no longer waiting for review."}
	errTooMany  = statusError{http.StatusTooManyRequests, "Too many attempts. Wait 15 minutes and try again."}
	errNotFound = statusError{http.StatusNotFound, "That could not be found."}
	errBadLogin = statusError{http.StatusUnauthorized, "That email and password do not match."}
)

func New(st *store.Store, opts Options) *Server {
	s := &Server{store: st, opts: opts, limiter: newLimiter(15 * time.Minute)}
	mux := http.NewServeMux()
	public := func(pattern string, h handler) { mux.HandleFunc(pattern, s.wrap(h)) }
	user := func(pattern string, h userHandler) { public(pattern, s.signedIn(h)) }
	staff := func(pattern string, h userHandler) { public(pattern, s.staffOnly(h)) }

	public("GET /healthz", s.health)
	public("GET /v1/catalog", s.catalog)

	public("POST /v1/auth/register", s.register)
	public("POST /v1/auth/login", s.login)
	public("POST /v1/auth/forgot", s.forgotPassword)
	public("POST /v1/auth/confirm", s.confirmEmail)
	user("POST /v1/auth/confirm/send", s.resendConfirmation)
	public("POST /v1/auth/reset", s.resetPassword)
	public("POST /v1/auth/logout", s.logout)
	user("GET /v1/me", s.me)

	user("PUT /v1/shop", s.confirmed(s.applyForShop))
	user("PATCH /v1/shop", s.updateShop)
	user("POST /v1/shop/products", s.addProduct)
	user("DELETE /v1/shop/products/{id}", s.removeProduct)

	user("PATCH /v1/shop/products/{id}", s.promote)
	user("PUT /v1/shop/delivery", s.setDelivery)
	user("PUT /v1/shop/payments/{method}", s.setPaymentKeys)
	user("PATCH /v1/shop/payments/{method}", s.switchPayments)
	user("DELETE /v1/shop/payments/{method}", s.removePaymentKeys)
	user("GET /v1/shop/orders", s.shopOrders)
	user("POST /v1/shop/orders/{id}", s.moveOrder)
	user("POST /v1/shop/plan", s.payForPlan)

	user("POST /v1/ads/bookings", s.confirmed(s.bookAd))
	user("DELETE /v1/ads/bookings/{id}", s.cancelAd)
	user("POST /v1/ads/bookings/{id}/pay", s.payForAd)

	public("POST /v1/orders", s.placeOrder)
	public("GET /v1/orders/{id}", s.order)
	public("POST /v1/orders/{id}/pay", s.payForOrder)
	public("GET /v1/payments/{id}", s.payment)
	public("POST /v1/callbacks/mpesa/{secret}", s.mpesaCallback)
	public("GET /v1/callbacks/pesapal", s.pesapalCallback)
	public("POST /v1/callbacks/pesapal", s.pesapalCallback)
	public("GET /v1/callbacks/pesapal/done", s.pesapalDone)

	staff("GET /v1/review", s.pending)
	staff("POST /v1/review/ads/{id}", s.review(st.ReviewAd))
	staff("POST /v1/review/payments", s.recordPayment)
	staff("GET /v1/income", s.income)
	staff("POST /v1/review/shops/{id}", s.review(st.ReviewShop))
	staff("POST /v1/review/products/{id}", s.review(st.ReviewProduct))
	staff("GET /v1/ads", s.ads)
	staff("POST /v1/ads", s.addAd)
	staff("DELETE /v1/ads/{id}", s.removeAd)

	public("/", func(http.ResponseWriter, *http.Request) error {
		return statusError{http.StatusNotFound, "There is nothing at this address."}
	})
	s.Handler = s.cors(mux)
	return s
}

// ---- Plumbing ----

func (s *Server) cors(next http.Handler) http.Handler {
	any := slices.Contains(s.opts.AllowedOrigins, "*")
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		h := w.Header()
		origin := r.Header.Get("Origin")
		if any {
			h.Set("Access-Control-Allow-Origin", "*")
		} else {
			h.Add("Vary", "Origin")
			if slices.Contains(s.opts.AllowedOrigins, origin) {
				h.Set("Access-Control-Allow-Origin", origin)
			}
		}
		if r.Method == http.MethodOptions && r.Header.Get("Access-Control-Request-Method") != "" {
			h.Set("Access-Control-Allow-Methods", "GET, POST, PUT, PATCH, DELETE")
			h.Set("Access-Control-Allow-Headers", "Authorization, Content-Type")
			h.Set("Access-Control-Max-Age", "3600")
			w.WriteHeader(http.StatusNoContent)
			return
		}
		h.Set("X-Content-Type-Options", "nosniff")
		h.Set("Cache-Control", "no-store")
		next.ServeHTTP(w, r)
	})
}

// wrap turns a handler's error into a JSON reply. Unexpected errors are logged
// and hidden from the caller.
func (s *Server) wrap(h handler) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		r.Body = http.MaxBytesReader(w, r.Body, maxBody)
		err := h(w, r)
		if err == nil {
			return
		}
		var known statusError
		var problem market.Problem
		switch {
		case errors.As(err, &known):
		case errors.As(err, &problem):
			known = statusError{http.StatusUnprocessableEntity, string(problem)}
		case errors.Is(err, context.Canceled) && r.Context().Err() != nil:
			return // the caller hung up
		default:
			slog.Error("request failed", "method", r.Method, "path", r.URL.Path, "error", err)
			known = statusError{http.StatusInternalServerError, "Something went wrong on our side. Try again."}
		}
		reply(w, known.status, map[string]string{"error": known.message})
	}
}

func reply(w http.ResponseWriter, status int, body any) error {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	if err := json.NewEncoder(w).Encode(body); err != nil {
		slog.Warn("reply not sent", "error", err)
	}
	return nil
}

func done(w http.ResponseWriter) error {
	w.WriteHeader(http.StatusNoContent)
	return nil
}

func read(r *http.Request, into any) error {
	if err := json.NewDecoder(r.Body).Decode(into); err != nil {
		var tooBig *http.MaxBytesError
		if errors.As(err, &tooBig) {
			return statusError{http.StatusRequestEntityTooLarge, "That is too long to send."}
		}
		return statusError{http.StatusBadRequest, "The request could not be read."}
	}
	return nil
}

var uuidPattern = regexp.MustCompile(`^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$`)

func pathID(r *http.Request) (string, error) {
	id := r.PathValue("id")
	if !uuidPattern.MatchString(id) {
		return "", errMissing
	}
	return id, nil
}

func token(r *http.Request) string {
	t, _ := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer ")
	return t
}

func (s *Server) signedIn(h userHandler) handler {
	return func(w http.ResponseWriter, r *http.Request) error {
		t := token(r)
		if t == "" {
			return errSignIn
		}
		u, err := s.store.UserBySession(r.Context(), t)
		if errors.Is(err, store.ErrNotFound) {
			return errSignIn
		}
		if err != nil {
			return err
		}
		return h(w, r, u)
	}
}

func (s *Server) staffOnly(h userHandler) handler {
	return s.signedIn(func(w http.ResponseWriter, r *http.Request, u store.User) error {
		if !u.IsStaff {
			return errStaff
		}
		return h(w, r, u)
	})
}

func (s *Server) callerIP(r *http.Request) string {
	if name := s.opts.ClientIPHeader; name != "" {
		if ip := strings.TrimSpace(r.Header.Get(name)); ip != "" {
			return ip
		}
	}
	if s.opts.TrustProxy {
		// The last entry is the one our own proxy added; earlier ones can be
		// made up by the caller.
		if values := r.Header.Values("X-Forwarded-For"); len(values) > 0 {
			hops := strings.Split(values[len(values)-1], ",")
			return strings.TrimSpace(hops[len(hops)-1])
		}
	}
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		return r.RemoteAddr
	}
	return host
}

// ---- Public ----

func (s *Server) health(w http.ResponseWriter, r *http.Request) error {
	if err := s.store.Ping(r.Context()); err != nil {
		return err
	}
	return reply(w, http.StatusOK, map[string]string{"status": "ok"})
}

func (s *Server) catalog(w http.ResponseWriter, r *http.Request) error {
	c, err := s.store.Catalog(r.Context())
	if err != nil {
		return err
	}
	c.Payments = s.ownMethods()
	if s.opts.Payments == nil { // nobody can check out
		for i := range c.Shops {
			c.Shops[i].Payments = []string{}
		}
	}
	return reply(w, http.StatusOK, c)
}

// ---- Accounts ----

type credentials struct {
	Email    string `json:"email"`
	Password string `json:"password"`
}

// decoyHash is compared against when no account matches, so that a wrong email
// takes as long to refuse as a wrong password.
var decoyHash, _ = bcrypt.GenerateFromPassword([]byte("decoy"), bcrypt.DefaultCost)

// hashPassword checks a new password and prepares it for storage.
func hashPassword(password string) (string, error) {
	if utf8.RuneCountInString(password) < 8 {
		return "", market.Problem("Use a password of at least 8 characters.")
	}
	if len(password) > 72 { // bcrypt reads no further
		return "", market.Problem("Use a password of 72 characters or fewer.")
	}
	hash, err := bcrypt.GenerateFromPassword([]byte(password), bcrypt.DefaultCost)
	return string(hash), err
}

func (s *Server) register(w http.ResponseWriter, r *http.Request) error {
	var c credentials
	if err := read(r, &c); err != nil {
		return err
	}
	email, err := market.NormalizeEmail(c.Email)
	if err != nil {
		return err
	}
	if !s.limiter.take("register "+s.callerIP(r), 20) {
		return errTooMany
	}
	hash, err := hashPassword(c.Password)
	if err != nil {
		return err
	}
	u, err := s.store.CreateUser(r.Context(), email, hash)
	if errors.Is(err, store.ErrEmailTaken) {
		return statusError{http.StatusConflict, "There is already an account with this email. Sign in instead."}
	}
	if err != nil {
		return err
	}
	s.sendConfirmation(r, u)
	return s.startSession(w, r, u, http.StatusCreated)
}

func (s *Server) login(w http.ResponseWriter, r *http.Request) error {
	var c credentials
	if err := read(r, &c); err != nil {
		return err
	}
	email := strings.ToLower(strings.TrimSpace(c.Email))
	ip := s.callerIP(r)
	if !s.limiter.take("login "+ip, 100) || !s.limiter.take("login "+ip+" "+email, 10) {
		return errTooMany
	}
	u, err := s.store.UserByEmail(r.Context(), email)
	if err != nil && !errors.Is(err, store.ErrNotFound) {
		return err
	}
	hash := decoyHash
	if err == nil {
		hash = []byte(u.PasswordHash)
	}
	if bcrypt.CompareHashAndPassword(hash, []byte(c.Password)) != nil || err != nil {
		return errBadLogin
	}
	s.limiter.reset("login " + ip + " " + email)
	return s.startSession(w, r, u, http.StatusOK)
}

func (s *Server) startSession(w http.ResponseWriter, r *http.Request, u store.User, status int) error {
	t := rand.Text()
	if err := s.store.CreateSession(r.Context(), u.ID, t, sessionLength); err != nil {
		return err
	}
	return reply(w, status, map[string]string{"token": t})
}

func (s *Server) logout(w http.ResponseWriter, r *http.Request) error {
	if err := s.store.DeleteSession(r.Context(), token(r)); err != nil {
		return err
	}
	return done(w)
}

type account struct {
	Email   string `json:"email"`
	IsStaff bool   `json:"isStaff"`
	// MustConfirmEmail is set until they open the link we sent.
	MustConfirmEmail bool             `json:"mustConfirmEmail"`
	Shop             *market.Shop     `json:"shop"`
	Products         []market.Product `json:"products"`
	Ads              []market.Ad      `json:"ads"`
	// Accounts are the shop's saved ways to get paid, without their keys.
	Accounts []store.PaymentAccount `json:"accounts"`
	// PlanPrices is what each plan the shop can move to now would cost.
	PlanPrices  map[string]int64 `json:"planPrices"`
	BannerWeeks int              `json:"bannerWeeks"` // included ones still unused
}

func (s *Server) me(w http.ResponseWriter, r *http.Request, u store.User) error {
	ctx := r.Context()
	a := account{Email: u.Email, IsStaff: u.IsStaff, MustConfirmEmail: s.mustConfirm(u), Products: []market.Product{},
		Accounts: []store.PaymentAccount{}, PlanPrices: map[string]int64{}}
	var err error
	if a.Ads, err = s.store.AdsOf(ctx, u.ID); err != nil {
		return err
	}
	shop, err := s.store.ShopOf(ctx, u.ID)
	if errors.Is(err, store.ErrNotFound) {
		return reply(w, http.StatusOK, a)
	}
	if err != nil {
		return err
	}
	a.Shop = &shop
	if a.Products, err = s.store.ProductsOf(ctx, u.ID); err != nil {
		return err
	}
	if a.Accounts, err = s.store.PaymentAccounts(ctx, u.ID); err != nil {
		return err
	}
	if a.PlanPrices, err = s.store.PlanPrices(ctx, shop.ID); err != nil {
		return err
	}
	if a.BannerWeeks, err = s.store.BannerWeeksLeft(ctx, u.ID); err != nil {
		return err
	}
	return reply(w, http.StatusOK, a)
}

// ---- Vendors ----

func (s *Server) applyForShop(w http.ResponseWriter, r *http.Request, u store.User) error {
	var v market.Shop
	if err := read(r, &v); err != nil {
		return err
	}
	if err := v.Check(s.store.Today()); err != nil {
		return err
	}
	switch err := s.store.ApplyForShop(r.Context(), u.ID, v); {
	case errors.Is(err, store.ErrNameTaken):
		return statusError{http.StatusConflict, "Another shop already uses this name."}
	case errors.Is(err, store.ErrHasShop):
		return statusError{http.StatusConflict, "You already have a shop."}
	case err != nil:
		return err
	}
	return done(w)
}

func (s *Server) updateShop(w http.ResponseWriter, r *http.Request, u store.User) error {
	var body struct {
		Currency *string `json:"currency"`
		Email    *string `json:"email"` // where order emails go
	}
	if err := read(r, &body); err != nil {
		return err
	}
	if body.Currency == nil && body.Email == nil {
		return market.Problem("There is nothing to change.")
	}
	if body.Currency != nil {
		if err := market.ValidCurrency(*body.Currency); err != nil {
			return err
		}
	}
	if body.Email != nil {
		email, err := market.NormalizeEmail(*body.Email)
		if err != nil {
			return err
		}
		body.Email = &email
	}
	if err := orMissing(s.store.UpdateShop(r.Context(), u.ID, body.Currency, body.Email)); err != nil {
		return err
	}
	return done(w)
}

func (s *Server) addProduct(w http.ResponseWriter, r *http.Request, u store.User) error {
	var p market.Product
	if err := read(r, &p); err != nil {
		return err
	}
	if err := p.Check(); err != nil {
		return err
	}
	err := s.store.AddProduct(r.Context(), u.ID, p)
	if errors.Is(err, store.ErrShopClosed) {
		return statusError{http.StatusConflict, "Your shop must be open, with a current certificate and stall plan, before you can list products."}
	}
	if errors.Is(err, store.ErrPlanLimit) {
		return statusError{http.StatusConflict, "Your stall plan is full. Remove a product or move to a bigger plan."}
	}
	if err != nil {
		return err
	}
	return done(w)
}

func (s *Server) removeProduct(w http.ResponseWriter, r *http.Request, u store.User) error {
	id, err := pathID(r)
	if err != nil {
		return err
	}
	if err := orMissing(s.store.RemoveProduct(r.Context(), u.ID, id)); err != nil {
		return err
	}
	return done(w)
}

// ---- Staff ----

func (s *Server) pending(w http.ResponseWriter, r *http.Request, _ store.User) error {
	q, err := s.store.Queue(r.Context())
	if err != nil {
		return err
	}
	return reply(w, http.StatusOK, q)
}

func (s *Server) review(decide func(ctx context.Context, staffID, id string, approve bool) error) userHandler {
	return func(w http.ResponseWriter, r *http.Request, u store.User) error {
		id, err := pathID(r)
		if err != nil {
			return err
		}
		var body struct {
			Approve *bool `json:"approve"`
		}
		if err := read(r, &body); err != nil {
			return err
		}
		if body.Approve == nil {
			return market.Problem("Say whether to approve it.")
		}
		err = decide(r.Context(), u.ID, id, *body.Approve)
		if errors.Is(err, store.ErrNotFound) {
			return errReviewed
		}
		if err != nil {
			return err
		}
		return done(w)
	}
}

func (s *Server) ads(w http.ResponseWriter, r *http.Request, _ store.User) error {
	ads, err := s.store.Ads(r.Context())
	if err != nil {
		return err
	}
	return reply(w, http.StatusOK, map[string]any{"ads": ads})
}

func (s *Server) addAd(w http.ResponseWriter, r *http.Request, _ store.User) error {
	var a market.Ad
	if err := read(r, &a); err != nil {
		return err
	}
	if err := a.Check(); err != nil {
		return err
	}
	if a.ShopID != nil && !uuidPattern.MatchString(*a.ShopID) {
		return market.Problem("That shop does not exist.")
	}
	id, err := s.store.AddAd(r.Context(), a)
	if err != nil {
		return err
	}
	return reply(w, http.StatusCreated, map[string]string{"id": id})
}

func (s *Server) removeAd(w http.ResponseWriter, r *http.Request, _ store.User) error {
	id, err := pathID(r)
	if err != nil {
		return err
	}
	if err := orMissing(s.store.RemoveAd(r.Context(), id)); err != nil {
		return err
	}
	return done(w)
}

func orMissing(err error) error {
	if errors.Is(err, store.ErrNotFound) {
		return errMissing
	}
	return err
}
