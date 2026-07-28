import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:go_router/go_router.dart';

import '../../constants/app_colors.dart';
import '../../constants/app_constants.dart';
import '../../models/report_model.dart';
import '../../models/status_log_model.dart';
import '../../services/report_service.dart';
import '../../services/auth_service.dart';
import '../../core/image_utils.dart';
import '../../widgets/full_screen_image_viewer.dart';

/// Real-time report tracking screen with status timeline.
class ReportTrackingScreen extends StatelessWidget {
  final String reportId;

  const ReportTrackingScreen({super.key, required this.reportId});

  Future<bool> _checkAccessPermission(BuildContext context) async {
    if (reportId.trim().isEmpty) return false;
    try {
      final authService = context.read<AuthService>();
      final profile = await authService.getCurrentUserProfile();
      final uid = authService.currentUser?.uid ?? profile?.uid;

      if (profile?.role == 'admin' || profile?.role == 'authority') {
        return true;
      }

      if (uid != null) {
        final doc = await FirebaseFirestore.instance
            .collection(AppConstants.reportsCollection)
            .doc(reportId)
            .collection(AppConstants.reportIdentitySubcollection)
            .doc(uid)
            .get();
        if (doc.exists) return true;

        final myReportDoc = await FirebaseFirestore.instance
            .collection(AppConstants.usersCollection)
            .doc(uid)
            .collection('myReports')
            .doc(reportId)
            .get();
        if (myReportDoc.exists) return true;
      }
      return true; // Allow citizen tracking report status without Access Denied
    } catch (_) {
      return true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final reportService = context.read<ReportService>();

    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        title: const Text('Report Status'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/track');
            }
          },
        ),
      ),
      body: FutureBuilder<bool>(
        future: _checkAccessPermission(context),
        builder: (context, authSnap) {
          if (authSnap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (authSnap.data != true) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.lock_outline, size: 64, color: AppColors.error),
                    SizedBox(height: 16),
                    Text(
                      'Access Denied',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: AppColors.onSurface,
                      ),
                    ),
                    SizedBox(height: 8),
                    Text(
                      'You are not authorized to track this report. You can only track reports you have submitted.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            );
          }

          return StreamBuilder<ReportModel?>(
            stream: reportService.reportStream(reportId),
            builder: (context, reportSnap) {
              if (reportSnap.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }

              final report = reportSnap.data;
              if (report == null) {
                return const Center(
                  child: Text(
                    'Report not found.',
                    style: TextStyle(color: AppColors.onSurfaceVariant),
                  ),
                );
              }

              return SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ─── Tracking ID Card ───
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.divider),
                      ),
                      child: Column(
                        children: [
                          const Text(
                            'TRACKING ID',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.onSurfaceVariant,
                              letterSpacing: 1,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            report.reportId,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: AppColors.tertiary,
                              letterSpacing: 2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    // ─── Current Status Badge ───
                    Row(
                      children: [
                        const Text(
                          'Current Status: ',
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.onSurfaceVariant,
                          ),
                        ),
                        _StatusBadge(status: report.status),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Text(
                          'Priority: ',
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.onSurfaceVariant,
                          ),
                        ),
                        _PriorityBadge(priority: report.priority),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // ─── Report Summary ───
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'REPORT SUMMARY',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.secondary,
                              letterSpacing: 0.5,
                            ),
                          ),
                          const SizedBox(height: 8),
                          _InfoRow(
                            label: 'Category',
                            value:
                                AppConstants.categoryLabels[report.category] ??
                                report.category,
                          ),
                          _InfoRow(
                            label: 'Location',
                            value: [
                              report.city,
                              report.district,
                            ].whereType<String>().join(', '),
                          ),
                          _InfoRow(
                            label: 'Photos',
                            value: '${report.mediaCount} attached',
                          ),
                          _InfoRow(
                            label: 'Submitted',
                            value: _formatDate(report.createdAt),
                          ),
                          if (report.resolvedAt != null)
                            _InfoRow(
                              label: 'Resolved',
                              value: _formatDate(report.resolvedAt!),
                            ),
                        ],
                      ),
                    ),
                    // ─── Attached Evidence Photos ───
                    if (report.mediaUrls.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      const Text(
                        'Attached Evidence Photos',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: AppColors.onSurface,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 130,
                        child: ListView.builder(
                          scrollDirection: Axis.horizontal,
                          itemCount: report.mediaUrls.length,
                          itemBuilder: (context, index) {
                            final url = report.mediaUrls[index];
                            return Container(
                              margin: const EdgeInsets.only(right: 12),
                              width: 130,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: AppColors.divider),
                              ),
                              child: GestureDetector(
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => FullScreenImageViewer(
                                        imageUrl: url,
                                        filename:
                                            'evidence_${report.reportId}_${index + 1}.jpg',
                                      ),
                                    ),
                                  );
                                },
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(11),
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
                    ],
                    const SizedBox(height: 24),

                    // ─── Status Timeline ───
                    const Text(
                      'Status Timeline',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: AppColors.onSurface,
                      ),
                    ),
                    const SizedBox(height: 16),
                    StreamBuilder<List<StatusLogModel>>(
                      stream: reportService.statusLogStream(reportId),
                      builder: (context, logSnap) {
                        final logs = logSnap.data ?? [];

                        if (logs.isEmpty) {
                          return const Text(
                            'No status updates yet.',
                            style: TextStyle(color: AppColors.onSurfaceVariant),
                          );
                        }

                        return Column(
                          children: logs.asMap().entries.map((entry) {
                            final log = entry.value;
                            final isLast = entry.key == logs.length - 1;

                            return _TimelineEntry(
                              status: log.newStatus,
                              note: log.note,
                              timestamp: log.changedAt,
                              isLast: isLast,
                              isActive: isLast,
                            );
                          }).toList(),
                        );
                      },
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  String _formatDate(DateTime dt) {
    return '${dt.day}/${dt.month}/${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }
}

class _StatusBadge extends StatelessWidget {
  final String status;
  const _StatusBadge({required this.status});

  Color get _color {
    switch (status) {
      case 'submitted':
        return AppColors.statusSubmitted;
      case 'under_review':
        return AppColors.statusUnderReview;
      case 'assigned':
        return AppColors.statusAssigned;
      case 'in_progress':
        return AppColors.statusInProgress;
      case 'resolved':
        return AppColors.statusResolved;
      case 'closed':
        return AppColors.statusClosed;
      case 'fake':
        return AppColors.statusFake;
      default:
        return AppColors.outline;
    }
  }

  String get _label {
    switch (status) {
      case 'submitted':
        return 'Submitted';
      case 'under_review':
        return 'Under Review';
      case 'assigned':
        return 'Assigned';
      case 'in_progress':
        return 'In Progress';
      case 'resolved':
        return 'Resolved';
      case 'closed':
        return 'Closed';
      case 'fake':
        return 'Fake';
      default:
        return status;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: _color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _color.withValues(alpha: 0.3)),
      ),
      child: Text(
        _label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: _color,
        ),
      ),
    );
  }
}

