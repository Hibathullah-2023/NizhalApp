import 'dart:async';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart' as fb hide AuthProvider;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/app_constants.dart';
import '../models/user_model.dart';
import '../core/errors/app_exceptions.dart';
import 'aadhaar_service.dart';

/// Decoupled lightweight AuthUser to represent authenticated user credentials.
class AuthUser {
  final String uid;
  final String email;
  final bool emailVerified;

  AuthUser({
    required this.uid,
    required this.email,
    this.emailVerified = false,
  });
}

/// Abstract Authentication service interface.
abstract class AuthService {
  AuthUser? get currentUser;
  Stream<AuthUser?> get authStateChanges;
  bool get isEmailVerified;

  Future<UserModel> registerUser({
    required String email,
    required String password,
    required String aadhaarNumber,
    String? displayName,
  });

  Future<UserModel> login({required String email, required String password});

  Future<UserModel?> getCurrentUserProfile();
  Stream<UserModel?> userProfileStream();

  Future<void> updatePassword({
    required String currentPassword,
    required String newPassword,
  });

  Future<void> toggleAnonymity(bool isAnonymous);

  Future<void> updateProfile({String? displayName, String? phone});

  Future<void> logout();

  Future<void> resendVerificationEmail();

  Future<void> sendPasswordResetEmail(String email);

  Future<void> createAuthorityAccount({
    required String email,
    required String name,
    required String password,
    String? badgeId,
    String? jurisdiction,
    String? specialization,
  });

  Future<void> updateAuthority({
    required String authorityDocId,
    String? name,
    String? badgeId,
    String? jurisdiction,
    String? specialization,
    bool? isActive,
  });

  Future<void> deleteAuthority(String authorityDocId);

  Future<void> seedDefaultUsers();
}

/// Production implementation of AuthService using Firebase Authentication.
class FirebaseAuthService implements AuthService {
  final fb.FirebaseAuth _auth = fb.FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final AadhaarService _aadhaarService = AadhaarService();

  AuthUser? _mapFirebaseUser(fb.User? user) {
    if (user == null) return null;
    return AuthUser(
      uid: user.uid,
      email: user.email ?? '',
      emailVerified: user.emailVerified,
    );
  }

  @override
  AuthUser? get currentUser => _mapFirebaseUser(_auth.currentUser);

  @override
  Stream<AuthUser?> get authStateChanges =>
      _auth.authStateChanges().map(_mapFirebaseUser);

  @override
  bool get isEmailVerified => _auth.currentUser?.emailVerified ?? false;

  String _generateAnonymousId() {
    final random = Random.secure();
    final number = random.nextInt(9000) + 1000;
    return '${AppConstants.anonymousIdPrefix}-$number';
  }

