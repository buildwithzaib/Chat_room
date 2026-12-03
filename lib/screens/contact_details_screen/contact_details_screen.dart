import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../chat_screen/chat_screen.dart';

class ContactDetailsScreen extends StatefulWidget {
  final Contact contact;

  const ContactDetailsScreen({super.key, required this.contact});

  @override
  State<ContactDetailsScreen> createState() => _ContactDetailsScreenState();
}

class _ContactDetailsScreenState extends State<ContactDetailsScreen> {
  bool isChecking = false;
  bool isLoadingProfile = true;
  String? profileImageUrl;
  String? registeredUserName;

  @override
  void initState() {
    super.initState();
    loadContactProfile();
  }

  Future<void> loadContactProfile() async {
    try {
      // Match the selected contact's normalized numbers with registered users.
      final contactNumbers = widget.contact.phones
          .map((phone) => normalizePhone(phone.number))
          .where((number) => number.isNotEmpty)
          .toSet();

      final usersSnapshot = await FirebaseFirestore.instance
          .collection('users')
          .get();

      for (final user in usersSnapshot.docs) {
        final data = user.data();
        final phone = data['phoneNumber'];

        if (phone == null) continue;

        final normalizedPhone = normalizePhone(phone.toString());

        if (contactNumbers.contains(normalizedPhone)) {
          if (!mounted) return;

          setState(() {
            registeredUserName = (data['name'] ?? 'Unknown User').toString();
            profileImageUrl = data['profileImage']?.toString();
            isLoadingProfile = false;
          });

          return;
        }
      }
    } catch (e) {
      debugPrint('Profile loading error: $e');
    }

    if (mounted) {
      setState(() {
        isLoadingProfile = false;
      });
    }
  }

  String normalizePhone(String phone) {
    // Use the same country-code normalization as the contacts list.
    String digits = phone.replaceAll(RegExp(r'\D'), '');

    if (digits.startsWith('00')) {
      digits = digits.substring(2);
    }

    if (digits.startsWith('0')) {
      digits = '92${digits.substring(1)}';
    } else if (digits.length == 10 && !digits.startsWith('92')) {
      digits = '92$digits';
    }

    return digits;
  }

  Future<void> openChat() async {
    setState(() {
      isChecking = true;
    });

    try {
      // Resolve this contact to a registered account before opening a chat.
      final currentUserId = FirebaseAuth.instance.currentUser?.uid;

      if (currentUserId == null) {
        throw Exception('Please login first.');
      }

      final contactNumbers = widget.contact.phones
          .map((phone) => normalizePhone(phone.number))
          .where((number) => number.isNotEmpty)
          .toSet();

      final usersSnapshot = await FirebaseFirestore.instance
          .collection('users')
          .get();

      String? matchedUserId;
      String? matchedUserName;

      for (final user in usersSnapshot.docs) {
        if (user.id == currentUserId) continue;

        final data = user.data();
        final phone = data['phoneNumber'];

        if (phone == null) continue;

        final normalizedPhone = normalizePhone(phone.toString());

        if (contactNumbers.contains(normalizedPhone)) {
          matchedUserId = user.id;
          matchedUserName = (data['name'] ?? 'Unknown User').toString();
          break;
        }
      }

      if (matchedUserId == null) {
        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('This contact is not registered on Chat App yet.'),
          ),
        );
        return;
      }

      if (!mounted) return;

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => ChatScreen(
            otherUserId: matchedUserId!,
            otherUserName: matchedUserName!,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Error: $e')));
    } finally {
      if (mounted) {
        setState(() {
          isChecking = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = (widget.contact.displayName ?? '').trim().isEmpty
        ? (widget.contact.phones.isNotEmpty
              ? widget.contact.phones.first.number
              : 'Unknown Contact')
        : widget.contact.displayName!.trim();

    return Scaffold(
      appBar: AppBar(title: const Text('Contact Info')),

      body: Padding(
        padding: const EdgeInsets.all(20),

        child: Column(
          children: [
            const SizedBox(height: 30),

            CircleAvatar(
              radius: 55,
              backgroundColor: Colors.blue,
              backgroundImage:
                  profileImageUrl != null && profileImageUrl!.isNotEmpty
                  ? NetworkImage(profileImageUrl!)
                  : null,
              child: isLoadingProfile
                  ? const CircularProgressIndicator(color: Colors.white)
                  : (profileImageUrl == null || profileImageUrl!.isEmpty)
                  ? Text(
                      name[0].toUpperCase(),
                      style: const TextStyle(color: Colors.white, fontSize: 40),
                    )
                  : null,
            ),

            const SizedBox(height: 15),

            Text(
              registeredUserName ?? name,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),

            const SizedBox(height: 25),

            const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Phone Numbers',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),

            const SizedBox(height: 10),

            ...widget.contact.phones.map((phone) {
              return ListTile(
                leading: const Icon(Icons.phone, color: Colors.blue),
                title: Text(phone.number),
              );
            }),

            const Spacer(),

            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: isChecking ? null : openChat,

                icon: isChecking
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.message),

                label: Text(isChecking ? 'Checking...' : 'Message'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
