import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

class VideoPreviewScreen extends StatefulWidget {
  final File videoFile;

  const VideoPreviewScreen({super.key, required this.videoFile});

  @override
  State<VideoPreviewScreen> createState() => _VideoPreviewScreenState();
}

class _VideoPreviewScreenState extends State<VideoPreviewScreen> {
  late VideoPlayerController videoController;

  final TextEditingController captionController = TextEditingController();

  bool isInitialized = false;

  @override
  void initState() {
    super.initState();

    // Prepare the selected clip before showing playback controls.
    initializeVideo();
  }

  Future<void> initializeVideo() async {
    videoController = VideoPlayerController.file(widget.videoFile);

    try {
      await videoController.initialize();

      if (!mounted) return;

      setState(() {
        isInitialized = true;
      });
    } catch (e) {
      debugPrint('VIDEO INITIALIZATION ERROR: $e');
    }
  }

  @override
  void dispose() {
    captionController.dispose();

    // The controller is only ready to dispose after successful initialization.
    if (isInitialized) {
      videoController.dispose();
    }

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,

      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Video Preview'),
      ),

      body: Column(
        children: [
          Expanded(
            child: Center(
              child: isInitialized
                  ? AspectRatio(
                      aspectRatio: videoController.value.aspectRatio,
                      child: VideoPlayer(videoController),
                    )
                  : const CircularProgressIndicator(color: Colors.white),
            ),
          ),

          if (isInitialized)
            IconButton(
              onPressed: () {
                setState(() {
                  if (videoController.value.isPlaying) {
                    videoController.pause();
                  } else {
                    videoController.play();
                  }
                });
              },
              icon: Icon(
                videoController.value.isPlaying
                    ? Icons.pause_circle
                    : Icons.play_circle,
                color: Colors.white,
                size: 50,
              ),
            ),

          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),

              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: captionController,
                      style: const TextStyle(color: Colors.white),
                      decoration: const InputDecoration(
                        hintText: 'Add a caption...',
                        hintStyle: TextStyle(color: Colors.white70),
                      ),
                    ),
                  ),

                  IconButton(
                    onPressed: () {
                      // A null result tells the caller not to upload this clip.
                      Navigator.pop(context, null);
                    },
                    icon: const Icon(Icons.close, color: Colors.white),
                  ),

                  IconButton(
                    onPressed: isInitialized
                        ? () {
                            videoController.pause();

                            // Return the caption to the chat before uploading.
                            Navigator.pop(
                              context,
                              captionController.text.trim(),
                            );
                          }
                        : null,
                    icon: const Icon(Icons.send, color: Colors.blue),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
