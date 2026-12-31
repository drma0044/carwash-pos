import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/app_settings.dart';
import '../../core/app_theme.dart';
import '../../core/phone_utils.dart';
import '../../services/whatsapp_sender.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/dialogs.dart';

/// عميل مستهدف بالإعلان: رقم الهاتف + رقم السيارة (اسم العميل).
typedef PromoRecipient = ({String phone, String carNumber});

/// محتوى الإعلان: نص + صورة اختيارية.
class PromoContent {
  const PromoContent({required this.text, this.imagePath});

  final String text;
  final String? imagePath;

  bool get hasImage => imagePath != null;

  String get imageMimeType {
    final path = imagePath?.toLowerCase() ?? '';
    if (path.endsWith('.png')) return 'image/png';
    if (path.endsWith('.webp')) return 'image/webp';
    return 'image/jpeg';
  }
}

/// نافذة (الخدمات الإعلانية): اختيار صورة العرض (اختياري) + نص الإعلان.
Future<PromoContent?> showPromoComposer(BuildContext context, {required int recipients}) {
  return showDialog<PromoContent>(
    context: context,
    builder: (_) => _PromoComposerDialog(recipients: recipients),
  );
}

class _PromoComposerDialog extends StatefulWidget {
  const _PromoComposerDialog({required this.recipients});

  final int recipients;

  @override
  State<_PromoComposerDialog> createState() => _PromoComposerDialogState();
}

class _PromoComposerDialogState extends State<_PromoComposerDialog> {
  final _controller = TextEditingController();
  String? _imagePath;
  bool _picking = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    setState(() => _picking = true);
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (picked == null) return;
      // نسخ الصورة للمجلد المؤقت (المسموح مشاركته مع واتساب عبر FileProvider)
      final dir = await getTemporaryDirectory();
      final extension = picked.path.contains('.') ? picked.path.split('.').last : 'jpg';
      final target = '${dir.path}/promo_${DateTime.now().millisecondsSinceEpoch}.$extension';
      await File(picked.path).copy(target);
      if (mounted) setState(() => _imagePath = target);
    } catch (e) {
      if (mounted) {
        showAppSnack(
          context,
          tr('تعذر اختيار الصورة: $e', 'Could not pick the image: $e'),
          type: SnackType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canSend = _controller.text.trim().isNotEmpty || _imagePath != null;
    final app = WhatsAppApp.fromPackage(AppSettings.instance.whatsappPackage);
    return AlertDialog(
      title: Text(tr('الخدمات الإعلانية', 'Promotions')),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.emerald.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.emerald.withValues(alpha: 0.4)),
                ),
                child: Text(
                  tr(
                    'سيُرسل العرض إلى ${widget.recipients} عميل محدد عبر ${app.label}: '
                        'تُفتح محادثة كل عميل والعرض جاهز، فتضغط (إرسال) ثم تنتقل للتالي.',
                    'The offer goes to ${widget.recipients} selected customers via ${app.label}: '
                        'each chat opens with the offer ready — tap Send, then move to the next.',
                  ),
                  style: TextStyle(color: AppColors.textPrimary, height: 1.6),
                ),
              ),
              const SizedBox(height: 14),
              if (_imagePath != null)
                Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.file(
                        File(_imagePath!),
                        height: 180,
                        width: double.infinity,
                        fit: BoxFit.cover,
                      ),
                    ),
                    PositionedDirectional(
                      top: 6,
                      end: 6,
                      child: IconButton.filled(
                        tooltip: tr('إزالة الصورة', 'Remove image'),
                        onPressed: () => setState(() => _imagePath = null),
                        icon: const Icon(Icons.close),
                      ),
                    ),
                  ],
                )
              else
                OutlinedButton.icon(
                  key: const ValueKey('promo_pick_image'),
                  onPressed: _picking ? null : _pickImage,
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(64)),
                  icon: _picking
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.add_photo_alternate_outlined),
                  label: Text(
                    tr('اختيار صورة العرض (اختياري)', 'Choose an offer image (optional)'),
                  ),
                ),
              const SizedBox(height: 14),
              TextField(
                controller: _controller,
                minLines: 4,
                maxLines: 8,
                maxLength: 1500,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: tr('نص الإعلان أو العرض', 'Offer text'),
                  alignLabelWithHint: true,
                  hintText: tr(
                    'مثال: عرض خاص هذا الأسبوع! خصم 20% على تلميع خارجي+داخلي...',
                    'Example: Special offer this week! 20% off full polishing...',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('إلغاء', 'Cancel'), style: TextStyle(color: AppColors.textSecondary)),
        ),
        FilledButton.icon(
          onPressed: canSend
              ? () => Navigator.of(
                  context,
                ).pop(PromoContent(text: _controller.text.trim(), imagePath: _imagePath))
              : null,
          icon: const Icon(Icons.campaign),
          label: Text(tr('متابعة', 'Continue')),
        ),
      ],
    );
  }
}

