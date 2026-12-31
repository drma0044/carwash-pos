import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import '../../core/app_exception.dart';
import '../../core/app_settings.dart';
import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/input_formatters.dart';
import '../../models/order_model.dart';
import '../../models/user_model.dart';
import '../../services/firestore_service.dart';
import '../../services/whatsapp_sender.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/pull_to_refresh.dart';
import '../../widgets/dialogs.dart';
import 'trash_screen.dart';

/// القسم 5: الإعدادات — إعدادات الجهاز (الفرع، واتساب، اللغة، المظهر)، الضريبة، سلة المحذوفات.
class SettingsTab extends StatelessWidget {
  const SettingsTab({super.key, required this.currentUser});

  final UserModel currentUser;

  @override
  Widget build(BuildContext context) {
    return PullToRefresh(
      onRefresh: () => FirestoreService.instance.refreshSettings(withTrash: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          MaxWidth(
            maxWidth: 760,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AppPreferencesCard(),
                const SizedBox(height: 14),
                const TaxSettingsCard(),
                const SizedBox(height: 14),
                const DiscountSettingsCard(),
                const SizedBox(height: 14),
                RecycleBinCard(currentUser: currentUser),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// إعدادات هذا الجهاز: الفرع، نسخة واتساب، اللغة، المظهر — مع زر حفظ.
class AppPreferencesCard extends StatefulWidget {
  const AppPreferencesCard({super.key});

  @override
  State<AppPreferencesCard> createState() => _AppPreferencesCardState();
}

class _AppPreferencesCardState extends State<AppPreferencesCard> {
  late AppLanguage _language = AppSettings.instance.language;
  late ThemeMode _themeMode = AppSettings.instance.themeMode;
  late String? _branchId = Branch.tryParse(AppSettings.instance.branchId)?.id;
  late WhatsAppApp _whatsapp = WhatsAppApp.fromPackage(AppSettings.instance.whatsappPackage);
  bool _saving = false;

  /// النسخ المثبتة فعلاً على الجهاز (للتنبيه).
  List<WhatsAppApp>? _installed;

  @override
  void initState() {
    super.initState();
    WhatsAppSender.instance.installedApps().then((apps) {
      if (mounted) setState(() => _installed = apps);
    });
  }

  bool get _changed =>
      _language != AppSettings.instance.language ||
      _themeMode != AppSettings.instance.themeMode ||
      _branchId != AppSettings.instance.branchId ||
      _whatsapp.packageName != AppSettings.instance.whatsappPackage;

  Future<void> _save() async {
    setState(() => _saving = true);
    await AppSettings.instance.save(
      language: _language,
      themeMode: _themeMode,
      branchId: _branchId,
      whatsappPackage: _whatsapp.packageName,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    showAppSnack(context, tr('تم حفظ الإعدادات', 'Settings saved'), type: SnackType.success);
  }

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(title: tr('إعدادات التطبيق', 'App preferences'), icon: Icons.tune),
          Text(
            tr('فرع هذا الجهاز', 'Branch of this device'),
            style: TextStyle(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            key: const ValueKey('device_branch_selector'),
            showSelectedIcon: false,
            emptySelectionAllowed: true,
            segments: [
              for (final branch in Branch.values)
                ButtonSegment(
                  value: branch.id,
                  icon: const Icon(Icons.storefront_outlined),
                  label: Text(branch.shortName),
                ),
            ],
            selected: {if (_branchId != null) _branchId!},
            onSelectionChanged: (selection) {
              if (selection.isNotEmpty) setState(() => _branchId = selection.first);
            },
          ),
          const SizedBox(height: 16),
          Text(
            tr('واتساب المستخدم في هذا الجهاز', 'WhatsApp app on this device'),
            style: TextStyle(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 8),
          SegmentedButton<WhatsAppApp>(
            key: const ValueKey('whatsapp_app_selector'),
            showSelectedIcon: false,
            segments: [
              for (final app in WhatsAppApp.values)
                ButtonSegment(
                  value: app,
                  icon: Icon(app == WhatsAppApp.business ? Icons.storefront : Icons.chat_outlined),
                  label: Text(app.label),
                ),
            ],
            selected: {_whatsapp},
            onSelectionChanged: (selection) => setState(() => _whatsapp = selection.first),
          ),
          if (_installed != null && !_installed!.contains(_whatsapp)) ...[
            const SizedBox(height: 6),
            Text(
              _installed!.isEmpty
                  ? tr(
                      'لا يوجد واتساب مثبت على هذا الجهاز.',
                      'No WhatsApp app is installed on this device.',
                    )
                  : tr(
                      '${_whatsapp.label} غير مثبت — سيُستخدم ${_installed!.first.label} تلقائياً.',
                      '${_whatsapp.label} is not installed — ${_installed!.first.label} will be used automatically.',
                    ),
              style: TextStyle(color: AppColors.warning, fontSize: 12.5),
            ),
          ],
          const SizedBox(height: 16),
          Text(tr('اللغة', 'Language'), style: TextStyle(color: AppColors.textSecondary)),
          const SizedBox(height: 8),
          SegmentedButton<AppLanguage>(
            showSelectedIcon: false,
            segments: [
              for (final language in AppLanguage.values)
                ButtonSegment(
                  value: language,
                  icon: const Icon(Icons.translate),
                  label: Text(language.nativeName),
                ),
            ],
            selected: {_language},
            onSelectionChanged: (selection) => setState(() => _language = selection.first),
          ),
          const SizedBox(height: 16),
          Text(tr('المظهر', 'Appearance'), style: TextStyle(color: AppColors.textSecondary)),
          const SizedBox(height: 8),
          SegmentedButton<ThemeMode>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: ThemeMode.system,
                icon: const Icon(Icons.brightness_auto_outlined),
                label: Text(tr('النظام', 'System')),
              ),
              ButtonSegment(
                value: ThemeMode.light,
                icon: const Icon(Icons.light_mode_outlined),
                label: Text(tr('فاتح', 'Light')),
              ),
              ButtonSegment(
                value: ThemeMode.dark,
                icon: const Icon(Icons.dark_mode_outlined),
                label: Text(tr('داكن', 'Dark')),
              ),
            ],
            selected: {_themeMode},
            onSelectionChanged: (selection) => setState(() => _themeMode = selection.first),
          ),
          const SizedBox(height: 6),
          Text(
            tr(
              'أيقونة التطبيق تتغير أيضاً: خلفية بيضاء للفاتح وسوداء للداكن (تظهر بعد الخروج من التطبيق).',
              'The app icon changes too: white for light, black for dark (applied after you leave the app).',
            ),
            style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            key: const ValueKey('save_app_preferences'),
            onPressed: _saving || !_changed ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check_rounded),
            label: Text(tr('حفظ الإعدادات', 'Save settings')),
          ),
          const SizedBox(height: 6),
          Text(
            tr(
              'تُحفظ على هذا الجهاز فقط: الكاشير يعمل على الفرع المختار، وتُرسل الفواتير من نسخة واتساب المختارة.',
              'Saved on this device only: the cashier works on the selected branch and invoices are sent from the selected WhatsApp app.',
            ),
            style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
          ),
        ],
      ),
    );
  }
}

