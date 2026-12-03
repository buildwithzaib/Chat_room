import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../contact_details_screen/contact_details_screen.dart';

class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key});

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  List<Contact> contacts = [];
  bool isLoading = true;
  final TextEditingController searchController = TextEditingController();

  List<Contact> filteredContacts = [];
  Map<String, String> registeredUserImages = {};

  @override
  void initState() {
    super.initState();

    print("🔥 CONTACT SCREEN OPENED");

    loadContacts();
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  String normalizePhone(String phone) {
    // Normalize local and international Pakistani numbers for reliable matching.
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

  Future<void> loadContacts() async {
    print("🔥 LOAD CONTACTS FUNCTION STARTED");
    try {
      // Load phone contacts only after the user grants address-book access.
      final permission = await FlutterContacts.permissions.request(
        PermissionType.read,
      );

      if (permission != PermissionStatus.granted &&
          permission != PermissionStatus.limited) {
        setState(() {
          isLoading = false;
        });
        return;
      }

      final result = await FlutterContacts.getAll(
        properties: {ContactProperty.name, ContactProperty.phone},
      );

      final filteredContacts = result
          .where((contact) => contact.phones.isNotEmpty)
          .toList();

      filteredContacts.sort((a, b) {
        final nameA = (a.displayName ?? '').trim().toLowerCase();
        final nameB = (b.displayName ?? '').trim().toLowerCase();

        return nameA.compareTo(nameB);
      });

      print("TOTAL FETCHED CONTACTS: ${result.length}");
      print("CONTACTS WITH PHONE NUMBERS: ${filteredContacts.length}");

      for (int i = 0; i < filteredContacts.length && i < 10; i++) {
        print("${i + 1}. ${filteredContacts[i].displayName}");
      }
      print("TOTAL PHONE CONTACTS: ${filteredContacts.length}");
      // Match contact numbers against registered accounts to show their avatars.
      final usersSnapshot = await FirebaseFirestore.instance
          .collection('users')
          .get();

      print("Total Registered Users: ${usersSnapshot.docs.length}");

      Map<String, String> userImages = {};

      for (var user in usersSnapshot.docs) {
        final userData = user.data();

        final phone = userData['phoneNumber'];
        final imageUrl = userData['profileImage'];

        if (phone != null && phone.toString().isNotEmpty) {
          final normalizedNumber = normalizePhone(phone.toString());

          if (imageUrl != null && imageUrl.toString().isNotEmpty) {
            userImages[normalizedNumber] = imageUrl.toString();
          }
        }
      }

      print("Total Contacts: ${filteredContacts.length}");

      if (!mounted) return;

      setState(() {
        contacts = filteredContacts;
        this.filteredContacts = filteredContacts;
        registeredUserImages = userImages;
        isLoading = false;
      });
    } catch (e) {
      print("CONTACT ERROR: $e");

      if (!mounted) return;

      setState(() {
        isLoading = false;
      });
    }
  }

  void searchContacts(String query) {
    // Filter the already loaded contacts locally as the search text changes.
    final results = contacts.where((contact) {
      final name = (contact.displayName ?? '').toLowerCase();

      final phone = contact.phones.map((p) => p.number).join(' ').toLowerCase();

      return name.contains(query.toLowerCase()) ||
          phone.contains(query.toLowerCase());
    }).toList();

    setState(() {
      filteredContacts = results;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Select Contact"), centerTitle: true),

      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: TextField(
                    controller: searchController,
                    onChanged: searchContacts,
                    decoration: InputDecoration(
                      hintText: "Search name or number...",
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          searchController.clear();
                          searchContacts('');
                        },
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),

                Expanded(
                  child: filteredContacts.isEmpty
                      ? const Center(child: Text("No contacts found"))
                      : ListView.builder(
                          itemCount: filteredContacts.length,
                          itemBuilder: (context, index) {
                            final contact = filteredContacts[index];

                            final name =
                                (contact.displayName ?? '').trim().isEmpty
                                ? (contact.phones.isNotEmpty
                                      ? contact.phones.first.number
                                      : 'Unknown Contact')
                                : contact.displayName!.trim();

                            final phone = contact.phones
                                .map((p) => p.number)
                                .join(', ');
                            String? imageUrl;

                            for (final contactPhone in contact.phones) {
                              final normalizedNumber = normalizePhone(
                                contactPhone.number,
                              );

                              final foundImage =
                                  registeredUserImages[normalizedNumber];

                              if (foundImage != null && foundImage.isNotEmpty) {
                                imageUrl = foundImage;
                                break;
                              }
                            }

                            return ListTile(
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) =>
                                        ContactDetailsScreen(contact: contact),
                                  ),
                                );
                              },
                              leading: CircleAvatar(
                                backgroundColor: Colors.blue,
                                backgroundImage: imageUrl != null
                                    ? NetworkImage(imageUrl)
                                    : null,
                                child: imageUrl == null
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
                              title: Text(
                                name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: Text(phone),
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }
}
