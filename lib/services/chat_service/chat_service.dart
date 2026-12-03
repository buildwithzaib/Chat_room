import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart' hide Query;

class ChatService {
  ChatService._();

  static final ChatService instance = ChatService._();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseDatabase _database = FirebaseDatabase.instanceFor(
    app: Firebase.app(),
    databaseURL: 'https://my-chat-app-b3ff3-default-rtdb.firebaseio.com/',
  );

  // Sorting keeps both participants pointed at the same one-to-one chat.
  String getChatId(String currentUserId, String otherUserId) {
    final userIds = [currentUserId, otherUserId]..sort();
    return userIds.join('_');
  }

  Stream<DatabaseEvent> watchUserStatus(String userId) {
    return _database.ref('status/$userId').onValue;
  }

  Stream<DatabaseEvent> watchTypingStatus(String chatId, String userId) {
    return _database.ref('typing/$chatId/$userId').onValue;
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchMessages(
    String chatId, {
    bool orderByCreatedAt = false,
    bool descending = false,
  }) {
    Query<Map<String, dynamic>> query = _firestore
        .collection('chats')
        .doc(chatId)
        .collection('messages');

    if (orderByCreatedAt) {
      query = query.orderBy('createdAt', descending: descending);
    }

    return query.snapshots();
  }

  Future<String?> getOtherUserProfileImage(String userId) async {
    try {
      final userDoc = await _firestore.collection('users').doc(userId).get();
      return userDoc.data()?['profileImage']?.toString();
    } catch (error) {
      print('Profile image error: $error');
      return null;
    }
  }

  Future<void> markMessagesAsRead({
    required String chatId,
    required String currentUserId,
  }) async {
    try {
      final unreadMessages = await _firestore
          .collection('chats')
          .doc(chatId)
          .collection('messages')
          .where('receiverId', isEqualTo: currentUserId)
          .where('isRead', isEqualTo: false)
          .get();

      if (unreadMessages.docs.isEmpty) return;

      final batch = _firestore.batch();
      for (final doc in unreadMessages.docs) {
        batch.update(doc.reference, {
          'isRead': true,
          'readAt': FieldValue.serverTimestamp(),
        });
      }

      await batch.commit();
      print('Messages marked as READ!');
    } catch (error) {
      print('READ RECEIPT ERROR: $error');
    }
  }

  // Keep the typing indicator under the current user's chat-specific record.
  Future<void> updateTypingStatus({
    required String chatId,
    required String userId,
    required bool isTyping,
  }) async {
    try {
      await _database.ref('typing/$chatId/$userId').set(isTyping);
    } catch (error) {
      print('TYPING STATUS ERROR: $error');
    }
  }

  Future<void> sendMessage({
    required String chatId,
    required String senderId,
    required String receiverId,
    required String lastMessage,
    List<String>? participants,
    String? text,
    String? type,
    String? mediaUrl,
    int? duration,
  }) async {
    final chatRef = _firestore.collection('chats').doc(chatId);

    // Keep conversation previews and message creation centralized in this service.
    await chatRef.set({
      'participants': participants ?? [senderId, receiverId],
      'lastMessage': lastMessage,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    final message = <String, dynamic>{
      'senderId': senderId,
      'receiverId': receiverId,
      'createdAt': FieldValue.serverTimestamp(),
      'isRead': false,
      'readAt': null,
    };

    if (text != null) message['text'] = text;
    if (type != null) message['type'] = type;
    if (type == 'image' && mediaUrl != null) message['imageUrl'] = mediaUrl;
    if (type == 'video' && mediaUrl != null) message['videoUrl'] = mediaUrl;
    if (type == 'voice' && mediaUrl != null) message['audioUrl'] = mediaUrl;
    if (duration != null) message['duration'] = duration;

    await chatRef.collection('messages').add(message);
  }

  Future<void> updateMessage({
    required String chatId,
    required String messageId,
    required String text,
  }) {
    return _firestore
        .collection('chats')
        .doc(chatId)
        .collection('messages')
        .doc(messageId)
        .update({
          'text': text,
          'isEdited': true,
          'editedAt': FieldValue.serverTimestamp(),
        });
  }

  Future<void> deleteMessageForUser({
    required String chatId,
    required String messageId,
    required String userId,
  }) {
    // Hiding a message for one person must not remove it for the other person.
    return _firestore
        .collection('chats')
        .doc(chatId)
        .collection('messages')
        .doc(messageId)
        .update({
          'deletedFor': FieldValue.arrayUnion([userId]),
        });
  }

  Future<void> deleteMessageForEveryone({
    required String chatId,
    required String messageId,
  }) {
    return _firestore
        .collection('chats')
        .doc(chatId)
        .collection('messages')
        .doc(messageId)
        .update({
          'isDeleted': true,
          'deletedAt': FieldValue.serverTimestamp(),
          'text': '',
          'imageUrl': FieldValue.delete(),
          'videoUrl': FieldValue.delete(),
          'audioUrl': FieldValue.delete(),
          'duration': FieldValue.delete(),
        });
  }
}
