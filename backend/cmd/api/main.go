// Command api runs the Mezens marketplace backend.
//
//	api                      serve HTTP
//	api seed                 add demo shops to an empty database
//	api make-staff <email>   let an existing account use the review desk
package main

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"net/url"
	"os"
	"os/signal"
	"strings"
	"syscall"
	"time"
	_ "time/tzdata" // so TIME_ZONE works in images without zone files

	"github.com/imoite-zn/swag_store/backend/internal/api"
	"github.com/imoite-zn/swag_store/backend/internal/mail"
	"github.com/imoite-zn/swag_store/backend/internal/market"
	"github.com/imoite-zn/swag_store/backend/internal/pay"
	"github.com/imoite-zn/swag_store/backend/internal/store"
)

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	if err := run(ctx, os.Args[1:]); err != nil {
		slog.Error("stopped", "error", err)
		os.Exit(1)
	}
}

func env(name, fallback string) string {
	if v := os.Getenv(name); v != "" {
		return v
	}
	return fallback
}

func run(ctx context.Context, args []string) error {
	database := os.Getenv("DATABASE_URL")
	if database == "" {
		return errors.New("set DATABASE_URL, for example postgres://mezens:mezens@localhost:5432/mezens")
	}
	loc, err := time.LoadLocation(env("TIME_ZONE", "Africa/Nairobi"))
	if err != nil {
		return err
	}
	st, err := store.Open(ctx, database, loc)
	if err != nil {
		return fmt.Errorf("connect to the database: %w", err)
	}
	defer st.Close()
	if err := st.Migrate(ctx); err != nil {
		return fmt.Errorf("migrate: %w", err)
	}

	switch {
	case len(args) == 0:
		return serve(ctx, st)
	case len(args) == 1 && args[0] == "seed":
		return st.Seed(ctx)
	case len(args) == 2 && args[0] == "make-staff":
		email, err := market.NormalizeEmail(args[1])
		if err != nil {
			return err
		}
		err = st.MakeStaff(ctx, email)
		if errors.Is(err, store.ErrNotFound) {
			return fmt.Errorf("no account for %s: create it in the app first", email)
		}
		return err
	default:
		return errors.New("usage: api [seed | make-staff <email>]")
	}
}

// payments reads the payment settings. With none set, checkout is off.
func payments(opts *api.Options) error {
	publicURL, key := os.Getenv("PUBLIC_URL"), os.Getenv("PAYMENTS_KEY")
	if publicURL == "" && key != "" {
		publicURL = os.Getenv("RENDER_EXTERNAL_URL") // Render sets this itself
	}
	if publicURL == "" && key == "" {
		slog.Warn("online payments are off: set PUBLIC_URL and PAYMENTS_KEY to switch them on")
		return nil
	}
	if u, err := url.Parse(publicURL); err != nil || u.Scheme != "https" || u.Host == "" {
		return errors.New("PUBLIC_URL must be this API's https address, so that Safaricom and Pesapal can reach it")
	}
	vault, err := pay.NewVault(key)
	if err != nil {
		return fmt.Errorf("PAYMENTS_KEY %w", err)
	}
	live := os.Getenv("PAYMENTS_LIVE") == "true"
	opts.Vault, opts.Payments = vault, pay.New(pay.NewConfig(publicURL, live))
	if !live {
		slog.Warn("payments use the providers' test systems: set PAYMENTS_LIVE=true to take real money")
	}

	mpesa := pay.MPesaKeys{ShortCode: os.Getenv("MPESA_SHORTCODE"), Till: os.Getenv("MPESA_TILL"),
		ConsumerKey: os.Getenv("MPESA_CONSUMER_KEY"), ConsumerSecret: os.Getenv("MPESA_CONSUMER_SECRET"),
		Passkey: os.Getenv("MPESA_PASSKEY")}
	switch {
	case mpesa == (pay.MPesaKeys{}):
	case mpesa.ShortCode == "" || mpesa.ConsumerKey == "" || mpesa.ConsumerSecret == "" || mpesa.Passkey == "":
		return errors.New("set all of MPESA_SHORTCODE, MPESA_CONSUMER_KEY, MPESA_CONSUMER_SECRET and MPESA_PASSKEY, or none")
	default:
		opts.MPesa = &mpesa
	}
	pesapal := pay.PesapalKeys{ConsumerKey: os.Getenv("PESAPAL_CONSUMER_KEY"), ConsumerSecret: os.Getenv("PESAPAL_CONSUMER_SECRET")}
	switch {
	case pesapal == (pay.PesapalKeys{}):
	case pesapal.ConsumerKey == "" || pesapal.ConsumerSecret == "":
		return errors.New("set both PESAPAL_CONSUMER_KEY and PESAPAL_CONSUMER_SECRET, or neither")
	default:
		opts.Pesapal = &pesapal
	}
	return nil
}

// mailer reads the email settings. With none set, no emails are sent.
func mailer() (mail.Sender, error) {
	host, from := os.Getenv("SMTP_HOST"), os.Getenv("MAIL_FROM")
	if host == "" && from == "" {
		slog.Warn("emails are off: set SMTP_HOST and MAIL_FROM to switch them on")
		return nil, nil
	}
	if host == "" || from == "" {
		return nil, errors.New("set both SMTP_HOST and MAIL_FROM, or neither")
	}
	sender, err := mail.NewSMTP(host, env("SMTP_PORT", "587"), os.Getenv("SMTP_USERNAME"), os.Getenv("SMTP_PASSWORD"), from)
	if err != nil {
		return nil, fmt.Errorf("MAIL_FROM: %w", err)
	}
	return sender, nil
}

// every runs work again and again until ctx ends.
func every(ctx context.Context, gap time.Duration, work func()) {
	for {
		select {
		case <-ctx.Done():
			return
		case <-time.After(gap):
			work()
		}
	}
}

func serve(ctx context.Context, st *store.Store) error {
	opts := api.Options{
		AllowedOrigins: strings.Split(env("ALLOWED_ORIGINS", "*"), ","),
		TrustProxy:     os.Getenv("TRUST_PROXY") == "true",
		ClientIPHeader: os.Getenv("CLIENT_IP_HEADER"),
	}
	if err := payments(&opts); err != nil {
		return err
	}
	var err error
	if opts.Mail, err = mailer(); err != nil {
		return err
	}
	opts.AppURL = os.Getenv("APP_URL")
	if u, err := url.Parse(opts.AppURL); opts.AppURL != "" && (err != nil || u.Host == "" || u.Scheme != "https" && u.Scheme != "http") {
		return errors.New("APP_URL must be the web app's address, such as https://example.com")
	}
	if opts.Mail != nil && opts.AppURL == "" {
		slog.Warn("password reset and email confirmation are off: set APP_URL to switch them on")
	}
	handler := api.New(st, opts)
	go every(ctx, time.Minute, func() { handler.CheckPayments(ctx) })
	if opts.Mail != nil {
		go every(ctx, 15*time.Second, func() { mail.SendOrders(ctx, st, opts.Mail, opts.AppURL) })
	}
	server := &http.Server{
		Addr:              ":" + env("PORT", "8080"),
		Handler:           handler,
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       15 * time.Second,
		WriteTimeout:      30 * time.Second,
		IdleTimeout:       2 * time.Minute,
	}
	failed := make(chan error, 1)
	go func() { failed <- server.ListenAndServe() }()
	slog.Info("listening", "address", server.Addr)
	select {
	case err := <-failed:
		return err
	case <-ctx.Done():
	}
	slog.Info("shutting down")
	wait, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	err = server.Shutdown(wait)
	handler.Wait()
	return err
}
