import 'package:flutter/material.dart';
import 'package:shoe_app/models/vendor.dart';
import 'package:shoe_app/pages/vendor_page.dart';
import 'package:shoe_app/theme/app_theme.dart';

double vendorCardHeight(BuildContext context) =>
    50 + MediaQuery.textScalerOf(context).scale(88);

class VendorCard extends StatelessWidget {
  const VendorCard({super.key, required this.vendor});

  final Vendor vendor;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => VendorPage.open(context, vendor.id),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                VendorAvatar(vendor: vendor),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(vendor.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium),
                      Text(vendor.tagline,
                          maxLines: 2, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 4),
                      CertificateLine(vendor: vendor),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

class VendorAvatar extends StatelessWidget {
  const VendorAvatar({super.key, required this.vendor, this.radius = 26});

  final Vendor vendor;
  final double radius;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CircleAvatar(
          radius: radius,
          backgroundColor: vendor.color,
          child: Text(vendor.name.characters.first.toUpperCase(),
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                  color: Colors.white,
                  fontSize: radius * 0.9,
                  fontWeight: FontWeight.w800)),
        ),
      );
}

class CertificateLine extends StatelessWidget {
  const CertificateLine({super.key, required this.vendor});

  final Vendor vendor;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          const Icon(Icons.verified, size: 16, color: AppColors.leaf),
          const SizedBox(width: 4),
          Expanded(
            child: Text(vendor.certificate.body,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.leaf)),
          ),
        ],
      );
}