/// نسبة الضريبة (الافتراضي 0%) — تُطبق على الطلبات والفواتير الجديدة.
class TaxSettingsCard extends StatefulWidget {
  const TaxSettingsCard({super.key});

  @override
  State<TaxSettingsCard> createState() => _TaxSettingsCardState();
}

class _TaxSettingsCardState extends State<TaxSettingsCard> {
  final _controller = TextEditingController();
  double? _saved;
  bool _saving = false;
  String? _error;
  StreamSubscription<double>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = FirestoreService.instance.streamTaxRate().listen((rate) {
      if (!mounted) return;
      // لا نستبدل ما يكتبه المستخدم قبل الحفظ
      final untouched = _saved == null || !_changed;
      setState(() => _saved = rate);
      if (untouched) _controller.text = Formatters.percent(rate).replaceAll('%', '');
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _controller.dispose();
    super.dispose();
  }

  double? get _value => Formatters.parseAmount(_controller.text.isEmpty ? '0' : _controller.text);

  bool get _changed => _value != null && _value != _saved;

  Future<void> _save() async {
    final value = _value;
    if (value == null || value < 0 || value > 100) {
      setState(() => _error = tr('أدخل نسبة بين 0 و 100', 'Enter a rate between 0 and 100'));
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await FirestoreService.instance.saveTaxRate(value);
      if (mounted) {
        showAppSnack(context, tr('تم حفظ نسبة الضريبة', 'Tax rate saved'), type: SnackType.success);
      }
    } catch (e) {
      if (mounted) setState(() => _error = describeError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(title: tr('الضريبة', 'Tax'), icon: Icons.percent),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('tax_rate_field'),
                  controller: _controller,
                  enabled: _saved != null,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  textDirection: TextDirection.ltr,
                  inputFormatters: [AmountInputFormatter()],
                  onChanged: (_) => setState(() => _error = null),
                  decoration: InputDecoration(
                    labelText: tr('نسبة الضريبة', 'Tax rate'),
                    hintText: '0',
                    suffixText: '%',
                    prefixIcon: const Icon(Icons.receipt_outlined),
                    errorText: _error,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: FilledButton(
                  onPressed: _saving || !_changed ? null : _save,
                  style: FilledButton.styleFrom(minimumSize: const Size(96, 52)),
                  child: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(tr('حفظ', 'Save')),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            tr(
              'النسبة الافتراضية لكل طلب جديد (بعد الخصم)، ويمكن تعديلها لطلب معين بالقلم في السلة. اتركها 0 بدون ضريبة.',
              'Default rate for new orders (after discount); can be changed for a single order with the pencil in the cart. Keep 0 for no tax.',
            ),
            style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
          ),
        ],
      ),
    );
  }
}

/// الخصم الافتراضي للطلبات الجديدة (يمكن تعديله لكل طلب من السلة).
/// متاح للأدمن والكاشير.
class DiscountSettingsCard extends StatefulWidget {
  const DiscountSettingsCard({super.key});

