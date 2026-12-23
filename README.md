# Mezens

A marketplace where independent vendors open shops and sell certified organic
products. The app is Flutter (web, Android, iOS and desktop); the backend is Go
with PostgreSQL, in [`backend/`](backend/README.md).

## Run it

```
cd backend && docker compose up --build -d
docker compose run --rm api seed     # optional demo shops
cd .. && flutter run -d chrome
```

The app looks for the backend at `localhost:8080`. For a real deployment, or to
test on a phone, give it the address:

```
flutter build web --dart-define=API_URL=https://api.example.com
```

Run the app's tests with `flutter test`.

## How selling works

1. A vendor signs up and applies from **Sell** with their organic certificate.
2. Staff approve the shop at the **Review desk** (in the menu, staff only).
3. The vendor adds products. Prohibited synthetic ingredients are refused
   automatically (`backend/internal/market/market.go`).
4. Staff approve each product, and it goes on sale.

If a certificate expires, the shop, its products and its ads are hidden until
the vendor renews it and staff approve the renewal.

## Currency

Prices are in Kenyan shillings (KES) by default. A vendor can choose another
currency for the shop, or for a single product. Changing the shop's currency
affects new products only. Nothing is converted: a basket with several
currencies shows a subtotal for each.

## Ads

Home page banners are `hero` (rotating), `side` (beside the hero) or `inline`
(full width). Each can have start and end dates, and all are labelled
"Sponsored". Staff add them through the API; see the backend README.

## Not built yet

- Checkout, payments and vendor payouts
- Email: address confirmation and password reset
- Product photo uploads (vendors choose built-in illustrations)
- Screens for managing ads
