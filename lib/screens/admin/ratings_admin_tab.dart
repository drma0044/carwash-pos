import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import '../../core/app_exception.dart';
import '../../core/app_settings.dart';
import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/phone_utils.dart';
import '../../models/rating_model.dart';
import '../../services/firestore_service.dart';
import '../../services/whatsapp_sender.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/pull_to_refresh.dart';
import '../../widgets/dialogs.dart';

enum _StarFilter { all, five, complaints, withComments }

/// القسم: التقييمات ⭐ — إحصائيات رضا العملاء وقائمة التقييمات من صفحة الويب.
class RatingsAdminTab extends StatefulWidget {
  const RatingsAdminTab({super.key});

  @override
  State<RatingsAdminTab> createState() => _RatingsAdminTabState();
}

class _RatingsAdminTabState extends State<RatingsAdminTab> {
  late Stream<List<RatingModel>> _stream = FirestoreService.instance.streamRatings();

  /// null = كل الفروع.
  String? _branch;
  _StarFilter _filter = _StarFilter.all;

  List<RatingModel> _applyFilters(List<RatingModel> ratings) {
    return ratings.where((r) {
      if (_branch != null && r.branchId != _branch) return false;
      return switch (_filter) {
        _StarFilter.all => true,
        _StarFilter.five => r.stars == 5,
        _StarFilter.complaints => r.stars < 3,
        _StarFilter.withComments => r.hasComment,
      };
    }).toList();
  }

  Future<void> _reply(RatingModel rating) async {
    if (rating.phone.isEmpty) {
      showAppSnack(
        context,
        tr('لا يوجد رقم هاتف لهذا التقييم', 'This rating has no phone number'),
        type: SnackType.error,
      );
      return;
    }
    final result = await WhatsAppSender.instance.openChat(
      phone: rating.phone,
      text: rating.stars >= 4
          ? 'شكراً جزيلاً لتقييمكم الرائع ⭐ نسعد بخدمتكم دائماً في ${BusinessInfo.nameEn} 🚗✨'
          : 'نعتذر عن أي تقصير، ونشكركم على ملاحظتكم القيّمة. نود معرفة المزيد لنخدمكم بشكل أفضل 🙏',
    );
    if (!result.success && mounted) {
      showAppSnack(context, result.error ?? '', type: SnackType.error);
    }
  }

