import 'package:flutter/material.dart';
import 'package:pdfx/pdfx.dart';

/// Light in-app PDF reader (platform renderer: Android PdfRenderer / iOS PDFKit — no bundled engine).
class PdfReaderScreen extends StatefulWidget {
  const PdfReaderScreen({super.key, required this.path, required this.title});
  final String path, title;

  static Future<void> open(BuildContext context, String path, String title) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PdfReaderScreen(path: path, title: title)));

  @override
  State<PdfReaderScreen> createState() => _PdfReaderScreenState();
}

class _PdfReaderScreenState extends State<PdfReaderScreen> {
  late final PdfControllerPinch controller = PdfControllerPinch(document: PdfDocument.openFile(widget.path));

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            PdfPageNumber(
              controller: controller,
              builder: (_, state, page, pages) => Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(state == PdfLoadingState.success ? '$page / ${pages ?? '?'}' : ''),
                ),
              ),
            ),
          ],
        ),
        body: PdfViewPinch(
          controller: controller,
          builders: PdfViewPinchBuilders<DefaultBuilderOptions>(
            options: const DefaultBuilderOptions(),
            errorBuilder: (_, error) => Center(
              child: Padding(padding: const EdgeInsets.all(24), child: Text('This PDF cannot be shown: $error')),
            ),
          ),
        ),
      );
}
