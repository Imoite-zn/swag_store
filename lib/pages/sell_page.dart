import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/async_button.dart';
import 'package:shoe_app/components/confirm_email.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/problem_text.dart';
import 'package:shoe_app/components/product_art.dart';
import 'package:shoe_app/components/product_card.dart';
import 'package:shoe_app/components/sign_in_form.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/models/money.dart';
import 'package:shoe_app/models/product.dart';
import 'package:shoe_app/models/vendor.dart';
import 'package:shoe_app/pages/add_product_page.dart';
import 'package:shoe_app/pages/cart_page.dart';
import 'package:shoe_app/pages/delivery_page.dart';
import 'package:shoe_app/pages/payment_settings_page.dart';
import 'package:shoe_app/pages/plan_page.dart';
import 'package:shoe_app/pages/shop_orders_page.dart';
import 'package:shoe_app/pages/vendor_page.dart';
import 'package:shoe_app/theme/app_theme.dart';

/// Vendor area: sign-in, the application form, then the shop's dashboard.
class SellPage extends StatefulWidget {
  const SellPage({super.key});

  @override
  State<SellPage> createState() => _SellPageState();
}

class _SellPageState extends State<SellPage> {
  @override
  void initState() {
    super.initState();
    // Picks up review decisions made since the app last checked.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final market = context.read<Marketplace>();
      if (market.loaded) market.refresh();
    });
  }

  @override
  Widget build(BuildContext context) {
    final market = context.watch<Marketplace>();
    final vendor = market.myVendor;
    final Widget content;
    if (market.account == null) {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SignInForm(
              title: 'Sell on $appName',
              reason: 'Open a stall, keep all of what you sell, and pay one '
                  'fee a year. You need an account to start.'),
          const SizedBox(height: 36),
          Text('Stall plans', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 14),
          const PlanCards(),
        ],
      );
    } else if (vendor == null || vendor.canApplyAgain) {
      content = market.account!.mustConfirmEmail
          ? const ConfirmEmail(
              reason: 'Do this before you apply to open a shop.')
          : _ShopForm(previous: vendor);
    } else {
      content = _Dashboard(vendor: vendor);
    }
    return MarketScaffold(
      route: '/sell',
      view: content.runtimeType,
      slivers: [PageSliver.box(bottom: 40, child: content)],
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
  late final _email = TextEditingController(
      text:
          widget.previous?.email ?? context.read<Marketplace>().account?.email);
  late final _number =
      TextEditingController(text: widget.previous?.certificate.number);
  late String? _body = widget.previous?.certificate.body;
  late DateTime? _expires = widget.previous?.certificate.expires;
  late Currency _currency = widget.previous?.currency ?? Currency.standard;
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

  Future<void> _submit() async {
    final valid = _form.currentState!.validate();
    String? problem;
    if (!valid) {
      problem = 'Fix the fields marked above.';
    } else if (_expires == null) {
      problem = 'Choose when your certificate expires.';
    } else if (!_organicOnly) {
      problem = 'Confirm that you will sell only organic products.';
    } else {
      problem = await context.read<Marketplace>().openShop(
            name: _name.text,
            tagline: _tagline.text,
            location: _location.text,
            email: _email.text,
            currency: _currency,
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
              : widget.previous!.status == ReviewStatus.rejected
                  ? 'Your last application was not approved. Check your '
                      'certificate details and apply again.'
                  : 'Your certificate has expired, so your shop is hidden. '
                      'Send us the new one to reopen it.',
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
        CurrencyField(
          value: _currency,
          label: 'Currency for your prices',
          onChanged: (c) => setState(() => _currency = c),
        ),
        const SizedBox(height: 24),
        Text('Your organic certificate', style: text.titleLarge),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: _body,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Certified by'),
          items: [
            for (final b in OrganicCertificate.bodies)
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
              : 'Expires ${MaterialLocalizations.of(context).formatShortDate(_expires!)}'),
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
        AsyncButton(onPressed: _submit, label: 'Send for approval'),
      ]),
    );
  }
}

class _Dashboard extends StatelessWidget {
  const _Dashboard({required this.vendor});

  final Vendor vendor;

