import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/async_button.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/problem_text.dart';
import 'package:shoe_app/components/sign_in_form.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/pages/cart_page.dart';

/// Where staff approve shops and products. The backend refuses anyone else.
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
            Future<String?> Function(bool approve) decide) =>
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
                products.isEmpty)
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
          ]),
        ),
      ],
    );
  }
}
