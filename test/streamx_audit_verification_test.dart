import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skystream/core/cloudstream/cloudstream_repository.dart';
import 'package:skystream/features/streamx_admin/streamx_firebase_service.dart';

class InMemoryFirebaseAdapter implements HttpClientAdapter {
  final Map<String, dynamic> db = {'users': <String, dynamic>{}, 'config': <String, dynamic>{}};
  bool forceServerError = false;

  dynamic _getNode(List<String> segs) {
    dynamic cur = db;
    for (final s in segs) {
      if (cur is Map && cur.containsKey(s)) {
        cur = cur[s];
      } else {
        return null;
      }
    }
    return cur == null ? null : jsonDecode(jsonEncode(cur));
  }

  void _setNode(List<String> segs, dynamic val, {bool merge = false}) {
    Map<String, dynamic> cur = db;
    for (int i = 0; i < segs.length - 1; i++) {
      cur = (cur[segs[i]] ??= <String, dynamic>{}) as Map<String, dynamic>;
    }
    final last = segs.last;
    if (val == null) {
      cur.remove(last);
    } else if (merge && cur[last] is Map && val is Map) {
      (cur[last] as Map<String, dynamic>).addAll(Map<String, dynamic>.from(val));
    } else {
      cur[last] = jsonDecode(jsonEncode(val));
    }
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (forceServerError) {
      return ResponseBody.fromString('{"error":"Permission denied"}', 403);
    }
    final path = options.uri.path.replaceAll(RegExp(r'^/+|\.json$'), '');
    final segs = path.isEmpty ? <String>[] : path.split('/');
    final method = options.method.toUpperCase();

    if (method == 'GET') {
      return ResponseBody.fromString(
        jsonEncode(_getNode(segs)),
        200,
        headers: {Headers.contentTypeHeader: ['application/json']},
      );
    } else if (method == 'PUT') {
      _setNode(segs, options.data, merge: false);
      return ResponseBody.fromString(
        jsonEncode(options.data),
        200,
        headers: {Headers.contentTypeHeader: ['application/json']},
      );
    } else if (method == 'PATCH') {
      _setNode(segs, options.data, merge: true);
      return ResponseBody.fromString(
        jsonEncode(_getNode(segs)),
        200,
        headers: {Headers.contentTypeHeader: ['application/json']},
      );
    } else if (method == 'DELETE') {
      _setNode(segs, null);
      return ResponseBody.fromString('null', 200);
    }
    return ResponseBody.fromString('{"error":"unsupported"}', 405);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late InMemoryFirebaseAdapter fakeFb;
  late StreamXFirebaseService svc;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    fakeFb = InMemoryFirebaseAdapter();
    final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
      ..httpClientAdapter = fakeFb;
    svc = StreamXFirebaseService.instance;
    svc.setDioForTesting(dio);
    svc.isAdmin = false;
    svc.familyModeOn = true;
    svc.user18UnlockedOnHome = false;
  });

  test('Phase 3 & 8: Family Mode restricts 18+ providers and persists across app restarts', () async {
    final providers = ['AllMovieLand', 'KidsToon', '18+ VIP Hub', 'AdultXXX'];
    List<String> visibleProviders() {
      final show18 = svc.show18PlusOnHome;
      return providers.where((name) {
        final n = name.toLowerCase();
        final isAdult = n.contains('18+') || n.contains('adult') || n.contains('xxx');
        return show18 ? isAdult : !isAdult;
      }).toList();
    }

    // Default Family Mode ON: adult providers hidden
    expect(svc.familyModeOn, isTrue);
    expect(visibleProviders(), ['AllMovieLand', 'KidsToon']);

    // Custom PIN setup & unlock 18+
    await svc.setCustomFamilyPin('4321');
    expect(svc.verifyFamilyPin('4321'), isTrue);
    expect(svc.verifyFamilyPin('0000'), isFalse);

    await svc.unlock18PlusOnHome(true);
    expect(svc.familyModeOn, isFalse);
    expect(visibleProviders(), ['18+ VIP Hub', 'AdultXXX']);

    // Simulate app restart
    svc.familyModeOn = true;
    svc.user18UnlockedOnHome = false;
    await svc.loadConfig();

    expect(svc.familyModeOn, isFalse);
    expect(svc.show18PlusOnHome, isTrue);

    // Re-enable Family Mode and verify persistence after restart
    await svc.setFamilyMode(true);
    svc.familyModeOn = false;
    await svc.loadConfig();
    expect(svc.familyModeOn, isTrue);
    expect(visibleProviders(), ['AllMovieLand', 'KidsToon']);
  });

  test('Phases 4, 5, 7 & 8: Phone A -> ACTIVE -> Phone B blocked -> RESET DEVICE -> Phone B allowed & Phone A revoked -> NON-ACTIVE -> Error handling', () async {
    SharedPreferences.setMockInitialValues({'streamx_device_id': 'phone_A_hw_001'});
    final regA = await svc.registerOrCheckUser(
      nameInput: 'Ali Raza',
      emailInput: 'ali@example.com',
      passInput: 'pass123',
    );
    expect(regA['allowed'], isFalse);
    expect(regA['status'], 'pending');

    // Admin activates customer (ACTIVE)
    await svc.updateUserPackage(
      'ali_example_com',
      status: 'active',
      days: 30,
      pricePkr: 150,
      adultEnabled: true,
    );

    final checkA = await svc.registerOrCheckUser();
    expect(checkA['allowed'], isTrue);
    expect(checkA['status'], 'active');

    // Phone B attempts login before RESET DEVICE -> blocked
    SharedPreferences.setMockInitialValues({'streamx_device_id': 'phone_B_hw_002'});
    final tryB = await svc.registerOrCheckUser(
      nameInput: 'Ali Raza',
      emailInput: 'ali@example.com',
      passInput: 'pass123',
    );
    expect(tryB['allowed'], isFalse);
    expect(tryB['status'], 'device_locked');

    // Admin presses RESET DEVICE -> preserves account, status, packageDays, packagePrice
    await svc.resetUserDevice('ali_example_com');
    final storedAfterReset = fakeFb.db['users']['ali_example_com'] as Map<String, dynamic>;
    expect(storedAfterReset['status'], 'active');
    expect(storedAfterReset['packageDays'], 30);
    expect(storedAfterReset['packagePrice'], 150);
    expect(storedAfterReset['authorizedDeviceId'], '');

    // Phone B logs in -> succeeds and binds Phone B
    final loginB = await svc.registerOrCheckUser(
      nameInput: 'Ali Raza',
      emailInput: 'ali@example.com',
      passInput: 'pass123',
    );
    expect(loginB['allowed'], isTrue);
    expect(loginB['status'], 'active');

    // Old Phone A opens app again -> unauthorized
    SharedPreferences.setMockInitialValues({
      'streamx_device_id': 'phone_A_hw_001',
      'streamx_user_email': 'ali@example.com',
      'streamx_user_pass': 'pass123',
    });
    final oldPhoneA = await svc.registerOrCheckUser();
    expect(oldPhoneA['allowed'], isFalse);
    expect(oldPhoneA['status'], 'device_locked');

    // Admin sets customer to NON-ACTIVE -> Phone B access restricted
    await svc.updateUserPackage(
      'ali_example_com',
      status: 'non-active',
      days: 30,
      pricePkr: 150,
      adultEnabled: true,
    );
    SharedPreferences.setMockInitialValues({
      'streamx_device_id': 'phone_B_hw_002',
      'streamx_user_email': 'ali@example.com',
      'streamx_user_pass': 'pass123',
    });
    final deactivatedB = await svc.registerOrCheckUser();
    expect(deactivatedB['allowed'], isFalse);
    expect(deactivatedB['status'], 'non-active');

    // Firebase error propagation check (no silent UI-only fake updates)
    fakeFb.forceServerError = true;
    expect(
      () => svc.updateUserPackage('ali_example_com', status: 'active', days: 30, pricePkr: 150, adultEnabled: true),
      throwsException,
    );
    expect(() => svc.resetUserDevice('ali_example_com'), throwsException);
  });

  test('Phases 6 & 8: Plugin archive integrity rejects corrupt/HTML files and accepts valid CS3 ZIP archives', () async {
    final tmpDir = await Directory.systemTemp.createTemp('streamx_cs3_test_');
    try {
      // 1. Truncated/incomplete file (< 256 bytes)
      final smallPart = File('${tmpDir.path}/small.cs3.part');
      await smallPart.writeAsBytes(List<int>.filled(40, 0x50));
      await expectLater(
        CsArchiveValidator.validatePartFile(smallPart),
        throwsA(isA<FormatException>()),
      );
      expect(await smallPart.exists(), isFalse);

      // 2. HTML 404 page disguised as .cs3
      final htmlPart = File('${tmpDir.path}/notfound.cs3.part');
      await htmlPart.writeAsString('<!DOCTYPE html><html><body>404 Not Found</body></html>' * 10);
      await expectLater(
        CsArchiveValidator.validatePartFile(htmlPart),
        throwsA(isA<FormatException>()),
      );
      expect(await htmlPart.exists(), isFalse);

      // 3. Valid PK ZIP/CS3 archive (> 256 bytes starting with 0x50 0x4B 0x03 0x04)
      final validPart = File('${tmpDir.path}/valid.cs3.part');
      final bytes = <int>[0x50, 0x4B, 0x03, 0x04, ...List<int>.filled(512, 0x00)];
      await validPart.writeAsBytes(bytes);
      await CsArchiveValidator.validatePartFile(validPart);
      expect(await validPart.exists(), isTrue);
    } finally {
      if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
    }
  });
}
