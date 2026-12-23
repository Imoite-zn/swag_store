import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/product_art.dart';
import 'package:shoe_app/components/product_card.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/models/product.dart';
import 'package:shoe_app/models/vendor.dart';
import 'package:shoe_app/pages/add_product_page.dart';
import 'package:shoe_app/pages/cart_page.dart';
import 'package:shoe_app/pages/vendor_page.dart';
import 'package:shoe_app/services/organic_policy.dart';
import 'package:shoe_app/theme/app_theme.dart';

/// Vendor area: the application form, then the shop's dashboard.
class SellPage extends StatelessWidget {
  const SellPage({super.key});

  @override
  Widget build(BuildContext context) {
    final vendor = context.watch<Marketplace>().myVendor;
    final apply = vendor == null || vendor.status == ReviewStatus.rejected;
    return MarketScaffold(
      route: '/sell',
      slivers: [
        PageSliver.box(
          bottom: 40,
          child:
              apply ? _ShopForm(previous: vendor) : _Dashboard(vendor: vendor),
        ),
      ],
    );
  }
}

String? requiredText(String? value) =>
    value == null || value.trim().isEmpty ? 'Required' : null;

class _ShopForm extends StatefulWidget {
  const _ShopForm({this.previous});

  /// The application being corrected after it was turned down.
  final Vendor? previous;

  @override
  State<_ShopForm> createState() => _ShopFormState();
}

class _ShopFormState extends State<_ShopForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.previous?.name);
  late final _tagline = TextEditingController(text: widget.previous?.tagline);
  late final _location = TextEditingController(text: widget.previous?.location);
  late final _email = TextEditingController(text: widget.previous?.email);
  late final _number =
      TextEditingController(text: widget.previous?.certificate.number);
  late String? _body = widget.previous?.certificate.body;
  late DateTime? _expires = widget.previous?.certificate.expires;
  bool _organicOnly = false;
  String? _problem;

  @override
  void dispose() {
    for (final c in [_name, _tagline, _location, _email, _number]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickExpiry() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final previous = _expires;
    final picked = await showDatePicker(
      context: context,
      helpText: 'Certificate expiry date',
      initialDate:
          previous != null && previous.isAfter(today) ? previous : today,
      firstDate: today,
      lastDate: DateTime(today.year + 10),
    );
    if (picked != null && mounted) setState(() => _expires = picked);
  }

  void _submit() {
    final valid = _form.currentState!.validate();
    String? problem;
    if (!valid) {
      problem = 'Fix the fields marked above.';
    } else if (_expires == null) {
      problem = 'Choose when your certificate expires.';
    } else if (!_organicOnly) {
      problem = 'Confirm that you will sell only organic products.';
    } else {
      problem = context.read<Marketplace>().openShop(
            name: _name.text,
            tagline: _tagline.text,
            location: _location.text,
            email: _email.text,
            certificate: OrganicCertificate(
                body: _body!, number: _number.text.trim(), expires: _expires!),
          );
    }
    if (mounted) setState(() => _problem = problem);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget field(TextEditingController c, String label,
            {String? Function(String?) validator = requiredText,
            TextInputType? keyboard}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: TextFormField(
            controller: c,
            keyboardType: keyboard,
            decoration: InputDecoration(labelText: label),
            validator: validator,
          ),
        );
    return Form(
      key: _form,
      child: NarrowColumn(children: [
        Text('Open a shop', style: text.headlineMedium),
        const SizedBox(height: 8),
        Text(
          widget.previous == null
              ? 'Only organic products are sold here, so we check your '
                  'certificate before your shop opens.'
              : 'Your last application was not approved. Check your '
                  'certificate details and apply again.',
          style: const TextStyle(fontSize: 16, height: 1.4),
        ),
        const SizedBox(height: 24),
        Text('Your shop', style: text.titleLarge),
        const SizedBox(height: 12),
        field(_name, 'Shop name'),
        field(_tagline, 'What you sell, in a few words'),
        field(_location, 'Where you are based'),
        field(_email, 'Contact email',
            keyboard: TextInputType.emailAddress,
            validator: (v) =>
                RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v?.trim() ?? '')
                    ? null
                    : 'Enter an email address like name@example.com'),
        const SizedBox(height: 10),
        Text('Your organic certificate', style: text.titleLarge),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: _body,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Certified by'),
          items: [
            for (final b in OrganicPolicy.certifyingBodies)
              DropdownMenuItem(value: b, child: Text(b)),
          ],
          validator: requiredText,
          onChanged: (b) => setState(() => _body = b),
        ),
        const SizedBox(height: 14),
        field(_number, 'Certificate number'),
        OutlinedButton.icon(
          onPressed: _pickExpiry,
          icon: const Icon(Icons.event_outlined),
          label: Text(_expires == null
              ? 'Choose expiry date'
              : 'Expires ${MaterialLocalizations.of(context).formatMediumDate(_expires!)}'),
        ),
        const SizedBox(height: 14),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _organicOnly,
          title: const Text('I will sell only certified organic products'),
          onChanged: (v) => setState(() => _organicOnly = v!),
        ),
        if (_problem != null) ProblemText(_problem!),
        const SizedBox(height: 14),
        FilledButton(
            onPressed: _submit, child: const Text('Send for approval')),
      ]),
    );
  }
}

