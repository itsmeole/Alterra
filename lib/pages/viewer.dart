import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Shows a temporary copy of an image, video or audio file.
class MediaViewer extends StatefulWidget {
  const MediaViewer({super.key, required this.file, required this.name, required this.isImage});

  final File file;
  final String name;
  final bool isImage;

  @override
  State<MediaViewer> createState() => _MediaViewerState();
}

class _MediaViewerState extends State<MediaViewer> {
  VideoPlayerController? _player;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (!widget.isImage) _open();
  }

  Future<void> _open() async {
    final player = VideoPlayerController.file(widget.file);
    _player = player;
    try {
      await player.initialize();
      await player.play();
    } catch (error) {
      _error = 'Format ini tidak bisa diputar';
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(title: Text(widget.name, overflow: TextOverflow.ellipsis)),
        body: SafeArea(child: Center(child: widget.isImage ? _image() : _video())),
      );

  Widget _image() => InteractiveViewer(
        maxScale: 8,
        child: Image.file(
          widget.file,
          errorBuilder: (context, error, stack) => const Text('Gambar tidak bisa ditampilkan'),
        ),
      );

  Widget _video() {
    final player = _player!;
    if (_error != null) return Text(_error!);
    if (!player.value.isInitialized) return const CircularProgressIndicator();
    final audioOnly = player.value.size.isEmpty;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (audioOnly)
          const Icon(Icons.music_note, size: 96)
        else
          Flexible(
            child: AspectRatio(
              aspectRatio: player.value.aspectRatio,
              child: VideoPlayer(player),
            ),
          ),
        VideoProgressIndicator(player, allowScrubbing: true, padding: const EdgeInsets.all(16)),
        ValueListenableBuilder(
          valueListenable: player,
          builder: (context, value, _) => IconButton.filled(
            iconSize: 36,
            onPressed: () => value.isPlaying ? player.pause() : player.play(),
            icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
          ),
        ),
      ],
    );
  }
}