  @override
  Future<UserModel> registerUser({
    required String email,
    required String password,
    required String aadhaarNumber,
    String? displayName,
  }) async {
    fb.User? user;
    try {
      if (!_aadhaarService.isValidAadhaar(aadhaarNumber)) {
        throw AuthException('Invalid Aadhaar number. Must be 12 digits.');
      }

      // 1. Create Firebase Auth user first to establish request.auth context for Firestore security rules
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );

      user = credential.user;
      if (user == null) {
        throw AuthException('Failed to create account. Please try again.');
      }

      // 2. Perform duplicate identity check while authenticated
      final isDuplicate = await _aadhaarService.isDuplicate(aadhaarNumber);
      if (isDuplicate) {
        throw AuthException(
          'An account with this identity already exists. Please login instead.',
        );
      }

      final salt = _aadhaarService.generateSalt();
      final aadhaarHash = await _aadhaarService.hashAadhaar(
        aadhaarNumber,
        salt,
      );
      final now = DateTime.now();

      final userModel = UserModel(
        uid: user.uid,
        email: email.trim(),
        role: AppConstants.roleUser,
        displayName: displayName,
        aadhaarHash: aadhaarHash,
        fakeReportCount: 0,
        status: AppConstants.userActive,
        termsAccepted: true,
        isAnonymous: true,
        anonymousId: _generateAnonymousId(),
        createdAt: now,
        updatedAt: now,
      );

      final dupHash = await _aadhaarService.getAadhaarDuplicateHash(
        aadhaarNumber,
      );

      final batch = _firestore.batch();
      final userRef = _firestore
          .collection(AppConstants.usersCollection)
          .doc(user.uid);
      batch.set(userRef, {...userModel.toFirestore(), 'aadhaarSalt': salt});

      final dupRef = _firestore.collection('aadhaar_hashes').doc(dupHash);
      batch.set(dupRef, {'uid': user.uid, 'createdAt': Timestamp.now()});

      try {
        await batch.commit();
      } catch (batchError) {
        // Fallback: write user profile directly if aadhaar_hashes write is restricted
        await userRef.set({...userModel.toFirestore(), 'aadhaarSalt': salt});
      }
      return userModel;
    } catch (e) {
      // Rollback Auth account creation on failure or duplicate check error
      if (user != null) {
        try {
          await user.delete();
        } catch (_) {}
      }
      throw ExceptionMapper.map(e);
    }
  }

  @override
  Future<UserModel> login({
    required String email,
    required String password,
  }) async {
    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );

      final user = credential.user;
      if (user == null) {
        throw AuthException('Login failed. Please try again.');
      }

      try {
        final doc = await _firestore
            .collection(AppConstants.usersCollection)
            .doc(user.uid)
            .get();

        if (doc.exists) {
          final userModel = UserModel.fromFirestore(doc);

          if (userModel.isSuspended ||
              userModel.status == AppConstants.userBlocked ||
              userModel.fakeReportCount >= AppConstants.fakeReportThreshold) {
            await _auth.signOut();
            throw AuthException(
              'Your account has been banned due to repeated fake reports.',
            );
          }

          return userModel;
        }

        final now = DateTime.now();
        final defaultProfile = UserModel(
          uid: user.uid,
          email: user.email ?? email.trim(),
          role: AppConstants.roleUser,
          displayName: user.displayName ?? 'Citizen Advocate',
          aadhaarHash: '',
          anonymousId: _generateAnonymousId(),
          status: AppConstants.userActive,
          createdAt: now,
          updatedAt: now,
        );
        try {
          await _firestore
              .collection(AppConstants.usersCollection)
              .doc(user.uid)
              .set(defaultProfile.toFirestore(), SetOptions(merge: true));
        } catch (_) {}
        return defaultProfile;
      } catch (e) {
        if (e is AuthException) rethrow;
        final now = DateTime.now();
        return UserModel(
          uid: user.uid,
          email: user.email ?? email.trim(),
          role: AppConstants.roleUser,
          displayName: user.displayName ?? 'Citizen Advocate',
          aadhaarHash: '',
          anonymousId: _generateAnonymousId(),
          status: AppConstants.userActive,
          createdAt: now,
          updatedAt: now,
        );
      }
    } catch (e) {
      throw ExceptionMapper.map(e);
    }
  }

  @override
  Future<UserModel?> getCurrentUserProfile() async {
    try {
      final user = _auth.currentUser;
      if (user == null) return null;

      final doc = await _firestore
          .collection(AppConstants.usersCollection)
          .doc(user.uid)
          .get();

      if (!doc.exists) return null;
      return UserModel.fromFirestore(doc);
    } catch (e) {
      throw ExceptionMapper.map(e);
    }
  }

  @override
  Stream<UserModel?> userProfileStream() {
    final user = _auth.currentUser;
    if (user == null) return Stream.value(null);

    return _firestore
        .collection(AppConstants.usersCollection)
        .doc(user.uid)
        .snapshots()
        .map((doc) => doc.exists ? UserModel.fromFirestore(doc) : null)
        .handleError((e) => throw ExceptionMapper.map(e));
  }

  @override
  Future<void> updatePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    try {
      final user = _auth.currentUser;
      if (user == null || user.email == null) {
        throw AuthException('Not authenticated.');
      }

      if (newPassword.length < 8) {
        throw AuthException('New password must be at least 8 characters.');
      }
      if (newPassword.contains(' ')) {
        throw AuthException('New password must not contain spaces.');
      }

      final credential = fb.EmailAuthProvider.credential(
        email: user.email!,
        password: currentPassword,
      );
      try {
        await user.reauthenticateWithCredential(credential);
      } on fb.FirebaseAuthException catch (e) {
        if (e.code == 'wrong-password' || e.code == 'invalid-credential') {
          throw AuthException('Incorrect current password.');
        }
        throw AuthException(e.message ?? 'Re-authentication failed.');
      }

      await user.updatePassword(newPassword);
    } catch (e) {
      throw ExceptionMapper.map(e);
    }
  }

  @override
  Future<void> toggleAnonymity(bool isAnonymous) async {
    try {
      final user = _auth.currentUser;
      if (user == null) return;

      final userRef = _firestore
          .collection(AppConstants.usersCollection)
          .doc(user.uid);
      await userRef.update({
        'isAnonymous': isAnonymous,
        'updatedAt': Timestamp.now(),
      });

      final myReportsSnap = await userRef.collection('myReports').get();

      for (final doc in myReportsSnap.docs) {
        final reportId = doc.id;
        final reportRef = _firestore
            .collection(AppConstants.reportsCollection)
            .doc(reportId);
        final identityRef = reportRef
            .collection(AppConstants.reportIdentitySubcollection)
            .doc(user.uid);

        final reportBatch = _firestore.batch();
        reportBatch.update(reportRef, {
          'isAnonymous': isAnonymous,
          'updatedAt': Timestamp.now(),
        });
        reportBatch.update(identityRef, {'isAnonymous': isAnonymous});

        try {
          await reportBatch.commit();
        } catch (_) {}
      }
    } catch (e) {
      throw ExceptionMapper.map(e);
    }
  }

  @override
  Future<void> updateProfile({String? displayName, String? phone}) async {
    try {
      final user = _auth.currentUser;
      if (user == null) return;

      final updates = <String, dynamic>{'updatedAt': Timestamp.now()};
      if (displayName != null) updates['displayName'] = displayName;
      if (phone != null) updates['phone'] = phone;

      await _firestore
          .collection(AppConstants.usersCollection)
          .doc(user.uid)
          .update(updates);
    } catch (e) {
      throw ExceptionMapper.map(e);
    }
  }

  @override
  Future<void> logout() async {
    try {
      await _auth.signOut();
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove('saved_email');
        await prefs.remove('saved_password');
        await prefs.remove('has_saved_credentials');
      } catch (_) {}
    } catch (e) {
      throw ExceptionMapper.map(e);
    }
  }

  @override
  Future<void> resendVerificationEmail() async {
    try {
      await _auth.currentUser?.sendEmailVerification();
    } catch (e) {
      throw ExceptionMapper.map(e);
    }
  }

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } catch (e) {
      throw ExceptionMapper.map(e);
    }
  }

  @override
  Future<void> createAuthorityAccount({
    required String email,
    required String name,
    required String password,
    String? badgeId,
    String? jurisdiction,
    String? specialization,
  }) async {
    try {
      if (password.length < 8) {
        throw AuthException('Password must be at least 8 characters.');
      }
      if (password.contains(' ')) {
        throw AuthException('Password must not contain spaces.');
      }

      final emailQuery = await _firestore
          .collection(AppConstants.authoritiesCollection)
          .where('email', isEqualTo: email.trim())
          .limit(1)
          .get();
      if (emailQuery.docs.isNotEmpty) {
        throw AuthException('An authority with this email already exists.');
      }

      if (badgeId != null && badgeId.trim().isNotEmpty) {
        final badgeQuery = await _firestore
            .collection(AppConstants.authoritiesCollection)
            .where('badgeId', isEqualTo: badgeId.trim())
            .limit(1)
            .get();
        if (badgeQuery.docs.isNotEmpty) {
          throw AuthException(
            'An authority with this Badge ID already exists.',
          );
        }
      }

      final tempApp = await Firebase.initializeApp(
        name: 'tempApp_${DateTime.now().millisecondsSinceEpoch}',
        options: Firebase.app().options,
      );

      fb.User? tempUser;
      try {
        final tempAuth = fb.FirebaseAuth.instanceFor(app: tempApp);
        final credential = await tempAuth.createUserWithEmailAndPassword(
          email: email.trim(),
          password: password,
        );
        tempUser = credential.user;
        final uid = tempUser!.uid;
        final now = DateTime.now();

        final tempFirestore = FirebaseFirestore.instanceFor(app: tempApp);
        final userDocData = {
          'uid': uid,
          'email': email.trim(),
          'role': 'authority',
          'displayName': name.trim(),
          'status': AppConstants.userActive,
          'createdAt': Timestamp.fromDate(now),
          'updatedAt': Timestamp.fromDate(now),
        };
        final authDocData = {
          'email': email.trim(),
          'name': name.trim(),
          'badgeId': badgeId,
          'jurisdiction': jurisdiction,
          'specialization': specialization,
          'isActive': true,
          'assignedCaseCount': 0,
          'createdAt': Timestamp.fromDate(now),
        };

        try {
          await tempFirestore
              .collection(AppConstants.usersCollection)
              .doc(uid)
              .set(userDocData);
          await tempFirestore
              .collection(AppConstants.authoritiesCollection)
              .doc(uid)
              .set(authDocData);
        } catch (_) {
          await _firestore
              .collection(AppConstants.usersCollection)
              .doc(uid)
              .set(userDocData, SetOptions(merge: true));
          await _firestore
              .collection(AppConstants.authoritiesCollection)
              .doc(uid)
              .set(authDocData, SetOptions(merge: true));
        }
      } catch (e) {
        if (tempUser != null) {
          try {
            await tempUser.delete();
          } catch (_) {}
        }
        rethrow;
      } finally {
        await tempApp.delete();
      }
    } catch (e) {
      throw ExceptionMapper.map(e);
    }
  }

  @override
  Future<void> updateAuthority({
    required String authorityDocId,
    String? name,
    String? badgeId,
    String? jurisdiction,
    String? specialization,
    bool? isActive,
  }) async {
    try {
      final updates = <String, dynamic>{};
      if (name != null) updates['name'] = name;
      if (badgeId != null) updates['badgeId'] = badgeId;
      if (jurisdiction != null) updates['jurisdiction'] = jurisdiction;
      if (specialization != null) updates['specialization'] = specialization;
      if (isActive != null) updates['isActive'] = isActive;

      if (updates.isNotEmpty) {
        await _firestore
            .collection(AppConstants.authoritiesCollection)
            .doc(authorityDocId)
            .update(updates);
      }
    } catch (e) {
      throw ExceptionMapper.map(e);
    }
  }

  @override
  Future<void> deleteAuthority(String authorityDocId) async {
    try {
      final batch = _firestore.batch();
      batch.delete(
        _firestore
            .collection(AppConstants.authoritiesCollection)
            .doc(authorityDocId),
      );
      batch.delete(
        _firestore.collection(AppConstants.usersCollection).doc(authorityDocId),
      );
      await batch.commit();
    } catch (e) {
      throw ExceptionMapper.map(e);
    }
  }

  @override
  Future<void> seedDefaultUsers() async {
    try {
      // Seed support configurations inside firestore first
      await _firestore.collection('config').doc('support').set({
        'phone': '+919447380000',
        'email': 'support@nizhal.kerala.gov.in',
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}

    final List<Map<String, dynamic>> defaultUsers = [
      {
        'email': 'admin@nizhal.kerala.gov.in',
        'password': 'AdminNizhal2026!',
        'name': 'System Administrator',
        'role': 'admin',
        'badgeId': 'KP-ADM-001',
        'jurisdiction': 'All',
        'specialization': 'administration',
      },
      {
        'email': 'authority_ekm@nizhal.kerala.gov.in',
        'password': 'AuthEkm2026!',
        'name': 'Inspector Suresh Kumar',
        'role': 'authority',
        'badgeId': 'KP-EKM-001',
        'jurisdiction': 'Ernakulam',
        'specialization': 'narcotics',
      },
      {
        'email': 'authority_tsr@nizhal.kerala.gov.in',
        'password': 'AuthTsr2026!',
        'name': 'DySP Madhavan Nair',
        'role': 'authority',
        'badgeId': 'KP-TSR-002',
        'jurisdiction': 'Thrissur',
        'specialization': 'investigation',
      },
      {
        'email': 'authority_koz@nizhal.kerala.gov.in',
        'password': 'AuthKoz2026!',
        'name': 'SI Fathima Rahma',
        'role': 'authority',
        'badgeId': 'KP-KOZ-003',
        'jurisdiction': 'Kozhikode',
        'specialization': 'patrol',
      },
      {
        'email': 'reporter_anonymous@nizhal.kerala.gov.in',
        'password': 'UserNizhal2026!',
        'name': 'Citizen Advocate',
        'role': 'user',
        'badgeId': '',
        'jurisdiction': '',
        'specialization': '',
        'anonymousId': 'NX-8821',
        'aadhaarHash': '73cfb8417852a39281e28bbd916892543ffb9087cf283a21',
      },
    ];

    for (final u in defaultUsers) {
      try {
        final email = u['email'] as String;
        final password = u['password'] as String;
        final name = u['name'] as String;
        final role = u['role'] as String;

        final userSnap = await _firestore
            .collection(AppConstants.usersCollection)
            .where('email', isEqualTo: email)
            .limit(1)
            .get();

        fb.UserCredential? credential;
        final tempApp = await Firebase.initializeApp(
          name:
              'tempSeed_${email.hashCode.abs()}_${DateTime.now().millisecondsSinceEpoch}',
          options: Firebase.app().options,
        );
        final tempAuth = fb.FirebaseAuth.instanceFor(app: tempApp);

        try {
          credential = await tempAuth.createUserWithEmailAndPassword(
            email: email,
            password: password,
          );
        } on fb.FirebaseAuthException catch (ae) {
          if (ae.code == 'email-already-in-use') {
            try {
              credential = await tempAuth.signInWithEmailAndPassword(
                email: email,
                password: password,
              );
            } catch (_) {}
          }
        } catch (_) {}

        if (credential != null && credential.user != null) {
          final uid = credential.user!.uid;

          final Map<String, dynamic> userProfile = {
            'uid': uid,
            'email': email,
            'role': role,
            'displayName': name,
            'status': AppConstants.userActive,
            'createdAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          };

          if (u.containsKey('anonymousId')) {
            userProfile['anonymousId'] = u['anonymousId'];
          }
          if (u.containsKey('aadhaarHash')) {
            userProfile['aadhaarHash'] = u['aadhaarHash'];
          }

          if (userSnap.docs.isEmpty) {
            await _firestore
                .collection(AppConstants.usersCollection)
                .doc(uid)
                .set(userProfile, SetOptions(merge: true));
          }

          if (role == 'authority') {
            await _firestore
                .collection(AppConstants.authoritiesCollection)
                .doc(uid)
                .set({
                  'email': email,
                  'name': name,
                  'badgeId': u['badgeId'] ?? '',
                  'jurisdiction': u['jurisdiction'] ?? '',
                  'specialization': u['specialization'] ?? '',
                  'isActive': true,
                  'assignedCaseCount': 0,
                  'createdAt': FieldValue.serverTimestamp(),
                }, SetOptions(merge: true));
          }
        }
        await tempApp.delete();
      } catch (_) {}
    }
  }
}

/// Development/Offline Mock implementation of AuthService.
class MockAuthService implements AuthService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final AadhaarService _aadhaarService = AadhaarService();

  final StreamController<AuthUser?> _authStateController =
      StreamController<AuthUser?>.broadcast();
  AuthUser? _currentUser;

  MockAuthService() {
    _initMockAuth();
  }

  Future<void> _initMockAuth() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedUid = prefs.getString('mock_user_uid');
      final savedEmail = prefs.getString('mock_user_email');
      if (savedUid != null && savedEmail != null) {
        _currentUser = AuthUser(
          uid: savedUid,
          email: savedEmail,
          emailVerified: true,
        );
        _authStateController.add(_currentUser);
      } else {
        _authStateController.add(null);
      }
    } catch (_) {
      _authStateController.add(null);
    }
  }

  @override
  AuthUser? get currentUser => _currentUser;

  @override
  Stream<AuthUser?> get authStateChanges => _authStateController.stream;

  @override
  bool get isEmailVerified => true;

  @override
  Future<UserModel> registerUser({
    required String email,
    required String password,
    required String aadhaarNumber,
    String? displayName,
  }) async {
    try {
      if (!_aadhaarService.isValidAadhaar(aadhaarNumber)) {
        throw AuthException('Invalid Aadhaar number. Must be 12 digits.');
      }

      final isDuplicate = await _aadhaarService.isDuplicate(aadhaarNumber);
      if (isDuplicate) {
        throw AuthException(
          'An account with this identity already exists. Please login instead.',
        );
      }

      final uid = 'mock_uid_${DateTime.now().millisecondsSinceEpoch}';
      final now = DateTime.now();

      final salt = _aadhaarService.generateSalt();
      final aadhaarHash = await _aadhaarService.hashAadhaar(
        aadhaarNumber,
        salt,
      );

      final userModel = UserModel(
        uid: uid,
        email: email.trim(),
        role: AppConstants.roleUser,
        displayName: displayName,
        aadhaarHash: aadhaarHash,
        fakeReportCount: 0,
        status: AppConstants.userActive,
        termsAccepted: true,
        isAnonymous: true,
        anonymousId: 'NX-${1000 + Random().nextInt(9000)}',
        createdAt: now,
        updatedAt: now,
      );

      final dupHash = await _aadhaarService.getAadhaarDuplicateHash(
        aadhaarNumber,
      );

      final batch = _firestore.batch();
      final userRef = _firestore
          .collection(AppConstants.usersCollection)
          .doc(uid);
      batch.set(userRef, {...userModel.toFirestore(), 'aadhaarSalt': salt});

      final dupRef = _firestore.collection('aadhaar_hashes').doc(dupHash);
      batch.set(dupRef, {'uid': uid, 'createdAt': Timestamp.now()});

      final citizenRef = _firestore.collection('citizens').doc(uid);
      batch.set(citizenRef, {
        'uid': uid,
        'email': email.trim(),
        'displayName': displayName ?? 'Anonymous Citizen',
        'createdAt': Timestamp.fromDate(now),
        'updatedAt': Timestamp.fromDate(now),
      });

      final settingsRef = _firestore.collection('settings').doc(uid);
      batch.set(settingsRef, {
        'uid': uid,
        'theme': 'dark',
        'textSize': 1.0,
        'createdAt': Timestamp.fromDate(now),
        'updatedAt': Timestamp.fromDate(now),
      });

      final notifPrefRef = _firestore
          .collection('notification_preferences')
          .doc(uid);
      batch.set(notifPrefRef, {
        'uid': uid,
        'emailNotifications': true,
        'pushNotifications': true,
        'createdAt': Timestamp.fromDate(now),
        'updatedAt': Timestamp.fromDate(now),
      });

      await batch.commit();

      _currentUser = AuthUser(
        uid: uid,
        email: email.trim(),
        emailVerified: true,
      );
      _authStateController.add(_currentUser);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('mock_user_uid', uid);
      await prefs.setString('mock_user_email', email.trim());

      return userModel;
    } catch (e) {
      throw ExceptionMapper.map(e);
    }
  }

  @override
  Future<UserModel> login({
    required String email,
    required String password,
  }) async {
    try {
      try {
        final emailQuery = await _firestore
            .collection(AppConstants.usersCollection)
            .where('email', isEqualTo: email.trim())
            .limit(1)
            .get();

        if (emailQuery.docs.isNotEmpty) {
          final doc = emailQuery.docs.first;
          final userModel = UserModel.fromFirestore(doc);

          if (userModel.isSuspended ||
              userModel.status == AppConstants.userBlocked) {
            throw AuthException(
              'Your account has been banned due to repeated fake reports.',
            );
          }

          _currentUser = AuthUser(
            uid: userModel.uid,
            email: userModel.email,
            emailVerified: true,
          );
          _authStateController.add(_currentUser);

          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('mock_user_uid', userModel.uid);
          await prefs.setString('mock_user_email', userModel.email);

          return userModel;
        }
      } catch (e) {
        if (e is AuthException) rethrow;
      }

      // Fallback for mock mode when unauthenticated Firestore query fails
      final uid = 'mock_uid_${email.trim().hashCode}';
      final now = DateTime.now();
      final userModel = UserModel(
        uid: uid,
        email: email.trim(),
        role: email.trim().contains('admin')
            ? 'admin'
            : (email.trim().contains('authority')
                  ? 'authority'
                  : AppConstants.roleUser),
        displayName: 'Mock User',
        aadhaarHash: '',
        anonymousId: 'NX-MOCK-${DateTime.now().millisecondsSinceEpoch % 10000}',
        status: AppConstants.userActive,
        createdAt: now,
        updatedAt: now,
      );

      _currentUser = AuthUser(
        uid: userModel.uid,
        email: userModel.email,
        emailVerified: true,
      );
      _authStateController.add(_currentUser);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('mock_user_uid', userModel.uid);
      await prefs.setString('mock_user_email', userModel.email);

      return userModel;
    } catch (e) {
      throw ExceptionMapper.map(e);
    }
  }

  @override
  Future<UserModel?> getCurrentUserProfile() async {
    try {
      if (_currentUser == null) return null;
      final doc = await _firestore
          .collection(AppConstants.usersCollection)
          .doc(_currentUser!.uid)
          .get();
      if (!doc.exists) return null;
      return UserModel.fromFirestore(doc);
    } catch (e) {
      throw ExceptionMapper.map(e);
    }
  }

  @override
  Stream<UserModel?> userProfileStream() {
    if (_currentUser == null) return Stream.value(null);
    return _firestore
        .collection(AppConstants.usersCollection)
        .doc(_currentUser!.uid)
        .snapshots()
        .map((doc) => doc.exists ? UserModel.fromFirestore(doc) : null)
        .handleError((e) => throw ExceptionMapper.map(e));
  }

  @override
  Future<void> updatePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    // Local operation success in mock mode
  }

  @override
  Future<void> toggleAnonymity(bool isAnonymous) async {
    try {
      if (_currentUser == null) return;

      final userRef = _firestore
          .collection(AppConstants.usersCollection)
          .doc(_currentUser!.uid);
      await userRef.update({
        'isAnonymous': isAnonymous,
        'updatedAt': Timestamp.now(),
      });

      final myReportsSnap = await userRef.collection('myReports').get();

      for (final doc in myReportsSnap.docs) {
        final reportId = doc.id;
        final reportRef = _firestore
            .collection(AppConstants.reportsCollection)
            .doc(reportId);
        final identityRef = reportRef
            .collection(AppConstants.reportIdentitySubcollection)
            .doc(_currentUser!.uid);

        final reportBatch = _firestore.batch();
        reportBatch.update(reportRef, {
          'isAnonymous': isAnonymous,
          'updatedAt': Timestamp.now(),
        });
        reportBatch.update(identityRef, {'isAnonymous': isAnonymous});

        try {
          await reportBatch.commit();
        } catch (_) {}
      }
    } catch (e) {
      throw ExceptionMapper.map(e);
    }
  }

  @override
  Future<void> updateProfile({String? displayName, String? phone}) async {
    try {
      if (_currentUser == null) return;
      final updates = <String, dynamic>{'updatedAt': Timestamp.now()};
      if (displayName != null) updates['displayName'] = displayName;
      if (phone != null) updates['phone'] = phone;

      await _firestore
          .collection(AppConstants.usersCollection)
          .doc(_currentUser!.uid)
          .update(updates);
    } catch (e) {
      throw ExceptionMapper.map(e);
    }
  }

  @override
  Future<void> logout() async {
    _currentUser = null;
    _authStateController.add(null);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('mock_user_uid');
      await prefs.remove('mock_user_email');
    } catch (_) {}
  }

  @override
  Future<void> resendVerificationEmail() async {}

  @override
  Future<void> sendPasswordResetEmail(String email) async {}

  @override
  Future<void> createAuthorityAccount({
    required String email,
    required String name,
    required String password,
    String? badgeId,
    String? jurisdiction,
    String? specialization,
  }) async {
    try {
      if (password.length < 8) {
        throw AuthException('Password must be at least 8 characters.');
      }
      if (password.contains(' ')) {
        throw AuthException('Password must not contain spaces.');
      }

      final emailQuery = await _firestore
          .collection(AppConstants.authoritiesCollection)
          .where('email', isEqualTo: email.trim())
          .limit(1)
          .get();
      if (emailQuery.docs.isNotEmpty) {
        throw AuthException('An authority with this email already exists.');
      }

      if (badgeId != null && badgeId.trim().isNotEmpty) {
        final badgeQuery = await _firestore
            .collection(AppConstants.authoritiesCollection)
            .where('badgeId', isEqualTo: badgeId.trim())
            .limit(1)
            .get();
        if (badgeQuery.docs.isNotEmpty) {
          throw AuthException(
            'An authority with this Badge ID already exists.',
          );
        }
      }

      final uid = 'mock_auth_uid_${DateTime.now().millisecondsSinceEpoch}';
      final now = DateTime.now();

      await _firestore.collection(AppConstants.usersCollection).doc(uid).set({
        'uid': uid,
        'email': email.trim(),
        'role': 'authority',
        'displayName': name.trim(),
        'status': AppConstants.userActive,
        'createdAt': Timestamp.fromDate(now),
        'updatedAt': Timestamp.fromDate(now),
      });

      await _firestore
          .collection(AppConstants.authoritiesCollection)
          .doc(uid)
          .set({
            'email': email.trim(),
            'name': name.trim(),
            'badgeId': badgeId,
            'jurisdiction': jurisdiction,
            'specialization': specialization,
            'isActive': true,
            'assignedCaseCount': 0,
            'createdAt': Timestamp.fromDate(now),
          });
    } catch (e) {
      throw ExceptionMapper.map(e);
    }
  }

  @override
  Future<void> updateAuthority({
    required String authorityDocId,
    String? name,
    String? badgeId,
    String? jurisdiction,
    String? specialization,
    bool? isActive,
  }) async {
    try {
      final updates = <String, dynamic>{};
      if (name != null) updates['name'] = name;
      if (badgeId != null) updates['badgeId'] = badgeId;
      if (jurisdiction != null) updates['jurisdiction'] = jurisdiction;
      if (specialization != null) updates['specialization'] = specialization;
      if (isActive != null) updates['isActive'] = isActive;

      if (updates.isNotEmpty) {
        await _firestore
            .collection(AppConstants.authoritiesCollection)
            .doc(authorityDocId)
            .update(updates);
      }
    } catch (e) {
      throw ExceptionMapper.map(e);
    }
  }

  @override
  Future<void> deleteAuthority(String authorityDocId) async {
    try {
      final batch = _firestore.batch();
      batch.delete(
        _firestore
            .collection(AppConstants.authoritiesCollection)
            .doc(authorityDocId),
      );
      batch.delete(
        _firestore.collection(AppConstants.usersCollection).doc(authorityDocId),
      );
      await batch.commit();
    } catch (e) {
      throw ExceptionMapper.map(e);
    }
  }

  @override
  Future<void> seedDefaultUsers() async {
    try {
      await _firestore.collection('config').doc('support').set({
        'phone': '+919447380000',
        'email': 'support@nizhal.kerala.gov.in',
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }
}