/// تنفيذ الإرسال: عميل تلو الآخر عبر واتساب الجهاز، مع شريط تقدم وتخطي وإيقاف.
class CampaignProgressDialog extends StatefulWidget {
  const CampaignProgressDialog({
    super.key,
    required this.recipients,
    required this.content,
    required this.title,
  });

  final List<PromoRecipient> recipients;
  final PromoContent content;
  final String title;

  @override
  State<CampaignProgressDialog> createState() => _CampaignProgressDialogState();
}

class _CampaignProgressDialogState extends State<CampaignProgressDialog> {
  int _index = 0;
  int _opened = 0;
  int _skipped = 0;
  bool _opening = false;
  String? _error;

  bool get _done => _index >= widget.recipients.length;

  Future<void> _sendCurrent() async {
    setState(() {
      _opening = true;
      _error = null;
    });
    final recipient = widget.recipients[_index];
    final content = widget.content;
    final result = content.hasImage
        ? await WhatsAppSender.instance.sendFile(
            filePath: content.imagePath!,
            mimeType: content.imageMimeType,
            phone: recipient.phone,
            contactName: customerContactName(recipient.carNumber, recipient.phone),
            caption: content.text,
          )
        : await WhatsAppSender.instance.openChat(phone: recipient.phone, text: content.text);
    if (!mounted) return;
    setState(() {
      _opening = false;
      if (result.success) {
        _opened++;
        _index++;
      } else {
        _error = result.error;
      }
    });
  }

  void _skip() => setState(() {
    _skipped++;
    _index++;
    _error = null;
  });

  @override
  Widget build(BuildContext context) {
    final total = widget.recipients.length;
    final current = _done ? null : widget.recipients[_index];
    return AlertDialog(
      title: Text(_done ? tr('انتهى الإرسال', 'Sending finished') : widget.title),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(value: total == 0 ? 1 : _index / total, minHeight: 10),
            ),
            const SizedBox(height: 10),
            Text(
              tr(
                '$_index من $total • فُتحت: $_opened • تم التخطي: $_skipped',
                '$_index of $total • opened: $_opened • skipped: $_skipped',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            if (current != null) ...[
              Text(
                tr('العميل الحالي', 'Current customer'),
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textMuted),
              ),
              const SizedBox(height: 4),
              Text(
                current.carNumber.isEmpty ? '-' : current.carNumber,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              ),
              LtrText(
                PhoneUtils.display(current.phone),
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary, fontSize: 15),
              ),
              const SizedBox(height: 8),
              Text(
                tr(
                  'اضغط (فتح واتساب) ثم (إرسال) في واتساب، وارجع هنا للعميل التالي.',
                  'Tap "Open WhatsApp", then Send in WhatsApp, and come back here for the next customer.',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
            ] else
              Icon(Icons.check_circle, color: AppColors.emerald, size: 56),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: TextStyle(color: AppColors.danger)),
            ],
          ],
        ),
      ),
      actions: _done
          ? [
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(tr('إغلاق', 'Close')),
              ),
            ]
          : [
              TextButton(
                onPressed: _opening ? null : () => Navigator.of(context).pop(),
                child: Text(tr('إيقاف', 'Stop'), style: TextStyle(color: AppColors.danger)),
              ),
              TextButton(onPressed: _opening ? null : _skip, child: Text(tr('تخطي', 'Skip'))),
              FilledButton.icon(
                key: const ValueKey('campaign_open_whatsapp'),
                onPressed: _opening ? null : _sendCurrent,
                icon: const Icon(Icons.send),
                label: Text(tr('فتح واتساب', 'Open WhatsApp')),
              ),
            ],
    );
  }
}