class ProblemText extends StatelessWidget {
  const ProblemText(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(message,
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.error)),
        ),
      );
}

class _Dashboard extends StatelessWidget {
  const _Dashboard({required this.vendor});

  final Vendor vendor;

  @override
  Widget build(BuildContext context) {
    final market = context.watch<Marketplace>();
    final products = market.productsOf(vendor.id);
    final open = market.liveVendors.any((v) => v.id == vendor.id);
    final text = Theme.of(context).textTheme;
    final String status;
    if (open) {
      status = 'Your shop is open. New products are checked before they '
          'go on sale.';
    } else if (vendor.status == ReviewStatus.pending) {
      status = 'We are checking your certificate. You can add products once '
          'your shop is approved.';
    } else {
      status = 'Your certificate has expired, so your shop is hidden.';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(vendor.name, style: text.headlineMedium),
            StatusTag(vendor.status),
          ],
        ),
        const SizedBox(height: 8),
        Text(status, style: const TextStyle(fontSize: 16)),
        const SizedBox(height: 18),
        if (open)
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              FilledButton.icon(
                onPressed: () => AddProductPage.open(context),
                icon: const Icon(Icons.add),
                label: const Text('Add product'),
              ),
              OutlinedButton(
                onPressed: () => VendorPage.open(context, vendor.id),
                child: const Text('See my shop'),
              ),
            ],
          ),
        const SizedBox(height: 28),
        Text('Products', style: text.titleLarge),
        const SizedBox(height: 10),
        if (products.isEmpty)
          const Text('Nothing listed yet.')
        else
          Panel(
            child: Column(
              children: [
                for (final p in products)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: SizedBox(
                        width: 44,
                        child: ProductArtView(art: p.art, color: p.color)),
                    title: Text(p.name),
                    subtitle: Wrap(
                      spacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [Text(money(p.price)), StatusTag(p.status)],
                    ),
                    trailing: IconButton(
                      tooltip: 'Remove ${p.name}',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _confirmRemove(context, p),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _confirmRemove(BuildContext context, Product product) async {
    final market = context.read<Marketplace>();
    final remove = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${product.name}?'),
        content: const Text('It will leave your shop and shoppers’ baskets.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep it')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Remove product')),
        ],
      ),
    );
    if (remove == true) market.removeMyProduct(product);
  }
}

class StatusTag extends StatelessWidget {
  const StatusTag(this.status, {super.key});

  final ReviewStatus status;

  @override
  Widget build(BuildContext context) => Tag(
        status.label,
        color: switch (status) {
          ReviewStatus.pending => const Color(0xFFFFE9A8),
          ReviewStatus.approved => AppColors.sprout,
          ReviewStatus.rejected => const Color(0xFFFFD6CC),
        },
      );
}
