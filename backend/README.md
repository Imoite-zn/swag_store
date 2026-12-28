# Mezens API

The marketplace backend: Go and PostgreSQL.

## Run it

```
docker compose up --build -d
docker compose run --rm api seed                          # optional demo shops
docker compose run --rm api make-staff you@example.com    # after signing up in the app
```

The API is at `localhost:8080`, and the database at `localhost:5433`. If either
port is taken, choose others in a file called `.env` next to `compose.yaml`:

```
API_PORT=8090
DB_PORT=5440
```

Then tell the app where the API is, from the main folder:
`flutter run -d chrome --dart-define=API_URL=http://localhost:8090`.

Or without Docker, with your own PostgreSQL (13 or newer):

```
export DATABASE_URL=postgres://mezens:mezens@localhost:5432/mezens
go run ./cmd/api
```

The database tables are created and updated at startup.

| Setting | Default | |
|---|---|---|
| `DATABASE_URL` | none | Required |
| `PORT` | `8080` | |
| `TIME_ZONE` | `Africa/Nairobi` | Certificates expire at midnight here |
| `ALLOWED_ORIGINS` | `*` | Websites that may call the API, separated by commas |
| `TRUST_PROXY` | off | Set to `true` only behind a proxy that sets `X-Forwarded-For` |
| `CLIENT_IP_HEADER` | none | A header holding the visitor's address, such as `CF-Connecting-IP`. Set it only behind a proxy that always overwrites that header |
| `PUBLIC_URL` | Render's address | This API's own `https://` address, which Safaricom and Pesapal call. Needed for payments. On Render it is found automatically |
| `PAYMENTS_KEY` | none | Encrypts vendors' payment keys. Make one with `openssl rand -base64 32`. Needed for payments |
| `PAYMENTS_LIVE` | off | Set to `true` to take real money. Otherwise the providers' test systems are used |
| `MPESA_SHORTCODE`, `MPESA_TILL`, `MPESA_CONSUMER_KEY`, `MPESA_CONSUMER_SECRET`, `MPESA_PASSKEY` | none | Mezens's own M-Pesa, for stall plans and ads. Leave out `MPESA_TILL` for a paybill |
| `PESAPAL_CONSUMER_KEY`, `PESAPAL_CONSUMER_SECRET` | none | Mezens's own Pesapal, for the same |
| `SMTP_HOST`, `SMTP_PORT`, `SMTP_USERNAME`, `SMTP_PASSWORD` | port `587` | Your email provider's SMTP server. The connection is always encrypted |
| `MAIL_FROM` | none | Who emails come from, such as `Mezens <orders@example.com>`. Use a domain your provider has verified |
| `APP_URL` | none | The web app's address, for links in emails. Needed for password reset and email confirmation |

Without `PUBLIC_URL` and `PAYMENTS_KEY`, all online payment is off. Keep
`PAYMENTS_KEY` safe and backed up: if it is lost, every vendor has to enter
their keys again. Never commit any of these.

Shops get an email for each order once it is paid for, at the shop's contact
address. Without `SMTP_HOST` and `MAIL_FROM` none are sent. If the mail server
fails, the email is tried again, less and less often, for 48 hours. Rows in
`order_emails` without a `sent_at` are the ones that haven't gone out.

Password reset needs the email settings and `APP_URL`. A link works once, for an
hour. If sending fails, the person has to ask again.

With the same settings, new accounts get a link to confirm their address, and
need to use it before they can apply for a shop or book a banner. That goes for
accounts from before the settings were added too. Shops that are already open
are not affected.

Demo shops have no payment keys, so to try a checkout, connect test keys from
[Daraja](https://developer.safaricom.co.ke) or
[Pesapal](https://developer.pesapal.com) to a shop of your own.

Serve it over HTTPS in production: put it behind a proxy or host that handles
certificates. The main README explains how to put it on Render.

## Test it

```
TEST_DATABASE_URL=postgres://mezens:mezens@localhost:5433/mezens go test ./...
```

Each test uses its own temporary schema. Without the variable, API tests are
skipped.

## Endpoints

Signed-in requests send `Authorization: Bearer <token>`. Errors are
`{"error": "message"}`, worded to be shown to people. Prices are whole numbers
in the currency's smallest unit: `125000` is KES 1,250.

| | Who | |
|---|---|---|
| `GET /healthz` | anyone | Checks the database too |
| `GET /v1/catalog` | anyone | Open shops, products on sale, running ads, plans and ad prices |
| `POST /v1/auth/register`, `/login` | anyone | `{email, password}` returns `{token}`, valid for 30 days |
| `POST /v1/auth/forgot` | anyone | `{email}` sends a reset link, if there is such an account. The reply never says |
| `POST /v1/auth/confirm` | anyone | `{token}` from the emailed link confirms the address |
| `POST /v1/auth/confirm/send` | signed in | Sends the link again. `{email, password}` first corrects an unconfirmed address |
| `POST /v1/auth/reset` | anyone | `{token, password}` sets the password, ends every session and returns a new `{token}` |
| `POST /v1/auth/logout` | signed in | |
| `GET /v1/me` | signed in | Account, shop and its products |
| `PUT /v1/shop` | signed in | Apply, or apply again after a refusal or expiry |
| `PATCH /v1/shop` | owner | `{currency}` for new products, `{email}` for order emails |
| `POST /v1/shop/products` | owner | Sends a product for review |
| `PATCH`, `DELETE /v1/shop/products/{id}` | owner | `{sponsored}` promotes it, within the plan's limit |
| `PUT /v1/shop/delivery` | owner | Replaces the delivery options |
| `PUT`, `PATCH`, `DELETE /v1/shop/payments/{mpesa or pesapal}` | owner | Save keys, `{enabled}`, remove |
| `POST /v1/shop/plan` | owner | `{plan, method, phone}` starts a payment |
| `GET /v1/shop/orders`, `POST /v1/shop/orders/{id}` | owner | Paid orders; `{status}` is `sent`, `done` or `cancelled` |
| `POST /v1/orders`, `GET /v1/orders/{id}` | anyone | No account needed: the order's id is the key to it |
| `POST /v1/orders/{id}/pay` | anyone | `{method, phone}` starts a payment |
| `GET /v1/payments/{id}` | anyone | `pending`, `paid` or `failed` |
| `POST /v1/ads/bookings`, `DELETE /v1/ads/bookings/{id}`, `POST .../pay` | signed in | Book, cancel and pay for a banner |
| `/v1/callbacks/...` | Safaricom, Pesapal | Where payment results arrive |
| `GET /v1/review` | staff | What's waiting |
| `POST /v1/review/shops/{id}`, `/products/{id}`, `/ads/{id}` | staff | `{approve: true or false}` |
| `POST /v1/review/payments` | staff | Record a payment that came another way |
| `GET /v1/income` | staff | Stall and ad income |
| `GET`, `POST /v1/ads`, `DELETE /v1/ads/{id}` | staff | Manage banners |

Run an ad without a booking or payment:

```
curl localhost:8080/v1/ads -H "Authorization: Bearer $TOKEN" -d '{
  "placement": "hero", "advertiser": "Bean Co",
  "headline": "New season beans", "body": "Straight from the farm.", "cta": "Shop beans",
  "background": "#0B5D3B", "art": [{"kind": "pouch", "color": "#5D9B3A"}],
  "category": "pantry",
  "startsAt": "2027-01-01T00:00:00+03:00", "endsAt": "2027-01-08T00:00:00+03:00"
}'
```

`placement` is `hero`, `side` or `inline`. Link to a `category`, a `shopId` or an outside `url`.
