import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:go_router/go_router.dart';

import '../../constants/app_colors.dart';
import '../../constants/app_constants.dart';
import '../../core/image_utils.dart';
import '../../constants/app_ui_system.dart';
import '../../models/report_model.dart';
import '../../models/authority_model.dart';
import '../../services/auth_service.dart';
import '../../services/report_service.dart';
import '../../services/pdf_service.dart';
import '../../widgets/full_screen_image_viewer.dart';

/// Admin report detail — view case details, assign to authority, mark fake.
/// Identity-blind: admin cannot see reporter PII unless opt-in profile is active.
class AdminReportDetailScreen extends StatefulWidget {
  final String reportId;
  const AdminReportDetailScreen({super.key, required this.reportId});

  @override
  State<AdminReportDetailScreen> createState() =>
      _AdminReportDetailScreenState();
}

class _AdminReportDetailScreenState extends State<AdminReportDetailScreen> {
  bool _isAnalyzing = false;

  Future<void> _launchMapDirections(ReportModel report) async {
    Uri url;
    if (report.location != null) {
      url = Uri.parse(
        "https://www.google.com/maps/dir/?api=1&destination=${report.location!.latitude},${report.location!.longitude}",
      );
    } else if (report.locationAddress != null &&
        report.locationAddress!.isNotEmpty) {
      url = Uri.parse(
        "https://www.google.com/maps/dir/?api=1&destination=${Uri.encodeComponent(report.locationAddress!)}",
      );
    } else {
      return;
    }
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _runPhotoAnalysis(ReportModel report) async {
    setState(() => _isAnalyzing = true);
    try {
      await context.read<ReportService>().analyzeAndSaveReportPhotos(
        reportId: report.reportId,
        mediaUrls: report.mediaUrls,
      );
      if (mounted) {
        AppToast.showSuccess(
          context,
          'Photo metadata analysis completed successfully!',
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Analysis failed: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isAnalyzing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reportService = context.read<ReportService>();

    return StreamBuilder<ReportModel?>(
      stream: reportService.reportStream(widget.reportId),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            backgroundColor: AppColors.surface,
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final report = snapshot.data;
        if (report == null) {
          return const Scaffold(
            backgroundColor: AppColors.surface,
            body: Center(child: Text('Report not found.')),
          );
        }

        return Scaffold(
          backgroundColor: AppColors.surface,
          appBar: AppBar(
            title: const Text('Case Details'),
            leading: IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/admin/cases');
                }
              },
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.picture_as_pdf),
                tooltip: 'Download PDF Report',
                onPressed: () =>
                    PdfService().generateAndPrintSingleCaseReport(report),
              ),
            ],
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ─── Report ID & Status ───
                Row(
                  children: [
                    Text(
                      report.reportId,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.tertiary,
                        letterSpacing: 1,
                      ),
                    ),
                    const Spacer(),
                    _Badge(
                      label: report.priority.toUpperCase(),
                      color: _priorityColor(report.priority),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // ─── Description ───
                _Section(
                  label: 'DESCRIPTION',
                  child: Text(
                    report.description,
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppColors.onSurface,
                      height: 1.5,
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // ─── Details Grid ───
                _Section(
                  label: 'CASE DETAILS',
                  child: Column(
                    children: [
                      _DetailRow(
                        'Category',
                        AppConstants.categoryLabels[report.category] ??
                            report.category,
                      ),
                      _DetailRow(
                        'Status',
                        report.status.replaceAll('_', ' ').toUpperCase(),
                      ),
                      _DetailRow('District', report.district ?? '—'),
                      _DetailRow('City', report.city ?? '—'),
                      _DetailRow('Address', report.locationAddress ?? '—'),
                      _DetailRow('Photos', '${report.mediaCount} attached'),
                      _DetailRow(
                        'Submitted',
                        '${report.createdAt.day}/${report.createdAt.month}/${report.createdAt.year}',
                      ),
                      _DetailRow(
                        'Anonymous',
                        report.isAnonymous ? 'Yes' : 'No',
                      ),
                      if (report.priorityBypassed)
                        _DetailRow('Bypass', 'Auto-routed to authority'),
                    ],
                  ),
                ),
                if (report.location != null ||
                    (report.locationAddress != null &&
                        report.locationAddress!.isNotEmpty)) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => _launchMapDirections(report),
                      icon: const Icon(
                        Icons.directions,
                        color: AppColors.secondary,
                      ),
                      label: const Text(
                        'Google Map Direction',
                        style: TextStyle(color: AppColors.secondary),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: AppColors.secondary),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),

                // ─── Keywords (for admin reference) ───
                if (report.keywords.isNotEmpty)
                  _Section(
                    label: 'DETECTED KEYWORDS',
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: report.keywords.map((k) {
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.error.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            k,
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.error,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),

                // ─── Evidence Photos & AI Verification ───
                if (report.mediaUrls.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _Section(
                    label: 'ATTACHED EVIDENCE PHOTOS',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          height: 120,
                          child: ListView.builder(
                            scrollDirection: Axis.horizontal,
                            itemCount: report.mediaUrls.length,
                            itemBuilder: (context, index) {
                              final url = report.mediaUrls[index];
                              return Container(
                                margin: const EdgeInsets.only(right: 12),
                                width: 120,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: AppColors.divider),
                                ),
                                child: GestureDetector(
                                  onTap: () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => FullScreenImageViewer(
                                          imageUrl: url,
                                          filename: 'evidence_${report.reportId}_${index + 1}.jpg',
                                        ),
                                      ),
                                    );
                                  },
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(7),
                                    child: ImageUtils.buildReportImage(
                                      url,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 10),

                        Column(
                          children: [
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: () async {
                                  int index = 1;
                                  for (final url in report.mediaUrls) {
                                    await ImageUtils.downloadImage(
                                      context,
                                      url,
                                      'evidence_${report.reportId}_$index.jpg',
                                    );
                                    index++;
                                  }
                                },
                                icon: const Icon(
                                  Icons.download,
                                  color: AppColors.secondary,
                                  size: 18,
                                ),
                                label: Text(
                                  'Download All Photos (${report.mediaUrls.length})',
                                  style: const TextStyle(
                                    color: AppColors.secondary,
                                    fontSize: 13,
                                  ),
                                ),
                                style: OutlinedButton.styleFrom(
                                  side: const BorderSide(
                                    color: AppColors.secondary,
                                  ),
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: () async {
                                  int index = 1;
                                  for (final url in report.mediaUrls) {
                                    await ImageUtils.shareImage(
                                      context,
                                      url,
                                      'evidence_${report.reportId}_$index.jpg',
                                    );
                                    index++;
                                  }
                                },
                                icon: const Icon(
                                  Icons.share,
                                  color: AppColors.secondary,
                                  size: 18,
                                ),
                                label: Text(
                                  'Share All Photos (${report.mediaUrls.length})',
                                  style: const TextStyle(
                                    color: AppColors.secondary,
                                    fontSize: 13,
                                  ),
                                ),
                                style: OutlinedButton.styleFrom(
                                  side: const BorderSide(
                                    color: AppColors.secondary,
                                  ),
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        // Render AI Metadata Analysis Card
                        if (report.photoAnalysis != null) ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color:
                                    (report.photoAnalysis!['status'] ==
                                                'Authentic'
                                            ? AppColors.tertiary
                                            : AppColors.error)
                                        .withValues(alpha: 0.3),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      report.photoAnalysis!['status'] ==
                                              'Authentic'
                                          ? Icons.verified_user
                                          : report.photoAnalysis!['status'] ==
                                                'AI Generated'
                                          ? Icons.psychology
                                          : Icons.warning_amber_rounded,
                                      color:
                                          report.photoAnalysis!['status'] ==
                                              'Authentic'
                                          ? AppColors.tertiary
                                          : AppColors.error,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      'AI PHOTO ANALYSIS',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color:
                                            report.photoAnalysis!['status'] ==
                                                'Authentic'
                                            ? AppColors.tertiary
                                            : AppColors.error,
                                      ),
                                    ),
                                    const Spacer(),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color:
                                            (report.photoAnalysis!['status'] ==
                                                        'Authentic'
                                                    ? AppColors.tertiary
                                                    : AppColors.error)
                                                .withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Text(
                                        '${report.photoAnalysis!['confidence']}% Match',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color:
                                              report.photoAnalysis!['status'] ==
                                                  'Authentic'
                                              ? AppColors.tertiary
                                              : AppColors.error,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'Classification: ${report.photoAnalysis!['status']}',
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                const Divider(color: AppColors.divider),
                                const SizedBox(height: 4),

                                // Embedded metadata EXIF specifications
                                const Text(
                                  'EXIF Metadata Details:',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                _metaRow(
                                  'Camera Brand',
                                  report.photoAnalysis!['cameraBrand'] ??
                                      'Unknown',
                                ),
                                _metaRow(
                                  'Camera Model',
                                  report.photoAnalysis!['cameraModel'] ??
                                      'Unknown',
                                ),
                                _metaRow(
                                  'Software',
                                  report.photoAnalysis!['software'] ??
                                      'Unknown',
                                ),
                                if (report.photoAnalysis!['gpsLatitude'] !=
                                        null &&
                                    report.photoAnalysis!['gpsLatitude'] != 0.0)
                                  _metaRow(
                                    'Embedded GPS',
                                    '${(report.photoAnalysis!['gpsLatitude'] as double).toStringAsFixed(4)}°, ${(report.photoAnalysis!['gpsLongitude'] as double).toStringAsFixed(4)}°',
                                  ),
                                const SizedBox(height: 8),

                                // Location mismatch checker (Kerala coords verification)
                                if (report.photoAnalysis!['gpsLatitude'] !=
                                        null &&
                                    report.photoAnalysis!['gpsLatitude'] !=
                                        0.0 &&
                                    (report.photoAnalysis!['gpsLatitude']
                                            as double) >
                                        30.0) ...[
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    margin: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.error.withValues(
                                        alpha: 0.1,
                                      ),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Row(
                                      children: [
                                        Icon(
                                          Icons.location_off,
                                          color: AppColors.error,
                                          size: 16,
                                        ),
                                        SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'Location Discrepancy: Photo was captured outside Kerala limits!',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: AppColors.error,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],

                                const Divider(color: AppColors.divider),
                                const SizedBox(height: 4),
                                ...((report.photoAnalysis!['findings']
                                            as List<dynamic>?) ??
                                        [])
                                    .map((finding) {
                                      return Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 4,
                                        ),
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            const Text(
                                              '• ',
                                              style: TextStyle(
                                                color:
                                                    AppColors.onSurfaceVariant,
                                              ),
                                            ),
                                            Expanded(
                                              child: Text(
                                                finding.toString(),
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  color: AppColors
                                                      .onSurfaceVariant,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    }),
                              ],
                            ),
                          ),
                        ] else ...[
                          // Metadata analyzer trigger button
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.divider),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Row(
                                  children: [
                                    Icon(
                                      Icons.search,
                                      color: AppColors.secondary,
                                      size: 20,
                                    ),
                                    SizedBox(width: 8),
                                    Text(
                                      'IMAGE VERIFICATION',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.secondary,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                const Text(
                                  'Photo metadata has not been verified for authenticity yet.',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: AppColors.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                SizedBox(
                                  width: double.infinity,
                                  child: _isAnalyzing
                                      ? const Center(
                                          child: CircularProgressIndicator(),
                                        )
                                      : ElevatedButton.icon(
                                          onPressed: () =>
                                              _runPhotoAnalysis(report),
                                          icon: const Icon(
                                            Icons.analytics_outlined,
                                          ),
                                          label: const Text(
                                            'Analyze Photo Metadata',
                                          ),
                                        ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // ─── Reporter Identity Notice / Display ───
                if (report.isAnonymous)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.outlineVariant.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.visibility_off,
                          color: AppColors.secondary,
                          size: 20,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Reporter identity is masked (Anonymous Mode is active).',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.onSurfaceVariant.withValues(
                                alpha: 0.7,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  StreamBuilder<ReportIdentity?>(
                    stream: reportService.reportIdentityStream(report.reportId),
                    builder: (context, identitySnap) {
                      if (identitySnap.connectionState ==
                          ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final identity = identitySnap.data;
                      if (identity == null) {
                        return Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.divider),
                          ),
                          child: const Text(
                            'Reporter identity could not be retrieved.',
                            style: TextStyle(
                              color: AppColors.error,
                              fontSize: 12,
                            ),
                          ),
                        );
                      }

                      return FutureBuilder<DocumentSnapshot>(
                        future: FirebaseFirestore.instance
                            .collection(AppConstants.usersCollection)
                            .doc(identity.reporterUid)
                            .get(),
                        builder: (context, userSnap) {
                          final userData =
                              userSnap.data?.data() as Map<String, dynamic>?;
                          final displayName =
                              userData?['displayName'] ?? 'Citizen User';
                          final phone = userData?['phone'] ?? 'Not provided';

                          return Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.divider),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.visibility,
                                      color: AppColors.secondary,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 8),
                                    const Text(
                                      'REPORTER IDENTITY (OPT-IN REVEAL)',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.secondary,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                _DetailRow('Name', displayName),
                                _DetailRow('Email', identity.reporterEmail),
                                _DetailRow('Phone', phone),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                const SizedBox(height: 24),

                // ─── Action Buttons ───
                if (report.status != AppConstants.statusFake &&
                    report.status != AppConstants.statusResolved &&
                    report.status != AppConstants.statusClosed) ...[
                  // Assign to Authority
                  if (report.assignedAuthorityUid == null)
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: () => _showAssignDialog(context, report),
                        icon: const Icon(Icons.assignment_ind),
                        label: const Text('Assign to Authority'),
                      ),
                    ),
                  const SizedBox(height: 8),

                  // Mark as Fake
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => _showMarkFakeDialog(context, report),
                      icon: const Icon(Icons.report, color: AppColors.error),
                      label: const Text(
                        'Mark as Fake',
                        style: TextStyle(color: AppColors.error),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(
                          color: AppColors.error.withValues(alpha: 0.3),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Update Status
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => _showStatusUpdateDialog(context, report),
                      icon: const Icon(Icons.update),
                      label: const Text('Update Status'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Color _priorityColor(String p) {
    switch (p) {
      case 'critical':
        return AppColors.priorityCritical;
      case 'high':
        return AppColors.priorityHigh;
      case 'medium':
        return AppColors.priorityMedium;
      case 'low':
        return AppColors.priorityLow;
      default:
        return AppColors.outline;
    }
  }

  Widget _metaRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppColors.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: AppColors.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showAssignDialog(BuildContext context, ReportModel report) async {
    final query = FirebaseFirestore.instance
        .collection(AppConstants.authoritiesCollection)
        .where('isActive', isEqualTo: true);

    final authorities = report.district != null
        ? await query.where('jurisdiction', isEqualTo: report.district).get()
        : await query.get();

    if (!context.mounted) return;

    final authorityList = authorities.docs
        .map((d) => AuthorityModel.fromFirestore(d))
        .toList();

    if (authorityList.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'No active authorities available for jurisdiction: ${report.district ?? 'Unknown'}.',
          ),
        ),
      );
      return;
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        AuthorityModel? selectedAuth = authorityList.first;
        bool isAssigning = false;

        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: AppColors.surfaceContainerHigh,
              title: const Text('Assign to Authority'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Select an authority to assign this case to:',
                    style: TextStyle(color: AppColors.onSurfaceVariant, fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<AuthorityModel>(
                    initialValue: selectedAuth,
                    dropdownColor: AppColors.surfaceContainerHigh,
                    decoration: const InputDecoration(
                      labelText: 'Select Authority',
                      prefixIcon: Icon(Icons.badge_outlined),
                    ),
                    items: authorityList.map((auth) {
                      return DropdownMenuItem<AuthorityModel>(
                        value: auth,
                        child: Text(
                          '${auth.name} (${auth.jurisdiction ?? 'General'} • ${auth.assignedCaseCount} cases)',
                          style: const TextStyle(fontSize: 13),
                        ),
                      );
                    }).toList(),
                    onChanged: isAssigning
                        ? null
                        : (val) {
                            setDialogState(() {
                              selectedAuth = val;
                            });
                          },
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: isAssigning ? null : () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: isAssigning || selectedAuth == null
                      ? null
                      : () async {
                          setDialogState(() {
                            isAssigning = true;
                          });
                          try {
                            final adminUid = context.read<AuthService>().currentUser?.uid ?? '';
                            await context.read<ReportService>().assignToAuthority(
                                  reportId: report.reportId,
                                  authorityUid: selectedAuth!.uid,
                                  adminUid: adminUid,
                                );
                            if (ctx.mounted) {
                              Navigator.pop(ctx);
                              AppToast.showSuccess(ctx, 'Assigned to ${selectedAuth!.name}');
                            }
                          } catch (e) {
                            if (ctx.mounted) {
                              setDialogState(() {
                                isAssigning = false;
                              });
                              AppToast.show(
                                ctx,
                                message: 'Assignment failed: $e',
                                isError: true,
                              );
                            }
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.onPrimary,
                  ),
                  child: isAssigning
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('OK'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showMarkFakeDialog(BuildContext context, ReportModel report) {
    final noteController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceContainerHigh,
        icon: const Icon(Icons.warning, color: AppColors.error, size: 40),
        title: const Text('Mark as Fake Report'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'This will increment the reporter\'s fake count. At 3 fake reports, the user will be auto-suspended.',
              style: TextStyle(color: AppColors.onSurfaceVariant, fontSize: 13),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: noteController,
              decoration: const InputDecoration(labelText: 'Reason (optional)'),
              maxLines: 2,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () async {
              Navigator.pop(ctx);
              final adminUid =
                  context.read<AuthService>().currentUser?.uid ?? '';
              await context.read<ReportService>().markAsFake(
                reportId: report.reportId,
                markedBy: adminUid,
                markedByRole: 'admin',
                note: noteController.text.trim().isNotEmpty
                    ? noteController.text.trim()
                    : null,
              );
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Report marked as fake.')),
                );
              }
            },
            child: const Text('Confirm', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _showStatusUpdateDialog(BuildContext context, ReportModel report) {
    showDialog(
      context: context,
      builder: (ctx) {
        String selectedStatus = report.status;
        return StatefulBuilder(
          builder: (dialogContext, setState) {
            return AlertDialog(
              backgroundColor: AppColors.surfaceContainerHigh,
              title: const Text('Update Status'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: AppConstants.statusPipeline.map((s) {
                  final isSelected = s == selectedStatus;
                  return ListTile(
                    title: Text(
                      s.replaceAll('_', ' ').toUpperCase(),
                      style: TextStyle(
                        fontWeight: isSelected
                            ? FontWeight.bold
                            : FontWeight.normal,
                        color: isSelected
                            ? AppColors.secondary
                            : AppColors.onSurface,
                        fontSize: 14,
                      ),
                    ),
                    trailing: isSelected
                        ? const Icon(
                            Icons.check,
                            color: AppColors.secondary,
                            size: 20,
                          )
                        : null,
                    onTap: () {
                      setState(() {
                        selectedStatus = s;
                      });
                    },
                  );
                }).toList(),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.secondary,
                  ),
                  onPressed: () async {
                    Future<void> executeUpdate() async {
                      final adminUid =
                          context.read<AuthService>().currentUser?.uid ?? '';
                      await context.read<ReportService>().updateReportStatus(
                        reportId: report.reportId,
                        newStatus: selectedStatus,
                        changedBy: adminUid,
                        changedByRole: 'admin',
                      );
                      if (dialogContext.mounted) {
                        Navigator.pop(ctx);
                      }
                    }

                    if (selectedStatus == AppConstants.statusResolved) {
                      final confirmResolved = await showDialog<bool>(
                        context: dialogContext,
                        builder: (confirmCtx) => AlertDialog(
                          backgroundColor: AppColors.surfaceContainerHigh,
                          title: const Text('Mark as Resolved?'),
                          content: const Text(
                            'Are you sure you want to mark this case as RESOLVED? This will notify the reporter.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(confirmCtx, false),
                              child: const Text('Cancel'),
                            ),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.secondary,
                              ),
                              onPressed: () => Navigator.pop(confirmCtx, true),
                              child: const Text(
                                'Confirm',
                                style: TextStyle(color: Colors.white),
                              ),
                            ),
                          ],
                        ),
                      );
                      if (confirmResolved == true) {
                        await executeUpdate();
                      }
                    } else {
                      await executeUpdate();
                    }
                  },
                  child: const Text(
                    'OK',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _Section extends StatelessWidget {
  final String label;
  final Widget child;
  const _Section({required this.label, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.secondary,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;
  const _DetailRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 90,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                color: AppColors.onSurfaceVariant.withValues(alpha: 0.7),
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 13, color: AppColors.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String label;
  final Color color;
  const _Badge({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
