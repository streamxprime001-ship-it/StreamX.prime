import 'package:flutter/foundation.dart';
// ignore_for_file: deprecated_member_use, use_build_context_synchronously, unused_import
import 'dart:math';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef JsonMap = Map<String, dynamic>;
typedef UsersMap = Map<String, JsonMap>;

class StreamXFirebaseService {
  static const String baseUrl = 'https://streamx-prime-default-rtdb.firebaseio.com';
  static const String adminEmail = 'streamx.prime001@gmail.com';
  static const String adminName = 'Tariq';
  static const String adminPinDefault = '7860';
  static const String adminPassDefault = 'Tariq0441#';
  static const String supportWhatsApp = '923296242076';
  static const String easyPaisaNumber = '03296242076';
  static const String accountHolderName = 'TARIQ AHMAD';

  @visibleForTesting
  void setDioForTesting(Dio client) => _dio = client;
  Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 12),
    receiveTimeout: const Duration(seconds: 12),
  ));

  static final StreamXFirebaseService instance = StreamXFirebaseService._();
  StreamXFirebaseService._();

  bool global18PlusEnabled = true;
  bool user18PlusEnabled = false;
  bool liveTvEnabled = true;
  bool downloadsEnabled = true;
  bool isAdmin = false;

  // Family Mode: ON by default (hides 18+ from Home until user turns Family Mode OFF & unlocks 18+)
  bool familyModeOn = true;
  bool user18UnlockedOnHome = false;
  String userFamilyPin = '';
  String _customFamilyPin = '';

  String selectedHomeCategory = 'All';
  void setHomeCategory(String cat) { selectedHomeCategory = cat; }

  String adminPin = adminPinDefault;
  String adminPass = adminPassDefault;
  String latestAppVersion = '';
  String updateApkUrl = '';
  static const String defaultAdultWebUrl = 'https://freeproom.com';
  String adultWebUrl = defaultAdultWebUrl;
  String updateNotes = '';
  JsonMap currentUserData = {};

  bool get canAccess18Plus => isAdmin || (global18PlusEnabled && user18PlusEnabled);

