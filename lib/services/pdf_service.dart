import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../core/image_utils.dart';
import '../models/report_model.dart';

/// PDF Service to generate filtered reports of drug incidents.
class PdfService {
  /// Generates a PDF containing the provided list of reports and matching filters,
  /// then triggers the system print/share dialog.
  Future<void> generateAndPrintReport({
    required List<ReportModel> reports,
    String? statusFilter,
    String? priorityFilter,
    String? categoryFilter,
    String? districtFilter,
  }) async {
    final fontRegular = await fontFromAssetBundle(
      'assets/fonts/NotoSans-Regular.ttf',
    );
    final fontBold = await fontFromAssetBundle(
      'assets/fonts/NotoSans-Bold.ttf',
    );
    final fontMalayalam = await fontFromAssetBundle(
      'assets/fonts/NotoSansMalayalam-Regular.ttf',
    );
    final fontMalayalamBold = await fontFromAssetBundle(
      'assets/fonts/NotoSansMalayalam-Bold.ttf',
    );

    final theme = pw.ThemeData.withFont(
      base: fontRegular,
      bold: fontBold,
      fontFallback: [fontMalayalam, fontMalayalamBold],
    );

    final pdf = pw.Document(theme: theme);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (pw.Context context) {
          return [
            // Header
            pw.Header(
              level: 0,
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'NIZHAL - Incident Summary Report',
                    style: pw.TextStyle(
                      fontSize: 20,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text(
                    'Date: ${DateTime.now().day}/${DateTime.now().month}/${DateTime.now().year}',
                    style: const pw.TextStyle(fontSize: 10),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 10),

            // Active Filters Info
            pw.Container(
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey300),
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'Report Filters Applied:',
                    style: pw.TextStyle(
                      fontWeight: pw.FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Row(
                    children: [
                      pw.Expanded(
                        child: pw.Text(
                          'Status: ${statusFilter ?? "All"}',
                          style: const pw.TextStyle(fontSize: 9),
                        ),
                      ),
                      pw.Expanded(
                        child: pw.Text(
                          'Priority: ${priorityFilter ?? "All"}',
                          style: const pw.TextStyle(fontSize: 9),
                        ),
                      ),
                      pw.Expanded(
                        child: pw.Text(
                          'Category: ${categoryFilter ?? "All"}',
                          style: const pw.TextStyle(fontSize: 9),
                        ),
                      ),
                      pw.Expanded(
                        child: pw.Text(
                          'District: ${districtFilter ?? "All"}',
                          style: const pw.TextStyle(fontSize: 9),
                        ),
                      ),
                    ],
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    'Total Cases Found: ${reports.length}',
                    style: pw.TextStyle(
                      fontWeight: pw.FontWeight.bold,
                      fontSize: 10,
                      color: PdfColors.teal,
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 20),

            // Table of Reports
            pw.TableHelper.fromTextArray(
              headers: [
                'Report ID',
                'Category',
                'Priority',
                'District',
                'Status',
                'Date',
              ],
              data: reports
                  .map(
                    (r) => [
                      r.reportId,
                      r.category,
                      r.priority,
                      r.district ?? '—',
                      r.status,
                      '${r.createdAt.day}/${r.createdAt.month}/${r.createdAt.year}',
                    ],
                  )
                  .toList(),
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                fontSize: 10,
              ),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColors.grey200,
              ),
              cellStyle: const pw.TextStyle(fontSize: 9),
              cellAlignment: pw.Alignment.centerLeft,
            ),
          ];
        },
      ),
    );

    // Show Print / Save Document UI
    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => pdf.save(),
      name:
          'Nizhal_Incident_Report_${DateTime.now().millisecondsSinceEpoch}.pdf',
    );
  }

  Future<void> generateAndPrintSingleCaseReport(ReportModel report) async {
    final fontRegular = await fontFromAssetBundle(
      'assets/fonts/NotoSans-Regular.ttf',
    );
    final fontBold = await fontFromAssetBundle(
      'assets/fonts/NotoSans-Bold.ttf',
    );
    final fontMalayalam = await fontFromAssetBundle(
      'assets/fonts/NotoSansMalayalam-Regular.ttf',
    );
    final fontMalayalamBold = await fontFromAssetBundle(
      'assets/fonts/NotoSansMalayalam-Bold.ttf',
    );

    final theme = pw.ThemeData.withFont(
      base: fontRegular,
      bold: fontBold,
      fontFallback: [fontMalayalam, fontMalayalamBold],
    );

    final pdf = pw.Document(theme: theme);

    // Pre-load all evidence photos for inclusion in the PDF
    final List<pw.MemoryImage> pdfImages = [];
    for (final url in report.mediaUrls) {
      try {
        if (url.startsWith('data:')) {
          final bytes = ImageUtils.dataUriToBytes(url);
          pdfImages.add(pw.MemoryImage(bytes));
        } else {
          final response = await http.get(Uri.parse(url));
          if (response.statusCode == 200) {
            pdfImages.add(pw.MemoryImage(response.bodyBytes));
          }
        }
      } catch (e) {
        debugPrint('Error loading image for PDF: $e');
      }
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (pw.Context context) {
          return [
            // Header
            pw.Header(
              level: 0,
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'NIZHAL - Detailed Case Report',
                    style: pw.TextStyle(
                      fontSize: 22,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.indigo900,
                    ),
                  ),
                  pw.Text(
                    'ID: ${report.reportId}',
                    style: pw.TextStyle(
                      fontSize: 12,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.grey700,
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 15),

            // Metadata Grid
            pw.Container(
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                color: PdfColors.grey100,
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
                border: pw.Border.all(color: PdfColors.grey300),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Row(
                    children: [
                      pw.Expanded(
                        child: pw.RichText(
                          text: pw.TextSpan(
                            style: const pw.TextStyle(
                              fontSize: 10,
                              color: PdfColors.black,
                            ),
                            children: [
                              pw.TextSpan(
                                text: 'Category: ',
                                style: pw.TextStyle(
                                  fontWeight: pw.FontWeight.bold,
                                ),
                              ),
                              pw.TextSpan(
                                text: report.category
                                    .replaceAll('_', ' ')
                                    .toUpperCase(),
                              ),
                            ],
                          ),
                        ),
                      ),
                      pw.Expanded(
                        child: pw.RichText(
                          text: pw.TextSpan(
                            style: const pw.TextStyle(
                              fontSize: 10,
                              color: PdfColors.black,
                            ),
                            children: [
                              pw.TextSpan(
                                text: 'Priority: ',
                                style: pw.TextStyle(
                                  fontWeight: pw.FontWeight.bold,
                                ),
                              ),
                              pw.TextSpan(text: report.priority.toUpperCase()),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  pw.SizedBox(height: 8),
                  pw.Row(
                    children: [
                      pw.Expanded(
                        child: pw.RichText(
                          text: pw.TextSpan(
                            style: const pw.TextStyle(
                              fontSize: 10,
                              color: PdfColors.black,
                            ),
                            children: [
                              pw.TextSpan(
                                text: 'Status: ',
                                style: pw.TextStyle(
                                  fontWeight: pw.FontWeight.bold,
                                ),
                              ),
                              pw.TextSpan(text: report.status.toUpperCase()),
                            ],
                          ),
                        ),
                      ),
                      pw.Expanded(
                        child: pw.RichText(
                          text: pw.TextSpan(
                            style: const pw.TextStyle(
                              fontSize: 10,
                              color: PdfColors.black,
                            ),
                            children: [
                              pw.TextSpan(
                                text: 'Submitted: ',
                                style: pw.TextStyle(
                                  fontWeight: pw.FontWeight.bold,
                                ),
                              ),
                              pw.TextSpan(
                                text:
                                    '${report.createdAt.day}/${report.createdAt.month}/${report.createdAt.year}',
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 20),

            // Incident Description
            pw.Text(
              'Incident Description',
              style: pw.TextStyle(
                fontSize: 14,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.indigo900,
              ),
            ),
            pw.Divider(color: PdfColors.indigo900, thickness: 1),
            pw.SizedBox(height: 8),
            pw.Text(
              report.description,
              style: const pw.TextStyle(fontSize: 11, lineSpacing: 1.4),
            ),
            pw.SizedBox(height: 20),

            // Location Info
            pw.Text(
              'Location Information',
              style: pw.TextStyle(
                fontSize: 14,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.indigo900,
              ),
            ),
            pw.Divider(color: PdfColors.indigo900, thickness: 1),
            pw.SizedBox(height: 8),
            pw.RichText(
              text: pw.TextSpan(
                style: const pw.TextStyle(fontSize: 11, color: PdfColors.black),
                children: [
                  pw.TextSpan(
                    text: 'Address: ',
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                  ),
                  pw.TextSpan(text: report.locationAddress ?? '—'),
                ],
              ),
            ),
            pw.SizedBox(height: 6),
            pw.Row(
              children: [
                pw.Expanded(
                  child: pw.RichText(
                    text: pw.TextSpan(
                      style: const pw.TextStyle(
                        fontSize: 11,
                        color: PdfColors.black,
                      ),
                      children: [
                        pw.TextSpan(
                          text: 'City: ',
                          style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                        ),
                        pw.TextSpan(text: report.city ?? '—'),
                      ],
                    ),
                  ),
                ),
                pw.Expanded(
                  child: pw.RichText(
                    text: pw.TextSpan(
                      style: const pw.TextStyle(
                        fontSize: 11,
                        color: PdfColors.black,
                      ),
                      children: [
                        pw.TextSpan(
                          text: 'District: ',
                          style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                        ),
                        pw.TextSpan(text: report.district ?? '—'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 20),

            // AI Metadata Analysis (if available)
            if (report.photoAnalysis != null) ...[
              pw.Text(
                'AI Metadata Analysis',
                style: pw.TextStyle(
                  fontSize: 14,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.indigo900,
                ),
              ),
              pw.Divider(color: PdfColors.indigo900, thickness: 1),
              pw.SizedBox(height: 8),
              pw.RichText(
                text: pw.TextSpan(
                  style: const pw.TextStyle(
                    fontSize: 11,
                    color: PdfColors.black,
                  ),
                  children: [
                    pw.TextSpan(
                      text: 'AI Classification: ',
                      style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                    ),
                    pw.TextSpan(
                      text: report.photoAnalysis!['status'] ?? 'Authentic',
                      style: pw.TextStyle(
                        fontWeight: pw.FontWeight.bold,
                        color: (report.photoAnalysis!['status'] == 'Authentic'
                            ? PdfColors.green800
                            : PdfColors.red800),
                      ),
                    ),
                    pw.TextSpan(
                      text:
                          ' (Confidence: ${report.photoAnalysis!['confidence'] ?? 100}%)',
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 6),
              pw.RichText(
                text: pw.TextSpan(
                  style: const pw.TextStyle(
                    fontSize: 11,
                    color: PdfColors.black,
                  ),
                  children: [
                    pw.TextSpan(
                      text: 'Integrity Score: ',
                      style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                    ),
                    pw.TextSpan(
                      text: report.photoAnalysis!['integrityScore'] ?? 'HIGH',
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 10),
              pw.Text(
                'Detailed Findings:',
                style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 4),
              ...((report.photoAnalysis!['findings'] as List<dynamic>? ?? [])
                  .map(
                    (finding) => pw.Bullet(
                      text: finding.toString(),
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                  )),
              pw.SizedBox(height: 20),
            ],

            if (pdfImages.isNotEmpty) ...[
              pw.SizedBox(height: 15),
              pw.Text(
                'Evidence Photos',
                style: pw.TextStyle(
                  fontSize: 14,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.indigo900,
                ),
              ),
              pw.Divider(color: PdfColors.indigo900, thickness: 1),
              pw.SizedBox(height: 8),
              pw.Wrap(
                spacing: 10,
                runSpacing: 10,
                children: pdfImages.map((img) {
                  return pw.Container(
                    width: 150,
                    height: 150,
                    decoration: pw.BoxDecoration(
                      border: pw.Border.all(color: PdfColors.grey300),
                      borderRadius: const pw.BorderRadius.all(
                        pw.Radius.circular(6),
                      ),
                    ),
                    child: pw.ClipRRect(
                      horizontalRadius: 6,
                      verticalRadius: 6,
                      child: pw.Image(img, fit: pw.BoxFit.cover),
                    ),
                  );
                }).toList(),
              ),
              pw.SizedBox(height: 15),
            ],

            // Footnote
            pw.Align(
              alignment: pw.Alignment.center,
              child: pw.Text(
                'Nizhal System generated report. Confirmed secure and anonymous.',
                style: pw.TextStyle(
                  fontSize: 8,
                  color: PdfColors.grey500,
                  fontStyle: pw.FontStyle.italic,
                ),
              ),
            ),
          ];
        },
      ),
    );

    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => pdf.save(),
      name: 'Nizhal_Case_Report_${report.reportId}.pdf',
    );
  }
}
