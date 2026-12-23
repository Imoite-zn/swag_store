# Mezens API

The marketplace backend: Go and PostgreSQL.

## Run it

```
docker compose up --build -d
docker compose run --rm api seed                          # optional demo shops
docker compose run --rm api make-staff you@example.com    # after signing up in the app
```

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

Serve it over HTTPS in production: put it behind a proxy or host that handles
certificates.

## Test it

```
TEST_DATABASE_URL=postgres://mezens:mezens@localhost:5432/mezens go test ./...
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
| `GET /v1/catalog` | anyone | Open shops, products on sale, running ads |
| `POST /v1/auth/register`, `/login` | anyone | `{email, password}` returns `{token}`, valid for 30 days |
| `POST /v1/auth/logout` | signed in | |
| `GET /v1/me` | signed in | Account, shop and its products |
| `PUT /v1/shop` | signed in | Apply, or apply again after a refusal or expiry |
| `PATCH /v1/shop` | owner | `{currency}` for new products |
| `POST /v1/shop/products` | owner | Sends a product for review |
| `DELETE /v1/shop/products/{id}` | owner | |
| `GET /v1/review` | staff | What's waiting |
| `POST /v1/review/shops/{id}`, `/products/{id}` | staff | `{approve: true or false}` |
| `GET`, `POST /v1/ads`, `DELETE /v1/ads/{id}` | staff | Manage banners |

Book an ad:

```
curl localhost:8080/v1/ads -H "Authorization: Bearer $TOKEN" -d '{
  "placement": "hero", "advertiser": "Bean Co",
  "headline": "New season beans", "body": "Straight from the farm.", "cta": "Shop beans",
  "background": "#0B5D3B", "art": [{"kind": "pouch", "color": "#5D9B3A"}],
  "category": "pantry",
  "startsAt": "2027-01-01T00:00:00+03:00", "endsAt": "2027-01-08T00:00:00+03:00"
}'
```

`placement` is `hero`, `side` or `inline`. Link to a `category` or a `shopId`.
