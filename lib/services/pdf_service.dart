import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:path_provider/path_provider.dart';
import '../models/bug_model.dart';
import '../models/project_model.dart';

/// PDF Generation Service with Ladybug Red Styling and Light Printable Background
class PdfService {
  /// Generate Bug Report PDF file saved to Downloads/BugsDay/
  static Future<File> generatePdf({
    required ProjectModel project,
    required List<BugModel> bugs,
  }) async {
    final pdf = pw.Document();

    final now = DateTime.now();
    final dateFormat = DateFormat('yyyyMMdd_HHmm');
    final formattedDate = DateFormat('MMM d, yyyy - hh:mm a').format(now);

    // Sanitize project name for filename
    final safeProjectName = project.name.replaceAll(RegExp(r'\s+'), '_');
    final fileName = 'BugsDay_${safeProjectName}_${dateFormat.format(now)}.pdf';

    debugPrint('[BugsDayCapture] Generating PDF: $fileName for ${bugs.length} bugs');

    // Build PDF Pages with light background for optimal printing
    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        header: (pw.Context context) {
          return pw.Container(
            alignment: pw.Alignment.centerRight,
            margin: const pw.EdgeInsets.only(bottom: 20),
            child: pw.Text(
              'BugsDay Bug Report',
              style: pw.TextStyle(
                fontSize: 10,
                color: PdfColors.grey700,
              ),
            ),
          );
        },
        footer: (pw.Context context) {
          return pw.Container(
            alignment: pw.Alignment.centerRight,
            margin: const pw.EdgeInsets.only(top: 20),
            child: pw.Text(
              'Page ${context.pageNumber} of ${context.pagesCount}',
              style: pw.TextStyle(
                fontSize: 10,
                color: PdfColors.grey700,
              ),
            ),
          );
        },
        build: (pw.Context context) {
          return [
            // Cover Header Block with Ladybug Red Accent
            pw.Container(
              padding: const pw.EdgeInsets.all(16),
              decoration: pw.BoxDecoration(
                color: PdfColor.fromHex('#FAF7EE'),
                borderRadius: pw.BorderRadius.circular(8),
                border: pw.Border.all(color: PdfColor.fromHex('#E5392B'), width: 1.5),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'BugsDay 🐞',
                    style: pw.TextStyle(
                      fontSize: 24,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColor.fromHex('#E5392B'),
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    'Project: ${project.name}',
                    style: pw.TextStyle(
                      fontSize: 18,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColor.fromHex('#2E312D'),
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text(
                        'Generated: $formattedDate',
                        style: pw.TextStyle(fontSize: 11, color: PdfColors.grey700),
                      ),
                      pw.Container(
                        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: pw.BoxDecoration(
                          color: PdfColor.fromHex('#E5392B'),
                          borderRadius: pw.BorderRadius.circular(12),
                        ),
                        child: pw.Text(
                          'Total Bugs: ${bugs.length}',
                          style: pw.TextStyle(
                            fontSize: 10,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 20),

            // Bug Blocks
            ...bugs.map((bug) {
              final bugImageFile = File(bug.localImagePath);
              final hasImage = bugImageFile.existsSync();
              final imageMemory = hasImage ? bugImageFile.readAsBytesSync() : null;
              final bugTime = DateFormat('MMM d, yyyy - hh:mm a').format(bug.createdAt);

              return pw.Container(
                margin: const pw.EdgeInsets.only(bottom: 24),
                padding: const pw.EdgeInsets.all(12),
                decoration: pw.BoxDecoration(
                  color: PdfColor.fromHex('#FFFFFF'),
                  border: pw.Border.all(color: PdfColors.grey300),
                  borderRadius: pw.BorderRadius.circular(8),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    // Bug Header Line with Red Accent
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text(
                          'Bug #${bug.seq.toString().padLeft(2, '0')}',
                          style: pw.TextStyle(
                            fontSize: 14,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColor.fromHex('#E5392B'),
                          ),
                        ),
                        pw.Text(
                          bugTime,
                          style: pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
                        ),
                      ],
                    ),
                    pw.SizedBox(height: 10),

                    // Bug Marked Image
                    if (imageMemory != null)
                      pw.Container(
                        width: double.infinity,
                        height: 260,
                        alignment: pw.Alignment.center,
                        child: pw.Image(
                          pw.MemoryImage(imageMemory),
                          fit: pw.BoxFit.contain,
                        ),
                      ),
                    pw.SizedBox(height: 10),

                    // Description
                    pw.Text(
                      'Description:',
                      style: pw.TextStyle(
                        fontSize: 11,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColor.fromHex('#2E312D'),
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text(
                      bug.description,
                      style: pw.TextStyle(fontSize: 10, color: PdfColor.fromHex('#2E312D')),
                    ),
                  ],
                ),
              );
            }),
          ];
        },
      ),
    );

    // Save Location: Downloads/BugsDay folder
    Directory? downloadsDir;
    if (Platform.isAndroid) {
      downloadsDir = Directory('/storage/emulated/0/Download/BugsDay');
      if (!downloadsDir.existsSync()) {
        downloadsDir.createSync(recursive: true);
      }
    } else {
      final appDir = await getApplicationDocumentsDirectory();
      downloadsDir = Directory('${appDir.path}/BugsDay')..createSync(recursive: true);
    }

    final pdfFile = File('${downloadsDir.path}/$fileName');
    await pdfFile.writeAsBytes(await pdf.save());

    debugPrint('[BugsDayCapture] PDF successfully created: ${pdfFile.path}, size: ${pdfFile.lengthSync()} bytes');
    return pdfFile;
  }
}
