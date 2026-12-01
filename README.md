# My Chat App 💬

A real-time messaging application built with **Flutter and Firebase**, designed to provide a smooth and interactive chatting experience. The app supports text messaging, media sharing, voice messages, online presence, typing indicators, read receipts, and message management features.

## 🚀 Features

### 💬 Messaging
- Real-time one-to-one messaging
- Send and receive text messages
- Message timestamps
- Message editing
- Delete messages for yourself
- Delete messages for everyone
- Edited message indicator
- Deleted message placeholder

### 📸 Media Sharing
- Send and receive images
- Image preview
- Send and receive videos
- Video preview and playback
- Record and send voice messages
- Voice message playback with play/pause controls
- Voice message duration display

### 🟢 User Activity & Status
- Online/offline presence
- Typing indicator
- Message read receipts
- Real-time message updates

### 👤 User & Contacts
- User authentication
- User profile management
- Contact synchronization
- Contact discovery through registered users

## 🛠️ Tech Stack

| Technology | Purpose |
|---|---|
| Flutter | Cross-platform mobile app development |
| Dart | Programming language |
| Firebase Authentication | User authentication |
| Cloud Firestore | Real-time chat and user data |
| Firebase Realtime Database | Online presence and typing status |
| Cloudinary | Image, video, and audio uploads |
| Git & GitHub | Version control |

## 📦 Flutter Packages

Some of the main packages used in this project:

- `firebase_core` – Firebase initialization
- `firebase_auth` – Authentication
- `cloud_firestore` – Database and real-time messaging
- `firebase_database` – Presence and typing status
- `image_picker` – Selecting images and videos
- `video_player` – Video playback
- `record` – Voice recording
- `just_audio` – Audio playback
- `audio_waveforms` – Audio recording and waveform-related functionality
- `path_provider` – Local file storage paths
- `flutter_contacts` – Accessing device contacts
- `http` – HTTP requests for media uploads

## ⚙️ Getting Started

Follow these steps to run the project locally.

### 1. Clone the Repository

```bash
git clone https://github.com/buildwithzaib/Chat_room.git
```

### 2. Open the Project

```bash
cd Chat_room/my_chat_app
```

### 3. Install Dependencies

```bash
flutter pub get
```

### 4. Configure Firebase

- Create a Firebase project.
- Add your Android app to Firebase.
- Configure Firebase using FlutterFire CLI.
- Generate the required `firebase_options.dart` file.
- Enable Firebase Authentication.
- Set up Cloud Firestore.
- Set up Firebase Realtime Database.
- Configure the required Firestore security rules.

### 5. Configure Cloudinary

Create a Cloudinary account and configure your upload settings.

Add your Cloudinary cloud name and unsigned upload preset to the appropriate upload configuration in the project.

**Important:** Never commit private API secrets or sensitive credentials to GitHub.

### 6. Run the Application

```bash
flutter run
```

## 📁 Project Structure

```text
my_chat_app/
│
├── android/
├── ios/
├── lib/
│   ├── screens/
│   │   ├── chat_screen.dart
│   │   └── ...
│   ├── services/
│   ├── widgets/
│   └── main.dart
│
├── assets/
├── pubspec.yaml
├── pubspec.lock
└── README.md
```

*Note: This is a simplified overview of the project structure.*

## 📸 Screenshots

Screenshots of the application will be added here.

## 🔮 Future Improvements

- Forward messages
- Search messages
- Notification settings
- Push notifications
- Group chats
- Improved chat interface
- Additional privacy and security features

## 🎯 Project Goal

The goal of this project is to build a practical real-time messaging application while learning Flutter development, Firebase integration, database operations, media handling, and mobile application architecture.

## 👨‍💻 Developer

**Shah Zaib**

BS Computer Science Graduate | Flutter Developer

- GitHub: [@buildwithzaib](https://github.com/buildwithzaib)

---

⭐ If you find this project interesting, consider giving it a star!
