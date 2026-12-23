import 'package:carousel_slider/carousel_slider.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/product_art.dart';
import 'package:shoe_app/models/ad_banner.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/pages/browse_page.dart';
import 'package:shoe_app/pages/vendor_page.dart';
import 'package:shoe_app/theme/app_theme.dart';
import 'package:url_launcher/url_launcher.dart';

void _openAd(BuildContext context, AdBanner ad) {
  final AdBanner(:vendorId, :website) = ad;
  if (website != null) {
    launchUrl(website, mode: LaunchMode.externalApplication);
  } else if (vendorId != null) {
    VendorPage.open(context, vendorId);
  } else {
    BrowsePage.open(context, category: ad.category);
  }
}

/// Whether a large ad of this width has space for its big headline.
bool _roomy(double width) => width > 600;

double _heroHeight(BuildContext context, double width) =>
    (_roomy(width) ? 340 : 216) *
    MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);

/// How an ad will look, for people booking or checking it.
class AdPreview extends StatelessWidget {
  const AdPreview(this.ad, {super.key});

  final AdBanner ad;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => SizedBox(
          height: _heroHeight(context, box.maxWidth),
          child: AdTile(ad: ad, large: true, preview: true),
        ),
      );
}

/// One ad. Always carries a "Sponsored" label so it can't pass for editorial.
class AdTile extends StatelessWidget {
  const AdTile(
      {super.key, required this.ad, this.large = false, this.preview = false});

  final AdBanner ad;
  final bool large;

  /// Shows the ad without opening anything when it's tapped.
  final bool preview;

  @override
  Widget build(BuildContext context) {
    final onDark =
        ThemeData.estimateBrightnessForColor(ad.background) == Brightness.dark;
    final fg = onDark ? Colors.white : AppColors.ink;
    return Material(
      color: ad.background,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: preview ? null : () => _openAd(context, ad),
        child: LayoutBuilder(builder: (context, box) {
          final roomy = large && _roomy(box.maxWidth);
          final art = roomy ? ad.art : ad.art.take(1).toList();
          return Padding(
            padding: EdgeInsets.all(roomy ? 32 : (large ? 18 : 14)),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('Sponsored by ${ad.advertiser}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: fg)),
                      const SizedBox(height: 6),
                      Flexible(
                        child: Text(ad.headline,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: roomy ? 38 : (large ? 24 : 19),
                                height: 1.08,
                                letterSpacing: -0.5,
                                fontWeight: FontWeight.w800,
                                color: fg)),
                      ),
                      const SizedBox(height: 6),
                      Text(ad.body,
                          maxLines: roomy ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              TextStyle(fontSize: roomy ? 16 : 14, color: fg)),
                      SizedBox(height: roomy ? 20 : 10),
                      Container(
                        padding: EdgeInsets.symmetric(
                            horizontal: roomy ? 20 : 14,
                            vertical: roomy ? 12 : 6),
                        decoration: ShapeDecoration(
                            shape: const StadiumBorder(), color: fg),
                        child: Text(ad.cta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: onDark ? ad.background : Colors.white)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: roomy ? 3 : 1,
                  child: Row(
                    children: [
                      for (final (kind, color) in art)
                        Expanded(
                            child: ProductArtView(art: kind, color: color)),
                    ],
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }
}

/// Rotating hero ads, with two fixed ads beside them on wide screens.
/// Renders nothing when no ad is booked.
class HeroAds extends StatefulWidget {
  const HeroAds({super.key});

  @override
  State<HeroAds> createState() => _HeroAdsState();
}

class _HeroAdsState extends State<HeroAds> {
  final _controller = CarouselSliderController();
  int _index = 0;
  bool _paused = false;

  @override
  Widget build(BuildContext context) {
    final market = context.watch<Marketplace>();
    final heroes = market.adsFor(AdPlacement.hero);
    final sides = market.adsFor(AdPlacement.side).take(2).toList();
    if (heroes.isEmpty && sides.isEmpty) return const SizedBox.shrink();

    final wide = isWide(context);
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    final heroHeight = _heroHeight(context, MediaQuery.sizeOf(context).width);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    final hero = heroes.isEmpty
        ? null
        : Column(
            children: [
              SizedBox(
                height: heroHeight,
                child: CarouselSlider(
                  carouselController: _controller,
                  items: [for (final ad in heroes) AdTile(ad: ad, large: true)],
                  options: CarouselOptions(
                    height: heroHeight,
                    viewportFraction: 1,
                    enableInfiniteScroll: heroes.length > 1,
                    autoPlay: heroes.length > 1 && !_paused && !reduceMotion,
                    autoPlayInterval: const Duration(seconds: 6),
                    onPageChanged: (i, _) => setState(() => _index = i),
                  ),
                ),
              ),
              if (heroes.length > 1)
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < heroes.length; i++)
                      IconButton(
                        tooltip: 'Show ad ${i + 1} of ${heroes.length}',
                        visualDensity: VisualDensity.compact,
                        iconSize: 12,
                        color: AppColors.leaf,
                        onPressed: () => _controller.animateToPage(i),
                        icon: Icon(
                            i == _index ? Icons.circle : Icons.circle_outlined),
                      ),
                    if (!reduceMotion)
                      IconButton(
                        tooltip: _paused ? 'Play ads' : 'Pause ads',
                        visualDensity: VisualDensity.compact,
                        iconSize: 18,
                        onPressed: () => setState(() => _paused = !_paused),
                        icon: Icon(_paused ? Icons.play_arrow : Icons.pause),
                      ),
                  ],
                ),
            ],
          );

    if (!wide) {
      return Column(
        children: [
          if (hero != null) hero,
          if (sides.isNotEmpty)
            SizedBox(
              height: 168 * scale,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                itemCount: sides.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (_, i) =>
                    SizedBox(width: 290, child: AdTile(ad: sides[i])),
              ),
            ),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hero != null) Expanded(flex: 3, child: hero),
        if (hero != null && sides.isNotEmpty) const SizedBox(width: 16),
        if (sides.isNotEmpty)
          Expanded(
            child: SizedBox(
              height: heroHeight,
              child: Column(
                spacing: 16,
                children: [
                  for (final ad in sides)
                    Expanded(
                        child: SizedBox(
                            width: double.infinity, child: AdTile(ad: ad))),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Full-width ad between product sections.
class InlineAd extends StatelessWidget {
  const InlineAd({super.key});

  @override
  Widget build(BuildContext context) {
    final ad =
        context.watch<Marketplace>().adsFor(AdPlacement.inline).firstOrNull;
    if (ad == null) return const SizedBox.shrink();
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return SizedBox(
        height: (_roomy(MediaQuery.sizeOf(context).width) ? 270 : 200) * scale,
        child: AdTile(ad: ad, large: true));
  }
}
