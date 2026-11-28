import "dart:convert";
import "dart:math";

import "package:crypto/crypto.dart";
import "package:flutter/foundation.dart";
import "package:flutter_secure_storage/flutter_secure_storage.dart";

/// 本机可选账号。
///
/// 设计边界：
/// - 不联网、不注册云端服务；邮箱 + 密码只用于本机区分资料与后续手动云同步。
/// - 密码只保存 SHA-256(salt|email|password)，不存明文；资料仍默认只在本机。
/// - 不登录也能完整使用全部离线功能，符合“不强制注册账号”。
class AccountProfile {
  AccountProfile({required this.email, required this.nickname, required this.createdAt});

  final String email;
  final String nickname;
  final DateTime createdAt;

  String get maskedEmail {
    final int at = email.indexOf("@");
    if (at <= 1) return email;
    final String name = email.substring(0, at);
    final String visible = name.length <= 3 ? name.substring(0, 1) : name.substring(0, 3);
    return "$visible***${email.substring(at)}";
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        "email": email,
        "nickname": nickname,
        "createdAt": createdAt.toIso8601String(),
      };

  static AccountProfile fromJson(Map<String, dynamic> json) => AccountProfile(
        email: (json["email"] as String?) ?? "",
        nickname: (json["nickname"] as String?) ?? "考研同学",
        createdAt: DateTime.tryParse((json["createdAt"] as String?) ?? "") ?? DateTime.now(),
      );
}

class AccountResult {
  const AccountResult(this.ok, this.message);

  final bool ok;
  final String message;
}

class AccountService {
  AccountService._();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _profileKey = "qinglan_account_profile";
  static const String _saltKey = "qinglan_account_salt";
  static const String _hashKey = "qinglan_account_hash";

  static final ValueNotifier<AccountProfile?> current = ValueNotifier<AccountProfile?>(null);
  static bool _loaded = false;

  static bool isValidEmail(String value) {
    return RegExp(r"^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$").hasMatch(value.trim());
  }

  static bool isQqEmail(String value) => value.trim().toLowerCase().endsWith("@qq.com");

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final String? raw = await _storage.read(key: _profileKey);
      if (raw == null || raw.trim().isEmpty) return;
      final dynamic decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        current.value = AccountProfile.fromJson(decoded);
      }
    } on Object {
      // 安全存储尚未初始化或数据损坏时，保持未登录状态即可。
    }
  }

  static Future<AccountResult> register({
    required String email,
    required String password,
    required String confirmPassword,
  }) async {
    final String normalized = email.trim().toLowerCase();
    if (!isValidEmail(normalized)) {
      return const AccountResult(false, "请输入有效邮箱，例如 123456@qq.com");
    }
    if (password.length < 6) {
      return const AccountResult(false, "密码至少 6 位");
    }
    if (password != confirmPassword) {
      return const AccountResult(false, "两次输入的密码不一致");
    }

    try {
      final String? existing = await _storage.read(key: _profileKey);
      if (existing != null && existing.trim().isNotEmpty) {
        return const AccountResult(false, "本机已有账号，请直接登录；如需换号请先退出");
      }

      final Random random = Random.secure();
      final String salt = base64UrlEncode(List<int>.generate(16, (_) => random.nextInt(256)));
      final AccountProfile profile = AccountProfile(
        email: normalized,
        nickname: normalized.split("@").first,
        createdAt: DateTime.now(),
      );
      await _storage.write(key: _profileKey, value: jsonEncode(profile.toJson()));
      await _storage.write(key: _saltKey, value: salt);
      await _storage.write(key: _hashKey, value: _hash(salt, normalized, password));
      current.value = profile;
      return AccountResult(true, isQqEmail(normalized) ? "QQ 邮箱账号已创建（仅保存在本机）" : "账号已创建（仅保存在本机）");
    } on Object catch (e) {
      return AccountResult(false, "创建失败：$e");
    }
  }

  static Future<AccountResult> login({required String email, required String password}) async {
    final String normalized = email.trim().toLowerCase();
    if (!isValidEmail(normalized)) {
      return const AccountResult(false, "请输入有效邮箱");
    }
    if (password.isEmpty) {
      return const AccountResult(false, "请输入密码");
    }

    try {
      final String? raw = await _storage.read(key: _profileKey);
      final String? salt = await _storage.read(key: _saltKey);
      final String? hash = await _storage.read(key: _hashKey);
      if (raw == null || salt == null || hash == null) {
        return const AccountResult(false, "本机还没有注册账号");
      }
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return const AccountResult(false, "账号数据损坏，请退出后重新注册");
      }
      final AccountProfile profile = AccountProfile.fromJson(decoded);
      if (profile.email != normalized) {
        return const AccountResult(false, "邮箱与本机账号不匹配");
      }
      if (_hash(salt, normalized, password) != hash) {
        return const AccountResult(false, "密码不正确");
      }
      current.value = profile;
      return const AccountResult(true, "已登录本机账号");
    } on Object catch (e) {
      return AccountResult(false, "登录失败：$e");
    }
  }

  static Future<void> logout() async {
    await _storage.delete(key: _profileKey);
    await _storage.delete(key: _saltKey);
    await _storage.delete(key: _hashKey);
    current.value = null;
  }

  static String _hash(String salt, String email, String password) {
    return sha256.convert(utf8.encode("$salt|$email|$password")).toString();
  }
}
