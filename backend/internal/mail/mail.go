// Package mail sends Mezens's emails through an SMTP server.
package mail

import (
	"bytes"
	"context"
	"crypto/tls"
	"errors"
	"fmt"
	"mime"
	"mime/quotedprintable"
	"net"
	"net/mail"
	"net/smtp"
	"strings"
	"time"
)

// Message is a plain text email.
type Message struct {
	// ID is the same each time a message is sent again, so that mail apps can
	// spot a copy.
	ID      string
	To      string
	ReplyTo string // optional
	Subject string
	Text    string
}

type Sender interface {
	Send(ctx context.Context, m Message) error
}

// SMTP sends through a mail provider. The connection is always encrypted.
type SMTP struct {
	host, port         string
	username, password string
	from               *mail.Address
	tls                *tls.Config
}

// NewSMTP uses port 465 with TLS from the start and any other with STARTTLS.
// from is an address, with or without a name: Mezens <orders@example.com>.
func NewSMTP(host, port, username, password, from string) (*SMTP, error) {
	address, err := mail.ParseAddress(from)
	if err != nil {
		return nil, fmt.Errorf("sender address: %w", err)
	}
	return &SMTP{host, port, username, password, address, &tls.Config{ServerName: host}}, nil
}

func (s *SMTP) Send(ctx context.Context, m Message) error {
	raw, err := s.format(m, time.Now())
	if err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(ctx, 30*time.Second)
	defer cancel()
	conn, err := (&net.Dialer{}).DialContext(ctx, "tcp", net.JoinHostPort(s.host, s.port))
	if err != nil {
		return err
	}
	defer conn.Close()
	deadline, _ := ctx.Deadline()
	if err := conn.SetDeadline(deadline); err != nil {
		return err
	}
	if s.port == "465" {
		conn = tls.Client(conn, s.tls)
	}
	c, err := smtp.NewClient(conn, s.host)
	if err != nil {
		return err
	}
	defer c.Close()
	if s.port != "465" {
		if ok, _ := c.Extension("STARTTLS"); !ok {
			return errors.New("the mail server does not offer encryption")
		}
		if err := c.StartTLS(s.tls); err != nil {
			return err
		}
	}
	if s.username != "" {
		if err := c.Auth(smtp.PlainAuth("", s.username, s.password, s.host)); err != nil {
			return err
		}
	}
	if err := c.Mail(s.from.Address); err != nil {
		return err
	}
	if err := c.Rcpt(m.To); err != nil {
		return err
	}
	w, err := c.Data()
	if err != nil {
		return err
	}
	if _, err := w.Write(raw); err != nil {
		return err
	}
	if err := w.Close(); err != nil {
		return err
	}
	c.Quit() // the message is already accepted, so a failure here doesn't matter
	return nil
}

func (s *SMTP) format(m Message, now time.Time) ([]byte, error) {
	var b bytes.Buffer
	header := func(name, value string) { fmt.Fprintf(&b, "%s: %s\r\n", name, value) }
	header("From", s.from.String())
	header("To", (&mail.Address{Address: m.To}).String())
	if m.ReplyTo != "" {
		header("Reply-To", (&mail.Address{Address: m.ReplyTo}).String())
	}
	header("Subject", mime.QEncoding.Encode("utf-8", m.Subject))
	header("Date", now.Format(time.RFC1123Z))
	header("Message-ID", "<"+m.ID+"@"+s.from.Address[strings.LastIndex(s.from.Address, "@")+1:]+">")
	header("Auto-Submitted", "auto-generated")
	header("MIME-Version", "1.0")
	header("Content-Type", "text/plain; charset=utf-8")
	header("Content-Transfer-Encoding", "quoted-printable")
	b.WriteString("\r\n")
	body := quotedprintable.NewWriter(&b)
	if _, err := body.Write([]byte(m.Text)); err != nil {
		return nil, err
	}
	return b.Bytes(), body.Close()
}