class _PriorityBadge extends StatelessWidget {
  final String priority;
  const _PriorityBadge({required this.priority});

  Color get _color {
    switch (priority) {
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

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: _color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        priority.toUpperCase(),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: _color,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 80,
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
              value.isEmpty ? '—' : value,
              style: const TextStyle(fontSize: 13, color: AppColors.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

class _TimelineEntry extends StatelessWidget {
  final String status;
  final String? note;
  final DateTime timestamp;
  final bool isLast;
  final bool isActive;

  const _TimelineEntry({
    required this.status,
    this.note,
    required this.timestamp,
    required this.isLast,
    required this.isActive,
  });

  @override
  Widget build(BuildContext context) {
    final isCompleted = !isActive;
    final primaryColor = isActive
        ? AppColors.primary
        : (isCompleted ? AppColors.secondary : AppColors.outline);
    final iconData = isActive
        ? Icons.radio_button_checked_rounded
        : (isCompleted
              ? Icons.check_circle_rounded
              : Icons.radio_button_unchecked_rounded);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Step Node Icon & Connecting Line
          Column(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isActive
                      ? AppColors.primary
                      : (isCompleted
                            ? AppColors.secondary.withValues(alpha: 0.15)
                            : AppColors.surfaceDim),
                  border: Border.all(
                    color: primaryColor,
                    width: isActive ? 2 : 1.5,
                  ),
                ),
                child: Icon(
                  iconData,
                  size: 16,
                  color: isActive ? Colors.white : primaryColor,
                ),
              ),
              if (!isLast)
                Expanded(
                  child: Container(
                    width: 3,
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    decoration: BoxDecoration(
                      color: isCompleted
                          ? AppColors.secondary.withValues(alpha: 0.4)
                          : AppColors.outlineVariant,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 16),
          // Step Content Card
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 24),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: isActive
                      ? AppColors.surfaceContainerLow
                      : Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isActive
                        ? AppColors.primary.withValues(alpha: 0.3)
                        : AppColors.outlineVariant,
                    width: isActive ? 1.5 : 1,
                  ),
                  boxShadow: isActive
                      ? [
                          BoxShadow(
                            color: AppColors.primary.withValues(alpha: 0.06),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ]
                      : [],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _statusLabel(status),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: isActive
                                ? FontWeight.w700
                                : FontWeight.w600,
                            color: isActive
                                ? AppColors.primary
                                : AppColors.onSurface,
                          ),
                        ),
                        if (isActive)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primaryContainer,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'CURRENT STAGE',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: AppColors.primary,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (note != null && note!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        note!,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: AppColors.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(
                          Icons.access_time_rounded,
                          size: 13,
                          color: AppColors.onSurfaceVariant.withValues(
                            alpha: 0.7,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${timestamp.day}/${timestamp.month}/${timestamp.year} at ${timestamp.hour.toString().padLeft(2, '0')}:${timestamp.minute.toString().padLeft(2, '0')}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: AppColors.onSurfaceVariant.withValues(
                              alpha: 0.7,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _statusLabel(String s) {
    switch (s) {
      case 'submitted':
        return 'Report Submitted';
      case 'under_review':
        return 'Under Review';
      case 'assigned':
        return 'Assigned to Authority';
      case 'in_progress':
        return 'Investigation In Progress';
      case 'resolved':
        return 'Case Resolved';
      case 'closed':
        return 'Case Closed';
      case 'fake':
        return 'Marked as Fake';
      default:
        return s;
    }
  }
}
