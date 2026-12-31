import 'package:flutter/material.dart';

import '../core/app_constants.dart';
import '../core/app_settings.dart';
import '../models/vip_customer_model.dart';

/// باركود داكن على مربع أبيض في المظهرين، حتى تقرأه كل الكاميرات.
const Color qrInk = Color(0xFF0E1116);

/// ألوان بطاقة الولاء — ثابتة في المظهرين، ومطابقة للموقع (`brand.css`) وبطاقة المحفظة.
class PassColors {
  PassColors._();

  static const Color background = Color(0xFF0E1116);
  static const Color text = Color(0xFFF3F4F6);
  static const Color label = Color(0xFFA8B0BE);
  static const Color gold = Color(0xFFF4C51F);
  static const Color starOff = Color(0xFF343B48);
  static const Color onGold = Color(0xFF1D1600);
  static const Color onGoldLabel = Color(0xFF5A4600);
}

/// صف النجوم الخمس.
class StarsRow extends StatelessWidget {
  const StarsRow({
    super.key,
    required this.stars,
    this.size = 30,
    this.on = PassColors.gold,
    this.off = PassColors.starOff,
  });

  final int stars;
  final double size;
  final Color on;
  final Color off;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '$stars / ${VipCustomerModel.goal}',
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < VipCustomerModel.goal; i++)
          Icon(Icons.star_rounded, size: size, color: i < stars ? on : off),
      ],
    ),
  );
}

/// بطاقة الولاء كما يراها العميل: داكنة، وتصبح ذهبية عند اكتمال النجوم.
class LoyaltyPassCard extends StatelessWidget {
  const LoyaltyPassCard({
    super.key,
    required this.name,
    required this.stars,
    required this.hasFreeWash,
    required this.branchId,
    this.footer,
  });

  final String name;
  final int stars;
  final bool hasFreeWash;
  final String branchId;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final text = hasFreeWash ? PassColors.onGold : PassColors.text;
    final label = TextStyle(
      fontSize: 13,
      color: hasFreeWash ? PassColors.onGoldLabel : PassColors.label,
    );
    final accent = hasFreeWash ? PassColors.onGold : PassColors.gold;

    Widget field(String title, String value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: label),
        Text(
          value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: text),
        ),
      ],
    );

    return AnimatedContainer(
      duration: const Duration(milliseconds: 350),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: hasFreeWash ? PassColors.gold : PassColors.background,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: hasFreeWash ? PassColors.gold : const Color(0xFF2A313D)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        tr('مغسلة النموذج', BusinessInfo.nameEn),
                        ?Branch.tryParse(branchId)?.name,
                      ].join(' - '),
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: text),
                    ),
                    Text(
                      Branch.tryParse(branchId)?.activity ?? tr('بطاقة العميل المميز', 'VIP card'),
                      style: label,
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(tr('النجوم', 'Stars'), style: label),
                  Text(
                    '$stars / ${VipCustomerModel.goal}',
                    textDirection: TextDirection.ltr,
                    style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, color: accent),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Center(
            child: Image.asset(
              BusinessInfo.logoAsset,
              height: 62,
              color: accent,
              colorBlendMode: BlendMode.srcIn,
              errorBuilder: (_, _, _) => Icon(Icons.local_car_wash, color: accent, size: 48),
            ),
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: StarsRow(
              stars: stars,
              size: 44,
              on: accent,
              off: hasFreeWash ? PassColors.onGoldLabel : PassColors.starOff,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: field(tr('الاسم', 'Name'), name)),
              const SizedBox(width: 14),
              Expanded(
                child: field(
                  tr('المكافأة', 'Reward'),
                  hasFreeWash
                      ? tr('غسلة مجانية جاهزة', 'Free wash ready')
                      : tr('5 نجوم = غسلة مجانية', '5 stars = free wash'),
                ),
              ),
            ],
          ),
          if (footer != null) ...[const SizedBox(height: 16), footer!],
        ],
      ),
    );
  }
}
