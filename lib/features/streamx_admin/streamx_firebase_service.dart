import 'dart:math';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

class StreamXFirebaseService {
  static const String baseUrl = 'https://streamx-prime-default-rtdb.firebaseio.com';
  static const String adminEmail = 'streamx.prime001@gmail.com';
  static const String adminName = 'Tariq';
  static const String adminPinDefault = '7860';
  static const String adminPassDefault = 'tariq0441';

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 12),
    receiveTimeout: const Duration(seconds: 12),
  ));

  static final StreamXFirebaseService instance = StreamXFirebaseService._();
  StreamXFirebaseService._();

  bool global18PlusEnabled = false;
  bool user18PlusEnabled = false;
  bool liveTvEnabled = true;
  bool downloadsEnabled = true;
  bool isAdmin = false;
  String adminPin = adminPinDefault;
  String adminPass = adminPassDefault;
  Map<String, dynamic> currentUserData = {};

  bool get canAccess18Plus => isAdmin || (global18PlusEnabled && user18PlusEnabled);

  Future<String> getOrCreateDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString('streamx_device_id');
    if (id == null || id.isEmpty) {
      final rand = Random.secure();
      id = 'SX-${List.generate(12, (_) => rand.nextInt(16).toRadixString(16)).join()}';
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
        final cfg = Map<String, dynamic>.from(res.data);
        global18PlusEnabled = cfg['global18Plus'] == true;
        liveTvEnabled = cfg['liveTv'] != false;
        downloadsEnabled = cfg['downloads'] != false;
        adminPin = (cfg['adminPin'] ?? adminPinDefault).toString();
        adminPass = (cfg['adminPass'] ?? adminPassDefault).toString();
      }
    } catch (_) {}
  }

  Future<bool> loginAsAdmin(String name, String email, String pass) async {
    await loadConfig();
    final eOk = email.trim().toLowerCase() == adminEmail.toLowerCase();
    final pOk = pass.trim() == adminPass || pass.trim() == adminPassDefault;
    if (eOk && pOk) {
      isAdmin = true;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('streamx_is_admin', true);
      await prefs.setString('streamx_user_name', name.trim().isEmpty ? adminName : name.trim());
      return true;
    }
    return false;
  }

  Future<void> logoutAdmin() async {
    isAdmin = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('streamx_is_admin', false);
  }

  Future<void> updateAdminCredentials({String? newPass, String? newPin}) async {
    final patch = <String, dynamic>{};
    if (newPass != null && newPass.trim().isNotEmpty) {
      adminPass = newPass.trim();
      patch['adminPass'] = adminPass;
    }
    if (newPin != null && newPin.trim().isNotEmpty) {
      adminPin = newPin.trim();
      patch['adminPin'] = adminPin;
    }
    if (patch.isNotEmpty) {
      await _dio.patch('$baseUrl/config.json', data: patch);
    }
  }

  Future<void> updateGlobalConfig(Map<String, dynamic> patch) async {
    await _dio.patch('$baseUrl/config.json', data: patch);
    await loadConfig();
  }

  Future> registerOrCheckUser({String? nameInput}) async {
    await loadConfig();
    final prefs = await SharedPreferences.getInstance();
    final deviceId = await getOrCreateDeviceId();
    final savedName = nameInput?.trim().isNotEmpty == true
        ? nameInput!.trim()
        : (prefs.getString('streamx_user_name') ?? '');
    if (savedName.isNotEmpty) {
      await prefs.setString('streamx_user_name', savedName);
    }

    if (isAdmin) {
      return {'allowed': true, 'status': 'active', 'deviceId': deviceId, 'name': adminName};
    }

    try {
      final res = await _dio.get('$baseUrl/users/$deviceId.json');
      final now = DateTime.now().millisecondsSinceEpoch;
      if (res.data == null) {
        if (savedName.isEmpty) {
          return {'allowed': false, 'needsLogin': true, 'deviceId': deviceId};
        }
        final newUser = {
          'deviceId': deviceId,
          'name': savedName,
          'status': 'pending',
          'expiry': now,
          'packageDays': 0,
          'packagePrice': 0,
          'adultEnabled': false,
          'createdAt': now,
        };
        await _dio.put('$baseUrl/users/$deviceId.json', data: newUser);
        currentUserData = newUser;
        return {'allowed': false, 'status': 'pending', 'deviceId': deviceId, 'name': savedName};
      }

      final data = Map<String, dynamic>.from(res.data);
      if (savedName.isNotEmpty && (data['name'] ?? '').toString().isEmpty) {
        data['name'] = savedName;
        await _dio.patch('$baseUrl/users/$deviceId.json', data: {'name': savedName});
      }
      currentUserData = data;
      user18PlusEnabled = data['adultEnabled'] == true;
      final status = (data['status'] ?? 'pending').toString();
      final expiry = int.tryParse((data['expiry'] ?? 0).toString()) ?? 0;

      if (status == 'active' && (expiry == 0 || expiry > now)) {
        return {'allowed': true, 'status': 'active', 'deviceId': deviceId, 'name': data['name'] ?? savedName};
      }
      return {
        'allowed': false,
        'status': status == 'active' ? 'expired' : status,
        'deviceId': deviceId,
        'name': data['name'] ?? savedName,
      };
    } catch (_) {
      return {'allowed': false, 'status': 'offline', 'deviceId': deviceId, 'name': savedName};
    }
  }

  Future>> fetchAllUsers() async {
    try {
      final res = await _dio.get('$baseUrl/users.json');
      if (res.data is Map) {
        final out = <String, Map<String, dynamic>>{};
        (res.data as Map).forEach((k, v) {
          if (v is Map) out[k.toString()] = Map<String, dynamic>.from(v);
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

  Future<void> deleteUser(String deviceId) async {
    await _dio.delete('$baseUrl/users/$deviceId.json');
  }

  Future<void> createOrUpdateWatchParty(String roomId, Map<String, dynamic> data) async {
    await _dio.patch('$baseUrl/watch_parties/$roomId.json', data: data);
  }

  Future?> getWatchParty(String roomId) async {
    try {
      final res = await _dio.get('$baseUrl/watch_parties/$roomId.json');
      if (res.data is Map) return Map<String, dynamic>.from(res.data);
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
