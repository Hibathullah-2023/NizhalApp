import 'package:flutter/material.dart';
import '../core/image_utils.dart';

class FullScreenImageViewer extends StatelessWidget {
  final String imageUrl;
  final String filename;

  const FullScreenImageViewer({
    super.key,
    required this.imageUrl,
    required this.filename,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text(
          filename,
          style: const TextStyle(color: Colors.white, fontSize: 16),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.download, color: Colors.white),
            tooltip: 'Download Photo',
            onPressed: () => ImageUtils.downloadImage(context, imageUrl, filename),
          ),
          IconButton(
            icon: const Icon(Icons.share, color: Colors.white),
            tooltip: 'Share Photo',
            onPressed: () => ImageUtils.shareImage(context, imageUrl, filename),
          ),
        ],
      ),
      body: Center(
        child: InteractiveViewer(
          minScale: 0.5,
          maxScale: 4.0,
          child: ImageUtils.buildReportImage(
            imageUrl,
            fit: BoxFit.contain,
            width: double.infinity,
            height: double.infinity,
          ),
        ),
      ),
    );
  }
}
