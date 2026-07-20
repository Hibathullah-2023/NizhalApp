import 'package:firebase_auth/firebase_auth.dart';

/// Base class for all structured application exceptions.
abstract class AppException implements Exception {
  final String message;
  final String? code;

  AppException(this.message, [this.code]);

  @override
  String toString() => message;
}

class AuthException extends AppException {
  AuthException(super.message, [super.code]);
}

class DatabaseException extends AppException {
  DatabaseException(super.message, [super.code]);
}

class NetworkException extends AppException {
  NetworkException(super.message, [super.code]);
}

class UnknownException extends AppException {
  UnknownException(super.message, [super.code]);
}

/// Utility to map raw exceptions to user-friendly structured AppExceptions.
class ExceptionMapper {
  static AppException map(dynamic error) {
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'user-not-found':
          return AuthException('No account found with this email.', error.code);
        case 'wrong-password':
        case 'invalid-credential':
          return AuthException('Invalid email or password.', error.code);
        case 'email-already-in-use':
          return AuthException('An account with this email already exists.', error.code);
        case 'weak-password':
          return AuthException('Password is too weak.', error.code);
        case 'network-request-failed':
          return NetworkException('Network connection failed. Please check your internet.', error.code);
        case 'too-many-requests':
          return AuthException('Too many login attempts. Please try again later.', error.code);
        case 'user-disabled':
          return AuthException('This account has been disabled.', error.code);
        default:
          return AuthException(error.message ?? 'Authentication error occurred.', error.code);
      }
    } else if (error is FirebaseException) {
      if (error.code == 'permission-denied') {
        return DatabaseException('You do not have permission to perform this operation.', error.code);
      }
      return DatabaseException(error.message ?? 'Database error occurred.', error.code);
    } else if (error is AppException) {
      return error;
    }
    
    final str = error.toString().toLowerCase();
    if (str.contains('network') || str.contains('socketexception') || str.contains('timeout')) {
      return NetworkException('Network timeout or connection issue. Please verify your connection.');
    }
    
    return UnknownException(error.toString());
  }
}
