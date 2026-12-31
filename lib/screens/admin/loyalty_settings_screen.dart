import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import '../../core/app_exception.dart';
import '../../core/app_settings.dart';
import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../models/vip_customer_model.dart';
import '../../services/loyalty_service.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/pull_to_refresh.dart';
import '../../widgets/dialogs.dart';
import 'door_poster_screen.dart';

/// إعدادات الولاء: باركود الباب، المدة بين المسحات، مواقع الفروع، ومفتاح WalletWallet.
class LoyaltySettingsScreen extends StatefulWidget {
  const LoyaltySettingsScreen({super.key});

  @override
  State<LoyaltySettingsScreen> createState() => _LoyaltySettingsScreenState();
}

class _LoyaltySettingsScreenState extends State<LoyaltySettingsScreen> {
  final _cooldown = TextEditingController();
  final _apiKey = TextEditingController();
  final _coordinates = {for (final b in Branch.values) b.id: TextEditingController()};
  final _texts = {for (final b in Branch.values) b.id: TextEditingController()};

  LoyaltySettings? _settings;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_cooldown, _apiKey, ..._coordinates.values, ..._texts.values]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(LoyaltySettings settings) {
    _settings = settings;
    _cooldown.text = '${settings.cooldownMinutes}';
    _apiKey.clear();
    for (final entry in settings.locations.entries) {
      _coordinates[entry.key]?.text = '${entry.value.latitude}, ${entry.value.longitude}';
      _texts[entry.key]?.text = entry.value.text;
    }
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final settings = await LoyaltyService.instance.getSettings();
      if (mounted) setState(() => _fill(settings));
    } catch (e) {
      if (mounted) setState(() => _error = describeError(e));
    }
  }

  bool get _edited {
    final saved = _settings;
    if (saved == null) return false;
    return _apiKey.text.isNotEmpty ||
        _cooldown.text != '${saved.cooldownMinutes}' ||
        saved.locations.entries.any(
          (e) =>
              _coordinates[e.key]?.text != '${e.value.latitude}, ${e.value.longitude}' ||
              _texts[e.key]?.text != e.value.text,
        );
  }

  Future<void> _refresh() async {
    if (_edited) {
      final discard = await confirmDialog(
        context,
        title: tr('تعديلات غير محفوظة', 'Unsaved changes'),
        message: tr(
          'التحديث يستبدل ما كتبته بالإعدادات المحفوظة. هل تريد المتابعة؟',
          'Refreshing replaces what you typed with the saved settings. Continue?',
        ),
        confirmText: tr('تحديث', 'Refresh'),
      );
      if (!discard) return;
    }
    final settings = await LoyaltyService.instance.getSettings();
    if (mounted) setState(() => _fill(settings));
  }

  /// يقبل الصيغة المنسوخة من خرائط Google: `23.5880000, 58.3829000`
  LoyaltyLocation _readLocation(Branch branch) {
    final parts = Formatters.normalizeDigits(
      _coordinates[branch.id]!.text,
    ).split(RegExp(r'[,،\s]+')).where((p) => p.isNotEmpty).map(double.tryParse).toList();
    if (parts.length != 2 || parts.contains(null)) {
      throw AppException(
        tr(
          'إحداثيات ${branch.nameAr} غير صحيحة. انسخها من خرائط Google مثل: 23.5880, 58.3829',
          'Invalid coordinates for ${branch.nameEn}. Copy them from Google Maps, e.g. 23.5880, 58.3829',
        ),
      );
    }
    return LoyaltyLocation(
      latitude: parts[0]!,
      longitude: parts[1]!,
      text: _texts[branch.id]!.text.trim(),
    );
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final saved = await LoyaltyService.instance.saveSettings(
        LoyaltySettings(
          cooldownMinutes: int.tryParse(Formatters.normalizeDigits(_cooldown.text.trim())) ?? 0,
          locations: {for (final b in Branch.values) b.id: _readLocation(b)},
        ),
        apiKey: _apiKey.text,
      );
      if (!mounted) return;
      setState(() => _fill(saved));
      showAppSnack(
        context,
        tr('تم حفظ إعدادات الولاء', 'Loyalty settings saved'),
        type: SnackType.success,
      );
    } catch (e) {
      if (mounted) showAppSnack(context, describeError(e), type: SnackType.error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _openPoster() =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DoorPosterScreen()));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('إعدادات الولاء', 'Loyalty settings'))),
      body: SafeArea(
        child: _error != null
            ? ErrorState(message: _error!, onRetry: _load)
            : _settings == null
            ? const LoadingView()
            : _form(),
      ),
    );
  }

  Widget _form() => PullToRefresh(
    onRefresh: _refresh,
    child: ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        MaxWidth(
          maxWidth: 760,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SectionHeader(
                      title: tr('باركود باب المغسلة', 'Door QR code'),
                      icon: Icons.qr_code_2_rounded,
                    ),
                    Text(
                      tr(
                        'ملصق A4 لكل فرع. يمسحه العميل ويحصل على بطاقة ذلك الفرع.',
                        'One A4 poster per branch. Customers scan it to get that branch card.',
                      ),
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _openPoster,
                      icon: const Icon(Icons.print_outlined),
                      label: Text(tr('اختيار الفرع والطباعة', 'Choose branch and print')),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              SectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SectionHeader(
                      title: tr('المدة بين المسحات', 'Time between scans'),
                      icon: Icons.timer_outlined,
                    ),
                    TextField(
                      controller: _cooldown,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: tr('بالدقائق', 'Minutes'),
                        helperText: tr(
                          'لا يحصل العميل على نجمة جديدة قبل مرورها.',
                          'A customer cannot get another star before it passes.',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              SectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SectionHeader(
                      title: tr('مواقع الفروع وإشعار القرب', 'Branch locations'),
                      icon: Icons.place_outlined,
                    ),
                    for (final branch in Branch.values) ...[
                      const SizedBox(height: 6),
                      Text(branch.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(
                        branch.activity,
                        style: TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _coordinates[branch.id],
                        textDirection: TextDirection.ltr,
                        decoration: InputDecoration(labelText: tr('الإحداثيات', 'Coordinates')),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _texts[branch.id],
                        maxLength: 128,
                        decoration: InputDecoration(
                          labelText: tr('النص عند الاقتراب', 'Text shown nearby'),
                          counterText: '',
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    Text(
                      tr(
                        'تصل التغييرات لكل بطاقة مع نجمتها التالية.',
                        'Changes reach each card with its next star.',
                      ),
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              SectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SectionHeader(
                      title: tr('مفتاح WalletWallet', 'WalletWallet API key'),
                      icon: Icons.key_outlined,
                    ),
                    TextField(
                      controller: _apiKey,
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(
                        labelText: tr('مفتاح جديد (اختياري)', 'New key (optional)'),
                        helperText: tr(
                          'المفتاح الحالي ينتهي بـ ${_settings!.apiKeyLast4}. اتركه فارغاً للإبقاء عليه.',
                          'The current key ends with ${_settings!.apiKeyLast4}. Leave empty to keep it.',
                        ),
                        helperMaxLines: 2,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(
                  _saving ? tr('جاري الحفظ...', 'Saving...') : tr('حفظ الإعدادات', 'Save settings'),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
