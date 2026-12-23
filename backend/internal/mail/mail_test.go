package mail

import (
	"bufio"
	"context"
	"crypto/tls"
	"crypto/x509"
	"io"
	"mime"
	"mime/quotedprintable"
	"net"
	"net/http"
	"net/http/httptest"
	"net/mail"
	"strings"
	"testing"

	"github.com/imoite-zn/swag_store/backend/internal/market"
)

// inbox is a mail server that takes one message and returns what the client
// sent, commands included.
func inbox(t *testing.T, cert tls.Certificate, startTLS bool) (port string, got chan string) {
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { l.Close() })
	got = make(chan string, 1)
	go func() {
		conn, err := l.Accept()
		if err != nil {
			return
		}
		defer func() { conn.Close() }()
		var log strings.Builder
		defer func() { got <- log.String() }()
		in := bufio.NewReader(conn)
		say := func(s string) { io.WriteString(conn, s+"\r\n") }
		say("220 ready")
		secure := false
		for {
			line, err := in.ReadString('\n')
			if err != nil {
				return
			}
			log.WriteString(line)
			switch verb := strings.ToUpper(strings.Fields(line)[0]); verb {
			case "EHLO":
				if startTLS && !secure {
					say("250-hi\r\n250 STARTTLS")
				} else {
					say("250-hi\r\n250 AUTH PLAIN")
				}
			case "STARTTLS":
				say("220 go")
				conn = tls.Server(conn, &tls.Config{Certificates: []tls.Certificate{cert}})
				in, secure = bufio.NewReader(conn), true
				log.WriteString("(encrypted)\n")
			case "AUTH":
				say("235 ok")
			case "DATA":
				say("354 go")
				for line != ".\r\n" {
					if line, err = in.ReadString('\n'); err != nil {
						return
					}
					log.WriteString(line)
				}
				say("250 taken")
			case "QUIT":
				say("221 bye")
				return
			default:
				say("250 ok")
			}
		}
	}()
	return port0(l), got
}

func port0(l net.Listener) string {
	_, port, _ := net.SplitHostPort(l.Addr().String())
	return port
}

func testServer(t *testing.T, startTLS bool) (*SMTP, chan string) {
	h := httptest.NewTLSServer(http.NotFoundHandler()) // for its certificate
	t.Cleanup(h.Close)
	port, got := inbox(t, h.TLS.Certificates[0], startTLS)
	s, err := NewSMTP("127.0.0.1", port, "user", "secret", "Mezens <orders@mezens.example>")
	if err != nil {
		t.Fatal(err)
	}
	roots := x509.NewCertPool()
	roots.AddCert(h.Certificate())
	s.tls.RootCAs = roots
	return s, got
}

var order = market.Order{ID: "abc", Number: 1001, ShopName: "Bean Co", Name: "Ann Wanjirũ", Phone: "0712345678",
	Email: "ann@example.com", Address: "Kilimani\r\n.\r\nBcc: x@example.com", Note: "Call first", DeliveryKind: "rider",
	DeliveryName: "Rider", Currency: "KES", SubtotalMinor: 70000, DeliveryMinor: 30000, TotalMinor: 100000,
	Items:    []market.OrderItem{{Name: "Black beans", Unit: "1 kg", PriceMinor: 35000, Quantity: 2}},
	Payments: []market.Receipt{{Method: "mpesa", Receipt: "SJK4XYZ", AmountMinor: 100000}}}

func TestSendsAnOrderOverAnEncryptedConnection(t *testing.T) {
	s, got := testServer(t, true)
	if err := s.Send(context.Background(), OrderMessage(order, "v@example.com", "https://mezens.example/")); err != nil {
		t.Fatal(err)
	}
	log := <-got
	before, after, _ := strings.Cut(log, "(encrypted)")
	if strings.Contains(before, "AUTH") || !strings.Contains(after, "AUTH PLAIN") ||
		!strings.Contains(after, "MAIL FROM:<orders@mezens.example>") || !strings.Contains(after, "RCPT TO:<v@example.com>") {
		t.Fatalf("conversation:\n%s", log)
	}
	_, raw, _ := strings.Cut(after, "DATA\r\n")
	m, err := mail.ReadMessage(strings.NewReader(strings.TrimSuffix(raw, ".\r\n")))
	if err != nil {
		t.Fatal(err)
	}
	subject, _ := new(mime.WordDecoder).DecodeHeader(m.Header.Get("Subject"))
	if subject != "New order 1001, KES 1,000" || m.Header.Get("Reply-To") != "<ann@example.com>" ||
		m.Header.Get("Message-Id") != "<order-abc@mezens.example>" || m.Header.Get("Bcc") != "" {
		t.Errorf("headers: %v", m.Header)
	}
	body, _ := io.ReadAll(quotedprintable.NewReader(m.Body))
	for _, want := range []string{"2 x Black beans, 1 kg: KES 700", "Rider: KES 300", "Total: KES 1,000",
		"M-Pesa, receipt SJK4XYZ", "Ann Wanjirũ", "0712345678", "Deliver to: Kilimani", "Note: Call first",
		"https://mezens.example/#/sell/orders"} {
		if !strings.Contains(string(body), want) {
			t.Errorf("no %q in:\n%s", want, body)
		}
	}
}

func TestRefusesAnUnencryptedServer(t *testing.T) {
	s, got := testServer(t, false)
	if err := s.Send(context.Background(), OrderMessage(order, "v@example.com", "")); err == nil {
		t.Fatal("sent without encryption")
	}
	if log := <-got; strings.Contains(log, "AUTH") || strings.Contains(log, "Ann") {
		t.Fatalf("leaked:\n%s", log)
	}
}
