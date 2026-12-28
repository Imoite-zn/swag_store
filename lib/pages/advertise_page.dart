import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/ad_slots.dart';
import 'package:shoe_app/components/async_button.dart';
import 'package:shoe_app/components/confirm_email.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/pay_form.dart';
import 'package:shoe_app/components/problem_text.dart';
import 'package:shoe_app/components/sign_in_form.dart';
import 'package:shoe_app/models/ad_banner.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/models/money.dart';
import 'package:shoe_app/models/product.dart';
import 'package:shoe_app/pages/cart_page.dart';
import 'package:shoe_app/pages/sell_page.dart';
import 'package:shoe_app/theme/app_theme.dart';

/// Where shops and outside businesses book home page banners.
class AdvertisePage extends StatelessWidget {
  const AdvertisePage({super.key});

  @override
  Widget build(BuildContext context) {
    final market = context.watch<Marketplace>();
    final text = Theme.of(context).textTheme;
    return MarketScaffold(
      view: market.account == null,
      slivers: [
        PageSliver.box(
          bottom: 40,
          child: NarrowColumn(children: [
            Text('Advertise on $appName', style: text.headlineMedium),
            const SizedBox(height: 8),
            const Text(
                'Any business can book a banner on our home page. Tell us what '
                'it should say. We check it, you pay, and it runs.',
                style: TextStyle(fontSize: 16, height: 1.4)),
            const SizedBox(height: 18),
            for (final p in AdPlacement.values)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text.rich(TextSpan(children: [
                  TextSpan(
                      text: '${p.label}, '
                          '${Currency.kes.format(market.adPrices[p]!)} a week. ',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  TextSpan(text: '${p.details}.'),
                ])),
              ),
            const Text('Banners in the same place take turns.'),
            const SizedBox(height: 28),
            if (market.account == null)
              const SignInForm(
                  title: 'Book a banner',
                  reason: 'You need an account to see when your banner is '
                      'approved, and to pay for it.')
            else ...[
              if (market.myAds.isNotEmpty) ...[
                Text('Your banners', style: text.titleLarge),
                const SizedBox(height: 12),
                for (final ad in market.myAds) _Booking(ad: ad),
                const SizedBox(height: 20),
              ],
              if (market.account!.mustConfirmEmail)
                const ConfirmEmail(reason: 'Do this before you book a banner.')
              else
                const _BookingForm(),
            ],
          ]),
        ),
      ],
    );
  }
}

/// Where a booking has got to.
String adState(BuildContext context, AdBanner ad) {
  final day = MaterialLocalizations.of(context).formatShortDate;
  final now = DateTime.now();
  return switch (ad) {
    AdBanner(status: ReviewStatus.pending) => 'We are checking it.',
    AdBanner(status: ReviewStatus.rejected) => 'Not approved.',
    AdBanner(paid: false) => 'Approved. It runs once it is paid for.',
    AdBanner(:final endsAt?) when endsAt.isBefore(now) =>
      'Finished on ${day(endsAt)}.',
    AdBanner(:final startsAt?) when startsAt.isAfter(now) =>
      'Starts on ${day(startsAt)}.',
    AdBanner(:final endsAt?) => 'Running until ${day(endsAt)}.',
    _ => 'Running.',
  };
}

class _Booking extends StatelessWidget {
  const _Booking({required this.ad});

  final AdBanner ad;

