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
3. The vendor pays for a stall plan, and the shop opens.
4. The vendor connects M-Pesa, Pesapal or both, and adds delivery options.
   Until then people can see the shop but not order from it.
5. The vendor adds products. Prohibited synthetic ingredients are refused
   automatically (`backend/internal/market/market.go`).
6. Staff approve each product, and it goes on sale.

If a certificate or stall plan expires, the shop, its products and its ads are hidden until
it is renewed. Staff approve each new certificate.

## How Mezens earns

Shops pay once a year for a stall. There is no commission.

| | Starter | Growth | Premier |
|---|---|---|---|
| A year | KES 6,000 | KES 15,000 | KES 40,000 |
| Products | 20 | 100 | Unlimited |
| Delivery options | 2 | 5 | 10 |
| Products promoted in listings | | 3 | 10 |
| Home page banners | | | 4 weeks |

Any business can also buy home page banners from **Advertise** in the menu, by
the week: KES 3,000 (hero), 1,500 (side) or 1,000 (inline). Prices and limits
are in the `plans` and `ad_prices` database tables.

## Checkout and delivery

Each vendor sets their own delivery options (pickup, rider or courier), each
with a fee and, if they like, an order size that makes it free. A basket can
hold products from many shops; each shop is checked out and paid separately.

Shoppers pay the vendor directly, by M-Pesa STK push (KES only) or Pesapal, with
the vendor's own keys. Mezens never holds that money, so refunds also come from
the vendor. Stall plans and banners are paid to Mezens's own accounts. The
backend README explains the settings.

Shops get an email when an order is paid for, with what to prepare, the
customer's contact details and where to deliver. They can change the address it
goes to under **Sell**.

## Currency

Prices are in Kenyan shillings (KES) by default. A vendor can choose another
currency for the shop, or for a single product. Changing the shop's currency
affects new products only. Nothing is converted: a basket with several
currencies shows a subtotal for each.

## Ads

Home page banners are `hero` (rotating), `side` (beside the hero) or `inline`
(full width), and all are labelled "Sponsored". Banners for outside businesses
open their website. Staff check each one at the Review desk before it can be
paid for, and can take any down under **Income and ads**.

## Not built yet

- Emails to shoppers, email address confirmation and password reset
- Product photo uploads (vendors choose built-in illustrations)
- Reminders before a stall plan runs out