  Future<void> _delete(RatingModel rating) async {
    final confirmed = await confirmDialog(
      context,
      title: tr('حذف التقييم', 'Delete rating'),
      message: tr(
        'هل تريد حذف تقييم السيارة (${rating.carNumbers}) نهائياً؟',
        'Delete the rating for car (${rating.carNumbers}) permanently?',
      ),
      confirmText: tr('حذف', 'Delete'),
      destructive: true,
    );
    if (!confirmed) return;
    try {
      await FirestoreService.instance.deleteRating(rating.id);
      if (mounted) {
        showAppSnack(context, tr('تم حذف التقييم', 'Rating deleted'), type: SnackType.success);
      }
    } catch (e) {
      if (mounted) showAppSnack(context, describeError(e), type: SnackType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<RatingModel>>(
      stream: _stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return ErrorState(
            message: describeError(snapshot.error!),
            onRetry: () => setState(() => _stream = FirestoreService.instance.streamRatings()),
          );
        }
        if (!snapshot.hasData) return const LoadingView();

        final all = snapshot.data!;
        // الإحصائيات حسب الفرع المختار (بدون فلتر النجوم)
        final scoped = _branch == null ? all : all.where((r) => r.branchId == _branch).toList();
        final visible = _applyFilters(all);
        final average = scoped.isEmpty
            ? 0.0
            : scoped.fold<int>(0, (sum, r) => sum + r.stars) / scoped.length;
        final withComments = scoped.where((r) => r.hasComment).length;
        final counts = {for (var s = 1; s <= 5; s++) s: scoped.where((r) => r.stars == s).length};

        return PullToRefresh(
          onRefresh: FirestoreService.instance.refreshRatings,
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: MaxWidth(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _SummaryCard(average: average, total: scoped.length, counts: counts),
                        const SizedBox(height: 12),
                        StatGrid(
                          children: [
                            StatCard(
                              label: tr('عدد المقيّمين', 'Ratings'),
                              value: '${scoped.length}',
                              icon: Icons.people_alt_outlined,
                              color: AppColors.info,
                            ),
                            StatCard(
                              label: tr('بها ملاحظات', 'With comments'),
                              value: '$withComments',
                              icon: Icons.comment_outlined,
                              color: AppColors.emerald,
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        DropdownButtonFormField<String?>(
                          key: const ValueKey('ratings_branch_filter'),
                          initialValue: _branch,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: tr('الفرع', 'Branch'),
                            prefixIcon: const Icon(Icons.storefront_outlined),
                            isDense: true,
                          ),
                          items: [
                            DropdownMenuItem<String?>(value: null, child: Text(tr('الكل', 'All'))),
                            for (final branch in Branch.values)
                              DropdownMenuItem<String?>(
                                value: branch.id,
                                child: Text(
                                  '${branch.name} - ${branch.activity}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (value) => setState(() => _branch = value),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final (filter, label) in [
                              (_StarFilter.all, tr('الكل', 'All')),
                              (_StarFilter.five, tr('5 نجوم', '5 stars')),
                              (
                                _StarFilter.complaints,
                                tr('أقل من 3 نجوم - شكاوى', 'Below 3 - complaints'),
                              ),
                              (
                                _StarFilter.withComments,
                                tr('بها ملاحظات فقط', 'With comments only'),
                              ),
                            ])
                              ChoiceChip(
                                label: Text(label),
                                selected: _filter == filter,
                                onSelected: (_) => setState(() => _filter = filter),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (visible.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: Icons.star_outline_rounded,
                    message: all.isEmpty
                        ? tr(
                            'لا توجد تقييمات بعد. تصل التقييمات من رابط رسالة الشكر عند إغلاق الطلب.',
                            'No ratings yet. Ratings arrive from the thank-you message link when orders are closed.',
                          )
                        : tr('لا توجد تقييمات مطابقة للفلتر', 'No ratings match the filter'),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                  sliver: SliverList.separated(
                    itemCount: visible.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) => MaxWidth(
                      child: _RatingCard(
                        rating: visible[index],
                        onReply: () => _reply(visible[index]),
                        onDelete: () => _delete(visible[index]),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Stars extends StatelessWidget {
  const _Stars({required this.value, this.size = 18});

  final double value;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 1; i <= 5; i++)
            Icon(
              value >= i
                  ? Icons.star_rounded
                  : value >= i - 0.5
                  ? Icons.star_half_rounded
                  : Icons.star_outline_rounded,
              size: size,
              color: AppColors.gold,
            ),
        ],
      ),
    );
  }
}

/// متوسط التقييم + توزيع النجوم.
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.average, required this.total, required this.counts});

  final double average;
  final int total;
  final Map<int, int> counts;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Column(
            children: [
              LtrText(
                average.toStringAsFixed(1),
                style: TextStyle(fontSize: 42, fontWeight: FontWeight.w800, color: AppColors.gold),
              ),
              _Stars(value: average, size: 20),
              const SizedBox(height: 4),
              Text(
                tr('من 5.0', 'out of 5.0'),
                style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
              ),
            ],
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              children: [
                for (var s = 5; s >= 1; s--)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 28,
                          child: Text(
                            '$s★',
                            textDirection: TextDirection.ltr,
                            style: TextStyle(color: AppColors.gold, fontWeight: FontWeight.w700),
                          ),
                        ),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: total == 0 ? 0 : (counts[s] ?? 0) / total,
                              minHeight: 8,
                              backgroundColor: AppColors.surfaceHighest,
                              color: s >= 4
                                  ? AppColors.emerald
                                  : s == 3
                                  ? AppColors.gold
                                  : AppColors.danger,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 34,
                          child: Text(
                            '${counts[s] ?? 0}',
                            textAlign: TextAlign.end,
                            style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RatingCard extends StatelessWidget {
  const _RatingCard({required this.rating, required this.onReply, required this.onDelete});

  final RatingModel rating;
  final VoidCallback onReply;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final complaint = rating.stars < 3;
    final branch = Branch.tryParse(rating.branchId);
    return Card(
      shape: complaint
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: AppColors.danger.withValues(alpha: 0.5)),
            )
          : null,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 6, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                _Stars(value: rating.stars.toDouble(), size: 22),
                const Spacer(),
                IconButton.filledTonal(
                  tooltip: tr('الرد عبر واتساب', 'Reply on WhatsApp'),
                  onPressed: onReply,
                  icon: Icon(Icons.chat, color: AppColors.emerald),
                ),
                IconButton(
                  tooltip: tr('حذف', 'Delete'),
                  onPressed: onDelete,
                  icon: Icon(Icons.delete_outline, color: AppColors.danger),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                IconText(icon: Icons.directions_car, text: rating.carNumbers),
                if (rating.phone.isNotEmpty)
                  IconText(
                    icon: Icons.phone_iphone,
                    text: PhoneUtils.display(rating.phone),
                    ltr: true,
                  ),
                IconText(icon: Icons.storefront_outlined, text: branch?.name ?? rating.branchId),
                if (rating.employeeName.isNotEmpty)
                  IconText(icon: Icons.person_outline, text: rating.employeeName),
              ],
            ),
            if (rating.tags.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final tag in rating.tags) Pill(text: tag, color: AppColors.emerald),
                ],
              ),
            ],
            if (rating.hasComment) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsetsDirectional.only(end: 8),
                decoration: BoxDecoration(
                  color: (complaint ? AppColors.danger : AppColors.gold).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(rating.comment, style: const TextStyle(fontSize: 15, height: 1.6)),
              ),
            ],
            if (rating.createdAt != null) ...[
              const SizedBox(height: 8),
              LtrText(
                Formatters.dateTime(rating.createdAt!),
                style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
