import 'dart:math';
import 'package:flutter/foundation.dart';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:firebase_database/firebase_database.dart' as rtdb;
import '../constants/app_constants.dart';
import '../constants/priority_keywords.dart';
import '../models/report_model.dart';
import '../models/status_log_model.dart';
import '../domain/repositories/report_repository.dart';
import '../data/repositories/report_repository_impl.dart';
import 'image_analyzer_service.dart';

/// Report service — handles CRUD, auto-priority, status updates,
/// bypass routing, and real-time listeners.
class ReportService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final ReportRepository _reportRepository;

  ReportService({ReportRepository? reportRepository})
    : _reportRepository = reportRepository ?? ReportRepositoryImpl();

  // ─── Report ID Generation ───

  /// Generate a unique report ID in format NZ-YYMMDD-XXXXX
  String _generateReportId() {
    final now = DateTime.now();
    final dateStr =
        '${now.year.toString().substring(2)}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final random = Random.secure();
    final seq = random.nextInt(90000) + 10000; // 5-digit number
    return '${AppConstants.reportIdPrefix}-$dateStr-$seq';
  }

  // Expose public method to pre-generate report ID for Storage paths
  String generateReportId() {
    return _generateReportId();
  }

  // ─── Create Report ───

  /// Submit a new incident report.
  /// Runs auto-priority engine, determines bypass routing.
  Future<ReportModel> submitReport({
    required String reporterUid,
    required String reporterEmail,
    required String reporterAadhaarHash,
    required String anonymousId,
    required bool isAnonymous,
    required String description,
    required String category,
    GeoPoint? location,
    String? locationAddress,
    String? landmark,
    String? city,
    String? district,
    String? pincode,
    String? state,
    String? taluk,
    String? village,
    String? ward,
    List<String> mediaUrls = const [],
    Map<String, dynamic>? photoAnalysis,
    String? pregeneratedReportId,
  }) async {
    // 1. Generate report ID
    final reportId = pregeneratedReportId ?? _generateReportId();

    // 2. Run auto-priority engine
    final priority = PriorityKeywords.calculatePriority(description, category);
    final shouldBypass = PriorityKeywords.shouldBypassAdmin(priority, category);
    final keywords = PriorityKeywords.extractKeywords(description);

    // 3. Determine initial status and assignment
    String initialStatus = AppConstants.statusSubmitted;
    String? assignedAuthorityUid;
    String? assignedBy;

    if (shouldBypass) {
      // Auto-assign to an available authority
      final authority = await _findAvailableAuthority(district);
      if (authority != null) {
        assignedAuthorityUid = authority['uid'] as String;
        assignedBy = 'SYSTEM';
        initialStatus = AppConstants.statusAssigned;
      }
    }

    // 4. Create the report document (NO reporter PII)
    final now = DateTime.now();
    final report = ReportModel(
      reportId: reportId,
      anonymousId: anonymousId,
      description: description,
      category: category,
      priority: priority,
      priorityBypassed: shouldBypass,
      status: initialStatus,
      location: location,
      locationAddress: locationAddress,
      landmark: landmark,
      city: city,
      district: district,
      pincode: pincode,
      state: state,
      taluk: taluk,
      village: village,
      ward: ward,
      assignedAuthorityUid: assignedAuthorityUid,
      assignedBy: assignedBy,
      createdAt: now,
      updatedAt: now,
      mediaUrls: mediaUrls,
      keywords: keywords,
      isAnonymous: isAnonymous,
      mediaCount: mediaUrls.length,
      photoAnalysis: photoAnalysis,
    );

    final batch = _firestore.batch();

    // Write report document
    final reportRef = _firestore
        .collection(AppConstants.reportsCollection)
        .doc(reportId);
    batch.set(reportRef, report.toFirestore());

    // Write reporter identity in encrypted sub-collection
    final identityRef = reportRef
        .collection(AppConstants.reportIdentitySubcollection)
        .doc(reporterUid);
    batch.set(identityRef, {
      'reportId': reportId,
      'reporterEmail': reporterEmail,
      'reporterAadhaarHash': reporterAadhaarHash,
      'isAnonymous': isAnonymous,
    });

    // Write initial status log
    final statusLogRef = reportRef
        .collection(AppConstants.reportStatusLogSubcollection)
        .doc();
    batch.set(
      statusLogRef,
      StatusLogModel(
        logId: statusLogRef.id,
        reportId: reportId,
        previousStatus: '',
        newStatus: initialStatus,
        changedBy: shouldBypass ? 'SYSTEM' : reporterUid,
        changedByRole: shouldBypass ? 'system' : 'user',
        note: shouldBypass
            ? 'Auto-assigned due to $priority priority'
            : 'Report submitted',
        changedAt: now,
      ).toFirestore(),
    );

    // Update authority's assigned case count if auto-assigned
    if (assignedAuthorityUid != null) {
      final authorityRef = _firestore
          .collection(AppConstants.authoritiesCollection)
          .doc(assignedAuthorityUid);
      batch.update(authorityRef, {
        'assignedCaseCount': FieldValue.increment(1),
      });
    }

    // Update aggregates
    final aggregateRef = _firestore
        .collection(AppConstants.aggregatesCollection)
        .doc('global');
    batch.set(aggregateRef, {
      'totalReports': FieldValue.increment(1),
      'pendingReports': FieldValue.increment(1),
      'categoryBreakdown': {category: FieldValue.increment(1)},
      'priorityBreakdown': {priority: FieldValue.increment(1)},
      'statusBreakdown': {initialStatus: FieldValue.increment(1)},
      if (district != null)
        'districtBreakdown': {district: FieldValue.increment(1)},
      'lastUpdated': Timestamp.now(),
    }, SetOptions(merge: true));

    await batch.commit();

    // Create real-time notification for Admin or Authority
    try {
      final notifRef = _firestore.collection('notifications').doc();
      if (shouldBypass && assignedAuthorityUid != null) {
        await notifRef.set({
          'id': notifRef.id,
          'title': 'New Bypassed Case: $reportId',
          'body':
              'High priority $priority report in ${district ?? "district"} auto-assigned to you.',
          'timestamp': FieldValue.serverTimestamp(),
          'target': assignedAuthorityUid,
          'senderId': reporterUid,
          'senderRole': 'user',
          'type': 'case_assigned',
          'reportId': reportId,
          'status': initialStatus,
          'isRead': false,
        });
      } else {
        await notifRef.set({
          'id': notifRef.id,
          'title': 'New Incident Reported: $reportId',
          'body':
              'A new $category crime report in ${district ?? "district"} requires admin review.',
          'timestamp': FieldValue.serverTimestamp(),
          'target': 'admin',
          'senderId': reporterUid,
          'senderRole': 'user',
          'type': 'new_report',
          'reportId': reportId,
          'status': initialStatus,
          'isRead': false,
        });
      }
    } catch (e) {
      debugPrint('Failed to create submission notification: $e');
    }

    // Synchronize to Realtime Database
    try {
      final Map<String, dynamic> rtdbData = {
        'latitude': report.location?.latitude,
        'longitude': report.location?.longitude,
        'createdAt': report.createdAt.millisecondsSinceEpoch,
      };
      if (report.mediaUrls.isNotEmpty &&
          !report.mediaUrls.first.startsWith('data:')) {
        rtdbData['photoUrl'] = report.mediaUrls.first;
      }
      await rtdb.FirebaseDatabase.instance
          .ref('reports/${report.reportId}')
          .set(rtdbData);
    } catch (e) {
      // Ignore or log error
      debugPrint('Failed to sync to Realtime Database in submitReport: $e');
    }

    return report;
  }

  /// Find an available authority, optionally matching jurisdiction
  Future<Map<String, dynamic>?> _findAvailableAuthority(
    String? district,
  ) async {
    Query query = _firestore
        .collection(AppConstants.authoritiesCollection)
        .where('isActive', isEqualTo: true);

    final snapshot = await query.get();
    if (snapshot.docs.isEmpty) return null;

    final docs = snapshot.docs;

    // Filter by district/jurisdiction locally if specified
    List<QueryDocumentSnapshot> matchingDocs = docs;
    if (district != null) {
      final districtDocs = docs.where((doc) {
        final data = doc.data() as Map<String, dynamic>;
        return data['jurisdiction'] == district;
      }).toList();
      if (districtDocs.isNotEmpty) {
        matchingDocs = districtDocs;
      }
    }

    // Sort by assignedCaseCount ascending locally
    matchingDocs.sort((a, b) {
      final dataA = a.data() as Map<String, dynamic>;
      final dataB = b.data() as Map<String, dynamic>;
      final countA = dataA['assignedCaseCount'] ?? 0;
      final countB = dataB['assignedCaseCount'] ?? 0;
      return countA.compareTo(countB);
    });

    final bestDoc = matchingDocs.first;
    final bestData = bestDoc.data() as Map<String, dynamic>;
    return {'uid': bestDoc.id, ...bestData};
  }

  // ─── Read Reports ───

  /// Stream all reports (for admin) with real-time updates.
  /// Filters are applied locally to avoid Firestore composite index requirements.
  Stream<List<ReportModel>> allReportsStream({
    String? statusFilter,
    String? categoryFilter,
    String? priorityFilter,
    String? districtFilter,
    DateTime? createdAfter,
  }) {
    Query query = _firestore.collection(AppConstants.reportsCollection);
    if (createdAfter != null) {
      query = query.where(
        'createdAt',
        isGreaterThanOrEqualTo: Timestamp.fromDate(createdAfter),
      );
    }
    query = query.orderBy('createdAt', descending: true);

    return query
        .snapshots()
        .map((snapshot) {
          try {
            return snapshot.docs
                .map((doc) => ReportModel.fromFirestore(doc))
                .where((r) {
                  if (statusFilter != null && r.status != statusFilter) {
                    return false;
                  }
                  if (categoryFilter != null && r.category != categoryFilter) {
                    return false;
                  }
                  if (priorityFilter != null && r.priority != priorityFilter) {
                    return false;
                  }
                  if (districtFilter != null && r.district != districtFilter) {
                    return false;
                  }
                  return true;
                })
                .toList();
          } catch (e) {
            debugPrint('Error parsing reports stream: $e');
            return <ReportModel>[];
          }
        })
        .handleError((error) {
          if (!error.toString().contains('permission-denied')) {
            debugPrint('Firestore reports stream error: $error');
          }
          return <ReportModel>[];
        });
  }

  /// Stream reports assigned to a specific authority
  Stream<List<ReportModel>> authorityReportsStream(String authorityUid) {
    return _firestore
        .collection(AppConstants.reportsCollection)
        .where('assignedAuthorityUid', isEqualTo: authorityUid)
        .snapshots()
        .map((snapshot) {
          final list = snapshot.docs
              .map((doc) => ReportModel.fromFirestore(doc))
              .toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  /// Get reports by user - using a separate user_reports collection
  Future<List<ReportModel>> getUserReports(String userUid) async {
    // Query from user's report references
    final userReportsSnap = await _firestore
        .collection(AppConstants.usersCollection)
        .doc(userUid)
        .collection('myReports')
        .orderBy('createdAt', descending: true)
        .get();

    final reportIds = userReportsSnap.docs.map((doc) => doc.id).toList();

    if (reportIds.isEmpty) return [];

    // Fetch actual reports (batch in groups of 10 for Firestore 'in' limit)
    final reports = <ReportModel>[];
    for (var i = 0; i < reportIds.length; i += 10) {
      final batch = reportIds.sublist(
        i,
        i + 10 > reportIds.length ? reportIds.length : i + 10,
      );
      final snapshot = await _firestore
          .collection(AppConstants.reportsCollection)
          .where(FieldPath.documentId, whereIn: batch)
          .get();
      reports.addAll(
        snapshot.docs.map((doc) => ReportModel.fromFirestore(doc)),
      );
    }

    reports.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return reports;
  }

  /// Stream a single report for real-time status tracking
  Stream<ReportModel?> reportStream(String reportId) {
    return _firestore
        .collection(AppConstants.reportsCollection)
        .doc(reportId)
        .snapshots()
        .map((doc) => doc.exists ? ReportModel.fromFirestore(doc) : null);
  }

  /// Get report by tracking ID
  Future<ReportModel?> getReportByTrackingId(String trackingId) async {
    final doc = await _firestore
        .collection(AppConstants.reportsCollection)
        .doc(trackingId)
        .get();

    return doc.exists ? ReportModel.fromFirestore(doc) : null;
  }

  /// Stream status log for a report
  Stream<List<StatusLogModel>> statusLogStream(String reportId) {
    return _firestore
        .collection(AppConstants.reportsCollection)
        .doc(reportId)
        .collection(AppConstants.reportStatusLogSubcollection)
        .orderBy('changedAt', descending: false)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => StatusLogModel.fromFirestore(doc))
              .toList(),
        );
  }

  /// Stream global count of resolved reports
  Stream<int> resolvedReportsCountStream() {
    return _firestore
        .collection(AppConstants.aggregatesCollection)
        .doc('global')
        .snapshots()
        .map((snapshot) {
          if (!snapshot.exists) return 0;
          final data = snapshot.data();
          if (data == null) return 0;
          return data['resolvedReports'] as int? ?? 0;
        });
  }

  // ─── Update Report Status ───

  /// Update report status (admin or authority)
  Future<void> updateReportStatus({
    required String reportId,
    required String newStatus,
    required String changedBy,
    required String changedByRole,
    String? note,
  }) async {
    final reportRef = _firestore
        .collection(AppConstants.reportsCollection)
        .doc(reportId);

    final reportDoc = await reportRef.get();
    if (!reportDoc.exists) throw Exception('Report not found.');

    final currentStatus = reportDoc.data()?['status'] ?? '';

    final batch = _firestore.batch();

    // Update report status
    final updates = <String, dynamic>{
      'status': newStatus,
      'updatedAt': Timestamp.now(),
    };
    if (newStatus == AppConstants.statusResolved ||
        newStatus == AppConstants.statusClosed) {
      updates['resolvedAt'] = Timestamp.now();
    }
    batch.update(reportRef, updates);

    _updateGlobalAggregatesStatusTransition(batch, currentStatus, newStatus);

    // Add status log entry
    final logRef = reportRef
        .collection(AppConstants.reportStatusLogSubcollection)
        .doc();
    batch.set(
      logRef,
      StatusLogModel(
        logId: logRef.id,
        reportId: reportId,
        previousStatus: currentStatus,
        newStatus: newStatus,
        changedBy: changedBy,
        changedByRole: changedByRole,
        note: note,
        changedAt: DateTime.now(),
      ).toFirestore(),
    );

    await batch.commit();

    // Trigger notification
    await _createStatusNotification(
      reportId: reportId,
      status: newStatus,
      title: 'Report Updated: $reportId',
      body:
          'Status changed to ${newStatus.toUpperCase().replaceAll('_', ' ')}.${note != null && note.isNotEmpty ? " Note: $note" : ""}',
    );
  }

  /// Assign a report to an authority (admin action)
  Future<void> assignToAuthority({
    required String reportId,
    required String authorityUid,
    required String adminUid,
  }) async {
    final reportRef = _firestore
        .collection(AppConstants.reportsCollection)
        .doc(reportId);

    final reportDoc = await reportRef.get();
    if (!reportDoc.exists) throw Exception('Report not found.');
    final currentStatus = reportDoc.data()?['status'] ?? '';

    final batch = _firestore.batch();

    batch.update(reportRef, {
      'assignedAuthorityUid': authorityUid,
      'assignedBy': adminUid,
      'status': AppConstants.statusAssigned,
      'updatedAt': Timestamp.now(),
    });

    _updateGlobalAggregatesStatusTransition(
      batch,
      currentStatus,
      AppConstants.statusAssigned,
    );

    // Update authority case count
    final authorityRef = _firestore
        .collection(AppConstants.authoritiesCollection)
        .doc(authorityUid);
    batch.update(authorityRef, {'assignedCaseCount': FieldValue.increment(1)});

    // Add status log
    final logRef = reportRef
        .collection(AppConstants.reportStatusLogSubcollection)
        .doc();
    batch.set(
      logRef,
      StatusLogModel(
        logId: logRef.id,
        reportId: reportId,
        previousStatus: '',
        newStatus: AppConstants.statusAssigned,
        changedBy: adminUid,
        changedByRole: 'admin',
        note: 'Assigned to authority',
        changedAt: DateTime.now(),
      ).toFirestore(),
    );

    await batch.commit();

    // Trigger notification to assigned Authority
    try {
      final authNotifRef = _firestore.collection('notifications').doc();
      await authNotifRef.set({
        'id': authNotifRef.id,
        'title': 'New Case Assigned: $reportId',
        'body': 'An Admin assigned report $reportId to you for investigation.',
        'timestamp': FieldValue.serverTimestamp(),
        'target': authorityUid,
        'senderId': adminUid,
        'senderRole': 'admin',
        'type': 'case_assigned',
        'reportId': reportId,
        'status': AppConstants.statusAssigned,
        'isRead': false,
      });
    } catch (e) {
      debugPrint('Failed to send notification to authority: $e');
    }

    // Trigger notification to Citizen
    await _createStatusNotification(
      reportId: reportId,
      status: AppConstants.statusAssigned,
      title: 'Report Assigned: $reportId',
      body: 'Your report has been assigned to an authority for investigation.',
    );
  }

  // ─── Mark Report as Fake ───

  /// Mark a report as fake (admin or authority).
  /// Increments the reporter's fake count. Auto-suspends at 3.
  Future<void> markAsFake({
    required String reportId,
    required String markedBy,
    required String markedByRole,
    String? note,
  }) async {
    final reportRef = _firestore
        .collection(AppConstants.reportsCollection)
        .doc(reportId);

    final reportDoc = await reportRef.get();
    if (!reportDoc.exists) throw Exception('Report not found.');
    final currentStatus = reportDoc.data()?['status'] ?? '';

    // Get the reporter's UID from the identity sub-collection
    final identitySnap = await reportRef
        .collection(AppConstants.reportIdentitySubcollection)
        .limit(1)
        .get();

    if (identitySnap.docs.isEmpty) {
      throw Exception('Reporter identity not found.');
    }

    final reporterUid = identitySnap.docs.first.id;

    final userRef = _firestore
        .collection(AppConstants.usersCollection)
        .doc(reporterUid);

    final userDoc = await userRef.get();
    final currentFakeCount = (userDoc.data()?['fakeReportCount'] ?? 0) as int;
    final newFakeCount = currentFakeCount + 1;
    final shouldSuspend = newFakeCount >= AppConstants.fakeReportThreshold;

    final batch = _firestore.batch();

    // Update report status to fake
    batch.update(reportRef, {
      'status': AppConstants.statusFake,
      'updatedAt': Timestamp.now(),
    });

    _updateGlobalAggregatesStatusTransition(
      batch,
      currentStatus,
      AppConstants.statusFake,
    );

    // Increment reporter's fake count and update status if suspended
    batch.update(userRef, {
      'fakeReportCount': newFakeCount,
      if (shouldSuspend) 'status': AppConstants.userSuspended,
      'updatedAt': Timestamp.now(),
    });

    // Add status log
    final logRef = reportRef
        .collection(AppConstants.reportStatusLogSubcollection)
        .doc();
    batch.set(
      logRef,
      StatusLogModel(
        logId: logRef.id,
        reportId: reportId,
        previousStatus: '',
        newStatus: AppConstants.statusFake,
        changedBy: markedBy,
        changedByRole: markedByRole,
        note: note ?? 'Marked as fake report',
        changedAt: DateTime.now(),
      ).toFirestore(),
    );

    await batch.commit();

    // Trigger notification
    await _createStatusNotification(
      reportId: reportId,
      status: AppConstants.statusFake,
      title: 'Report Flagged: $reportId',
      body:
          'Your report has been marked as invalid/fake. ${note != null && note.isNotEmpty ? "Reason: $note" : ""}',
    );
  }

  Future<void> _createStatusNotification({
    required String reportId,
    required String status,
    required String title,
    required String body,
  }) async {
    try {
      final reportRef = _firestore
          .collection(AppConstants.reportsCollection)
          .doc(reportId);
      final identitySnap = await reportRef
          .collection(AppConstants.reportIdentitySubcollection)
          .limit(1)
          .get();

      if (identitySnap.docs.isNotEmpty) {
        final reporterUid = identitySnap.docs.first.id;
        final notifRef = _firestore.collection('notifications').doc();
        await notifRef.set({
          'id': notifRef.id,
          'title': title,
          'body': body,
          'timestamp': FieldValue.serverTimestamp(),
          'target': reporterUid,
          'senderId': 'system',
          'senderRole': 'system',
          'type': 'case_update',
          'reportId': reportId,
          'status': status,
          'isRead': false,
        });
      }
    } catch (e) {
      debugPrint('Failed to create status notification: $e');
    }
  }

  /// Delete a report from Firestore, Realtime Database and Storage.
  Future<void> deleteReport(String reportId) async {
    await _reportRepository.deleteReportSync(reportId);
  }

  // ─── Aggregates ───

  /// Stream global aggregates for home screen floating stats
  Stream<Map<String, dynamic>?> globalAggregatesStream() {
    return _firestore
        .collection(AppConstants.aggregatesCollection)
        .doc('global')
        .snapshots()
        .map((doc) => doc.exists ? doc.data() : null);
  }

  /// Stream the identity of a report from the subcollection
  Stream<ReportIdentity?> reportIdentityStream(String reportId) {
    return _firestore
        .collection(AppConstants.reportsCollection)
        .doc(reportId)
        .collection(AppConstants.reportIdentitySubcollection)
        .snapshots()
        .map((snap) {
          if (snap.docs.isEmpty) return null;
          return ReportIdentity.fromFirestore(snap.docs.first);
        });
  }

  /// Performs photo metadata analysis on all uploaded media URLs and saves it back to the report.
  Future<Map<String, dynamic>?> analyzeAndSaveReportPhotos({
    required String reportId,
    required List<String> mediaUrls,
  }) async {
    if (mediaUrls.isEmpty) return null;

    // Analyze the first photo (representative of the evidence)
    final analysis = ImageAnalyzerService.analyzeImageUrl(mediaUrls.first);

    await _firestore
        .collection(AppConstants.reportsCollection)
        .doc(reportId)
        .update({'photoAnalysis': analysis});

    return analysis;
  }

  /// Recalculates and overwrites global aggregates by scanning all reports.
  /// Used at startup to ensure 100% accurate statistics for the user home screen.
  Future<void> recalculateGlobalAggregates() async {
    try {
      final reportsSnap = await _firestore
          .collection(AppConstants.reportsCollection)
          .get();

      int totalReports = 0;
      int resolvedReports = 0;
      int pendingReports = 0;
      final Map<String, int> categoryBreakdown = {};
      final Map<String, int> priorityBreakdown = {};
      final Map<String, int> statusBreakdown = {};
      final Map<String, int> districtBreakdown = {};

      for (final doc in reportsSnap.docs) {
        final data = doc.data();
        final status = data['status'] as String? ?? '';
        final category = data['category'] as String? ?? '';
        final priority = data['priority'] as String? ?? '';
        final district = data['district'] as String?;

        totalReports++;
        if (status == AppConstants.statusResolved ||
            status == AppConstants.statusClosed) {
          resolvedReports++;
        } else if (status != AppConstants.statusFake) {
          pendingReports++;
        }

        categoryBreakdown[category] = (categoryBreakdown[category] ?? 0) + 1;
        priorityBreakdown[priority] = (priorityBreakdown[priority] ?? 0) + 1;
        statusBreakdown[status] = (statusBreakdown[status] ?? 0) + 1;
        if (district != null && district.isNotEmpty) {
          districtBreakdown[district] = (districtBreakdown[district] ?? 0) + 1;
        }
      }

      final aggregateRef = _firestore
          .collection(AppConstants.aggregatesCollection)
          .doc('global');

      await aggregateRef.set({
        'totalReports': totalReports,
        'resolvedReports': resolvedReports,
        'pendingReports': pendingReports,
        'categoryBreakdown': categoryBreakdown,
        'priorityBreakdown': priorityBreakdown,
        'statusBreakdown': statusBreakdown,
        'districtBreakdown': districtBreakdown,
        'lastUpdated': Timestamp.now(),
      }, SetOptions(merge: true));
      debugPrint('Global aggregates successfully recalculated.');
    } catch (e) {
      debugPrint('Error recalculating global aggregates: $e');
    }
  }

  void _updateGlobalAggregatesStatusTransition(
    WriteBatch batch,
    String currentStatus,
    String newStatus,
  ) {
    if (currentStatus == newStatus) return;

    final aggregateRef = _firestore
        .collection(AppConstants.aggregatesCollection)
        .doc('global');

    final Map<String, dynamic> aggregateUpdates = {
      'lastUpdated': Timestamp.now(),
    };

    if (currentStatus.isNotEmpty) {
      aggregateUpdates['statusBreakdown.$currentStatus'] = FieldValue.increment(
        -1,
      );
    }
    if (newStatus.isNotEmpty) {
      aggregateUpdates['statusBreakdown.$newStatus'] = FieldValue.increment(1);
    }

    final bool currentIsSolvedOrDismissed =
        currentStatus == AppConstants.statusResolved ||
        currentStatus == AppConstants.statusClosed ||
        currentStatus == AppConstants.statusFake;
    final bool newIsSolvedOrDismissed =
        newStatus == AppConstants.statusResolved ||
        newStatus == AppConstants.statusClosed ||
        newStatus == AppConstants.statusFake;

    final bool currentIsResolved =
        currentStatus == AppConstants.statusResolved ||
        currentStatus == AppConstants.statusClosed;
    final bool newIsResolved =
        newStatus == AppConstants.statusResolved ||
        newStatus == AppConstants.statusClosed;

    // Adjust resolvedCount
    if (newIsResolved && !currentIsResolved) {
      aggregateUpdates['resolvedReports'] = FieldValue.increment(1);
    } else if (!newIsResolved && currentIsResolved) {
      aggregateUpdates['resolvedReports'] = FieldValue.increment(-1);
    }

    // Adjust pendingCount
    if (newIsSolvedOrDismissed && !currentIsSolvedOrDismissed) {
      aggregateUpdates['pendingReports'] = FieldValue.increment(-1);
    } else if (!newIsSolvedOrDismissed && currentIsSolvedOrDismissed) {
      aggregateUpdates['pendingReports'] = FieldValue.increment(1);
    }

    batch.set(aggregateRef, aggregateUpdates, SetOptions(merge: true));
  }
}
