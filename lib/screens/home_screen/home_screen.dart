import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';

import '../../services/presence_service/presence_service.dart';
import '../chat_screen/chat_screen.dart';
import '../contacts_screen/contacts_screen.dart';
import '../profile_screen/profile_screen.dart';

String formatChatTime(Timestamp? timestamp) {
  if (timestamp == null) return '';
  final date = timestamp.toDate().toLocal();
  final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
  final minute = date.minute.toString().padLeft(2, '0');
  final period = date.hour >= 12 ? 'PM' : 'AM';
  return '$hour:$minute $period';
}

String formatLastSeen(num? timestamp) {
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
  if (seenDate == today) return 'Last seen today at $time';
  if (seenDate == yesterday) return 'Last seen yesterday at $time';
  final day = date.day.toString().padLeft(2, '0');
  final month = date.month.toString().padLeft(2, '0');
  return 'Last seen $day/$month/${date.year} at $time';
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  void initState() {
    super.initState();

    // Let other users know this account is online while the app is active.
    PresenceService.instance.startPresence();
  }

  // Request address-book access and print the available contact details.
  Future<void> getContacts() async {
    final permission = await FlutterContacts.permissions.request(
      PermissionType.read,
    );

    if (permission == PermissionStatus.granted ||
        permission == PermissionStatus.limited) {
      final contacts = await FlutterContacts.getAll(
        properties: {ContactProperty.name, ContactProperty.phone},
      );

      print("Total Contacts: ${contacts.length}");

      for (var contact in contacts) {
        print("Name: ${contact.displayName}");
        print("Phone count: ${contact.phones.length}");

        for (var phone in contact.phones) {
          print("Phone: ${phone.number}");
        }

        print("----------------------");
      }
    } else {
      print("Contacts permission denied!");
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentUser = FirebaseAuth.instance.currentUser;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.blue,
        title: const Text("Chat Room"),
        centerTitle: true,
        actions: [
          IconButton(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const ContactsScreen()),
              );
            },
            icon: const Icon(Icons.contacts),
          ),
          IconButton(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const ProfileScreen()),
              );
            },
            icon: const Icon(Icons.person),
          ),
          IconButton(
            onPressed: () async {
              // Publish the offline status before ending the authenticated session.
              await PresenceService.instance.stopPresence();
              await FirebaseAuth.instance.signOut();
            },
            icon: const Icon(Icons.logout),
          ),
        ],
      ),

      // Keep the contact list in sync with newly registered users.
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance.collection('users').snapshots(),

        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return const Center(child: Text("Something went wrong!"));
          }

          if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
            return const Center(child: Text("No users found"));
          }

          // A user should not see their own account in the chat list.
          final users = snapshot.data!.docs.where((doc) {
            return doc.id != currentUser?.uid;
          }).toList();

          if (users.isEmpty) {
            return const Center(child: Text("No other users available yet"));
          }

          return ListView.builder(
            itemCount: users.length,
            itemBuilder: (context, index) {
              final user = users[index].data() as Map<String, dynamic>;
              final name = user['name'] ?? 'Unknown User';
              final email = user['email'] ?? '';
              final otherUserId = users[index].id;
              final profileImage = user['profileImage']?.toString();
              // Sorting both IDs gives each pair the same chat document ID.
              final ids = [currentUser!.uid, otherUserId]..sort();
              final chatId = ids.join('_');

              return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                stream: FirebaseFirestore.instance
                    .collection('chats')
                    .doc(chatId)
                    .snapshots(),
                builder: (context, chatSnapshot) {
                  final chatData = chatSnapshot.data?.data();
                  final lastMessage = chatData?['lastMessage'] ?? '';
                  final timestamp = chatData?['updatedAt'] as Timestamp?;

                  return ListTile(
                    // The avatar indicator follows this user's live presence.
                    leading: StreamBuilder<DatabaseEvent>(
                      stream: FirebaseDatabase.instanceFor(
                        app: Firebase.app(),
                        databaseURL: 'https://my-chat-app-b3ff3-default-rtdb.firebaseio.com/',
                      ).ref('status/$otherUserId').onValue,

                      builder: (context, statusSnapshot) {
                        bool isOnline = false;

                        if (statusSnapshot.hasData) {
                          final data = statusSnapshot.data!.snapshot.value;

                          if (data is Map) {
                            isOnline = data['state'] == 'online';
                          }
                        }

                        return Stack(
                          children: [
                            CircleAvatar(
                              backgroundColor: Colors.blue,
                              backgroundImage:
                                  profileImage != null &&
                                      profileImage.isNotEmpty
                                  ? NetworkImage(profileImage)
                                  : null,
                              child:
                                  profileImage == null || profileImage.isEmpty
                                  ? Text(
                                      name.isNotEmpty
                                          ? name[0].toUpperCase()
                                          : '?',
                                      style: const TextStyle(
                                        color: Colors.white,
                                      ),
                                    )
                                  : null,
                            ),

                            Positioned(
                              right: 0,
                              bottom: 0,
                              child: Container(
                                width: 13,
                                height: 13,
                                decoration: BoxDecoration(
                                  color: isOnline ? Colors.green : Colors.grey,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 2,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    title: Text(
                      name,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          lastMessage.toString().isNotEmpty
                              ? lastMessage.toString()
                              : email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),

                        const SizedBox(height: 4),

                        StreamBuilder<DatabaseEvent>(
                          stream: FirebaseDatabase.instanceFor(
                            app: Firebase.app(),
                            databaseURL: 'https://my-chat-app-b3ff3-default-rtdb.firebaseio.com/',
                          ).ref('status/$otherUserId').onValue,

                          builder: (context, statusSnapshot) {
                            final data = statusSnapshot.data?.snapshot.value;

                            if (data is Map) {
                              final state = data['state'];
                              final timestamp = data['last_changed'];

                              if (state == 'online') {
                                return const Text(
                                  'Online',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.green,
                                    fontWeight: FontWeight.w600,
                                  ),
                                );
                              }

                              return Text(
                                formatLastSeen(
                                  timestamp is num ? timestamp : null,
                                ),
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.grey,
                                ),
                              );
                            }

                            return const Text(
                              'Offline',
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.grey,
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          formatChatTime(timestamp),

                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.grey,
                          ),
                        ),
                        const SizedBox(height: 5),
                        const Icon(Icons.arrow_forward_ios, size: 14),
                      ],
                    ),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => ChatScreen(
                            otherUserId: otherUserId,
                            otherUserName: name,
                          ),
                        ),
                      );
                    },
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