  @override
  State<DiscountSettingsCard> createState() => _DiscountSettingsCardState();
}

class _DiscountSettingsCardState extends State<DiscountSettingsCard> {
  final _controller = TextEditingController();
  DiscountType _type = DiscountType.percent;
  Discount? _saved;
  bool _saving = false;
  String? _error;
  StreamSubscription<Discount>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = FirestoreService.instance.streamDefaultDiscount().listen((discount) {
      if (!mounted) return;
      final untouched = _saved == null || !_changed;
      setState(() => _saved = discount);
      if (untouched) {
        _type = discount.type;
        _controller.text = Formatters.percent(discount.value).replaceAll('%', '');
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Discount? get _value {
    final amount = Formatters.parseAmount(_controller.text.isEmpty ? '0' : _controller.text);
    return amount == null ? null : Discount(_type, amount);
  }

  bool get _changed => _value != null && _value != _saved;

  Future<void> _save() async {
    final value = _value;
    if (value == null) {
      setState(() => _error = tr('أدخل قيمة صحيحة', 'Enter a valid value'));
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await FirestoreService.instance.saveDefaultDiscount(value);
      if (mounted) {
        showAppSnack(context, tr('تم حفظ الخصم', 'Discount saved'), type: SnackType.success);
      }
    } catch (e) {
      if (mounted) setState(() => _error = describeError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(title: tr('الخصم', 'Discount'), icon: Icons.discount_outlined),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('default_discount_field'),
                  controller: _controller,
                  enabled: _saved != null,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  textDirection: TextDirection.ltr,
                  inputFormatters: [AmountInputFormatter()],
                  onChanged: (_) => setState(() => _error = null),
                  decoration: InputDecoration(
                    labelText: tr('الخصم الافتراضي', 'Default discount'),
                    hintText: '0',
                    suffixText: _type.label,
                    prefixIcon: const Icon(Icons.local_offer_outlined),
                    errorText: _error,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: SegmentedButton<DiscountType>(
                  showSelectedIcon: false,
                  segments: [
                    for (final type in DiscountType.values)
                      ButtonSegment(value: type, label: Text(type.label)),
                  ],
                  selected: {_type},
                  onSelectionChanged: (selection) => setState(() => _type = selection.first),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: _saving || !_changed ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(tr('حفظ الخصم', 'Save discount')),
          ),
          const SizedBox(height: 8),
          Text(
            tr(
              'يُطبق تلقائياً على كل طلب جديد، ويمكن تعديله لطلب معين بالقلم في السلة. يُحسب قبل الضريبة. اتركه 0 بدون خصم.',
              'Applied automatically to new orders; can be changed for a single order with the pencil in the cart. Calculated before tax. Keep 0 for none.',
            ),
            style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
          ),
        ],
      ),
    );
  }
}