  @override
  Widget build(BuildContext context) {
    final market = context.read<Marketplace>();
    final price =
        ad.price == 0 ? 'included in your plan' : Currency.kes.format(ad.price);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(ad.headline, style: Theme.of(context).textTheme.titleMedium),
            Text('${ad.placement.label}, ${weeksText(ad.weeks ?? 1)}, $price'),
            Text(adState(context, ad)),
            if (!ad.paid) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  if (ad.status == ReviewStatus.approved)
                    FilledButton(
                      onPressed: () => showPayment(
                        context,
                        title: 'Pay for your banner',
                        price: Currency.kes.format(ad.price),
                        thanks: 'Your banner is booked',
                        start: (method, phone) =>
                            market.payForAd(ad, method, phone),
                      ),
                      child: Text('Pay ${Currency.kes.format(ad.price)}'),
                    ),
                  AsyncButton(
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      final problem = await market.cancelAd(ad);
                      if (problem != null) {
                        messenger
                            .showSnackBar(SnackBar(content: Text(problem)));
                      }
                    },
                    label: ad.status == ReviewStatus.rejected
                        ? 'Remove'
                        : 'Cancel booking',
                    outlined: true,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String weeksText(int weeks) => weeks == 1 ? '1 week' : '$weeks weeks';

class _BookingForm extends StatefulWidget {
  const _BookingForm();

  @override
  State<_BookingForm> createState() => _BookingFormState();
}

class _BookingFormState extends State<_BookingForm> {
  static const _backgrounds = {
    'Green': Color(0xFF0B5D3B),
    'Orange': Color(0xFFFFD9A8),
    'Purple': Color(0xFF4B4A9C),
    'Blue': Color(0xFF1F6E8C),
    'Yellow': Color(0xFFFFE48A),
    'Red': Color(0xFFB4421F),
  };

  final _form = GlobalKey<FormState>();
  final _business = TextEditingController();
  final _website = TextEditingController(text: 'https://');
  final _headline = TextEditingController();
  final _body = TextEditingController();
  final _button = TextEditingController();
  late bool _forShop = context.read<Marketplace>().myVendor?.isOpen ?? false;
  AdPlacement _placement = AdPlacement.hero;
  Color _background = _backgrounds.values.first;
  ProductArt _art = ProductArt.pouch;
  int _weeks = 1;
  DateTime _start = DateUtils.dateOnly(DateTime.now());
  String? _problem;

  @override
  void initState() {
    super.initState();
    for (final c in [_business, _headline, _body, _button]) {
      c.addListener(() => setState(() {})); // for the preview
    }
  }

  @override
  void dispose() {
    for (final c in [_business, _website, _headline, _body, _button]) {
      c.dispose();
    }
    super.dispose();
  }

  AdBanner _draft(Marketplace market) {
    final shop = _forShop ? market.myVendor : null;
    String or(TextEditingController c, String example) =>
        c.text.trim().isEmpty ? example : c.text.trim();
    return AdBanner(
      id: '',
      placement: _placement,
      advertiser: shop?.name ?? or(_business, 'your business'),
      headline: or(_headline, 'Your headline'),
      body: or(_body, 'One line about your offer.'),
      cta: or(_button, 'Your button'),
      background: _background,
      art: [(_art, const Color(0xFFF08A24))],
      vendorId: shop?.id,
      website:
          shop == null ? Uri.tryParse(_website.text.trim()) ?? Uri() : null,
      weeks: _weeks,
    );
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) {
      setState(() => _problem = 'Fix the fields marked above.');
      return;
    }
    final market = context.read<Marketplace>();
    final messenger = ScaffoldMessenger.of(context);
    final problem = await market.bookAd(_draft(market), _start);
    if (!mounted) return;
    setState(() => _problem = problem);
    if (problem != null) return;
    _form.currentState!.reset();
    for (final c in [_headline, _body, _button]) {
      c.clear();
    }
    messenger.showSnackBar(
        const SnackBar(content: Text('Banner sent. We will check it soon.')));
  }

  Future<void> _pickStart() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      helpText: 'First day of your banner',
      initialDate: _start.isBefore(today) ? today : _start,
      firstDate: today,
      lastDate: today.add(const Duration(days: 180)),
    );
    if (picked != null && mounted) setState(() => _start = picked);
  }

  @override
  Widget build(BuildContext context) {
    final market = context.watch<Marketplace>();
    final text = Theme.of(context).textTheme;
    final canUseShop = market.myVendor?.isOpen ?? false;
    if (!canUseShop) _forShop = false;
    final included = _forShop && market.bannerWeeks >= _weeks;
    final price = Currency.kes.format(market.adPrices[_placement]! * _weeks);
    Widget field(TextEditingController c, String label, int max,
            {String? Function(String?) validator = requiredText,
            String? hint}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextFormField(
            controller: c,
            maxLength: max,
            decoration: InputDecoration(labelText: label, hintText: hint),
            validator: validator,
          ),
        );
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Book a banner', style: text.titleLarge),
          const SizedBox(height: 12),
          if (canUseShop) ...[
            SegmentedButton(
              segments: const [
                ButtonSegment(value: true, label: Text('My shop')),
                ButtonSegment(value: false, label: Text('Another business')),
              ],
              selected: {_forShop},
              onSelectionChanged: (s) => setState(() => _forShop = s.first),
            ),
            const SizedBox(height: 14),
          ],
          if (!_forShop) ...[
            field(_business, 'Business name', 60),
            field(_website, 'Website the banner opens', 500,
                validator: (v) =>
                    RegExp(r'^https://[^/\s]+\.[^/\s]+').hasMatch(v!.trim())
                        ? null
                        : 'Enter an address that starts with https://'),
          ],
          field(_headline, 'Headline', 60),
          field(_body, 'One line about your offer', 120),
          field(_button, 'Button text', 24, hint: 'See the offer'),
          DropdownButtonFormField(
            value: _placement,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Place'),
            items: [
              for (final p in AdPlacement.values)
                DropdownMenuItem(value: p, child: Text(p.label)),
            ],
            onChanged: (p) => setState(() => _placement = p!),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField(
            value: _background,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Colour'),
            items: [
              for (final MapEntry(key: name, value: c) in _backgrounds.entries)
                DropdownMenuItem(value: c, child: Text(name)),
            ],
            onChanged: (c) => setState(() => _background = c!),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField(
            value: _art,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Picture'),
            items: [
              for (final a in ProductArt.values)
                DropdownMenuItem(value: a, child: Text(a.label)),
            ],
            onChanged: (a) => setState(() => _art = a!),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField(
            value: _weeks,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'How long'),
            items: [
              for (var w = 1; w <= 12; w++)
                DropdownMenuItem(value: w, child: Text(weeksText(w))),
            ],
            onChanged: (w) => setState(() => _weeks = w!),
          ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: _pickStart,
            icon: const Icon(Icons.event_outlined),
            label: Text('Starts '
                '${MaterialLocalizations.of(context).formatShortDate(_start)}'),
          ),
          const SizedBox(height: 22),
          Text('Preview', style: text.titleMedium),
          const SizedBox(height: 10),
          AdPreview(_draft(market)),
          const SizedBox(height: 18),
          Text(
              included
                  ? 'Included in your plan. You have '
                      '${weeksText(market.bannerWeeks)} left.'
                  : '$price for ${weeksText(_weeks)}. You pay after we '
                      'approve it.',
              style: text.titleMedium),
          if (_problem != null) ProblemText(_problem!),
          const SizedBox(height: 14),
          AsyncButton(onPressed: _submit, label: 'Send for approval'),
        ],
      ),
    );
  }
}
