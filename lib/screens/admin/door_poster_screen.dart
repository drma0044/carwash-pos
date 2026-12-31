import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../../core/app_constants.dart';
import '../../core/app_settings.dart';
import '../../core/app_theme.dart';
import '../../services/door_poster_pdf.dart';
import '../../widgets/common_widgets.dart';

/// اختيار الفرع ومعاينة ملصق الباب قبل طباعته.
class DoorPosterScreen extends StatefulWidget {
  const DoorPosterScreen({super.key});

  @override
  State<DoorPosterScreen> createState() => _DoorPosterScreenState();
}

class _DoorPosterScreenState extends State<DoorPosterScreen> {
  late Branch _branch = Branch.tryParse(AppSettings.instance.branchId) ?? Branch.values.first;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('ملصق باب المغسلة', 'Door poster'))),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: MaxWidth(
              maxWidth: 760,
              child: DropdownButtonFormField<Branch>(
                key: const ValueKey('poster_branch'),
                initialValue: _branch,
                isExpanded: true,
                decoration: InputDecoration(labelText: tr('الفرع', 'Branch')),
                items: [
                  for (final branch in Branch.values)
                    DropdownMenuItem(
                      value: branch,
                      child: Text(
                        '${branch.name} - ${branch.activity}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (branch) => setState(() => _branch = branch ?? _branch),
              ),
            ),
          ),
          Expanded(
            child: PdfPreview(
              key: ValueKey(_branch.id),
              build: (_) => DoorPosterPdf.generate(_branch),
              initialPageFormat: PdfPageFormat.a4,
              pdfFileName: 'carwash-door-${_branch.id}.pdf',
              canChangePageFormat: false,
              canChangeOrientation: false,
              canDebug: false,
              scrollViewDecoration: BoxDecoration(color: AppColors.surface),
            ),
          ),
        ],
      ),
    ),
  );
}
