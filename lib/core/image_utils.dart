import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:http/http.dart' as http;
import '../utils/platform_helper.dart';
import '../constants/app_ui_system.dart';

/// Utility helpers for working with report images.
///
/// Supports both legacy Firebase Storage URLs (https://...) and
/// new base64 data URIs (data:image/jpeg;base64,...).
class ImageUtils {
  ImageUtils._();

  /// Check whether [url] is a base64 data URI.
  static bool isDataUri(String url) => url.startsWith('data:');

  /// Decode a `data:image/...;base64,...` URI into raw bytes.
  static Uint8List dataUriToBytes(String dataUri) {
    // Format: data:image/jpeg;base64,/9j/4AAQ...
    final commaIndex = dataUri.indexOf(',');
    if (commaIndex == -1) {
      throw ArgumentError('Invalid data URI: missing comma separator');
    }
    return base64Decode(dataUri.substring(commaIndex + 1));
  }

  /// Encode raw image bytes into a data URI string.
  static String bytesToDataUri(
    Uint8List bytes, {
    String mimeType = 'image/jpeg',
  }) {
    return 'data:$mimeType;base64,${base64Encode(bytes)}';
  }

  /// Build an [Image] widget that automatically handles both data URIs and
  /// network URLs, with standard loading/error placeholders.
  static Widget buildReportImage(
    String url, {
    BoxFit fit = BoxFit.cover,
    double? width,
    double? height,
  }) {
    if (isDataUri(url)) {
      try {
        final bytes = dataUriToBytes(url);
        return Image.memory(
          bytes,
          fit: fit,
          width: width,
          height: height,
          errorBuilder: (context, error, stackTrace) {
            return const Center(
              child: Icon(Icons.broken_image, color: Colors.grey),
            );
          },
        );
      } catch (_) {
        return const Center(
          child: Icon(Icons.broken_image, color: Colors.grey),
        );
      }
    }

    // Legacy Firebase Storage URL
    return Image.network(
      url,
      fit: fit,
      width: width,
      height: height,
      errorBuilder: (context, error, stackTrace) {
        return const Center(
          child: Icon(Icons.broken_image, color: Colors.grey),
        );
      },
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return const Center(child: CircularProgressIndicator());
      },
    );
  }

  /// Download a report photo (supports both data URIs and Firebase Storage URLs)
  static Future<void> downloadImage(BuildContext context, String url, String filename) async {
    try {
      String dataUri;
      if (isDataUri(url)) {
        dataUri = url;
      } else {
        final response = await http.get(Uri.parse(url));
        if (response.statusCode != 200) {
          throw Exception(
            'Failed to download image (status: ${response.statusCode})',
          );
        }
        dataUri = bytesToDataUri(response.bodyBytes);
      }

      if (context.mounted) {
        downloadWebFile(context, dataUri, filename);
      }
    } catch (e) {
      if (context.mounted) {
        AppToast.show(context, message: 'Download failed: $e', isError: true);
      }
    }
  }

  /// Share a report photo (supports both data URIs and Firebase Storage URLs)
  static Future<void> shareImage(BuildContext context, String url, String filename) async {
    try {
      if (kIsWeb) {
        shareWebFile(context, url, filename);
      } else {
        Uint8List bytes;
        if (isDataUri(url)) {
          bytes = dataUriToBytes(url);
        } else {
          final response = await http.get(Uri.parse(url));
          if (response.statusCode != 200) {
            throw Exception(
              'Failed to download image (status: ${response.statusCode})',
            );
          }
          bytes = response.bodyBytes;
        }

        final xFile = XFile.fromData(
          bytes,
          mimeType: 'image/jpeg',
          name: filename,
        );

        await Share.shareXFiles([xFile], subject: 'Evidence Photo - $filename');
      }
    } catch (e) {
      if (context.mounted) {
        AppToast.show(context, message: 'Share failed: $e', isError: true);
      }
    }
  }
}
