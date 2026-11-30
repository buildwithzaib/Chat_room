import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'edit_profile_screen.dart';

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'dart:io';

import 'package:image_picker/image_picker.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  File? selectedImage;
  bool isUploading = false;

  final ImagePicker picker = ImagePicker();

  Future<void> pickImage() async {
    // Open mobile gallery
    final XFile? image = await picker.pickImage(source: ImageSource.gallery);

    // If user cancels
    if (image == null) return;

    // Store selected image
    setState(() {
      selectedImage = File(image.path);
    });
  }

  Future<void> uploadProfilePicture() async {
    if (selectedImage == null) return;

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    setState(() {
      isUploading = true;
    });

    try {
      // 1. Cloudinary upload URL
      final uri = Uri.parse(
        'https://api.cloudinary.com/v1_1/gogydhsb/image/upload',
      );

      // 2. Create multipart request
      final request = http.MultipartRequest('POST', uri);

      // 3. Add upload preset
      request.fields['upload_preset'] = 'chat_app_profile';

      // 4. Attach selected image
      request.files.add(
        await http.MultipartFile.fromPath('file', selectedImage!.path),
      );

      // 5. Send image to Cloudinary
      final response = await request.send();

      // 6. Read Cloudinary response
      final responseBody = await response.stream.bytesToString();

      if (response.statusCode != 200) {
        throw Exception('Cloudinary upload failed: $responseBody');
      }

      final data = jsonDecode(responseBody);

      // 7. Get uploaded image URL
      final imageUrl = data['secure_url'];

      // 8. Save URL in Firestore
      await FirebaseFirestore.instance.collection('users').doc(user.uid).update(
        {'profileImage': imageUrl},
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile picture updated successfully!')),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Upload failed: $e')));
    } finally {
      if (mounted) {
        setState(() {
          isUploading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Current logged-in user
    final currentUser = FirebaseAuth.instance.currentUser;

    return Scaffold(
      appBar: AppBar(title: const Text('My Profile')),

      body: currentUser == null
          ? const Center(child: Text('Please login first'))
          : StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('users')
                  .doc(currentUser.uid)
                  .snapshots(),

              builder: (context, snapshot) {
                // Loading state
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                // Error state
                if (snapshot.hasError) {
                  return const Center(child: Text('Something went wrong!'));
                }

                // Document check
                if (!snapshot.hasData || !snapshot.data!.exists) {
                  return const Center(child: Text('Profile not found'));
                }

                // Get user data
                final userData = snapshot.data!.data()!;
                debugPrint('PROFILE IMAGE URL: ${userData['profileImage']}');

                final name = userData['name'] ?? 'No Name';
                final email = userData['email'] ?? 'No Email';
                final phone = userData['phoneNumber'] ?? 'No Phone';
                final bio = userData['bio'] ?? 'No bio added yet';

                return Padding(
                  padding: const EdgeInsets.all(20),

                  child: Column(
                    children: [
                      const SizedBox(height: 30),

                      // Profile Avatar
                      // Profile Picture
                      GestureDetector(
                        onTap: pickImage,
                        child: Stack(
                          children: [
                            CircleAvatar(
                              radius: 55,
                              backgroundColor: Colors.blue,

                              backgroundImage: selectedImage != null
                                  ? FileImage(selectedImage!)
                                  : (userData['profileImage'] != null &&
                                        userData['profileImage']
                                            .toString()
                                            .isNotEmpty)
                                  ? NetworkImage(userData['profileImage'])
                                  : null,
                              onBackgroundImageError: (exception, stackTrace) {
                                debugPrint('PROFILE IMAGE ERROR: $exception');
                              },

                              child:
                                  selectedImage == null &&
                                      (userData['profileImage'] == null ||
                                          userData['profileImage']
                                              .toString()
                                              .isEmpty)
                                  ? Text(
                                      name.toString().isNotEmpty
                                          ? name.toString()[0].toUpperCase()
                                          : '?',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 40,
                                      ),
                                    )
                                  : null,
                            ),

                            Positioned(
                              bottom: 0,
                              right: 0,
                              child: CircleAvatar(
                                radius: 18,
                                backgroundColor: Colors.blue,
                                child: const Icon(
                                  Icons.camera_alt,
                                  color: Colors.white,
                                  size: 20,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 20),

                      ElevatedButton.icon(
                        onPressed: selectedImage == null || isUploading
                            ? null
                            : uploadProfilePicture,

                        icon: isUploading
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.cloud_upload),

                        label: Text(
                          isUploading ? 'Uploading...' : 'Save Profile Picture',
                        ),
                      ),

                      const SizedBox(height: 20),
                      // Name
                      Text(
                        name.toString(),
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      const SizedBox(height: 30),

                      // Email
                      ListTile(
                        leading: const Icon(Icons.email),
                        title: const Text('Email'),
                        subtitle: Text(email.toString()),
                      ),

                      // Phone
                      ListTile(
                        leading: const Icon(Icons.phone),
                        title: const Text('Phone Number'),
                        subtitle: Text(phone.toString()),
                      ),
                      // Bio
                      ListTile(
                        leading: const Icon(Icons.info_outline),
                        title: const Text('Bio'),
                        subtitle: Text(bio.toString()),
                      ),
                      const SizedBox(height: 20),

                      ElevatedButton.icon(
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => EditProfileScreen(
                                name: name.toString(),
                                phone: phone.toString(),
                                bio: bio.toString(),
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.edit),
                        label: const Text('Edit Profile'),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