/// نافذة (تهيئة وإضافة المحددين للمجتمع).
/// يعيد: 'save' لحفظ الأرقام وفتح واتساب، أو رابط المجتمع لإرساله للمحددين، أو null.
Future<({bool save, String? link})?> showCommunityDialog(
  BuildContext context, {
  required int recipients,
}) {
  return showDialog<({bool save, String? link})>(
    context: context,
    builder: (_) => _CommunityDialog(recipients: recipients),
  );
}

/// البادئة الموحدة لأرقام المجتمع في جهات الاتصال (للبحث عنها في واتساب).
const communityContactPrefix = 'مجتمع المغسلة';

class _CommunityDialog extends StatefulWidget {
  const _CommunityDialog({required this.recipients});

  final int recipients;

  @override
  State<_CommunityDialog> createState() => _CommunityDialogState();
}

class _CommunityDialogState extends State<_CommunityDialog> {
  final _link = TextEditingController();

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  bool get _validLink => _link.text.trim().startsWith('https://chat.whatsapp.com/');

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      icon: Icon(Icons.groups_2_outlined, color: AppColors.emerald, size: 38),
      title: Text(tr('إضافة المحددين للمجتمع', 'Add selected to the Community')),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr(
                  'الطريقة 1 (إضافة مباشرة): سيتم حفظ أرقام ${widget.recipients} عميل في جهات '
                      'اتصال الهاتف باسم "$communityContactPrefix - رقم السيارة"، ثم يُفتح واتساب.\n'
                      'في واتساب: المجتمع ← إضافة أعضاء ← ابحث عن "$communityContactPrefix" وحدّدهم دفعة واحدة.',
                  'Option 1 (add directly): ${widget.recipients} numbers will be saved to the phone '
                      'contacts as "$communityContactPrefix - car number", then WhatsApp opens.\n'
                      'In WhatsApp: Community → Add members → search "$communityContactPrefix" and select them all.',
                ),
                style: TextStyle(color: AppColors.textPrimary, height: 1.6),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const ValueKey('community_save_contacts'),
                onPressed: () => Navigator.of(context).pop((save: true, link: null)),
                icon: const Icon(Icons.contact_phone_outlined),
                label: Text(tr('حفظ الأرقام وفتح واتساب', 'Save numbers & open WhatsApp')),
              ),
              const Divider(height: 28),
              Text(
                tr(
                  'الطريقة 2: إرسال رابط دعوة المجتمع للمحددين.',
                  'Option 2: send the Community invite link to the selected customers.',
                ),
                style: TextStyle(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _link,
                textDirection: TextDirection.ltr,
                keyboardType: TextInputType.url,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  hintText: 'https://chat.whatsapp.com/...',
                  prefixIcon: Icon(Icons.link),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _validLink
                    ? () => Navigator.of(context).pop((save: false, link: _link.text.trim()))
                    : null,
                icon: const Icon(Icons.send_outlined),
                label: Text(tr('إرسال الرابط للمحددين', 'Send link to selected')),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('إغلاق', 'Close'), style: TextStyle(color: AppColors.textSecondary)),
        ),
      ],
    );
  }
}