Future<String> getOrCreateDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
      userFamilyPin = prefs.getString('streamx_user_family_pin') ?? '';
    var id = prefs.getString('streamx_device_id');
    if (id == null || id.isEmpty) {
      final rand = Random.secure();
      id = 'SX-${List.generate(12, (_) => rand.nextInt(16).toRadixString(16)).join().toUpperCase()}';
      await prefs.setString('streamx_device_id', id);
    }
    return id;
  }

  Future<void> loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    familyModeOn = prefs.getBool('streamx_family_mode_on') ?? true;
    user18UnlockedOnHome = prefs.getBool('streamx_18_unlocked') ?? false;
    _customFamilyPin = prefs.getString('streamx_custom_family_pin') ?? '';
    user18PlusEnabled = prefs.getBool('streamx_user_18_enabled') ?? false;
    global18PlusEnabled = prefs.getBool('streamx_global_18_enabled') ?? true;
    try {
      isAdmin = prefs.getBool('streamx_is_admin') ?? false;
      final res = await _dio.get('$baseUrl/config.json');
      if (res.data is Map) {
        final cfg = JsonMap.from(res.data);
        global18PlusEnabled = cfg['global18Plus'] != false;
        await prefs.setBool('streamx_global_18_enabled', global18PlusEnabled);
        liveTvEnabled = cfg['liveTv'] != false;
        downloadsEnabled = cfg['downloads'] != false;
        adminPin = (cfg['adminPin'] ?? adminPinDefault).toString();
        adminPass = (cfg['adminPass'] ?? adminPassDefault).toString();
        latestAppVersion = (cfg['latestVersion'] ?? '').toString().trim();
        updateApkUrl = (cfg['updateApkUrl'] ?? '').toString().trim();
        updateNotes = (cfg['updateNotes'] ?? '').toString().trim();
        final rawAdult = (cfg['adultWebUrl'] ?? '').toString().trim();
        adultWebUrl = rawAdult.startsWith('http') ? rawAdult : defaultAdultWebUrl;
      }
    } catch (_) {}
  }

  Future<bool> loginAsAdmin(String name, String email, String pass) async {
    await loadConfig();
    if (email.trim().toLowerCase() == adminEmail.toLowerCase() &&
        (pass.trim() == adminPass || pass.trim() == adminPassDefault)) {
      isAdmin = true;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('streamx_is_admin', true);
      await prefs.setString('streamx_user_name', name.trim().isEmpty ? adminName : name.trim());
      return true;
    }
    return false;
  }

  Future<void> updateAdminCredentials({String? newPass, String? newPin}) async {
    final patch = JsonMap();
    if (newPass != null && newPass.trim().isNotEmpty) {
      adminPass = newPass.trim();
      patch['adminPass'] = adminPass;
    }
    if (newPin != null && newPin.trim().isNotEmpty) {
      adminPin = newPin.trim();
      patch['adminPin'] = adminPin;
    }
    if (patch.isNotEmpty) await _dio.patch('$baseUrl/config.json', data: patch);
  }


  Future<void> updateGlobalConfig(JsonMap patch) async {
    await _dio.patch('$baseUrl/config.json', data: patch);
    await loadConfig();
  }

  Future<void> pushAppUpdate({
    required String version,
    required String apkUrl,
    String notes = '',
  }) async {
    await _dio.patch('$baseUrl/config.json', data: {
      'latestVersion': version.trim(),
      'updateApkUrl': apkUrl.trim(),
      'updateNotes': notes.trim(),
    });
    await loadConfig();
  }

  bool get show18PlusOnHome => !familyModeOn && user18UnlockedOnHome && canAccess18Plus;
  bool get hasCustomFamilyPin => _customFamilyPin.trim().length >= 4;

  Future<void> setCustomFamilyPin(String pin) async {
    _customFamilyPin = pin.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('streamx_custom_family_pin', _customFamilyPin);
  }

  bool verifyFamilyPin(String entered) {
    final clean = entered.trim();
    if (clean.isEmpty) return false;
    if (_customFamilyPin.trim().length >= 4) {
      return clean == _customFamilyPin.trim();
    }
    return clean == '7860';
  }

  Future<void> setFamilyMode(bool on) async {
    familyModeOn = on;
    if (on) user18UnlockedOnHome = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('streamx_family_mode_on', familyModeOn);
    await prefs.setBool('streamx_18_unlocked', user18UnlockedOnHome);
  }

  Future<void> unlock18PlusOnHome(bool unlocked) async {
    if (unlocked && !canAccess18Plus) {
      user18UnlockedOnHome = false;
      familyModeOn = true;
      final p = await SharedPreferences.getInstance();
      await p.setBool('streamx_family_mode_on', true);
      await p.setBool('streamx_18_unlocked', false);
      return;
    }
    user18UnlockedOnHome = unlocked;
    if (unlocked) familyModeOn = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('streamx_family_mode_on', familyModeOn);
    await prefs.setBool('streamx_18_unlocked', user18UnlockedOnHome);
  }

  String _accountKeyForEmail(String email) {
    final norm = email.trim().toLowerCase();
    return norm.replaceAll(RegExp(r'[^a-z0-9]'), '_');
  }

  Future<JsonMap> registerOrCheckUser({
    String? nameInput,
    String? emailInput,
    String? passInput,
  }) async {
    await loadConfig();
    final prefs = await SharedPreferences.getInstance();
    final deviceId = await getOrCreateDeviceId();

    final savedName = (nameInput != null && nameInput.trim().isNotEmpty)
        ? nameInput.trim()
        : (prefs.getString('streamx_user_name') ?? '');
    final savedEmail = (emailInput != null && emailInput.trim().isNotEmpty)
        ? emailInput.trim().toLowerCase()
        : (prefs.getString('streamx_user_email') ?? '').toLowerCase();
    final savedPass = (passInput != null && passInput.trim().isNotEmpty)
        ? passInput.trim()
        : (prefs.getString('streamx_user_pass') ?? '');

    if (savedName.isNotEmpty) await prefs.setString('streamx_user_name', savedName);
    if (savedEmail.isNotEmpty) await prefs.setString('streamx_user_email', savedEmail);
    if (savedPass.isNotEmpty) await prefs.setString('streamx_user_pass', savedPass);

    if (isAdmin) {
      return {
        'allowed': true,
        'status': 'active',
        'deviceId': deviceId,
        'name': adminName,
      };
    }

    if (savedEmail.isEmpty || savedPass.isEmpty) {
      return {'allowed': false, 'needsLogin': true, 'deviceId': deviceId};
    }

    try {
      final accountKey = _accountKeyForEmail(savedEmail);
      final now = DateTime.now().millisecondsSinceEpoch;
      String targetKey = accountKey;
      JsonMap? data;

      // 1. Primary lookup by normalized email account key
      final res = await _dio.get('$baseUrl/users/$accountKey.json');
      if (res.data is Map) {
        data = JsonMap.from(res.data);
      } else {
        // 2. Backwards-compatible lookup for existing deviceId-keyed customers
        final legacyRes = await _dio.get('$baseUrl/users/$deviceId.json');
        if (legacyRes.data is Map) {
          final legacyMap = JsonMap.from(legacyRes.data);
          final legacyEmail = (legacyMap['email'] ?? '').toString().trim().toLowerCase();
          if (legacyEmail.isEmpty || legacyEmail == savedEmail) {
            targetKey = deviceId;
            data = legacyMap;
          }
        }
        if (data == null) {
          final allRes = await _dio.get('$baseUrl/users.json');
          if (allRes.data is Map) {
            for (final entry in (allRes.data as Map).entries) {
              if (entry.value is Map) {
                final m = JsonMap.from(entry.value);
                if ((m['email'] ?? '').toString().trim().toLowerCase() == savedEmail) {
                  targetKey = entry.key.toString();
                  data = m;
                  break;
                }
              }
            }
          }
        }
      }

      // 3. New customer registration (starts pending, bound to first phone)
      if (data == null) {
        if (savedName.isEmpty) {
          return {'allowed': false, 'needsLogin': true, 'deviceId': deviceId};
        }
        final newUser = <String, dynamic>{
          'accountKey': accountKey,
          'deviceId': deviceId,
          'authorizedDeviceId': deviceId,
          'deviceSessionVersion': 1,
          'name': savedName,
          'email': savedEmail,
          'password': savedPass,
          'status': 'pending',
          'expiry': now,
          'packageDays': 30,
          'packagePrice': 150,
          'adultEnabled': true,
          'createdAt': now,
        };
        await _dio.put('$baseUrl/users/$accountKey.json', data: newUser);
        currentUserData = newUser;
        return {
          'allowed': false,
          'status': 'pending',
          'deviceId': deviceId,
          'name': savedName,
          'email': savedEmail,
          'password': savedPass,
        };
      }

      // 4. Verify password
      final storedPass = (data['password'] ?? '').toString();
      if (storedPass.isNotEmpty && storedPass != savedPass) {
        return {
          'allowed': false,
          'status': 'invalid_credentials',
          'message': 'Incorrect password for this account.',
          'deviceId': deviceId,
        };
      }

      // 5. Single-device authorization (supports Admin RESET DEVICE flow)
      final authDev = (data['authorizedDeviceId'] ?? data['deviceId'] ?? '').toString().trim();
      final sessionVer = int.tryParse((data['deviceSessionVersion'] ?? 1).toString()) ?? 1;

      if (authDev.isEmpty) {
        // Admin cleared authorizedDeviceId via RESET DEVICE: bind this new phone securely
        await _dio.patch('$baseUrl/users/$targetKey.json', data: {
          'authorizedDeviceId': deviceId,
          'deviceId': deviceId,
          if (savedName.isNotEmpty) 'name': savedName,
          'lastLoginAt': now,
        });
        data['authorizedDeviceId'] = deviceId;
        data['deviceId'] = deviceId;
      } else if (authDev != deviceId) {
        return {
          'allowed': false,
          'status': 'device_locked',
          'message': 'This account is registered on another phone. Ask Admin to press RESET DEVICE.',
          'deviceId': deviceId,
          'name': data['name'] ?? savedName,
        };
      }

      currentUserData = data;
      user18PlusEnabled = data['adultEnabled'] != false;
      final _p18 = await SharedPreferences.getInstance();
      await _p18.setBool('streamx_user_18_enabled', user18PlusEnabled);
      if (!canAccess18Plus && user18UnlockedOnHome) {
        user18UnlockedOnHome = false;
        familyModeOn = true;
        await _p18.setBool('streamx_family_mode_on', true);
        await _p18.setBool('streamx_18_unlocked', false);
      }
      final status = (data['status'] ?? 'pending').toString().trim().toLowerCase();
      final expiry = int.tryParse((data['expiry'] ?? 0).toString()) ?? 0;

      if ((status == 'active' || status == 'approved') && (expiry == 0 || expiry > now)) {
        return {
          'allowed': true,
          'status': 'active',
          'deviceId': deviceId,
          'deviceSessionVersion': sessionVer,
          'name': data['name'] ?? savedName,
        };
      }

      final resolvedStatus = (status == 'active' || status == 'approved')
          ? 'expired'
          : (status == 'non-active' || status == 'blocked' ? 'non-active' : status);
      return {
        'allowed': false,
        'status': resolvedStatus,
        'deviceId': deviceId,
        'name': data['name'] ?? savedName,
      };
    } catch (e) {
      return {
        'allowed': false,
        'status': 'offline',
        'message': 'Firebase connection error: $e',
        'deviceId': deviceId,
        'name': savedName,
        'email': savedEmail,
      };
    }
  }

  Future<UsersMap> fetchAllUsers() async {
    final res = await _dio.get('$baseUrl/users.json');
    final out = UsersMap();
    if (res.data is Map) {
      (res.data as Map).forEach((k, v) {
        if (v is Map) out[k.toString()] = JsonMap.from(v);
      });
    }
    return out;
  }

  Future<void> updateUserPackage(
    String userKey, {
    required String status,
    required int days,
    required int pricePkr,
    required bool adultEnabled,
  }) async {
    final normalizedStatus = status.trim().toLowerCase();
    final expiry = normalizedStatus == 'active'
        ? DateTime.now().add(Duration(days: days)).millisecondsSinceEpoch
        : DateTime.now().millisecondsSinceEpoch;
    final res = await _dio.patch(
      '$baseUrl/users/$userKey.json',
      data: {
        'status': normalizedStatus,
        'expiry': expiry,
        'packageDays': days,
        'packagePrice': pricePkr,
        'adultEnabled': adultEnabled,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      },
    );
    if ((res.statusCode ?? 500) >= 400) {
      throw Exception('Firebase rejected status update (HTTP ${res.statusCode})');
    }
  }

  Future<void> resetUserDevice(String userKey) async {
    final curRes = await _dio.get('$baseUrl/users/$userKey.json');
    if (curRes.data is! Map) {
      throw Exception('Customer record not found in Firebase.');
    }
    final cur = JsonMap.from(curRes.data);
    final nextVer = (int.tryParse((cur['deviceSessionVersion'] ?? 1).toString()) ?? 1) + 1;
    // Preserves status, expiry, packageDays, packagePrice, name, email, password
    final res = await _dio.patch(
      '$baseUrl/users/$userKey.json',
      data: {
        'authorizedDeviceId': '',
        'deviceId': '',
        'deviceSessionVersion': nextVer,
        'lastDeviceResetAt': DateTime.now().millisecondsSinceEpoch,
      },
    );
    if ((res.statusCode ?? 500) >= 400) {
      throw Exception('Firebase rejected device reset (HTTP ${res.statusCode})');
    }
  }

  Future<void> deleteUser(String userKey) async {
    final res = await _dio.delete('$baseUrl/users/$userKey.json');
    if ((res.statusCode ?? 500) >= 400) {
      throw Exception('Firebase rejected delete (HTTP ${res.statusCode})');
    }
  }

  Future<void> createOrUpdateWatchParty(String roomId, JsonMap data) async =>
      _dio.patch('$baseUrl/watch_parties/$roomId.json', data: data);

  Future<JsonMap?> getWatchParty(String roomId) async {
    try {
      final res = await _dio.get('$baseUrl/watch_parties/$roomId.json');
      if (res.data is Map) return JsonMap.from(res.data);
    } catch (_) {}
    return null;
  }

  Future<void> postWatchPartyMessage(String roomId, String sender, String text) async {
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    await _dio.put('$baseUrl/watch_parties/$roomId/chat/$id.json', data: {
      'sender': sender,
      'text': text,
      'ts': DateTime.now().millisecondsSinceEpoch,
    });
  }
}
