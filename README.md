# Swag Organics

A Flutter marketplace where independent vendors open shops and sell certified
organic products. Runs on web, Android, iOS and desktop.

```
flutter pub get
flutter run -d chrome
flutter test
```

## How selling works

1. A vendor applies from **Sell** with their organic certificate.
2. A reviewer approves the shop at the **Review desk** (in the menu).
3. The vendor adds products. Prohibited synthetic ingredients are refused
   automatically (`lib/services/organic_policy.dart`).
4. A reviewer approves each product, and it goes on sale.

If a certificate expires, the shop, its products and its ads are hidden.

## Home page ads

Ads are `AdBanner` records with a placement: `hero` (rotating), `side` (beside
the hero) or `inline` (full width between sections). Each can have start and end
dates. Slots with no running ad disappear. Every ad is labelled "Sponsored".

## Not built yet

- **Backend.** Shops, products and ads live in memory (`Marketplace`) and reset
  when the app restarts. The starting content in `lib/data/demo_data.dart` is
  invented.
- **Accounts.** Anyone can open the review desk. Put it behind a staff sign-in
  before launch.
- **Checkout, payments and vendor payouts.**
- **Product photos.** Vendors choose from built-in illustrations.
- **Ad booking.** Ads are set in code.
