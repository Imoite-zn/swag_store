import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/async_button.dart';
import 'package:shoe_app/components/market_search.dart';
import 'package:shoe_app/models/cart.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/models/product.dart';
import 'package:shoe_app/pages/browse_page.dart';
import 'package:shoe_app/theme/app_theme.dart';

typedef _Destination = ({String label, IconData icon, String route});

const List<_Destination> _destinations = [
  (label: 'Home', icon: Icons.home_outlined, route: '/'),
  (label: 'Browse', icon: Icons.grid_view_outlined, route: '/store'),
  (label: 'Shops', icon: Icons.storefront_outlined, route: '/shops'),
  (label: 'Basket', icon: Icons.shopping_basket_outlined, route: '/cart'),
  (label: 'Sell', icon: Icons.add_business_outlined, route: '/sell'),
];

/// Goes to a top-level page, keeping only the home page beneath it.
void goTo(BuildContext context, String route) {
  final navigator = Navigator.of(context);
  if (route == '/') {
    navigator.popUntil((r) => r.isFirst);
  } else {
    navigator.pushNamedAndRemoveUntil(route, (r) => r.isFirst);
  }
}

/// The frame around every page: header, delivery picker, category strip on
/// wide screens, bottom navigation on phones.
class MarketScaffold extends StatelessWidget {
  const MarketScaffold({super.key, required this.slivers, this.route});

  final List<Widget> slivers;

  /// The top-level route this page is, if it is one.
  final String? route;

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final market = context.watch<Marketplace>();
    final selected = _destinations.indexWhere((d) => d.route == route);
    return Scaffold(
      drawer: const _MarketDrawer(),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              backgroundColor: Colors.white,
              indicatorColor:
                  selected < 0 ? Colors.transparent : AppColors.sprout,
              selectedIndex: selected < 0 ? 0 : selected,
              onDestinationSelected: (i) {
                if (i != selected) goTo(context, _destinations[i].route);
              },
              destinations: [
                for (final d in _destinations)
                  NavigationDestination(
                    icon: d.route == '/cart'
                        ? _BasketBadge(child: Icon(d.icon))
                        : Icon(d.icon),
                    label: d.label,
                  ),
              ],
            ),
      body: Column(
        children: [
          _Header(wide: wide, route: route),
          Expanded(
            child: CustomScrollView(
              slivers: market.loaded ? slivers : [_LoadState(market: market)],
            ),
          ),
        ],
      ),
    );
  }
}

/// Stands in for the page until the store has loaded.
class _LoadState extends StatelessWidget {
  const _LoadState({required this.market});

  final Marketplace market;

  @override
  Widget build(BuildContext context) {
    final problem = market.loadProblem;
    return SliverFillRemaining(
      hasScrollBody: false,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: problem == null
              ? const CircularProgressIndicator(
                  semanticsLabel: 'Loading the store')
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(problem,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 16)),
                    const SizedBox(height: 16),
                    AsyncButton(onPressed: market.start, label: 'Try again'),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Pads a sliver to the page's content width.
class PageSliver extends StatelessWidget {
  const PageSliver(
      {super.key, required this.sliver, this.top = 24, this.bottom = 0});

  PageSliver.box(
      {super.key, required Widget child, this.top = 24, this.bottom = 0})
      : sliver = SliverToBoxAdapter(child: child);

  final Widget sliver;
  final double top;
  final double bottom;

  @override
  Widget build(BuildContext context) => SliverPadding(
        padding:
            EdgeInsets.fromLTRB(gutter(context), top, gutter(context), bottom),
        sliver: sliver,
      );
}

/// A single readable column, used by forms and text pages.
class NarrowColumn extends StatelessWidget {
  const NarrowColumn({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: children),
        ),
      );
}

class _BasketBadge extends StatelessWidget {
  const _BasketBadge({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final count = context.select<Cart, int>((c) => c.itemCount);
    return Badge(
      isLabelVisible: count > 0,
      backgroundColor: AppColors.citrus,
      label: Text('$count'),
      child: child,
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.wide, required this.route});

  final bool wide;
  final String? route;

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    final brand = InkWell(
      onTap: () => goTo(context, '/'),
      child: const Padding(
        padding: EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.eco, color: Color(0xFFB8E07A), size: 26),
            SizedBox(width: 6),
            Text(appName,
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 21,
                    letterSpacing: -0.4,
                    fontWeight: FontWeight.w800)),
          ],
        ),
      ),
    );
    final leading = Builder(
      builder: (context) => IconButton(
        tooltip: canPop && !wide ? 'Back' : 'Open menu',
        color: Colors.white,
        onPressed: () => canPop && !wide
            ? Navigator.of(context).pop()
            : Scaffold.of(context).openDrawer(),
        icon: Icon(canPop && !wide ? Icons.arrow_back : Icons.menu),
      ),
    );

    return Material(
      color: AppColors.leaf,
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.symmetric(
                  horizontal: wide ? gutter(context) : 8, vertical: 8),
              child: wide
                  ? Row(
                      children: [
                        leading,
                        brand,
                        const SizedBox(width: 20),
                        const Expanded(child: _SearchField()),
                        const SizedBox(width: 12),
                        const _DeliveryButton(),
                        for (final d in _destinations.skip(2))
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.white,
                              iconColor: Colors.white,
                              backgroundColor:
                                  d.route == route ? AppColors.leafDark : null,
                            ),
                            onPressed: d.route == route
                                ? () {}
                                : () => goTo(context, d.route),
                            icon: d.route == '/cart'
                                ? _BasketBadge(child: Icon(d.icon))
                                : Icon(d.icon),
                            label: Text(d.label),
                          ),
                      ],
                    )
                  : Column(
                      children: [
                        Row(
                          children: [
                            leading,
                            Flexible(
                                child: FittedBox(
                                    fit: BoxFit.scaleDown, child: brand)),
                          ],
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8),
                          child: _SearchField(),
                        ),
                        const Align(
                            alignment: Alignment.centerLeft,
                            child: _DeliveryButton()),
                      ],
                    ),
            ),
            if (wide)
              Container(
                width: double.infinity,
                color: AppColors.leafDark,
                padding: EdgeInsets.symmetric(horizontal: gutter(context)),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _stripLink('Deals',
                          () => BrowsePage.open(context, dealsOnly: true)),
                      for (final c in Category.values)
                        _stripLink(c.label,
                            () => BrowsePage.open(context, category: c)),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _stripLink(String label, VoidCallback onPressed) => TextButton(
        style: TextButton.styleFrom(
            foregroundColor: Colors.white,
            iconColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14)),
        onPressed: onPressed,
        child: Text(label),
      );
}

