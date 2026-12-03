import 'dart:async';
import 'dart:io';

import 'package:audio_waveforms/audio_waveforms.dart';

import 'package:just_audio/just_audio.dart' as just_audio;
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:image_picker/image_picker.dart';

import '../image_preview_screen/image_preview_screen.dart';
import '../video_preview_screen/video_preview_screen.dart';
import '../../services/chat_service/chat_service.dart';
import '../../services/media_upload_service/media_upload_service.dart';

class ChatScreen extends StatefulWidget {
  final String otherUserId;
  final String otherUserName;

  const ChatScreen({
    super.key,
    required this.otherUserId,
    required this.otherUserName,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

String formatChatLastSeen(num? timestamp) {
  if (timestamp == null) return 'Last seen recently';

  final date = DateTime.fromMillisecondsSinceEpoch(timestamp.toInt()).toLocal();

  final now = DateTime.now();

  final today = DateTime(now.year, now.month, now.day);
  final yesterday = today.subtract(const Duration(days: 1));

  final seenDate = DateTime(date.year, date.month, date.day);

  final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
  final minute = date.minute.toString().padLeft(2, '0');
  final period = date.hour >= 12 ? 'PM' : 'AM';

  final time = '$hour:$minute $period';

  if (seenDate == today) {
    return 'Last seen today at $time';
  }

  if (seenDate == yesterday) {
    return 'Last seen yesterday at $time';
  }

  return 'Last seen ${date.day}/${date.month}/${date.year} at $time';
}

String formatMessageTime(Timestamp? timestamp) {
  if (timestamp == null) return '';

  final date = timestamp.toDate().toLocal();

  final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
  final minute = date.minute.toString().padLeft(2, '0');
  final period = date.hour >= 12 ? 'PM' : 'AM';

  return '$hour:$minute $period';
}

class _ChatScreenState extends State<ChatScreen> {
  final messageController = TextEditingController();
  StreamSubscription<QuerySnapshot>? readSubscription;
  final RecorderController recorderController = RecorderController();

  // ID of the text message currently being edited.
  String? editingMessageId;

  // Restore focus after the user chooses Edit from a message's action menu.
  final FocusNode messageFocusNode = FocusNode();

  StreamSubscription<Duration>? recordingDurationSubscription;

  Duration recordingDuration = Duration.zero;

  final just_audio.AudioPlayer audioPlayer = just_audio.AudioPlayer();

  bool isPlayingVoice = false;
  bool isSendingVoice = false;
  StreamSubscription<just_audio.PlayerState>? audioCompleteSubscription;

  bool isRecordingVoice = false;
  String? recordedAudioPath;

  bool isSending = false;
  Timer? typingTimer;
  final ImagePicker picker = ImagePicker();

  bool isUploadingImage = false;

  String formatRecordingDuration(Duration duration) {
    final minutes = duration.inMinutes.toString().padLeft(2, '0');

    final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');

    return '$minutes:$seconds';
  }

  // Save recordings locally first so they can be previewed before sending.
  Future<void> startVoiceRecording() async {
    try {
      final hasPermission = await recorderController.checkPermission();

      if (!hasPermission) {
        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Microphone permission is required')),
        );
        return;
      }

      final directory = await getTemporaryDirectory();

      final filePath =
          '${directory.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';

      recorderController.reset();

      await recorderController.record(path: filePath);

      if (!mounted) {
        await recorderController.stop();
        return;
      }

      recordingDurationSubscription?.cancel();

      recordingDurationSubscription = recorderController.onCurrentDuration
          .listen((duration) {
            if (!mounted) return;

            setState(() {
              recordingDuration = duration;
            });
          });

      setState(() {
        isRecordingVoice = true;
        recordingDuration = Duration.zero;
      });

      debugPrint('Recording started: $filePath');
    } catch (e) {
      debugPrint('Recording Start Error: $e');
    }
  }

  Future<void> stopVoiceRecording() async {
    try {
      if (!isRecordingVoice) return;

      final String? path = await recorderController.stop(false);

      await recordingDurationSubscription?.cancel();

      if (!mounted) return;

      setState(() {
        isRecordingVoice = false;
        recordedAudioPath = path;
      });

      if (path != null) {
        debugPrint('Voice recording saved: $path');
      }
    } catch (e) {
      debugPrint('Recording Stop Error: $e');

      if (!mounted) return;

      setState(() {
        isRecordingVoice = false;
      });
    }
  }

  Future<void> playRecordedVoice() async {
    try {
      if (recordedAudioPath == null) return;

      if (isPlayingVoice) {
        await audioPlayer.pause();

        if (!mounted) return;

        setState(() {
          isPlayingVoice = false;
        });
      } else {
        await audioPlayer.setFilePath(recordedAudioPath!);
        await audioPlayer.play();

        if (!mounted) return;

        setState(() {
          isPlayingVoice = true;
        });
      }
    } catch (e) {
      debugPrint('VOICE PLAY ERROR: $e');

      if (!mounted) return;

      setState(() {
        isPlayingVoice = false;
      });

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Audio playback failed: $e')));
    }
  }

  String get chatId {
    final currentUserId = FirebaseAuth.instance.currentUser!.uid;
    return ChatService.instance.getChatId(currentUserId, widget.otherUserId);
  }

  Future<String?> getOtherUserProfileImage() async {
    return ChatService.instance.getOtherUserProfileImage(widget.otherUserId);
  }

  Future<void> markMessagesAsRead() async {
    final currentUserId = FirebaseAuth.instance.currentUser!.uid;
    await ChatService.instance.markMessagesAsRead(
      chatId: chatId,
      currentUserId: currentUserId,
    );
  }

  Future<void> updateTypingStatus(bool isTyping) async {
    final currentUserId = FirebaseAuth.instance.currentUser!.uid;
    await ChatService.instance.updateTypingStatus(
      chatId: chatId,
      userId: currentUserId,
      isTyping: isTyping,
    );
  }

  void handleTyping(String value) {
    typingTimer?.cancel();

    if (value.trim().isEmpty) {
      updateTypingStatus(false);
      return;
    }

    updateTypingStatus(true);

    // Clear the typing indicator after a short pause in input.
    typingTimer = Timer(const Duration(seconds: 2), () {
      updateTypingStatus(false);
    });
  }

  // Let the user preview and caption a clip before uploading it to the chat.
  Future<void> pickVideo() async {
    try {
      final XFile? pickedVideo = await picker.pickVideo(
        source: ImageSource.gallery,
      );

      if (pickedVideo == null) return;

      final File videoFile = File(pickedVideo.path);

      if (!mounted) return;
      final String? caption = await Navigator.push<String>(
        context,
        MaterialPageRoute(
          builder: (context) => VideoPreviewScreen(videoFile: videoFile),
        ),
      );

      if (caption == null) return;

      setState(() {
        isUploadingImage = true;
      });

      final String? videoUrl = await MediaUploadService.instance.uploadVideo(
        videoFile,
      );

      if (videoUrl == null) {
        throw Exception('Video upload failed');
      }

      final currentUserId = FirebaseAuth.instance.currentUser!.uid;
      final videoChatId = ChatService.instance.getChatId(
        currentUserId,
        widget.otherUserId,
      );
      final chatUsers = [currentUserId, widget.otherUserId]..sort();
      await ChatService.instance.sendMessage(
        chatId: videoChatId,
        senderId: currentUserId,
        receiverId: widget.otherUserId,
        participants: chatUsers,
        type: 'video',
        mediaUrl: videoUrl,
        text: caption,
        lastMessage: caption.isNotEmpty ? '🎥 $caption' : '🎥 Video',
      );

      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Video sent successfully!')));
    } catch (e) {
      debugPrint('Video Sending Error: $e');

      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Video sending failed: $e')));
    } finally {
      if (mounted) {
        setState(() {
          isUploadingImage = false;
        });
      }
    }
  }

  // Let the user add a caption before uploading a gallery image.
  Future<void> pickImage() async {
    try {
      final XFile? selectedImage = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 80,
      );

      if (selectedImage == null) return;

      final imageFile = File(selectedImage.path);

      if (!mounted) return;
      final caption = await Navigator.push<String>(
        context,
        MaterialPageRoute(
          builder: (context) => ImagePreviewScreen(imageFile: imageFile),
        ),
      );

      if (caption == null) return;

      if (!mounted) return;

      setState(() {
        isUploadingImage = true;
      });

      final imageUrl = await MediaUploadService.instance.uploadImage(imageFile);

      if (imageUrl == null) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Image upload failed!')));
        return;
      }

      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) {
        throw Exception('No user is currently signed in.');
      }

      await ChatService.instance.sendMessage(
        chatId: chatId,
        senderId: currentUser.uid,
        receiverId: widget.otherUserId,
        type: 'image',
        mediaUrl: imageUrl,
        text: caption,
        lastMessage: caption.isNotEmpty ? '📷 $caption' : '📷 Photo',
      );

      debugPrint('IMAGE MESSAGE SENT SUCCESSFULLY');

      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Photo sent successfully')));
    } catch (e) {
      debugPrint('IMAGE PICKER ERROR: $e');

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not send image. Please try again.'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          isUploadingImage = false;
        });
      }
    }
  }

  // Reuse the image preview flow for photos captured with the camera.
  Future<void> takePhoto() async {
    try {
      final XFile? capturedImage = await picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 80,
      );

      if (capturedImage == null) return;

      if (!mounted) return;

      final imageFile = File(capturedImage.path);

      final caption = await Navigator.push<String>(
        context,
        MaterialPageRoute(
          builder: (context) => ImagePreviewScreen(imageFile: imageFile),
        ),
      );

      if (caption == null) return;

      if (!mounted) return;

      setState(() {
        isUploadingImage = true;
      });

      final imageUrl = await MediaUploadService.instance.uploadImage(imageFile);

      if (imageUrl == null) {
        throw Exception('Image upload failed');
      }

      final currentUser = FirebaseAuth.instance.currentUser;

      if (currentUser == null) {
        throw Exception('User not logged in');
      }

      await ChatService.instance.sendMessage(
        chatId: chatId,
        senderId: currentUser.uid,
        receiverId: widget.otherUserId,
        type: 'image',
        mediaUrl: imageUrl,
        text: caption,
        lastMessage: caption.isNotEmpty ? '📷 $caption' : '📷 Photo',
      );

      debugPrint('CAMERA IMAGE SENT SUCCESSFULLY');

      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Photo sent successfully')));
    } catch (e) {
      debugPrint('CAMERA ERROR: $e');

      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Could not send photo')));
    } finally {
      if (mounted) {
        setState(() {
          isUploadingImage = false;
        });
      }
    }
  }

  // Upload the recording and save its duration with the voice message.
  Future<void> sendVoiceMessage() async {
    if (recordedAudioPath == null || isSendingVoice) return;

    final audioFile = File(recordedAudioPath!);

    if (!await audioFile.exists()) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Recording file not found')));
      return;
    }

    final currentUser = FirebaseAuth.instance.currentUser;

    if (currentUser == null) return;

    final voiceDuration = recordingDuration.inMilliseconds;

    setState(() {
      isSendingVoice = true;
    });

    try {
      final audioUrl = await MediaUploadService.instance.uploadVoice(audioFile);

      if (audioUrl == null) {
        throw Exception('Voice upload failed');
      }

      await ChatService.instance.sendMessage(
        chatId: chatId,
        senderId: currentUser.uid,
        receiverId: widget.otherUserId,
        type: 'voice',
        mediaUrl: audioUrl,
        duration: voiceDuration,
        lastMessage: '🎤 Voice message',
      );

      // Clear the local draft only after the upload and message save succeed.
      await audioPlayer.stop();

      if (!mounted) return;

      setState(() {
        recordedAudioPath = null;
        isPlayingVoice = false;
        recordingDuration = Duration.zero;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Voice message sent successfully!')),
      );

      debugPrint('VOICE MESSAGE SAVED IN FIRESTORE');
    } catch (e) {
      debugPrint('VOICE SENDING ERROR: $e');

      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Voice sending failed: $e')));
    } finally {
      if (mounted) {
        setState(() {
          isSendingVoice = false;
        });
      }
    }
  }

  // Discard the local voice draft and reset its playback controls.
  Future<void> deleteRecordedVoice() async {
    try {
      await audioPlayer.stop();

      if (recordedAudioPath != null) {
        final audioFile = File(recordedAudioPath!);

        if (await audioFile.exists()) {
          await audioFile.delete();
        }
      }

      if (!mounted) return;

      setState(() {
        recordedAudioPath = null;
        isPlayingVoice = false;
        recordingDuration = Duration.zero;
      });

      debugPrint('VOICE RECORDING DELETED');
    } catch (e) {
      debugPrint('VOICE DELETE ERROR: $e');
    }
  }

  // Save edits to the selected text message and reset the composer.
  Future<void> updateMessage() async {
    final editedText = messageController.text.trim();

    if (editedText.isEmpty || editingMessageId == null || isSending) {
      return;
    }

    setState(() {
      isSending = true;
    });

    try {
      await ChatService.instance.updateMessage(
        chatId: chatId,
        messageId: editingMessageId!,
        text: editedText,
      );

      messageController.clear();

      setState(() {
        editingMessageId = null;
      });

      messageFocusNode.unfocus();

      typingTimer?.cancel();
      await updateTypingStatus(false);

      debugPrint('MESSAGE UPDATED SUCCESSFULLY');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Message edited successfully')),
      );
    } catch (e) {
      debugPrint('MESSAGE UPDATE ERROR: $e');

      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Message update failed: $e')));
    } finally {
      if (mounted) {
        setState(() {
          isSending = false;
        });
      }
    }
  }

  // The composer sends a new message or saves an edit, depending on its state.
  Future<void> sendMessage() async {
    if (editingMessageId != null) {
      await updateMessage();
      return;
    }
    final message = messageController.text.trim();

    if (message.isEmpty || isSending) return;

    setState(() {
      isSending = true;
    });

    try {
      final currentUser = FirebaseAuth.instance.currentUser!;

      await ChatService.instance.sendMessage(
        chatId: chatId,
        senderId: currentUser.uid,
        receiverId: widget.otherUserId,
        text: message,
        lastMessage: message,
      );

      messageController.clear();

      typingTimer?.cancel();
      await updateTypingStatus(false);
    } catch (e) {
      print("MESSAGE ERROR: $e");

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Message could not be sent")),
      );
    } finally {
      if (mounted) {
        setState(() {
          isSending = false;
        });
      }
    }
  }

  void showDeleteConfirmation(String messageId) {
    showDialog(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Delete message?'),

          content: const Text('Choose how you want to delete this message.'),

          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
              },
              child: const Text('Cancel'),
            ),

            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                deleteMessageForMe(messageId);
              },
              child: const Text('Delete for me'),
            ),

            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                deleteMessageForEveryone(messageId);
              },
              child: const Text(
                'Delete for everyone',
                style: TextStyle(color: Colors.red),
              ),
            ),
          ],
        );
      },
    );
  }

  // Hide this message only for the signed-in user.
  Future<void> deleteMessageForMe(String messageId) async {
    final userId = FirebaseAuth.instance.currentUser?.uid;

    if (userId == null) return;

    try {
      await ChatService.instance.deleteMessageForUser(
        chatId: chatId,
        messageId: messageId,
        userId: userId,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Message deleted for you')));
    } catch (e) {
      debugPrint('DELETE MESSAGE ERROR: $e');

      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Delete failed: $e')));
    }
  }

  // Keep the message bubble as a tombstone while removing its original content.
  Future<void> deleteMessageForEveryone(String messageId) async {
    try {
      await ChatService.instance.deleteMessageForEveryone(
        chatId: chatId,
        messageId: messageId,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Message deleted for everyone')),
      );
    } catch (e) {
      debugPrint('DELETE FOR EVERYONE ERROR: $e');

      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Delete failed: $e')));
    }
  }

  void showMessageOptions({
    required String messageId,
    required String currentText,
    required bool canEdit,
  }) {
    showModalBottomSheet(
      context: context,
      builder: (bottomSheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (canEdit)
                ListTile(
                  leading: const Icon(Icons.edit, color: Colors.blue),
                  title: const Text('Edit message'),
                  onTap: () {
                    Navigator.pop(bottomSheetContext);

                    setState(() {
                      editingMessageId = messageId;
                      messageController.text = currentText;
                    });

                    messageFocusNode.requestFocus();
                  },
                ),

              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
                title: const Text('Delete message'),
                onTap: () {
                  Navigator.pop(bottomSheetContext);

                  showDeleteConfirmation(messageId);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  void initState() {
    super.initState();

    // Reset the recording controls when voice playback reaches the end.
    audioCompleteSubscription = audioPlayer.playerStateStream.listen((state) {
      if (state.processingState == just_audio.ProcessingState.completed) {
        if (!mounted) return;

        setState(() {
          isPlayingVoice = false;
        });
      }
    });

    // Mark incoming messages as read whenever the conversation changes.
    readSubscription = ChatService.instance.watchMessages(chatId).listen((
      snapshot,
    ) {
      markMessagesAsRead();
    });
  }

  @override
  void dispose() {
    // Cancel timers and subscriptions so this screen leaves no active listeners.
    typingTimer?.cancel();
    recordingDurationSubscription?.cancel();
    recorderController.dispose();
    // Clear the typing indicator before closing the conversation.
    unawaited(updateTypingStatus(false));

    readSubscription?.cancel();
    messageController.dispose();
    audioCompleteSubscription?.cancel();
    unawaited(audioPlayer.dispose());

    messageFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId = FirebaseAuth.instance.currentUser!.uid;

    // The list is reversed, so fetch newest messages first.
    final messagesStream = ChatService.instance.watchMessages(
      chatId,
      orderByCreatedAt: true,
      descending: true,
    );

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,

        title: StreamBuilder<DatabaseEvent>(
          stream: ChatService.instance.watchUserStatus(widget.otherUserId),

          builder: (context, snapshot) {
            final data = snapshot.data?.snapshot.value;

            String statusText = 'Checking status...';
            Color statusColor = Colors.white70;

            if (data is Map) {
              final state = data['state'];
              final timestamp = data['last_changed'];

              if (state == 'online') {
                statusText = 'Online';
                statusColor = Colors.lightGreenAccent;
              } else {
                statusText = formatChatLastSeen(
                  timestamp is num ? timestamp : null,
                );
              }
            } else if (snapshot.hasData) {
              statusText = 'Offline';
            }

            return Row(
              children: [
                FutureBuilder<String?>(
                  future: getOtherUserProfileImage(),

                  builder: (context, imageSnapshot) {
                    final imageUrl = imageSnapshot.data;

                    return CircleAvatar(
                      radius: 20,
                      backgroundColor: Colors.white24,
                      backgroundImage: imageUrl != null && imageUrl.isNotEmpty
                          ? NetworkImage(imageUrl)
                          : null,
                      child: imageUrl == null || imageUrl.isEmpty
                          ? Text(
                              widget.otherUserName.isNotEmpty
                                  ? widget.otherUserName[0].toUpperCase()
                                  : '?',
                              style: const TextStyle(color: Colors.white),
                            )
                          : null,
                    );
                  },
                ),

                const SizedBox(width: 12),

                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.otherUserName,
                        style: const TextStyle(fontSize: 18),
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        statusText,
                        style: TextStyle(fontSize: 12, color: statusColor),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),

      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: messagesStream,

              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Center(child: Text("Error loading messages"));
                }

                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                final messages = snapshot.data!.docs;

                if (messages.isEmpty) {
                  return const Center(
                    child: Text("Say hello! Start your conversation."),
                  );
                }
                final visibleMessages = messages.where((message) {
                  final data = message.data() as Map<String, dynamic>;

                  final deletedFor = List<String>.from(
                    data['deletedFor'] ?? [],
                  );

                  return !deletedFor.contains(currentUserId);
                }).toList();

                return ListView.builder(
                  reverse: true,
                  itemCount: visibleMessages.length,
                  itemBuilder: (context, index) {
                    final data =
                        visibleMessages[index].data() as Map<String, dynamic>;

                    final messageId = visibleMessages[index].id;

                    final isMe = data['senderId'] == currentUserId;

                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,

                      onLongPress: isMe && data['isDeleted'] != true
                          ? () {
                              debugPrint('LONG PRESS MESSAGE: $messageId');

                              showMessageOptions(
                                messageId: messageId,
                                currentText: data['text'] ?? '',
                                canEdit:
                                    data['type'] == null ||
                                    data['type'] == 'text',
                              );
                            }
                          : null,

                      child: Align(
                        alignment: isMe
                            ? Alignment.centerRight
                            : Alignment.centerLeft,

                        child: Container(
                          margin: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5,
                          ),

                          padding: const EdgeInsets.all(12),

                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.of(context).size.width * 0.75,
                          ),

                          decoration: BoxDecoration(
                            color: data['isDeleted'] == true
                                ? Colors.grey.shade200
                                : isMe
                                ? Colors.blue
                                : Colors.grey.shade300,
                            borderRadius: BorderRadius.circular(15),
                          ),

                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // Keep a clear placeholder instead of deleted content.
                              if (data['isDeleted'] == true)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    'This message was deleted',
                                    style: const TextStyle(
                                      color: Colors.black54,
                                      fontSize: 13,
                                      fontStyle: FontStyle.italic,
                                    ),
                                  ),
                                )
                              // Show an image and its optional caption.
                              else if (data['type'] == 'image') ...[
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: Image.network(
                                    data['imageUrl'],
                                    width: 220,
                                    fit: BoxFit.cover,
                                    errorBuilder: (context, error, stackTrace) {
                                      return const SizedBox(
                                        width: 220,
                                        height: 150,
                                        child: Center(
                                          child: Text('Image failed to load'),
                                        ),
                                      );
                                    },
                                  ),
                                ),

                                if ((data['text'] ?? '')
                                    .toString()
                                    .isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      data['text'],
                                      style: TextStyle(
                                        color: isMe
                                            ? Colors.white
                                            : Colors.black87,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ),
                                ],
                              ]
                              // Show a playable video and its optional caption.
                              else if (data['type'] == 'video') ...[
                                VideoMessagePlayer(
                                  videoUrl: data['videoUrl'] ?? '',
                                ),

                                if ((data['text'] ?? '')
                                    .toString()
                                    .isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      data['text'],
                                      style: TextStyle(
                                        color: isMe
                                            ? Colors.white
                                            : Colors.black87,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ),
                                ],
                              ]
                              // Voice messages have their own playback controls.
                              else if (data['type'] == 'voice') ...[
                                VoiceMessageBubble(
                                  audioUrl: data['audioUrl'] ?? '',
                                  durationMs:
                                      (data['duration'] as num?)?.toInt() ?? 0,
                                  isMe: isMe,
                                ),
                              ]
                              // Text messages can also show an edited indicator.
                              else
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        data['text'] ?? '',
                                        style: TextStyle(
                                          color: isMe
                                              ? Colors.white
                                              : Colors.black87,
                                        ),
                                      ),

                                      if (data['isEdited'] == true)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 3,
                                          ),
                                          child: Text(
                                            'Edited',
                                            style: TextStyle(
                                              color: isMe
                                                  ? Colors.white70
                                                  : Colors.black54,
                                              fontSize: 10,
                                              fontStyle: FontStyle.italic,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),

                              const SizedBox(height: 5),

                              // Show when the message was sent and whether it was read.
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    formatMessageTime(
                                      data['createdAt'] as Timestamp?,
                                    ),
                                    style: TextStyle(
                                      color: isMe
                                          ? Colors.white70
                                          : Colors.black54,
                                      fontSize: 10,
                                    ),
                                  ),

                                  if (isMe) ...[
                                    const SizedBox(width: 4),
                                    Icon(
                                      Icons.done_all,
                                      size: 16,
                                      color: data['isRead'] == true
                                          ? Colors.lightBlueAccent
                                          : Colors.white70,
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          if (recordedAudioPath != null)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.grey.shade200,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  IconButton(
                    onPressed: isSendingVoice ? null : playRecordedVoice,
                    icon: Icon(
                      isPlayingVoice ? Icons.pause_circle : Icons.play_circle,
                      color: Colors.blue,
                      size: 35,
                    ),
                  ),

                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Voice message',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          formatRecordingDuration(recordingDuration),
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.black54,
                          ),
                        ),
                      ],
                    ),
                  ),

                  IconButton(
                    onPressed: isSendingVoice ? null : deleteRecordedVoice,
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                  ),

                  IconButton(
                    onPressed: isSendingVoice ? null : sendVoiceMessage,
                    icon: isSendingVoice
                        ? const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send, color: Colors.blue),
                  ),
                ],
              ),
            ),

          Container(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                IconButton(
                  onPressed: isUploadingImage ? null : pickImage,
                  icon: const Icon(Icons.image, color: Colors.blue, size: 28),
                ),

                IconButton(
                  onPressed: isUploadingImage ? null : takePhoto,
                  icon: const Icon(
                    Icons.camera_alt,
                    color: Colors.blue,
                    size: 28,
                  ),
                ),

                IconButton(
                  onPressed: isUploadingImage ? null : pickVideo,
                  icon: const Icon(
                    Icons.video_library,
                    color: Colors.blue,
                    size: 28,
                  ),
                ),

                Expanded(
                  child: isRecordingVoice
                      ? Row(
                          children: [
                            const Icon(Icons.mic, color: Colors.red),

                            const SizedBox(width: 8),

                            Text(
                              formatRecordingDuration(recordingDuration),
                              style: const TextStyle(
                                color: Colors.red,
                                fontWeight: FontWeight.bold,
                              ),
                            ),

                            const SizedBox(width: 10),

                            Expanded(
                              child: AudioWaveforms(
                                size: const Size(double.infinity, 45),
                                recorderController: recorderController,
                                waveStyle: const WaveStyle(),
                              ),
                            ),
                          ],
                        )
                      : TextField(
                          controller: messageController,
                          focusNode: messageFocusNode,
                          onChanged: handleTyping,
                          decoration: InputDecoration(
                            hintText: editingMessageId != null
                                ? 'Edit your message...'
                                : 'Type a message...',
                            border: const OutlineInputBorder(),
                          ),
                        ),
                ),

                const SizedBox(width: 4),

                IconButton(
                  onPressed: isRecordingVoice
                      ? stopVoiceRecording
                      : startVoiceRecording,
                  icon: Icon(
                    isRecordingVoice ? Icons.stop : Icons.mic,
                    color: isRecordingVoice ? Colors.red : Colors.blue,
                  ),
                ),

                IconButton(
                  onPressed: isSending ? null : sendMessage,
                  icon: Icon(
                    editingMessageId != null ? Icons.check : Icons.send,
                    color: Colors.blue,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// Plays remote video messages and displays loading or error feedback.
class VideoMessagePlayer extends StatefulWidget {
  final String videoUrl;

  const VideoMessagePlayer({super.key, required this.videoUrl});

  @override
  State<VideoMessagePlayer> createState() => _VideoMessagePlayerState();
}

class _VideoMessagePlayerState extends State<VideoMessagePlayer> {
  late VideoPlayerController controller;

  bool isInitialized = false;
  bool hasError = false;

  @override
  void initState() {
    super.initState();

    initializeVideo();
  }

  Future<void> initializeVideo() async {
    try {
      controller = VideoPlayerController.networkUrl(Uri.parse(widget.videoUrl));

      await controller.initialize();

      if (!mounted) return;

      setState(() {
        isInitialized = true;
      });
    } catch (e) {
      debugPrint('Video Player Error: $e');

      if (!mounted) return;

      setState(() {
        hasError = true;
      });
    }
  }

  @override
  void dispose() {
    if (isInitialized || hasError) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (hasError || widget.videoUrl.isEmpty) {
      return const SizedBox(
        width: 220,
        height: 150,
        child: Center(child: Text('Video failed to load')),
      );
    }

    if (!isInitialized) {
      return const SizedBox(
        width: 220,
        height: 150,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 220,
        child: AspectRatio(
          aspectRatio: controller.value.aspectRatio,
          child: Stack(
            alignment: Alignment.center,
            children: [
              VideoPlayer(controller),

              Container(color: Colors.black26),

              IconButton(
                iconSize: 50,
                color: Colors.white,
                icon: Icon(
                  controller.value.isPlaying
                      ? Icons.pause_circle
                      : Icons.play_circle,
                ),
                onPressed: () {
                  setState(() {
                    if (controller.value.isPlaying) {
                      controller.pause();
                    } else {
                      controller.play();
                    }
                  });
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String formatVoiceTime(Duration duration) {
  final minutes = duration.inMinutes.toString().padLeft(2, '0');
  final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');

  return '$minutes:$seconds';
}

// Streams playback progress so the voice message can be paused and scrubbed.
class VoiceMessageBubble extends StatefulWidget {
  final String audioUrl;
  final int durationMs;
  final bool isMe;

  const VoiceMessageBubble({
    super.key,
    required this.audioUrl,
    required this.durationMs,
    required this.isMe,
  });

  @override
  State<VoiceMessageBubble> createState() => _VoiceMessageBubbleState();
}

class _VoiceMessageBubbleState extends State<VoiceMessageBubble> {
  late final just_audio.AudioPlayer player;

  bool isLoaded = false;

  @override
  void initState() {
    super.initState();
    player = just_audio.AudioPlayer();
  }

  Future<void> togglePlayback() async {
    try {
      if (player.playing) {
        await player.pause();
        return;
      }

      if (!isLoaded) {
        await player.setUrl(widget.audioUrl);
        isLoaded = true;
      }

      if (player.processingState == just_audio.ProcessingState.completed) {
        await player.seek(Duration.zero);
      }

      await player.play();
    } catch (e) {
      debugPrint('VOICE PLAYBACK ERROR: $e');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not play voice message')),
      );
    }
  }

  Future<void> seekVoice(double percentage) async {
    if (!isLoaded) return;

    final duration = player.duration;

    if (duration == null) return;

    final position = Duration(
      milliseconds: (duration.inMilliseconds * percentage).round().clamp(
        0,
        duration.inMilliseconds,
      ),
    );

    await player.seek(position);
  }

  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mainColor = widget.isMe ? Colors.white : Colors.black87;
    final mutedColor = widget.isMe ? Colors.white70 : Colors.black54;

    return SizedBox(
      width: 230,
      child: StreamBuilder<just_audio.PlayerState>(
        stream: player.playerStateStream,
        builder: (context, playerSnapshot) {
          final isPlaying = playerSnapshot.data?.playing ?? false;

          return StreamBuilder<Duration>(
            stream: player.positionStream,
            initialData: Duration.zero,
            builder: (context, positionSnapshot) {
              final position = positionSnapshot.data ?? Duration.zero;

              return StreamBuilder<Duration?>(
                stream: player.durationStream,
                builder: (context, durationSnapshot) {
                  final actualDuration =
                      durationSnapshot.data ??
                      Duration(milliseconds: widget.durationMs);

                  final totalMilliseconds = actualDuration.inMilliseconds;

                  final progress = totalMilliseconds > 0
                      ? (position.inMilliseconds / totalMilliseconds)
                            .clamp(0.0, 1.0)
                            .toDouble()
                      : 0.0;

                  final remainingDuration = isLoaded && totalMilliseconds > 0
                      ? actualDuration
                      : Duration(milliseconds: widget.durationMs);

                  return Row(
                    children: [
                      IconButton(
                        onPressed: widget.audioUrl.isEmpty
                            ? null
                            : togglePlayback,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 42,
                          minHeight: 42,
                        ),
                        icon: Icon(
                          isPlaying
                              ? Icons.pause_circle_filled
                              : Icons.play_circle_fill,
                          size: 38,
                          color: mainColor,
                        ),
                      ),

                      const SizedBox(width: 8),

                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            LayoutBuilder(
                              builder: (context, constraints) {
                                return GestureDetector(
                                  onTapDown: (details) {
                                    if (!isLoaded ||
                                        constraints.maxWidth <= 0) {
                                      return;
                                    }

                                    final percentage =
                                        (details.localPosition.dx /
                                                constraints.maxWidth)
                                            .clamp(0.0, 1.0)
                                            .toDouble();

                                    seekVoice(percentage);
                                  },
                                  child: SizedBox(
                                    height: 32,
                                    width: double.infinity,
                                    child: CustomPaint(
                                      painter: VoiceWaveformPainter(
                                        progress: progress,
                                        playedColor: mainColor,
                                        unplayedColor: mutedColor,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),

                            const SizedBox(height: 3),

                            Text(
                              formatVoiceTime(
                                isPlaying || position > Duration.zero
                                    ? position
                                    : remainingDuration,
                              ),
                              style: TextStyle(color: mutedColor, fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}

// Colors waveform bars differently as playback moves through the recording.
class VoiceWaveformPainter extends CustomPainter {
  final double progress;
  final Color playedColor;
  final Color unplayedColor;

  VoiceWaveformPainter({
    required this.progress,
    required this.playedColor,
    required this.unplayedColor,
  });

  final List<double> bars = [
    8,
    15,
    22,
    12,
    27,
    18,
    10,
    24,
    30,
    16,
    11,
    25,
    19,
    29,
    13,
    22,
    9,
    17,
    28,
    14,
    23,
    11,
    19,
    30,
    15,
    24,
    10,
    20,
    13,
    26,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    const spacing = 3.0;

    final barWidth = (size.width - (bars.length - 1) * spacing) / bars.length;

    final playedPaint = Paint()
      ..color = playedColor
      ..strokeCap = StrokeCap.round
      ..strokeWidth = barWidth;

    final unplayedPaint = Paint()
      ..color = unplayedColor.withValues(alpha: 0.5)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = barWidth;

    for (int i = 0; i < bars.length; i++) {
      final x = i * (barWidth + spacing) + barWidth / 2;
      final height = bars[i].clamp(4.0, size.height);
      final top = (size.height - height) / 2;

      final paint = (i / bars.length) <= progress ? playedPaint : unplayedPaint;

      canvas.drawLine(Offset(x, top), Offset(x, top + height), paint);
    }
  }

  @override
  bool shouldRepaint(covariant VoiceWaveformPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.playedColor != playedColor ||
        oldDelegate.unplayedColor != unplayedColor;
  }
}
