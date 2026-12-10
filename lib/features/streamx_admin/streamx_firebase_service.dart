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

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 12),
    receiveTimeout: const Duration(seconds: 12),
  ));

  static final StreamXFirebaseService instance = StreamXFirebaseService._();
  StreamXFirebaseService._();

  bool global18PlusEnabled = true;
  bool user18PlusEnabled = true;
  bool liveTvEnabled = true;
  bool downloadsEnabled = true;
  bool isAdmin = false;

  // Family Mode: ON by default (hides 18+ from Home until user turns Family Mode OFF & unlocks 18+)
  bool familyModeOn = true;
  bool user18UnlockedOnHome = false;
  String userFamilyPin = '';
  bool get hasCustomFamilyPin => userFamilyPin.isNotEmpty;
  String selectedHomeCategory = 'All';
  void setHomeCategory(String cat) { selectedHomeCategory = cat; }

  String adminPin = adminPinDefault;
  String adminPass = adminPassDefault;
  String latestAppVersion = '';
  String updateApkUrl = '';
  String updateNotes = '';
  JsonMap currentUserData = {};

  bool get canAccess18Plus => isAdmin || (global18PlusEnabled && user18PlusEnabled);
  bool get show18PlusOnHome => !familyModeOn && user18UnlockedOnHome && canAccess18Plus;

  void setFamilyMode(bool enabled) {
    familyModeOn = enabled;
    if (enabled) {
      user18UnlockedOnHome = false;
    }
  }


  Future<void> setCustomFamilyPin(String pin) async {
    final clean = pin.trim();
    if (clean.isEmpty) return;
    userFamilyPin = clean;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('streamx_user_family_pin', clean);
  }

  bool verifyFamilyPin(String input) {
    final clean = input.trim();
    if (clean.isEmpty) return false;
    if (clean == adminPin || clean == adminPinDefault) return true;
    return userFamilyPin.isNotEmpty && clean == userFamilyPin;
  }

  void unlock18PlusOnHome(bool unlocked) {
    if (unlocked) {
      familyModeOn = false;
      global18PlusEnabled = true;
      user18PlusEnabled = true;
      user18UnlockedOnHome = true;
    } else {
      user18UnlockedOnHome = false;
    }
  }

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
    try {
      final prefs = await SharedPreferences.getInstance();
      isAdmin = prefs.getBool('streamx_is_admin') ?? false;
      final res = await _dio.get('$baseUrl/config.json');
      if (res.data is Map) {
        final cfg = JsonMap.from(res.data);
        global18PlusEnabled = cfg['global18Plus'] != false;
        liveTvEnabled = cfg['liveTv'] != false;
        downloadsEnabled = cfg['downloads'] != false;
        adminPin = (cfg['adminPin'] ?? adminPinDefault).toString();
        adminPass = (cfg['adminPass'] ?? adminPassDefault).toString();
        latestAppVersion = (cfg['latestVersion'] ?? '').toString().trim();
        updateApkUrl = (cfg['updateApkUrl'] ?? '').toString().trim();
        updateNotes = (cfg['updateNotes'] ?? '').toString().trim();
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

  Future<void> resetUserDevice(String userId) async {
    await _dio.patch('$baseUrl/users/$userId.json', data: {'deviceId': ''});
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
        ? emailInput.trim()
        : (prefs.getString('streamx_user_email') ?? '');
    final savedPass = (passInput != null && passInput.trim().isNotEmpty)
        ? passInput.trim()
        : (prefs.getString('streamx_user_pass') ?? '');

    if (savedName.isNotEmpty) await prefs.setString('streamx_user_name', savedName);
    if (savedEmail.isNotEmpty) await prefs.setString('streamx_user_email', savedEmail);
    if (savedPass.isNotEmpty) await prefs.setString('streamx_user_pass', savedPass);

    if (isAdmin) {
      return {'allowed': true, 'status': 'active', 'deviceId': deviceId, 'name': adminName};
    }

    try {
      final res = await _dio.get('$baseUrl/users/$deviceId.json');
      final now = DateTime.now().millisecondsSinceEpoch;
      if (res.data == null) {
        if (savedName.isEmpty || savedEmail.isEmpty || savedPass.isEmpty) {
          return {'allowed': false, 'needsLogin': true, 'deviceId': deviceId};
        }
        final newUser = {
          'deviceId': deviceId,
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
        await _dio.put('$baseUrl/users/$deviceId.json', data: newUser);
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

      final data = JsonMap.from(res.data);
      // Update credentials on device if user re-submitted registration
      if (nameInput != null && nameInput.trim().isNotEmpty) {
        data['name'] = savedName;
        if (savedEmail.isNotEmpty) data['email'] = savedEmail;
        if (savedPass.isNotEmpty) data['password'] = savedPass;
        await _dio.patch('$baseUrl/users/$deviceId.json', data: {
          'name': savedName,
          if (savedEmail.isNotEmpty) 'email': savedEmail,
          if (savedPass.isNotEmpty) 'password': savedPass,
        });
      }

      currentUserData = data;
      user18PlusEnabled = data['adultEnabled'] != false;
      final status = (data['status'] ?? 'pending').toString();
      final expiry = int.tryParse((data['expiry'] ?? 0).toString()) ?? 0;
      if ((status == 'active' || status == 'approved') && (expiry == 0 || expiry > now)) {
        return {
          'allowed': true,
          'status': 'active',
          'deviceId': deviceId,
          'name': data['name'] ?? savedName,
        };
      }
      return {
        'allowed': false,
        'status': status == 'active' ? 'expired' : status,
        'deviceId': deviceId,
        'name': data['name'] ?? savedName,
        'email': data['email'] ?? savedEmail,
        'password': data['password'] ?? savedPass,
      };
    } catch (_) {
      return {
        'allowed': false,
        'status': 'offline',
        'deviceId': deviceId,
        'name': savedName,
        'email': savedEmail,
        'password': savedPass,
      };
    }
  }

  Future<UsersMap> fetchAllUsers() async {
    try {
      final res = await _dio.get('$baseUrl/users.json');
      if (res.data is Map) {
        final out = UsersMap();
        (res.data as Map).forEach((k, v) {
          if (v is Map) out[k.toString()] = JsonMap.from(v);
        });
        return out;
      }
    } catch (_) {}
    return {};
  }

  Future<void> updateUserPackage(
    String deviceId, {
    required String status,
    required int days,
    required int pricePkr,
    required bool adultEnabled,
  }) async {
    final expiry = DateTime.now().add(Duration(days: days)).millisecondsSinceEpoch;
    await _dio.patch('$baseUrl/users/$deviceId.json', data: {
      'status': status,
      'expiry': expiry,
      'packageDays': days,
      'packagePrice': pricePkr,
      'adultEnabled': adultEnabled,
    });
  }

  Future<void> deleteUser(String deviceId) async => _dio.delete('$baseUrl/users/$deviceId.json');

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
