import 'dart:io';

import 'package:flutter/material.dart';

import 'pages/viewer.dart';
import 'parsers.dart';
import 'system.dart';

/// A small picture of the file when it is an image or video, otherwise an icon.
class FileThumbnail extends StatelessWidget {
  const FileThumbnail(this.system, this.entry, {super.key, this.size = 40});

  final SystemService system;
  final FileEntry entry;
  final double size;

  Widget _icon(IconData icon) =>
      Icon(icon, size: size * 0.8, color: entry.hidden ? Colors.amber : null);

  @override
  Widget build(BuildContext context) {
    Widget child;
    if (entry.isDir) {
      child = _icon(Icons.folder);
    } else if (isImageName(entry.name)) {
      child = Image.file(
        File(entry.path),
        width: size,
        height: size,
        fit: BoxFit.cover,
        // Decoding at thumbnail size keeps large folders light on memory.
        cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
        errorBuilder: (_, _, _) => _icon(Icons.image_outlined),
      );
    } else if (isVideoName(entry.name)) {
      child = FutureBuilder(
        future: system.videoThumbnail(entry.path),
        builder: (context, snapshot) => snapshot.data == null
            ? _icon(Icons.movie_outlined)
            : Stack(
                alignment: Alignment.center,
                children: [
                  Image.memory(snapshot.data!, width: size, height: size, fit: BoxFit.cover),
                  Icon(Icons.play_circle_fill, size: size * 0.4, color: Colors.white),
                ],
              ),
      );
    } else {
      child = _icon(Icons.insert_drive_file_outlined);
    }
    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(borderRadius: BorderRadius.circular(8), child: Center(child: child)),
    );
  }
}

/// Shows an image or video where it is; returns false for other files.
bool previewMedia(BuildContext context, FileEntry entry) {
  final image = isImageName(entry.name);
  if (!image && !isVideoName(entry.name)) return false;
  Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) =>
          MediaViewer(file: File(entry.path), name: entry.name, isImage: image),
    ),
  );
  return true;
}
