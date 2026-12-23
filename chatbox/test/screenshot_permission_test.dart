import 'package:chatbox/database/app_database.dart';
import 'package:chatbox/database/local_database.dart';
import 'package:chatbox/models/ephemeral_relay_envelope.dart';
import 'package:chatbox/models/screenshot_permission.dart';
import 'package:chatbox/models/user.dart';
import 'package:chatbox/repositories/chat_repository.dart';
import 'package:chatbox/services/chat_service.dart';
import 'package:chatbox/services/encryption_service.dart';
import 'package:chatbox/services/inbox_store.dart';
import 'package:chatbox/services/notification_service.dart';
import 'package:chatbox/services/screen_security_service.dart';
import 'package:chatbox/services/screenshot_permission_service.dart';
import 'package:chatbox/services/sealed_inbox_relay_service.dart';
import 'package:chatbox/services/secure_storage_service.dart';
import 'package:chatbox/screens/chat_screen.dart';
import 'package:chatbox/services/user_directory_service.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ScreenshotDurationOption provides all 6 durations including Until I change it', () {
    expect(ScreenshotDurationOption.values.length, 6);
    expect(ScreenshotDurationOption.min10.duration, const Duration(minutes: 10));
    expect(ScreenshotDurationOption.min15.duration, const Duration(minutes: 15));
    expect(ScreenshotDurationOption.min30.duration, const Duration(minutes: 30));
    expect(ScreenshotDurationOption.hour1.duration, const Duration(hours: 1));
    expect(ScreenshotDurationOption.hour2.duration, const Duration(hours: 2));
    expect(ScreenshotDurationOption.untilChanged.duration, isNull);
  });

  test('End-to-end screenshot request, timed grant, FLAG_SECURE toggle, and revoke', () async {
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
    final db = LocalDatabase(database: AppDatabase(NativeDatabase.memory()));

    final aliceNotif = DefaultNotificationService();
    final bobNotif = DefaultNotificationService();
    aliceNotif.displayedAlerts.clear();
    bobNotif.displayedAlerts.clear();

    final alicePerms = ScreenshotPermissionService(chatService: ChatService(relayService: aliceRelay));
    final bobPerms = ScreenshotPermissionService(chatService: ChatService(relayService: bobRelay));

    final aliceRepo = LocalChatRepository(
      database: db,
      chatService: ChatService(relayService: aliceRelay),
      encryptionService: aliceEnc,
      notificationService: aliceNotif,
      screenshotPermissionService: alicePerms,
    );
    final bobRepo = LocalChatRepository(
      database: db,
      chatService: ChatService(relayService: bobRelay),
      encryptionService: bobEnc,
      notificationService: bobNotif,
      screenshotPermissionService: bobPerms,
    );

    // 1. Default: FLAG_SECURE is on and Alice cannot capture
    await alicePerms.syncScreenSecurityForPartner('@bob');
    expect(alicePerms.canCaptureInChat('@bob'), isFalse);
    expect(ScreenSecurityService.isSecure, isTrue);

    // 2. Alice requests screenshot permission -> Bob gets request + notification
    final incomingReqs = <ScreenshotAccessRequest>[];
    final reqSub = bobPerms.incomingRequests.listen(incomingReqs.add);

    await alicePerms.requestPermission(currentUserId: '@alice', partnerUsername: '@bob');
    await bobRepo.syncPendingRelayMessages('@bob');
    await Future<void>.delayed(Duration.zero);

    expect(incomingReqs.map((r) => r.senderUsername), ['@alice']);
    expect(bobNotif.displayedAlerts.last['body'], contains('asking permission'));
    expect(await bobRepo.getMessages('@alice', currentUserId: '@bob'), isEmpty);

    // 3. Bob grants Alice 15-minute access -> Alice's FLAG_SECURE turns off inside @bob's chat
    await bobPerms.grantPermission(
      currentUserId: '@bob',
      partnerUsername: '@alice',
      option: ScreenshotDurationOption.min15,
    );
    await aliceRepo.syncPendingRelayMessages('@alice');

    expect(alicePerms.canCaptureInChat('@bob'), isTrue);
    expect(ScreenSecurityService.isSecure, isFalse);
    expect(aliceNotif.displayedAlerts.last['body'], contains('15 minutes'));

    // 4. Leaving chat immediately re-enables FLAG_SECURE
    await alicePerms.syncScreenSecurityForPartner(null);
    expect(ScreenSecurityService.isSecure, isTrue);

    // Re-entering chat unlocks again while grant is active
    await alicePerms.syncScreenSecurityForPartner('@bob');
    expect(ScreenSecurityService.isSecure, isFalse);

    // 5. Bob revokes permission -> Alice's FLAG_SECURE immediately turns back on
    await bobPerms.revokePermission(currentUserId: '@bob', partnerUsername: '@alice');
    await aliceRepo.syncPendingRelayMessages('@alice');

    expect(alicePerms.canCaptureInChat('@bob'), isFalse);
    expect(ScreenSecurityService.isSecure, isTrue);
    expect(aliceNotif.displayedAlerts.last['body'], contains('revoked'));

    // 6. Screenshot attempt alert notifies partner
    await alicePerms.notifyScreenshotAttempt(
      currentUserId: '@alice',
      partnerUsername: '@bob',
      event: 'attempt',
    );
    await bobRepo.syncPendingRelayMessages('@bob');
    expect(bobNotif.displayedAlerts.last['body'], contains('tried to take a screenshot'));

    await reqSub.cancel();
    alicePerms.dispose();
    bobPerms.dispose();
    await db.close();
  });

  test('Screenshot envelopes serialize and deserialize cleanly', () {
    final env = EphemeralRelayEnvelope.screenshotGrant(
      grantId: 'g1',
      senderId: '@bob',
      recipientId: '@alice',
      durationLabel: 'Until I change it',
    );
    expect(env.isScreenshotSignal, isTrue);
    expect(env.isSignalEnvelope, isTrue);
    final decoded = EphemeralRelayEnvelope.deserialize(env.serialize());
    expect(decoded.envelopeType, 'screenshot_grant');
    expect(decoded.isScreenshotSignal, isTrue);
  });

  testWidgets('Blinking red dot appears in both inboxes when granted and tapping Revoke revokes both', (tester) async {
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
    final db = LocalDatabase(database: AppDatabase(NativeDatabase.memory()));

    final aliceNotif = DefaultNotificationService();
    final bobNotif = DefaultNotificationService();
    final alicePerms = ScreenshotPermissionService(chatService: ChatService(relayService: aliceRelay));
    final bobPerms = ScreenshotPermissionService(chatService: bobRelay == aliceRelay ? ChatService(relayService: aliceRelay) : ChatService(relayService: bobRelay));

    final aliceRepo = LocalChatRepository(
      database: db,
      chatService: ChatService(relayService: aliceRelay),
      encryptionService: aliceEnc,
      notificationService: aliceNotif,
      screenshotPermissionService: alicePerms,
    );
    final bobRepo = LocalChatRepository(
      database: db,
      chatService: ChatService(relayService: bobRelay),
      encryptionService: bobEnc,
      notificationService: bobNotif,
      screenshotPermissionService: bobPerms,
    );

    // Bob grants permission to Alice -> both Bob (granter) and Alice (receiver) have active grants
    await bobPerms.grantPermission(
      currentUserId: '@bob',
      partnerUsername: '@alice',
      option: ScreenshotDurationOption.min15,
    );
    await aliceRepo.syncPendingRelayMessages('@alice');

    // 1. Check receiver's ChatScreen (Alice): blinking red dot is visible
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(
          partnerName: 'Bob',
          partnerId: '@bob',
          currentUser: User(id: 'uid_alice', username: '@alice'),
          repository: aliceRepo,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byTooltip('Screenshot access active'), findsOneWidget);

    // 2. Tap red dot -> Revoke sheet opens -> tap Revoke -> revokes Alice & notifies Bob
    await tester.tap(find.byTooltip('Screenshot access active'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Revoke'), findsOneWidget);

    await tester.tap(find.text('Revoke'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip('Screenshot access active'), findsNothing);
    expect(alicePerms.canCaptureInChat('@bob'), isFalse);

    // Sync Bob's inbox -> Bob's grant is also revoked
    await bobRepo.syncPendingRelayMessages('@bob');
    expect(bobPerms.getGrant('@alice'), isNull);

    // 3. Re-grant -> verify granter's ChatScreen (Bob) also shows red dot and can revoke
    await bobPerms.grantPermission(
      currentUserId: '@bob',
      partnerUsername: '@alice',
      option: ScreenshotDurationOption.untilChanged,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(
          key: const ValueKey('bob_chat'),
          partnerName: 'Alice',
          partnerId: '@alice',
          currentUser: User(id: 'uid_bob', username: '@bob'),
          repository: bobRepo,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byTooltip('Screenshot access active'), findsOneWidget);

    await tester.tap(find.byTooltip('Screenshot access active'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Revoke'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip('Screenshot access active'), findsNothing);
    expect(bobPerms.getGrant('@alice'), isNull);

    aliceRepo.stopRelayListener();
    bobRepo.stopRelayListener();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    alicePerms.dispose();
    bobPerms.dispose();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await db.close();
    });
  });
}

