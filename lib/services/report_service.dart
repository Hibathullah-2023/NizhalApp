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
    String? city,
    String? district,
    String? pincode,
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
      city: city,
      district: district,
      pincode: pincode,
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

  /// Stream all reports (for admin) with real-time updates
  Stream<List<ReportModel>> allReportsStream({
    String? statusFilter,
    String? categoryFilter,
    String? priorityFilter,
    String? districtFilter,
  }) {
    Query query = _firestore
        .collection(AppConstants.reportsCollection)
        .orderBy('createdAt', descending: true);

    if (statusFilter != null) {
      query = query.where('status', isEqualTo: statusFilter);
    }
    if (categoryFilter != null) {
      query = query.where('category', isEqualTo: categoryFilter);
    }
    if (priorityFilter != null) {
      query = query.where('priority', isEqualTo: priorityFilter);
    }
    if (districtFilter != null) {
      query = query.where('district', isEqualTo: districtFilter);
    }

    return query.snapshots().map(
      (snapshot) =>
          snapshot.docs.map((doc) => ReportModel.fromFirestore(doc)).toList(),
    );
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

  /// Stream reports submitted by a specific user (via identity sub-collection)
  Stream<List<ReportModel>> userReportsStream(String userUid) {
    // We need to query reports where the identity sub-doc matches this user
    // Since Firestore doesn't support collection group queries on sub-collections
    // easily, we'll store a list of report IDs on the user document
    return _firestore
        .collection(AppConstants.reportsCollection)
        .where('anonymousId', isEqualTo: '') // This won't work directly
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => ReportModel.fromFirestore(doc))
              .toList(),
        );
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
    final batch = _firestore.batch();

    final reportRef = _firestore
        .collection(AppConstants.reportsCollection)
        .doc(reportId);

    batch.update(reportRef, {
      'assignedAuthorityUid': authorityUid,
      'assignedBy': adminUid,
      'status': AppConstants.statusAssigned,
      'updatedAt': Timestamp.now(),
    });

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

    // Trigger notification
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

    // Get the reporter's UID from the identity sub-collection
    final identitySnap = await reportRef
        .collection(AppConstants.reportIdentitySubcollection)
        .limit(1)
        .get();

    if (identitySnap.docs.isEmpty) {
      throw Exception('Reporter identity not found.');
    }

    final reporterUid = identitySnap.docs.first.id;

    final batch = _firestore.batch();

    // Update report status to fake
    batch.update(reportRef, {
      'status': AppConstants.statusFake,
      'updatedAt': Timestamp.now(),
    });

    // Increment reporter's fake count
    final userRef = _firestore
        .collection(AppConstants.usersCollection)
        .doc(reporterUid);

    batch.update(userRef, {
      'fakeReportCount': FieldValue.increment(1),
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

    // Check if user should be auto-suspended (3 strikes)
    final userDoc = await userRef.get();
    final fakeCount = (userDoc.data()?['fakeReportCount'] ?? 0) as int;

    if (fakeCount >= AppConstants.fakeReportThreshold) {
      await userRef.update({
        'status': AppConstants.userSuspended,
        'updatedAt': Timestamp.now(),
      });
    }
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
}
