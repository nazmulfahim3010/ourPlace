import 'dart:typed_data';
import 'package:chatbox/database/app_database.dart';
import 'package:chatbox/database/local_database.dart';
import 'package:chatbox/models/call_session.dart';
import 'package:chatbox/models/ephemeral_relay_envelope.dart';
import 'package:chatbox/models/media_attachment.dart';
import 'package:chatbox/models/message.dart';
import 'package:chatbox/repositories/chat_repository.dart';
import 'package:chatbox/services/call_service.dart';
import 'package:chatbox/services/chat_service.dart';
import 'package:chatbox/services/encryption_service.dart';
import 'package:chatbox/services/inbox_store.dart';
import 'package:chatbox/services/media_relay_service.dart';
import 'package:chatbox/services/media_storage_service.dart';
import 'package:chatbox/services/notification_service.dart';
import 'package:chatbox/services/sealed_inbox_relay_service.dart';
import 'package:chatbox/services/secure_storage_service.dart';
import 'package:chatbox/services/user_directory_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

class _FailingMediaRelayService implements MediaRelayService {
  @override
  Future<String> uploadEncryptedBlob(String blobId, List<int> ciphertextBytes,
      {Duration ttl = const Duration(hours: 24)}) async {
    throw Exception('Firebase Storage disabled on Spark');
  }

  @override
  Future<Uint8List> downloadEncryptedBlob(String blobIdOrUrl) async {
    throw Exception('Firebase Storage disabled on Spark');
  }

  @override
  Future<bool> purgeEncryptedBlob(String blobIdOrUrl) async => false;

  @override
  Future<int> purgeExpiredBlobs() async => 0;

  @override
  Future<bool> hasBlob(String blobIdOrUrl) async => false;
}