class _SearchField extends StatelessWidget {
  const _SearchField();

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => showSearch(context: context, delegate: MarketSearch()),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(Icons.search, color: AppColors.leaf),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text('Search products and shops',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15, color: AppColors.muted)),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class _DeliveryButton extends StatelessWidget {
  const _DeliveryButton();

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<Cart>();
    final hasArea = cart.deliveryArea.isNotEmpty;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: isWide(context) ? 230 : 360),
      child: TextButton.icon(
        style: TextButton.styleFrom(
            foregroundColor: Colors.white, iconColor: Colors.white),
        onPressed: () => showDialog<void>(
            context: context, builder: (_) => const _DeliveryDialog()),
        icon: const Icon(Icons.location_on_outlined),
        label: Text(
          hasArea
              ? '${cart.deliveryArea}: ${cart.deliveryWindow}'
              : 'Set delivery area',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}

class _DeliveryDialog extends StatefulWidget {
  const _DeliveryDialog();

  @override
  State<_DeliveryDialog> createState() => _DeliveryDialogState();
}

class _DeliveryDialogState extends State<_DeliveryDialog> {
  late final Cart _cart = context.read<Cart>();
  late final _area = TextEditingController(text: _cart.deliveryArea);
  late String _window = _cart.deliveryWindow;

  @override
  void dispose() {
    _area.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Delivery'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _area,
                decoration:
                    const InputDecoration(labelText: 'Area or postcode'),
              ),
              const SizedBox(height: 12),
              for (final w in Cart.deliveryWindows)
                RadioListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(w),
                  value: w,
                  groupValue: _window,
                  onChanged: (v) => setState(() => _window = v!),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              _cart.setDelivery(area: _area.text, window: _window);
              Navigator.pop(context);
            },
            child: const Text('Save delivery'),
          ),
        ],
      );
}

class _MarketDrawer extends StatelessWidget {
  const _MarketDrawer();

  @override
  Widget build(BuildContext context) {
    Widget link(IconData icon, String label, String route) => ListTile(
          leading: Icon(icon),
          title: Text(label),
          onTap: () {
            Navigator.pop(context);
            goTo(context, route);
          },
        );
    final account = context.watch<Marketplace>().account;
    return Drawer(
      backgroundColor: Colors.white,
      child: SafeArea(
        child: ListView(
          children: [
            for (final d in _destinations) link(d.icon, d.label, d.route),
            const Divider(),
            link(Icons.verified_outlined, 'Our organic standard', '/info'),
            if (account?.isStaff ?? false)
              link(Icons.fact_check_outlined, 'Review desk', '/review'),
            link(Icons.settings_outlined, 'Settings', '/settings'),
            link(Icons.person_outline,
                account == null ? 'Sign in' : 'Your account', '/account'),
          ],
        ),
      ),
    );
  }
}