  @override
  Widget build(BuildContext context) {
    final market = context.watch<Marketplace>();
    final products = market.myProducts;
    final open = vendor.isOpen;
    final text = Theme.of(context).textTheme;
    final approved = vendor.status == ReviewStatus.approved;
    final day = MaterialLocalizations.of(context).formatShortDate;
    final status = open
        ? 'Your shop is open. New products are checked before they go on sale.'
        : approved
            ? 'Your shop is approved. Choose a stall plan to open it.'
            : 'We are checking your certificate. You can choose a stall plan '
                'and add products once your shop is approved.';
    final plan =
        market.plans.where((p) => p.id == vendor.planId).firstOrNull?.name;
    final methods = vendor.payments.map((m) => m.label).join(' and ');
    // The three things a shop needs, with how each one stands.
    Widget setting(IconData icon, String title, String state, bool ready,
            void Function(BuildContext) open) =>
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon, color: AppColors.leaf),
          title: Text(title),
          subtitle: Text(state,
              style: ready
                  ? null
                  : TextStyle(
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.error)),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => open(context),
        );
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
                onPressed: () => ShopOrdersPage.open(context),
                child: const Text('Orders'),
              ),
              OutlinedButton(
                onPressed: () => VendorPage.open(context, vendor.id),
                child: const Text('See my shop'),
              ),
              OutlinedButton(
                onPressed: () => goTo(context, '/advertise'),
                child: const Text('Advertise'),
              ),
            ],
          ),
        if (approved) ...[
          const SizedBox(height: 20),
          Panel(
            child: Column(
              children: [
                setting(
                    Icons.storefront_outlined,
                    'Stall plan',
                    open
                        ? '$plan, until ${day(vendor.planUntil!)}'
                        : 'Choose a plan to open your shop',
                    open,
                    PlanPage.open),
                setting(
                    Icons.payments_outlined,
                    'Getting paid',
                    methods.isEmpty
                        ? 'Connect M-Pesa or Pesapal to take orders'
                        : '$methods on',
                    methods.isNotEmpty,
                    PaymentSettingsPage.open),
                setting(
                    Icons.local_shipping_outlined,
                    'Delivery',
                    vendor.delivery.isEmpty
                        ? 'Add a delivery option to take orders'
                        : vendor.delivery.map((d) => d.name).join(', '),
                    vendor.delivery.isNotEmpty,
                    DeliveryPage.open),
                setting(Icons.mail_outline, 'Order emails',
                    'Sent to ${vendor.email}', true, _changeEmail),
              ],
            ),
          ),
        ],
        const SizedBox(height: 28),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: CurrencyField(
            value: vendor.currency,
            label: 'Currency for new products',
            helper: 'Products you have already listed keep their currency.',
            onChanged: (c) => _show(context, market.setCurrency(c)),
          ),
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
                      children: [
                        Text(p.currency.format(p.price)),
                        StatusTag(p.status),
                        if (p.sponsored)
                          const Tag('Promoted', color: Color(0xFFD5EAF7)),
                      ],
                    ),
                    trailing: PopupMenuButton<VoidCallback>(
                      tooltip: 'Options for ${p.name}',
                      onSelected: (run) => run(),
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: () =>
                              _show(context, market.promote(p, !p.sponsored)),
                          child: Text(p.sponsored
                              ? 'Stop promoting'
                              : 'Promote in listings'),
                        ),
                        PopupMenuItem(
                          value: () => _confirmRemove(context, p),
                          child: const Text('Remove'),
                        ),
                      ],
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
    if (remove == true && context.mounted) {
      await _show(context, market.removeMyProduct(product));
    }
  }

  void _changeEmail(BuildContext context) => showDialog<void>(
      context: context, builder: (_) => _EmailDialog(email: vendor.email));

  /// Reports a problem with a change made straight from the dashboard.
  static Future<void> _show(BuildContext context, Future<String?> work) async {
    final messenger = ScaffoldMessenger.of(context);
    final problem = await work;
    if (problem != null) {
      messenger.showSnackBar(SnackBar(content: Text(problem)));
    }
  }
}

class _EmailDialog extends StatefulWidget {
  const _EmailDialog({required this.email});

  final String email;

  @override
  State<_EmailDialog> createState() => _EmailDialogState();
}

class _EmailDialogState extends State<_EmailDialog> {
  late final _email = TextEditingController(text: widget.email);
  String? _problem;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final problem = await context.read<Marketplace>().setShopEmail(_email.text);
    if (!mounted) return;
    if (problem == null) {
      Navigator.pop(context);
    } else {
      setState(() => _problem = problem);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Order emails'),
        scrollable: true,
        content: SizedBox(
          width: 440,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('We email this address each time an order is paid '
                  'for. It is also how we contact your shop.'),
              const SizedBox(height: 16),
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Email'),
              ),
              if (_problem != null) ProblemText(_problem!),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          AsyncButton(onPressed: _save, label: 'Save email'),
        ],
      );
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

class CurrencyField extends StatelessWidget {
  const CurrencyField(
      {super.key,
      required this.value,
      required this.label,
      required this.onChanged,
      this.helper});

  final Currency value;
  final String label;
  final String? helper;
  final ValueChanged<Currency> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<Currency>(
        value: value,
        isExpanded: true,
        decoration: InputDecoration(
            labelText: label, helperText: helper, helperMaxLines: 2),
        items: [
          for (final c in Currency.values)
            DropdownMenuItem(
                value: c,
                child: Text('${c.code}, ${c.label}',
                    overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (c) => onChanged(c!),
      );
}
