// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'package:flutter/material.dart';
import '../constants/app_ui_system.dart';

void downloadWebFile(BuildContext context, String dataUrl, String filename) {
  try {
    final anchor = html.AnchorElement(href: dataUrl)
      ..setAttribute('download', filename)
      ..style.display = 'none';
    html.document.body?.children.add(anchor);
    anchor.click();
    anchor.remove();
    AppToast.showSuccess(context, 'Downloading started.');
  } catch (e) {
    AppToast.show(context, message: 'Download failed: $e', isError: true);
  }
}

void shareWebFile(BuildContext context, String dataUrl, String filename) {
  try {
    html.window.navigator.clipboard?.writeText(dataUrl);
    AppToast.showSuccess(context, 'Image URI copied to clipboard.');
  } catch (e) {
    AppToast.show(context, message: 'Share failed: $e', isError: true);
  }
}
