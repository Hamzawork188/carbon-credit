import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/constants/app_constants.dart';
import '../../core/utils/formatters.dart';
import '../../data/local/app_database.dart';
import '../../domain/models/carbon_calculation.dart';
import '../../domain/models/tree_summary.dart';

/// Generates PDF, Excel (SpreadsheetML .xls), and CSV reports for Houses,
/// Societies, Marketplace Invoices, and Carbon Inventory.
class ReportService {
  const ReportService();

  Future<Uint8List> buildSocietyPdf(
    SocietySummary society, {
    CarbonParameters parameters = const CarbonParameters(),
  }) async {
    final doc = pw.Document();
    final now = DateTime.now();

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (context) => [
          pw.Header(
            level: 0,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'Housing Society Carbon Report - ${society.name}',
                  style: pw.TextStyle(
                    fontSize: 20,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  '${society.city}, ${society.country} | Generated ${AppFormatters.dateTime(now)}',
                  style: const pw.TextStyle(fontSize: 10),
                ),
              ],
            ),
          ),
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.amber700),
              color: PdfColors.amber50,
            ),
            child: pw.Text(
              'DISCLAIMER: ${AppConstants.estimatedCreditLabel}. '
              'Officially tradeable carbon credits require an accredited registry (e.g. Verra VCS / Gold Standard), '
              'baseline/additionality, permanence, and independent third-party verification.',
              style: const pw.TextStyle(fontSize: 9),
            ),
          ),
          pw.SizedBox(height: 12),
          pw.Text(
            'Society Carbon, Emissions & Inventory Totals',
            style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headers: ['Metric', 'Value', 'Notes'],
            data: [
              ['Houses Recorded', '${society.houseCount}', ''],
              [
                'Alive Trees (Public / Private)',
                '${society.aliveTreeCount} (${society.publicTreeCount} / ${society.privateTreeCount})',
                'Excludes dead/removed',
              ],
              [
                'Carbon Stock (tCO2e)',
                AppFormatters.tonnes(society.stockCo2eTonnes),
                '${society.stockRangeTonnes.min.toStringAsFixed(3)} - ${society.stockRangeTonnes.max.toStringAsFixed(3)} tCO2e',
              ],
              [
                'Annual Capture (Flux)',
                '${AppFormatters.tonnes(society.annualCaptureTonnes)}/yr',
                society.hasModelledFlux
                    ? 'Includes modelled growth fallback'
                    : 'Measured growth',
              ],
              [
                'Recorded Society Emissions',
                AppFormatters.tonnes(society.annualEmissionsTonnes),
                'Operational GHG balance',
              ],
              [
                'Net Emissions Footprint',
                '${society.netEmissionsTonnes.toStringAsFixed(3)} tCO2e',
                society.netEmissionsTonnes < 0 ? 'Net carbon sink' : 'Net emitter',
              ],
              [
                'Estimated Credits (after ${society.creditEstimate.bufferPercent.toStringAsFixed(0)}% buffer)',
                society.creditEstimate.estimatedCredits.toStringAsFixed(3),
                AppConstants.estimatedCreditLabel,
              ],
            ],
          ),
          pw.SizedBox(height: 14),
          pw.Text(
            'House Breakdown',
            style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headers: [
              'House',
              'Owner',
              'Alive Trees',
              'Stock (kg CO2e)',
              'Annual Flux (kg/yr)'
            ],
            data: society.topHouses
                .map(
                  (h) => [
                    h.displayName,
                    h.ownerName,
                    '${h.aliveTreeCount}',
                    h.stockCo2eKg.toStringAsFixed(1),
                    '${h.annualCaptureKg.toStringAsFixed(1)}${h.hasModelledFlux ? ' (M)' : ''}',
                  ],
                )
                .toList(),
          ),
          pw.SizedBox(height: 12),
          pw.Text(
            'Methodology (${parameters.formulaVersion}): Chave et al. (2014) pantropical AGB = 0.0673 * (rho * DBH^2 * H)^0.976; '
            'BGB = ${parameters.rootShootRatio.toStringAsFixed(2)} * AGB; '
            'Carbon = ${parameters.carbonFraction.toStringAsFixed(2)} * Total Biomass; '
            'CO2e = C * ${parameters.co2Factor.toStringAsFixed(4)}.',
            style: const pw.TextStyle(fontSize: 9),
          ),
        ],
      ),
    );

    return doc.save();
  }

  Future<Uint8List> buildHousePdf(HouseSummary house, String societyName) async {
    final doc = pw.Document();
    final now = DateTime.now();

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (context) => [
          pw.Header(
            level: 0,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'House Carbon Report - ${house.displayName}',
                  style: pw.TextStyle(
                    fontSize: 18,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.Text(
                  '$societyName | Owner: ${house.ownerName} | ${AppFormatters.dateTime(now)}',
                  style: const pw.TextStyle(fontSize: 10),
                ),
              ],
            ),
          ),
          pw.Container(
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.amber700),
              color: PdfColors.amber50,
            ),
            child: pw.Text(
              '${AppConstants.estimatedCreditLabel}. Values carry +/-${house.stockRangeTonnes.uncertaintyPercent.toStringAsFixed(0)}% uncertainty.',
              style: const pw.TextStyle(fontSize: 9),
            ),
          ),
          pw.SizedBox(height: 12),
          pw.Text(
            'Stock: ${AppFormatters.kg(house.stockCo2eKg)} (${AppFormatters.tonnes(house.stockCo2eTonnes)}) | '
            'Annual Capture: ${AppFormatters.kg(house.annualCaptureKg)}/yr',
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 10),
          pw.TableHelper.fromTextArray(
            headers: [
              'Tree',
              'Species',
              'Status',
              'DBH (cm)',
              'Height (m)',
              'Stock (kg CO2e)',
              'Flux (kg/yr)',
            ],
            data: house.trees
                .map(
                  (t) => [
                    t.label,
                    t.speciesName,
                    t.status.label,
                    t.latestValidMeasurement?.dbhCm.toStringAsFixed(1) ?? '-',
                    t.latestValidMeasurement?.heightM.toStringAsFixed(1) ?? '-',
                    t.stockCo2eKg.toStringAsFixed(1),
                    '${t.annualCaptureKg.toStringAsFixed(1)}${t.annualFlux.isModelled ? ' (M)' : ''}',
                  ],
                )
                .toList(),
          ),
        ],
      ),
    );

    return doc.save();
  }

  Future<Uint8List> buildPurchaseInvoicePdf({
    required Purchase purchase,
    required String projectTitle,
    required String societyName,
  }) async {
    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              'CARBON CREDIT PURCHASE INVOICE',
              style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 6),
            pw.Text('Invoice Number: ${purchase.invoiceNumber}'),
            pw.Text('Payment Reference: ${purchase.paymentReference ?? '-'}'),
            pw.Text('Issued: ${AppFormatters.dateTime(purchase.createdAt)}'),
            pw.Divider(),
            pw.SizedBox(height: 8),
            pw.Text('Project: $projectTitle'),
            pw.Text('Housing Society: $societyName'),
            pw.Text('Beneficiary: ${purchase.beneficiaryName}'),
            pw.Text('Status: ${purchase.status.toUpperCase()}'),
            pw.SizedBox(height: 12),
            pw.TableHelper.fromTextArray(
              headers: ['Description', 'Quantity (tCO2e)', 'Unit Price', 'Total (USD)'],
              data: [
                [
                  projectTitle,
                  purchase.quantity.toStringAsFixed(2),
                  '\$${purchase.unitPriceUsd.toStringAsFixed(2)}',
                  '\$${purchase.totalAmountUsd.toStringAsFixed(2)}',
                ],
              ],
            ),
            pw.SizedBox(height: 16),
            if (purchase.retirementReason.isNotEmpty)
              pw.Text('Retirement Note: ${purchase.retirementReason}'),
          ],
        ),
      ),
    );
    return doc.save();
  }

  String buildSocietyCsv(SocietySummary society) {
    final rows = <List<dynamic>>[
      [
        'Society',
        'House',
        'Owner',
        'Tree Label',
        'Species',
        'Ownership',
        'Health',
        'Verification',
        'Status',
        'Last Measured',
        'Circumference (cm)',
        'DBH (cm)',
        'Height (m)',
        'AGB (kg)',
        'BGB (kg)',
        'CO2e Stock (kg)',
        'Annual Flux (kg/yr)',
        'Flux Source',
        'Formula Version',
      ],
    ];

    for (final house in society.topHouses) {
      for (final tree in house.trees) {
        final m = tree.latestValidMeasurement;
        rows.add([
          society.name,
          house.displayName,
          house.ownerName,
          tree.label,
          tree.speciesName,
          tree.ownershipType.label,
          tree.healthStatus.label,
          tree.verificationStatus.label,
          tree.status.label,
          m != null ? AppFormatters.date(m.measuredAt) : '',
          m?.circumferenceCm.toStringAsFixed(2) ?? '',
          m?.dbhCm.toStringAsFixed(2) ?? '',
          m?.heightM.toStringAsFixed(2) ?? '',
          m?.agbKg.toStringAsFixed(2) ?? '',
          m?.bgbKg.toStringAsFixed(2) ?? '',
          tree.stockCo2eKg.toStringAsFixed(2),
          tree.annualCaptureKg.toStringAsFixed(2),
          tree.annualFlux.isModelled ? 'modelled' : 'measured',
          m?.formulaVersion ?? '',
        ]);
      }
    }

    return const CsvEncoder().convert(rows);
  }

  /// Generates a multi-worksheet Excel SpreadsheetML (.xls) file compatible with
  /// Excel and LibreOffice without native dependency or xml version conflicts.
  String buildSocietyExcelXml(SocietySummary society) {
    final buf = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<?mso-application progid="Excel.Sheet"?>')
      ..writeln(
        '<Workbook xmlns="urn:schemas-microsoft-com:office:spreadsheet" '
        'xmlns:ss="urn:schemas-microsoft-com:office:spreadsheet">',
      );

    // Sheet 1: Summary & Net Footprint
    _writeWorksheet(
      buf,
      name: 'Society Summary',
      rows: [
        ['Housing Society', society.name],
        ['Location', '${society.city}, ${society.country}'],
        ['Houses Count', society.houseCount],
        ['Alive Trees', society.aliveTreeCount],
        ['Public Trees', society.publicTreeCount],
        ['Private Trees', society.privateTreeCount],
        ['Carbon Stock (tCO2e)', society.stockCo2eTonnes.toStringAsFixed(3)],
        ['Annual Sequestration (tCO2e/yr)', society.annualCaptureTonnes.toStringAsFixed(3)],
        ['Annual Emissions (tCO2e)', society.annualEmissionsTonnes.toStringAsFixed(3)],
        ['Net Footprint (tCO2e)', society.netEmissionsTonnes.toStringAsFixed(3)],
        [
          'Estimated Credits (non-certified)',
          society.creditEstimate.estimatedCredits.toStringAsFixed(3)
        ],
      ],
    );

    // Sheet 2: Species Distribution
    _writeWorksheet(
      buf,
      name: 'Species Mix',
      rows: [
        ['Species', 'Alive Tree Count'],
        ...society.speciesMix.entries.map((e) => [e.key, e.value]),
      ],
    );

    // Sheet 3: Tree Inventory
    final treeRows = <List<dynamic>>[
      [
        'House',
        'Tree Label',
        'Species',
        'Ownership',
        'Health',
        'Verification',
        'Status',
        'DBH (cm)',
        'Height (m)',
        'Stock (kg CO2e)',
        'Annual Flux (kg/yr)',
      ],
    ];
    for (final house in society.topHouses) {
      for (final tree in house.trees) {
        final m = tree.latestValidMeasurement;
        treeRows.add([
          house.displayName,
          tree.label,
          tree.speciesName,
          tree.ownershipType.label,
          tree.healthStatus.label,
          tree.verificationStatus.label,
          tree.status.label,
          m?.dbhCm.toStringAsFixed(2) ?? '',
          m?.heightM.toStringAsFixed(2) ?? '',
          tree.stockCo2eKg.toStringAsFixed(2),
          tree.annualCaptureKg.toStringAsFixed(2),
        ]);
      }
    }
    _writeWorksheet(buf, name: 'Tree Inventory', rows: treeRows);

    buf.writeln('</Workbook>');
    return buf.toString();
  }

  void _writeWorksheet(
    StringBuffer buf, {
    required String name,
    required List<List<dynamic>> rows,
  }) {
    final safeName = const HtmlEscape().convert(name);
    buf.writeln('<Worksheet ss:Name="$safeName"><Table>');
    for (final row in rows) {
      buf.write('<Row>');
      for (final cell in row) {
        if (cell is num) {
          buf.write('<Cell><Data ss:Type="Number">$cell</Data></Cell>');
        } else {
          final escaped = const HtmlEscape().convert(cell.toString());
          buf.write('<Cell><Data ss:Type="String">$escaped</Data></Cell>');
        }
      }
      buf.writeln('</Row>');
    }
    buf.writeln('</Table></Worksheet>');
  }
}
