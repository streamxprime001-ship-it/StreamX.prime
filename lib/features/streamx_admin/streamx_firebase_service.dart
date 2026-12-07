import 'dart:math';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

class StreamXFirebaseService {
  static const String baseUrl = 'https://streamx-prime-default-rtdb.firebaseio.com';
  static const String adminEmail = 'streamxprime001@gmail.com';
  static const String adminPinDefault = '7860';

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
  Map<String, dynamic> currentUserData = {};

  bool get canAccess18Plus => isAdmin || (global18PlusEnabled && user18PlusEnabled);

  Future<String> getOrCreateDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString('streamx_device_id');
    if (id == null || id.isEmpty) {
      final rand = Random.secure();
      id = 'SX-${List.generate(12, (_) => rand.nextInt(16).toRadixString(16)).join().toUpperCase()}';
      await prefs.setString('streamx_device_id', id);
    }
    return id;
  }

  String sanitizeKey(String email) => email.trim().toLowerCase().replaceAll(RegExp(r'[.#$\[\]]'), '_');

  Future<void> loadGlobalConfig() async {
    try {
      final res = await _dio.get('$baseUrl/config.json');
      if (res.data is Map) {
        final cfg = Map<String, dynamic>.from(res.data);
        global18PlusEnabled = cfg['global18Plus'] == true;
        liveTvEnabled = cfg['liveTvEnabled'] != false;
        downloadsEnabled = cfg['downloadsEnabled'] != false;
        adminPin = (cfg['adminPin'] ?? adminPinDefault).toString();
      }
    } catch (_) {}
  }

  Future<void> updateGlobalConfig(Map<String, dynamic> updates) async {
    await _dio.patch('$baseUrl/config.json', data: updates);
    await loadGlobalConfig();
  }

  Future<Map<String, dynamic>> loginOrRegister({
    required String email,
    required String password,
    String name = '',
    bool isSignUp = false,
  }) async {
    await loadGlobalConfig();
    final cleanEmail = email.trim().toLowerCase();
    final key = sanitizeKey(cleanEmail);
    final deviceId = await getOrCreateDeviceId();

    // Admin direct login
    if (cleanEmail == adminEmail && password == 'Tariq@786') {
      isAdmin = true;
      user18PlusEnabled = true;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('sx_email', cleanEmail);
      await prefs.setString('sx_pass', password);
      return {'ok': true, 'isAdmin': true};
    }

    final res = await _dio.get('$baseUrl/users/$key.json');
    final existing = res.data;

    if (isSignUp) {
      if (existing != null) {
        return {'ok': false, 'msg': 'Yeh Email pehle se registered hai. Login karein.'};
      }
      final newUser = {
        'name': name.trim().isEmpty ? cleanEmail.split('@').first : name.trim(),
        'email': cleanEmail,
        'password': password,
        'deviceId': deviceId,
        'status': 'pending',
        'expiryMs': 0,
        'allow18Plus': false,
        'createdAt': DateTime.now().millisecondsSinceEpoch,
      };
      await _dio.put('$baseUrl/users/$key.json', data: newUser);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('sx_email', cleanEmail);
      await prefs.setString('sx_pass', password);
      currentUserData = newUser;
      return {'ok': false, 'pending': true, 'msg': 'Account ban gaya hai! Admin approval ke liye payment bhejein.'};
    }

    if (existing == null || existing is! Map) {
      return {'ok': false, 'msg': 'Account nahi mila. Pehle Sign Up karein.'};
    }

    final user = Map<String, dynamic>.from(existing);
    if (user['password'] != password) {
      return {'ok': false, 'msg': 'Password ghalat hai.'};
    }

    // Single Device Lock
    final savedDevice = (user['deviceId'] ?? '').toString();
    if (savedDevice.isEmpty) {
      await _dio.patch('$baseUrl/users/$key.json', data: {'deviceId': deviceId});
      user['deviceId'] = deviceId;
    } else if (savedDevice != deviceId) {
      return {
        'ok': false,
        'msg': 'Single-Device Lock: Yeh account kisi aur mobile/TV par active hai. Admin se device reset karwayein.'
      };
    }

    currentUserData = user;
    user18PlusEnabled = user['allow18Plus'] == true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('sx_email', cleanEmail);
    await prefs.setString('sx_pass', password);

    final status = (user['status'] ?? 'pending').toString();
    final expiryMs = (user['expiryMs'] is int) ? user['expiryMs'] as int : int.tryParse('${user['expiryMs']}') ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;

    if (status == 'blocked') {
      return {'ok': false, 'msg': 'Aapka account Admin ne block kar diya hai.'};
    }
    if (status != 'active' || expiryMs < now) {
      return {
        'ok': false,
        'pending': true,
        'msg': status == 'active' ? 'Aapka package expire ho gaya hai. Renew karwayein.' : 'Aapka account abhi pending hai.'
      };
    }

    return {'ok': true, 'user': user};
  }

  Future<Map<String, Map<String, dynamic>>> fetchAllUsers() async {
    final res = await _dio.get('$baseUrl/users.json');
    if (res.data is! Map) return {};
    final raw = Map<String, dynamic>.from(res.data);
    final result = <String, Map<String, dynamic>>{};
    raw.forEach((k, v) {
      if (v is Map) result[k] = Map<String, dynamic>.from(v);
    });
    return result;
  }

  Future<void> updateUser(String key, Map<String, dynamic> updates) async {
    await _dio.patch('$baseUrl/users/$key.json', data: updates);
  }

  Future<void> deleteUser(String key) async {
    await _dio.delete('$baseUrl/users/$key.json');
  }

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('sx_email');
    await prefs.remove('sx_pass');
    isAdmin = false;
    user18PlusEnabled = false;
    currentUserData = {};
  }
}
