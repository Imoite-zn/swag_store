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
	"os"
	"os/signal"
	"strings"
	"syscall"
	"time"
	_ "time/tzdata" // so TIME_ZONE works in images without zone files

	"github.com/imoite-zn/swag_store/backend/internal/api"
	"github.com/imoite-zn/swag_store/backend/internal/market"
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
	url := os.Getenv("DATABASE_URL")
	if url == "" {
		return errors.New("set DATABASE_URL, for example postgres://mezens:mezens@localhost:5432/mezens")
	}
	loc, err := time.LoadLocation(env("TIME_ZONE", "Africa/Nairobi"))
	if err != nil {
		return err
	}
	st, err := store.Open(ctx, url, loc)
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

func serve(ctx context.Context, st *store.Store) error {
	server := &http.Server{
		Addr: ":" + env("PORT", "8080"),
		Handler: api.New(st, api.Options{
			AllowedOrigins: strings.Split(env("ALLOWED_ORIGINS", "*"), ","),
			TrustProxy:     os.Getenv("TRUST_PROXY") == "true",
		}),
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
	return server.Shutdown(wait)
}
