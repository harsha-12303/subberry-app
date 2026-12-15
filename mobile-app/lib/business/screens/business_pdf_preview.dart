import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdfx/pdfx.dart';

class BusinessPdfPreview extends StatefulWidget {
  const BusinessPdfPreview({
    super.key,
    required this.title,
    required this.bytes,
  });

  final String title;
  final Uint8List bytes;

  @override
  State<BusinessPdfPreview> createState() => _BusinessPdfPreviewState();
}

class _BusinessPdfPreviewState extends State<BusinessPdfPreview> {
  late final _controller = PdfControllerPinch(
    document: PdfDocument.openData(widget.bytes),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: SafeArea(
      child: PdfViewPinch(
        controller: _controller,
        scrollDirection: Axis.vertical,
        builders: PdfViewPinchBuilders<DefaultBuilderOptions>(
          options: const DefaultBuilderOptions(),
          documentLoaderBuilder: (_) =>
              const Center(child: CircularProgressIndicator()),
          errorBuilder: (_, _) =>
              const Center(child: Text('Could not display this PDF.')),
        ),
      ),
    ),
  );
}
