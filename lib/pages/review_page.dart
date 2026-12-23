import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/ad_slots.dart';
import 'package:shoe_app/components/async_button.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/problem_text.dart';
import 'package:shoe_app/components/sign_in_form.dart';
import 'package:shoe_app/models/ad_banner.dart';
import 'package:shoe_app/models/business.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/models/money.dart';
import 'package:shoe_app/models/vendor.dart';
import 'package:shoe_app/pages/advertise_page.dart';
import 'package:shoe_app/pages/cart_page.dart';

/// Where staff approve shops, products and banners, and record payments. The backend refuses anyone else.
class ReviewPage extends StatefulWidget {
  const ReviewPage({super.key});

  @override
  State<ReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends State<ReviewPage> {
  String? _problem;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
        (_) => _run(context.read<Marketplace>().loadReviews()));
  }

  Future<void> _run(Future<String?> work) async {
    final problem = await work;
    if (mounted) setState(() => _problem = problem);
  }

  Widget _unpaid(String title, VoidCallback record) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Panel(
          child: Wrap(
            spacing: 14,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              OutlinedButton(
                  onPressed: record, child: const Text('Record payment')),
            ],
          ),
        ),
      );

  Future<void> _record({Vendor? vendor, AdBanner? ad}) async {
    final market = context.read<Marketplace>();
    final found = await showDialog<(Plan?, String)>(
      context: context,
      builder: (_) =>
          _RecordDialog(plans: vendor == null ? const [] : market.plans),
    );
    if (found == null || !mounted) return;
    final (plan, reference) = found;
    await _run(market.recordPayment(
        vendor: vendor, plan: plan, ad: ad, reference: reference));
  }

  @override
  Widget build(BuildContext context) {
    final market = context.watch<Marketplace>();
    if (market.account == null) {
      return MarketScaffold(slivers: [
        PageSliver.box(
          bottom: 40,
          child: const SignInForm(
              title: 'Review desk', reason: 'Sign in with a staff account.'),
        ),
      ]);
    }
    if (!market.account!.isStaff) {
      return MarketScaffold(slivers: [
        PageSliver.box(
            child: const Text('Only staff can use the review desk.')),
      ]);
    }
    final vendors = market.pendingVendors ?? const [];
    final products = market.pendingProducts;
    final text = Theme.of(context).textTheme;
    final dates = MaterialLocalizations.of(context);

    Widget entry(String id, String title, List<String> facts,
            Future<String?> Function(bool approve) decide,
            {AdBanner? preview}) =>
        Padding(
          key: ValueKey(id),
          padding: const EdgeInsets.only(bottom: 12),
          child: Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: text.titleLarge),
                const SizedBox(height: 6),
                for (final f in facts) Text(f),
                if (preview != null) ...[
                  const SizedBox(height: 12),
                  AdPreview(preview),
                ],
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    AsyncButton(
                        onPressed: () => _run(decide(true)), label: 'Approve'),
                    AsyncButton(
                        onPressed: () => _run(decide(false)),
                        label: 'Turn down',
                        outlined: true),
                  ],
                ),
              ],
            ),
          ),
        );

    return MarketScaffold(
      slivers: [
        PageSliver.box(
          bottom: 40,
          child: NarrowColumn(children: [
            Text('Review desk', style: text.headlineMedium),
            const SizedBox(height: 8),
            const Text(
                'Check each certificate number with the body that issued it '
                'before approving a shop.',
                style: TextStyle(fontSize: 16)),
            const SizedBox(height: 20),
            if (_problem != null) ProblemText(_problem!),
            if (market.pendingVendors != null &&
                vendors.isEmpty &&
                products.isEmpty &&
                market.pendingAds.isEmpty)
              const Text('Nothing is waiting for review.'),
            for (final v in vendors)
              entry(
                v.id,
                v.name,
                [
                  'New shop in ${v.location}',
                  v.email,
                  '${v.certificate.body}, ${v.certificate.number}',
                  'Expires ${dates.formatShortDate(v.certificate.expires)}',
                ],
                (ok) => market.reviewVendor(v.id, approve: ok),
              ),
            for (final p in products)
              entry(
                p.id,
                p.name,
                [
                  'New product from ${p.vendorName}',
                  '${p.category.label}, ${p.unit}, ${p.currency.format(p.price)}',
                  'Ingredients: ${p.ingredients}',
                ],
                (ok) => market.reviewProduct(p.id, approve: ok),
              ),
            for (final ad in market.pendingAds)
              entry(
                ad.id,
                ad.headline,
                [
                  'Banner from ${ad.advertiser}',
                  if (ad.website != null) 'Opens ${ad.website}',
                  '${ad.placement.label}, ${weeksText(ad.weeks ?? 1)}, '
                      '${ad.price == 0 ? 'included in the shop’s plan' : Currency.kes.format(ad.price)}',
                ],
                (ok) => market.reviewAd(ad.id, approve: ok),
                preview: ad,
              ),
            if (market.unpaidVendors.isNotEmpty ||
                market.unpaidAds.isNotEmpty) ...[
              const SizedBox(height: 24),
              Text('Waiting for payment', style: text.titleLarge),
              const SizedBox(height: 6),
              const Text('Online payments start these by themselves. Record a '
                  'payment only if the money came another way, such as by bank '
                  'transfer.'),
              const SizedBox(height: 14),
              for (final v in market.unpaidVendors)
                _unpaid('${v.name}: stall plan', () => _record(vendor: v)),
              for (final ad in market.unpaidAds)
                _unpaid(
                    '${ad.advertiser}: banner, ${Currency.kes.format(ad.price)}',
                    () => _record(ad: ad)),
            ],
          ]),
        ),
      ],
    );
  }
}

class _RecordDialog extends StatefulWidget {
  const _RecordDialog({required this.plans});

  /// Plans to choose from. Empty for an ad.
  final List<Plan> plans;

  @override
  State<_RecordDialog> createState() => _RecordDialogState();
}

class _RecordDialogState extends State<_RecordDialog> {
  final _reference = TextEditingController();
  late Plan? _plan = widget.plans.firstOrNull;

  @override
  void dispose() {
    _reference.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Record a payment'),
        scrollable: true,
        content: SizedBox(
          width: 440,
          child: Column(
            spacing: 14,
            children: [
              const SizedBox.shrink(),
              if (widget.plans.isNotEmpty)
                DropdownButtonFormField(
                  value: _plan,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Plan paid for'),
                  items: [
                    for (final p in widget.plans)
                      DropdownMenuItem(
                          value: p,
                          child: Text(
                              '${p.name}, ${Currency.kes.format(p.price)}')),
                  ],
                  onChanged: (p) => setState(() => _plan = p),
                ),
              TextField(
                controller: _reference,
                maxLength: 60,
                decoration: const InputDecoration(
                    labelText: 'Payment reference',
                    helperText: 'Such as the bank or M-Pesa code'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, (_plan, _reference.text)),
              child: const Text('Save payment')),
        ],
      );
}
