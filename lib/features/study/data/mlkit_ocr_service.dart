import 'dart:io';
import 'dart:ui' as ui;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

/// On-device Google ML Kit OCR service for extracting text from
/// images and scanned PDF pages.
class OcrWordBox {
  const OcrWordBox(this.text, this.bounds);
  final String text;
  final ui.Rect bounds;
}

class OcrPageResult {
  const OcrPageResult(this.text, this.words, {this.imageSize});
  final String text;
  final List<OcrWordBox> words;
  final ui.Size? imageSize;
}

class MlkitOcrService {
  MlkitOcrService._();
  static final MlkitOcrService instance = MlkitOcrService._();

  final TextRecognizer _recognizer = TextRecognizer(
    script: TextRecognitionScript.latin,
  );

  /// Extracts text from a single image file path.
  Future<String> extractTextFromImage(String imagePath) async {
    return (await extractPageFromImage(imagePath)).text;
  }

  Future<OcrPageResult> extractPageFromImage(String imagePath) async {
    final inputImage = InputImage.fromFilePath(imagePath);
    final recognized = await _recognizer.processImage(inputImage);
    return OcrPageResult(recognized.text.trim(), [
      for (final block in recognized.blocks)
        for (final line in block.lines)
          for (final element in line.elements)
            OcrWordBox(element.text, element.boundingBox),
    ]);
  }

  /// Extracts text from multiple images in order, returning one entry per image.
  Future<List<String>> extractTextFromImages(List<String> imagePaths) async {
    final results = <String>[];
    for (final path in imagePaths) {
      results.add(await extractTextFromImage(path));
    }
    return results;
  }

  /// Renders a specific 1-based [pageNumber] of a scanned PDF at [pdfPath]
  /// into a high-resolution image and runs Google ML Kit OCR on it.
  Future<String> extractTextFromPdfPage({
    required String pdfPath,
    required int pageNumber,
  }) async => (await extractPageFromPdfPage(
    pdfPath: pdfPath,
    pageNumber: pageNumber,
  )).text;

  Future<OcrPageResult> extractPageFromPdfPage({
    required String pdfPath,
    required int pageNumber,
  }) async {
    final document = await PdfDocument.openFile(pdfPath);
    try {
      if (document.pages.isEmpty) return const OcrPageResult('', []);
      final safePage = pageNumber.clamp(1, document.pages.length);
      final page = document.pages[safePage - 1];

      // Render at ~2x resolution for crisp OCR accuracy
      final targetWidth = (page.width * 2.0).round().clamp(800, 2400);
      final targetHeight = (page.height * 2.0).round().clamp(800, 3400);

      final pdfImage = await page.render(
        fullWidth: targetWidth.toDouble(),
        fullHeight: targetHeight.toDouble(),
      );
      if (pdfImage == null) return const OcrPageResult('', []);

      final uiImage = await pdfImage.createImage();
      pdfImage.dispose();

      final imageSize = ui.Size(
        uiImage.width.toDouble(),
        uiImage.height.toDouble(),
      );
      final byteData = await uiImage.toByteData(format: ui.ImageByteFormat.png);
      uiImage.dispose();
      if (byteData == null) return const OcrPageResult('', []);

      final tempDir = await getTemporaryDirectory();
      final tempFile = File(
        '${tempDir.path}/ocr_pdf_p${safePage}_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await tempFile.writeAsBytes(byteData.buffer.asUint8List(), flush: true);

      try {
        final result = await extractPageFromImage(tempFile.path);
        return OcrPageResult(result.text, result.words, imageSize: imageSize);
      } finally {
        if (await tempFile.exists()) {
          await tempFile.delete().catchError((_) => tempFile);
        }
      }
    } finally {
      await document.dispose();
    }
  }

  Future<void> dispose() async {
    await _recognizer.close();
  }
}
