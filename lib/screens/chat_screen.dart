import 'dart:async';
import 'dart:io';
import 'dart:convert';

import 'package:record/record.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:image_picker/image_picker.dart';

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
  final AudioRecorder audioRecorder = AudioRecorder();

  bool isRecordingVoice = false;
  String? recordedAudioPath;

  bool isSending = false;
  Timer? typingTimer;
  final ImagePicker picker = ImagePicker();

  bool isUploadingImage = false;

  Future<void> startVoiceRecording() async {
    try {
      // Step 1: Microphone permission check
      final bool hasPermission = await audioRecorder.hasPermission();

      if (!hasPermission) {
        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Microphone permission is required')),
        );
        return;
      }

      // Step 2: Temporary folder ka path lena
      final directory = await getTemporaryDirectory();

      // Step 3: Recording file ka unique naam
      final String filePath =
          '${directory.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';

      // Step 4: Recording start
      await audioRecorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 128000,
          sampleRate: 44100,
          numChannels: 1,
        ),
        path: filePath,
      );

      if (!mounted) {
        await audioRecorder.cancel();
        return;
      }

      setState(() {
        isRecordingVoice = true;
      });

      debugPrint('Voice recording started: $filePath');
    } catch (e) {
      debugPrint('Recording Start Error: $e');
    }
  }

  Future<void> stopVoiceRecording() async {
    try {
      if (!isRecordingVoice) return;

      // Recording stop
      final String? path = await audioRecorder.stop();

      if (!mounted) return;

      setState(() {
        isRecordingVoice = false;
        recordedAudioPath = path;
      });

      if (path != null) {
        debugPrint('Voice recording saved: $path');

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Voice recording completed!')),
        );
      }
    } catch (e) {
      debugPrint('Recording Stop Error: $e');

      if (!mounted) return;

      setState(() {
        isRecordingVoice = false;
      });
    }
  }

  final FirebaseDatabase database = FirebaseDatabase.instanceFor(
    app: Firebase.app(),
    databaseURL: 'https://my-chat-app-b3ff3-default-rtdb.firebaseio.com/',
  );

  DatabaseReference get myTypingRef {
    final currentUserId = FirebaseAuth.instance.currentUser!.uid;
    return database.ref('typing/$chatId/$currentUserId');
  }

  DatabaseReference get otherTypingRef {
    return database.ref('typing/$chatId/${widget.otherUserId}');
  }

  String get chatId {
    final currentUserId = FirebaseAuth.instance.currentUser!.uid;

    final ids = [currentUserId, widget.otherUserId];

    ids.sort();

    return ids.join('_');
  }

  Future<String?> getOtherUserProfileImage() async {
    try {
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(widget.otherUserId)
          .get();

      final data = userDoc.data();

      return data?['profileImage']?.toString();
    } catch (e) {
      debugPrint('Profile image error: $e');
      return null;
    }
  }

  Future<void> markMessagesAsRead() async {
    try {
      final currentUserId = FirebaseAuth.instance.currentUser!.uid;

      final messagesRef = FirebaseFirestore.instance
          .collection('chats')
          .doc(chatId)
          .collection('messages');

      final unreadMessages = await messagesRef
          .where('receiverId', isEqualTo: currentUserId)
          .where('isRead', isEqualTo: false)
          .get();

      final batch = FirebaseFirestore.instance.batch();

      for (final doc in unreadMessages.docs) {
        batch.update(doc.reference, {
          'isRead': true,
          'readAt': FieldValue.serverTimestamp(),
        });
      }

      if (unreadMessages.docs.isNotEmpty) {
        await batch.commit();
        print('Messages marked as READ!');
      }
    } catch (e) {
      print('READ RECEIPT ERROR: $e');
    }
  }

  Future<void> updateTypingStatus(bool isTyping) async {
    try {
      await myTypingRef.set(isTyping);
    } catch (e) {
      print('TYPING STATUS ERROR: $e');
    }
  }

  void handleTyping(String value) {
    typingTimer?.cancel();

    if (value.trim().isEmpty) {
      updateTypingStatus(false);
      return;
    }

    updateTypingStatus(true);

    // Agar 2 seconds tak typing na ho,
    // to status automatically false ho jayega.
    typingTimer = Timer(const Duration(seconds: 2), () {
      updateTypingStatus(false);
    });
  }

  Future<String?> uploadVideoToCloudinary(File videoFile) async {
    try {
      final url = Uri.parse(
        'https://api.cloudinary.com/v1_1/gogydhsb/video/upload',
      );

      final request = http.MultipartRequest('POST', url);
      request.fields['upload_preset'] = 'chat_app_profile';
      request.files.add(
        await http.MultipartFile.fromPath('file', videoFile.path),
      );

      final response = await request.send();
      final responseData = await response.stream.bytesToString();

      if (response.statusCode == 200) {
        final decodedData = jsonDecode(responseData);
        final videoUrl = decodedData['secure_url'];

        debugPrint('VIDEO UPLOADED: $videoUrl');
        return videoUrl;
      } else {
        debugPrint('CLOUDINARY VIDEO ERROR: $responseData');
        return null;
      }
    } catch (e) {
      debugPrint('VIDEO UPLOAD ERROR: $e');
      return null;
    }
  }

  Future<void> pickVideo() async {
    try {
      // 1. Gallery se video select karein
      final XFile? pickedVideo = await picker.pickVideo(
        source: ImageSource.gallery,
      );

      if (pickedVideo == null) return;

      final File videoFile = File(pickedVideo.path);

      // 2. Video preview screen open karein
      final String? caption = await Navigator.push<String>(
        context,
        MaterialPageRoute(
          builder: (context) => VideoPreviewScreen(videoFile: videoFile),
        ),
      );

      // User ne cancel kar diya
      if (caption == null) return;

      setState(() {
        isUploadingImage = true;
      });

      // 3. Cloudinary par video upload karein
      final String? videoUrl = await uploadVideoToCloudinary(videoFile);

      if (videoUrl == null) {
        throw Exception('Video upload failed');
      }

      // 4. Chat ID
      final List<String> chatUsers = [
        FirebaseAuth.instance.currentUser!.uid,
        widget.otherUserId,
      ];

      chatUsers.sort();

      final String chatId = chatUsers.join('_');
      // 5. Chat document update karein
      final chatRef = FirebaseFirestore.instance
          .collection('chats')
          .doc(chatId);

      await chatRef.set({
        'participants': chatUsers,
        'lastMessage': caption.isNotEmpty ? '🎥 $caption' : '🎥 Video',
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      // 6. Video message Firestore mein save karein
      await chatRef.collection('messages').add({
        'senderId': FirebaseAuth.instance.currentUser!.uid,
        'receiverId': widget.otherUserId,
        'type': 'video',
        'videoUrl': videoUrl,
        'text': caption,
        'createdAt': FieldValue.serverTimestamp(),
        'isRead': false,
        'readAt': null,
      });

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

  Future<void> pickImage() async {
    try {
      // Step 1: Open the phone gallery.
      final XFile? selectedImage = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 80,
      );

      // User cancelled the gallery.
      if (selectedImage == null) return;

      // Create image file.
      final imageFile = File(selectedImage.path);

      // Open image preview screen.
      final caption = await Navigator.push<String>(
        context,
        MaterialPageRoute(
          builder: (context) => ImagePreviewScreen(imageFile: imageFile),
        ),
      );

      // User cancelled preview.
      if (caption == null) return;

      if (!mounted) return;

      setState(() {
        isUploadingImage = true;
      });

      // Step 2: Upload the selected image to Cloudinary.
      final imageUrl = await uploadImageToCloudinary(imageFile);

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

      final chatRef = FirebaseFirestore.instance
          .collection('chats')
          .doc(chatId);

      // Step 3: Create/update the chat document BEFORE adding its message.
      await chatRef.set({
        'participants': [currentUser.uid, widget.otherUserId],
        'lastMessage': caption.isNotEmpty ? '📷 $caption' : '📷 Photo',
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      // Step 4: Save the image message exactly ONCE.
      await chatRef.collection('messages').add({
        'senderId': currentUser.uid,
        'receiverId': widget.otherUserId,
        'type': 'image',
        'imageUrl': imageUrl,
        'text': caption,
        'createdAt': FieldValue.serverTimestamp(),
        'isRead': false,
        'readAt': null,
      });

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

  Future<void> takePhoto() async {
    try {
      // Step 1: Open phone camera.
      final XFile? capturedImage = await picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 80,
      );

      // User cancelled camera.
      if (capturedImage == null) return;

      if (!mounted) return;

      // Step 2: Convert image into File.
      final imageFile = File(capturedImage.path);

      // Step 3: Open existing image preview screen.
      final caption = await Navigator.push<String>(
        context,
        MaterialPageRoute(
          builder: (context) => ImagePreviewScreen(imageFile: imageFile),
        ),
      );

      // User cancelled preview.
      if (caption == null) return;

      if (!mounted) return;

      setState(() {
        isUploadingImage = true;
      });

      // Step 4: Upload image to Cloudinary.
      final imageUrl = await uploadImageToCloudinary(imageFile);

      if (imageUrl == null) {
        throw Exception('Image upload failed');
      }

      final currentUser = FirebaseAuth.instance.currentUser;

      if (currentUser == null) {
        throw Exception('User not logged in');
      }

      // Step 5: Save chat information.
      final chatRef = FirebaseFirestore.instance
          .collection('chats')
          .doc(chatId);

      await chatRef.set({
        'participants': [currentUser.uid, widget.otherUserId],
        'lastMessage': caption.isNotEmpty ? '📷 $caption' : '📷 Photo',
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      // Step 6: Save image message.
      await chatRef.collection('messages').add({
        'senderId': currentUser.uid,
        'receiverId': widget.otherUserId,
        'type': 'image',
        'imageUrl': imageUrl,
        'text': caption,
        'createdAt': FieldValue.serverTimestamp(),
        'isRead': false,
        'readAt': null,
      });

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

  Future<String?> uploadImageToCloudinary(File imageFile) async {
    try {
      final url = Uri.parse(
        'https://api.cloudinary.com/v1_1/gogydhsb/image/upload',
      );

      final request = http.MultipartRequest('POST', url);

      request.fields['upload_preset'] = 'chat_app_profile';

      request.files.add(
        await http.MultipartFile.fromPath('file', imageFile.path),
      );

      final response = await request.send();

      final responseData = await response.stream.bytesToString();

      if (response.statusCode == 200) {
        final decodedData = jsonDecode(responseData);

        final imageUrl = decodedData['secure_url'];

        debugPrint('CHAT IMAGE UPLOADED: $imageUrl');

        return imageUrl;
      } else {
        debugPrint('CLOUDINARY ERROR: $responseData');
        return null;
      }
    } catch (e) {
      debugPrint('IMAGE UPLOAD ERROR: $e');
      return null;
    }
  }

  Future<void> sendMessage() async {
    final message = messageController.text.trim();

    if (message.isEmpty || isSending) return;

    setState(() {
      isSending = true;
    });

    try {
      final currentUser = FirebaseAuth.instance.currentUser!;

      final chatRef = FirebaseFirestore.instance
          .collection('chats')
          .doc(chatId);

      // Create or update chat information
      await chatRef.set({
        'participants': [currentUser.uid, widget.otherUserId],
        'lastMessage': message,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      // Save message
      await chatRef.collection('messages').add({
        'senderId': currentUser.uid,
        'receiverId': widget.otherUserId,
        'text': message,
        'createdAt': FieldValue.serverTimestamp(),
        'isRead': false,
        'readAt': null,
      });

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

  @override
  void initState() {
    super.initState();

    final messagesRef = FirebaseFirestore.instance
        .collection('chats')
        .doc(chatId)
        .collection('messages');

    readSubscription = messagesRef.snapshots().listen((snapshot) {
      markMessagesAsRead();
    });
  }

  @override
  void dispose() {
    // Cancel any pending typing timer when leaving the chat screen.
    typingTimer?.cancel();
    unawaited(audioRecorder.dispose());
    // Stop the typing indicator so it does not remain active for the other user.
    unawaited(updateTypingStatus(false));

    readSubscription?.cancel();
    messageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId = FirebaseAuth.instance.currentUser!.uid;

    final messagesRef = FirebaseFirestore.instance
        .collection('chats')
        .doc(chatId)
        .collection('messages')
        .orderBy('createdAt', descending: true);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,

        title: StreamBuilder<DatabaseEvent>(
          stream: database.ref('status/${widget.otherUserId}').onValue,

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
          // Messages list
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: messagesRef.snapshots(),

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

                return ListView.builder(
                  reverse: true,
                  itemCount: messages.length,

                  itemBuilder: (context, index) {
                    final data = messages[index].data() as Map<String, dynamic>;

                    final isMe = data['senderId'] == currentUserId;

                    return Align(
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
                          color: isMe ? Colors.blue : Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(15),
                        ),

                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // IMAGE MESSAGE
                            if (data['type'] == 'image') ...[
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
                            // VIDEO MESSAGE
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
                            // NORMAL TEXT MESSAGE
                            else
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  data['text'] ?? '',
                                  style: TextStyle(
                                    color: isMe ? Colors.white : Colors.black87,
                                  ),
                                ),
                              ),

                            const SizedBox(height: 5),

                            // MESSAGE TIME AND READ RECEIPTS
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
                    );
                  },
                );
              },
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

                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: messageController,
                        onChanged: handleTyping,
                        decoration: const InputDecoration(
                          hintText: "Type a message...",
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),

                    const SizedBox(width: 8),

                    // Voice recording button
                    IconButton(
                      onPressed: isRecordingVoice
                          ? stopVoiceRecording
                          : startVoiceRecording,
                      icon: Icon(
                        isRecordingVoice ? Icons.stop : Icons.mic,
                        color: isRecordingVoice ? Colors.red : Colors.blue,
                      ),
                    ),

                    // Send text button
                    IconButton(
                      onPressed: isSending ? null : sendMessage,
                      icon: const Icon(Icons.send, color: Colors.blue),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ImagePreviewScreen extends StatefulWidget {
  final File imageFile;

  const ImagePreviewScreen({super.key, required this.imageFile});

  @override
  State<ImagePreviewScreen> createState() => _ImagePreviewScreenState();
}

class _ImagePreviewScreenState extends State<ImagePreviewScreen> {
  // Controller for caption input.
  final TextEditingController captionController = TextEditingController();

  @override
  void dispose() {
    captionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,

      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Preview Image'),
      ),

      body: Column(
        children: [
          // Selected image preview.
          Expanded(
            child: Center(
              child: InteractiveViewer(
                child: Image.file(widget.imageFile, fit: BoxFit.contain),
              ),
            ),
          ),

          // Caption input and send button.
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),

              child: Row(
                children: [
                  // Caption field.
                  Expanded(
                    child: TextField(
                      controller: captionController,
                      style: const TextStyle(color: Colors.white),
                      minLines: 1,
                      maxLines: 4,

                      decoration: InputDecoration(
                        hintText: 'Add a caption...',
                        hintStyle: const TextStyle(color: Colors.white70),
                        filled: true,
                        fillColor: Colors.white24,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(25),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(width: 10),

                  // Send button.
                  FloatingActionButton(
                    backgroundColor: Colors.blue,
                    onPressed: () {
                      Navigator.pop(context, captionController.text.trim());
                    },
                    child: const Icon(Icons.send, color: Colors.white),
                  ),
                ],
              ),
            ),
          ),

          // Cancel button.
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: TextButton.icon(
              onPressed: () {
                Navigator.pop(context, null);
              },
              icon: const Icon(Icons.close, color: Colors.white),
              label: const Text(
                'Cancel',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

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
                      Navigator.pop(context, null);
                    },
                    icon: const Icon(Icons.close, color: Colors.white),
                  ),

                  IconButton(
                    onPressed: isInitialized
                        ? () {
                            videoController.pause();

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
