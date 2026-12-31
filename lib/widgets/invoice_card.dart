import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/phone_utils.dart';
import '../models/invoice_model.dart';
import 'common_widgets.dart';

/// بطاقة فاتورة مختصرة في القوائم.
class InvoiceCard extends StatelessWidget {
  const InvoiceCard({
    super.key,
    required this.invoice,
    this.onTap,
    this.showDate = false,
    this.showBranch = false,
    this.trailing,
  });

  final InvoiceModel invoice;
  final VoidCallback? onTap;
  final bool showDate;
  final bool showBranch;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  WhatsAppStatusIcon(invoice.whatsappStatus),
                  const SizedBox(width: 8),
                  LtrText(
                    invoice.invoiceNumber,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5),
                  ),
                  const Spacer(),
                  LtrText(
                    Formatters.money(invoice.totalAmount),
                    style: TextStyle(
                      color: AppColors.gold,
                      fontWeight: FontWeight.w800,
                      fontSize: 16.5,
                    ),
                  ),
                  ?trailing,
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  IconText(
                    icon: Icons.schedule,
                    text: showDate
                        ? Formatters.dateTime(invoice.createdAt)
                        : Formatters.time(invoice.createdAt),
                  ),
                  IconText(
                    icon: Icons.phone_iphone,
                    text: PhoneUtils.display(invoice.customerPhone),
                    ltr: true,
                  ),
                  IconText(icon: Icons.directions_car, text: invoice.carDisplay),
                  IconText(icon: Icons.person_outline, text: invoice.employeeDisplayName),
                  if (showBranch) IconText(icon: Icons.storefront, text: invoice.branchName),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      invoice.servicesSummary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppColors.textPrimary, fontSize: 13.5),
                    ),
                  ),
                  const SizedBox(width: 8),
                  PaymentPill(invoice.paymentMethod),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
