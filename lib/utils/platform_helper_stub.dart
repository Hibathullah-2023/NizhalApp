import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../constants/app_ui_system.dart';

void downloadWebFile(BuildContext context, String dataUrl, String filename) async {
  try {
    final parts = dataUrl.split(',');
    final base64Str = parts.length > 1 ? parts[1] : parts[0];
    final bytes = base64Decode(base64Str.trim());
    
    final dir = Directory('/storage/emulated/0/Download');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final file = File('${dir.path}/$filename');
    await file.writeAsBytes(bytes);
    if (context.mounted) {
      AppToast.showSuccess(context, 'Saved to Downloads folder.');
    }
  } catch (e) {
    if (context.mounted) {
      AppToast.show(context, message: 'Download failed: $e', isError: true);
    }
  }
}

void shareWebFile(BuildContext context, String dataUrl, String filename) {
  // No-op stub for native mobile platforms
}
