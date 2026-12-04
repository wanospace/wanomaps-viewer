/// Print options: title, paper size and orientation.
library;

import 'package:flutter/material.dart';

import '../app/i18n.dart';
import 'print_geometry.dart';

class PrintOptions {
  const PrintOptions({required this.title, required this.paper, required this.landscape, this.utmGrid = false});
  final String title;
  final Paper paper;
  final bool landscape;
  final bool utmGrid;
}

Future<PrintOptions?> showPrintOptions(BuildContext context, {required String defaultTitle, bool utmGrid = false}) =>
    showModalBottomSheet<PrintOptions>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _PrintOptionsSheet(defaultTitle: defaultTitle, utmGrid: utmGrid),
    );

class _PrintOptionsSheet extends StatefulWidget {
  const _PrintOptionsSheet({required this.defaultTitle, required this.utmGrid});
  final String defaultTitle;
  final bool utmGrid;

  @override
  State<_PrintOptionsSheet> createState() => _PrintOptionsSheetState();
}

class _PrintOptionsSheetState extends State<_PrintOptionsSheet> {
  late final _title = TextEditingController(text: widget.defaultTitle);
  Paper _paper = Paper.a4;
  bool _landscape = true;
  late bool _utm = widget.utmGrid;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('Print map (PDF)'), style: t.titleLarge),
          const SizedBox(height: 4),
          Text(tr('The area you see now, with grid, scale, north arrow, legend and date of issue. '
              'Coordinates are embedded (GeoPDF), so GIS and map apps can place it.'),
              style: t.bodySmall?.copyWith(color: muted)),
          const SizedBox(height: 14),
          TextField(
            controller: _title,
            maxLength: 80,
            decoration: InputDecoration(labelText: tr('Map title'), border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 6),
          Text(tr('Paper'), style: t.labelLarge),
          const SizedBox(height: 6),
          SegmentedButton<Paper>(
            segments: const [
              ButtonSegment(value: Paper.a4, label: Text('A4')),
              ButtonSegment(value: Paper.a3, label: Text('A3')),
            ],
            selected: {_paper},
            onSelectionChanged: (v) => setState(() => _paper = v.first),
          ),
          const SizedBox(height: 12),
          Text(tr('Orientation'), style: t.labelLarge),
          const SizedBox(height: 6),
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: true, icon: const Icon(Icons.crop_landscape), label: Text(tr('Landscape'))),
              ButtonSegment(value: false, icon: const Icon(Icons.crop_portrait), label: Text(tr('Portrait'))),
            ],
            selected: {_landscape},
            onSelectionChanged: (v) => setState(() => _landscape = v.first),
          ),
          const SizedBox(height: 12),
          Text(tr('Grid'), style: t.labelLarge),
          const SizedBox(height: 6),
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: false, label: Text(tr('Degrees'))),
              const ButtonSegment(value: true, label: Text('UTM')),
            ],
            selected: {_utm},
            onSelectionChanged: (v) => setState(() => _utm = v.first),
          ),
          const SizedBox(height: 10),
          Text(tr('The map turns north-up for printing. It needs a connection for online basemaps and layers.'),
              style: t.bodySmall?.copyWith(color: muted)),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: Text(tr('Create PDF')),
              onPressed: () => Navigator.pop(
                context,
                PrintOptions(title: _title.text.trim().isEmpty ? widget.defaultTitle : _title.text.trim(), paper: _paper, landscape: _landscape, utmGrid: _utm),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