void main() {
  test('Call signaling envelopes round-trip and set isCallSignal', () {
    final offer = EphemeralRelayEnvelope.callOffer(
      callId: 'call_1',
      senderId: '@alice',
      recipientId: '@bob',
      sdp: 'v=0\r\no=- 1 1 IN IP4 127.0.0.1\r\n',
      isVideo: true,
    );
    expect(offer.isCallSignal, isTrue);
    expect(offer.isSignalEnvelope, isTrue);

    final decoded = EphemeralRelayEnvelope.deserialize(offer.serialize());
    expect(decoded.envelopeType, 'call_offer');
    expect(decoded.isCallSignal, isTrue);

    final ice = EphemeralRelayEnvelope.callIce(
      callId: 'call_1',
      senderId: '@alice',
      recipientId: '@bob',
      candidate: 'candidate:1 1 UDP 2122252543 192.168.1.2 50000 typ host',
      sdpMid: '0',
      sdpMLineIndex: 0,
    );
    expect(EphemeralRelayEnvelope.deserialize(ice.serialize()).envelopeType, 'call_ice');
  });

  test('SyncService routes call_offer and call_hangup to CallService without saving to SQLite', () async {
    final store = InMemoryInboxStore();
    final directory = InMemoryUserDirectoryService();
    DefaultUserDirectoryService().setDelegate(directory);

    final aliceEnc = StandardE2EEEncryptionService(secureStorage: InMemorySecureStorageService());
    final bobEnc = StandardE2EEEncryptionService(secureStorage: InMemorySecureStorageService());
    await aliceEnc.initializeUserKeys('uid_alice');
    await bobEnc.initializeUserKeys('uid_bob');
    await directory.publishProfile(DirectoryProfile(
      accountId: 'uid_alice',
      username: '@alice',
      publicIdentityKey: await aliceEnc.getPublicIdentityKey(),
    ));
    await directory.publishProfile(DirectoryProfile(
      accountId: 'uid_bob',
      username: '@bob',
      publicIdentityKey: await bobEnc.getPublicIdentityKey(),
    ));

    final aliceRelay = SealedInboxRelayService(store: store, encryption: aliceEnc, directory: directory);
    final bobRelay = SealedInboxRelayService(store: store, encryption: bobEnc, directory: directory);
    final bobDb = LocalDatabase(database: AppDatabase(NativeDatabase.memory()));
    final bobNotif = DefaultNotificationService();
    bobNotif.displayedAlerts.clear();
    final bobCall = WebRtcCallService(chatService: ChatService(relayService: bobRelay));
    final bobRepo = LocalChatRepository(
      database: bobDb,
      chatService: ChatService(relayService: bobRelay),
      encryptionService: bobEnc,
      notificationService: bobNotif,
      callService: bobCall,
    );

    await aliceRelay.enqueueMessage(EphemeralRelayEnvelope.callOffer(
      callId: 'call_42',
      senderId: '@alice',
      recipientId: '@bob',
      sdp: 'dummy_sdp_offer',
      isVideo: false,
    ));

    await bobRepo.syncPendingRelayMessages('@bob');
    expect(bobCall.currentSession?.callId, 'call_42');
    expect(bobCall.currentSession?.state, CallState.incomingRinging);
    expect(bobNotif.displayedAlerts, isNotEmpty);
    expect(bobNotif.displayedAlerts.last['body'], contains('call'));
    expect(await bobRepo.getMessages('@alice', currentUserId: '@bob'), isEmpty);

    await aliceRelay.enqueueMessage(EphemeralRelayEnvelope.callHangup(
      callId: 'call_42',
      senderId: '@alice',
      recipientId: '@bob',
    ));
    await bobRepo.syncPendingRelayMessages('@bob');
    expect(bobCall.currentSession?.state, CallState.ended);

    await bobCall.dispose();
    await bobDb.close();
  });

  test('Inline Spark-safe E2EE image sharing works when Firebase Storage fails', () async {
    final store = InMemoryInboxStore();
    final directory = InMemoryUserDirectoryService();
    DefaultUserDirectoryService().setDelegate(directory);

    final aliceEnc = StandardE2EEEncryptionService(secureStorage: InMemorySecureStorageService());
    final bobEnc = StandardE2EEEncryptionService(secureStorage: InMemorySecureStorageService());
    await aliceEnc.initializeUserKeys('uid_alice');
    await bobEnc.initializeUserKeys('uid_bob');
    await directory.publishProfile(DirectoryProfile(
      accountId: 'uid_alice',
      username: '@alice',
      publicIdentityKey: await aliceEnc.getPublicIdentityKey(),
    ));
    await directory.publishProfile(DirectoryProfile(
      accountId: 'uid_bob',
      username: '@bob',
      publicIdentityKey: await bobEnc.getPublicIdentityKey(),
    ));

    final db = LocalDatabase(database: AppDatabase(NativeDatabase.memory()));
    final storage = DefaultMediaStorageService();

    final aliceRepo = LocalChatRepository(
      database: db,
      chatService: ChatService(
        relayService: SealedInboxRelayService(store: store, encryption: aliceEnc, directory: directory),
      ),
      encryptionService: aliceEnc,
      mediaRelayService: _FailingMediaRelayService(),
      mediaStorageService: storage,
    );
    final bobRepo = LocalChatRepository(
      database: db,
      chatService: ChatService(
        relayService: SealedInboxRelayService(store: store, encryption: bobEnc, directory: directory),
      ),
      encryptionService: bobEnc,
      mediaRelayService: _FailingMediaRelayService(),
      mediaStorageService: storage,
    );

    final imageBytes = List<int>.generate(512, (i) => i % 256);
    await aliceRepo.sendMediaMessage(
      ChatMessage(
        id: 'img_msg_1',
        senderId: '@alice',
        recipientId: '@bob',
        text: '',
        timestamp: DateTime.now(),
        type: MessageType.image,
        mediaAttachment: MediaAttachment(
          id: 'att_1',
          type: MessageType.image,
          fileName: 'photo.jpg',
          mimeType: 'image/jpeg',
          fileSizeBytes: imageBytes.length,
        ),
      ),
      imageBytes,
    );

    final received = await bobRepo.syncPendingRelayMessages('@bob');
    expect(received, hasLength(1));
    final att = received.single.mediaAttachment!;
    expect(att.localPath, isNotNull);
    final decryptedBytes = await storage.readFromSandbox(att.localPath!);
    expect(decryptedBytes, imageBytes);

    await db.close();
  });
}
