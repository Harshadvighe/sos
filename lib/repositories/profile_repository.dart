import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/user_role.dart';

abstract class ProfileRepository {
  Future<ActiveProfile?> getActiveProfile();
  Future<UserProfile?> getRegisteredUser();
  Future<HospitalProfile?> getRegisteredHospital();

  Future<void> saveUserProfile(UserProfile profile);
  Future<void> saveHospitalProfile(HospitalProfile profile);

  Future<bool> isLoggedIn();
  Future<bool> login({
    required AppRole role,
    required String phone,
    required String password,
  });
  Future<void> logout();

  Future<void> switchRole(AppRole role);
  Future<void> clearProfile();

  Future<void> saveLastKnownLocation(double lat, double lng);
  Future<({double lat, double lng, DateTime? updatedAt})?>
      getLastKnownLocation();
}

class SharedPreferencesProfileRepository implements ProfileRepository {
  static const _keyActiveRole = 'profile_active_role';
  static const _keyUserProfile = 'profile_user_json';
  static const _keyHospitalProfile = 'profile_hospital_json';
  static const _keyIsLoggedIn = 'profile_is_logged_in';
  static const _keyLastLat = 'last_gps_lat';
  static const _keyLastLng = 'last_gps_lng';
  static const _keyLastGpsAt = 'last_gps_updated_at';

  final SharedPreferences _prefs;

  SharedPreferencesProfileRepository(this._prefs);

  @override
  Future<bool> isLoggedIn() async {
    await _prefs.reload();
    return _prefs.getBool(_keyIsLoggedIn) ?? false;
  }

  @override
  Future<UserProfile?> getRegisteredUser() async {
    await _prefs.reload();
    final userRaw = _prefs.getString(_keyUserProfile);
    if (userRaw == null || userRaw.isEmpty) return null;
    try {
      return UserProfile.fromJson(jsonDecode(userRaw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<HospitalProfile?> getRegisteredHospital() async {
    await _prefs.reload();
    final hospitalRaw = _prefs.getString(_keyHospitalProfile);
    if (hospitalRaw == null || hospitalRaw.isEmpty) return null;
    try {
      return HospitalProfile.fromJson(
        jsonDecode(hospitalRaw) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<ActiveProfile?> getActiveProfile() async {
    await _prefs.reload();
    final loggedIn = _prefs.getBool(_keyIsLoggedIn) ?? false;
    if (!loggedIn) return null;

    final roleStr = _prefs.getString(_keyActiveRole);
    final role = AppRole.fromString(roleStr);
    if (role == null) return null;

    final user = await getRegisteredUser();
    final hospital = await getRegisteredHospital();

    if (role == AppRole.user && user == null) return null;
    if (role == AppRole.hospital && hospital == null) return null;

    return ActiveProfile(
      role: role,
      userProfile: user,
      hospitalProfile: hospital,
    );
  }

  @override
  Future<void> saveUserProfile(UserProfile profile) async {
    await _prefs.setString(_keyUserProfile, jsonEncode(profile.toJson()));
    await _prefs.setString(_keyActiveRole, AppRole.user.name);
    await _prefs.setBool(_keyIsLoggedIn, true);
  }

  @override
  Future<void> saveHospitalProfile(HospitalProfile profile) async {
    await _prefs.setString(
      _keyHospitalProfile,
      jsonEncode(profile.toJson()),
    );
    await _prefs.setString(_keyActiveRole, AppRole.hospital.name);
    await _prefs.setBool(_keyIsLoggedIn, true);
  }

  @override
  Future<bool> login({
    required AppRole role,
    required String phone,
    required String password,
  }) async {
    final cleanPhone = phone.trim();
    if (role == AppRole.user) {
      final user = await getRegisteredUser();
      if (user == null) return false;
      if (user.phone.trim() == cleanPhone && user.password == password) {
        await _prefs.setString(_keyActiveRole, AppRole.user.name);
        await _prefs.setBool(_keyIsLoggedIn, true);
        return true;
      }
      return false;
    } else {
      final hospital = await getRegisteredHospital();
      if (hospital == null) return false;
      if (hospital.phone.trim() == cleanPhone &&
          hospital.password == password) {
        await _prefs.setString(_keyActiveRole, AppRole.hospital.name);
        await _prefs.setBool(_keyIsLoggedIn, true);
        return true;
      }
      return false;
    }
  }

  @override
  Future<void> logout() async {
    await _prefs.setBool(_keyIsLoggedIn, false);
  }

  @override
  Future<void> switchRole(AppRole role) async {
    await _prefs.setString(_keyActiveRole, role.name);
  }

  @override
  Future<void> clearProfile() async {
    await _prefs.remove(_keyActiveRole);
    await _prefs.remove(_keyUserProfile);
    await _prefs.remove(_keyHospitalProfile);
    await _prefs.setBool(_keyIsLoggedIn, false);
  }

  @override
  Future<void> saveLastKnownLocation(double lat, double lng) async {
    await _prefs.setDouble(_keyLastLat, lat);
    await _prefs.setDouble(_keyLastLng, lng);
    await _prefs.setString(_keyLastGpsAt, DateTime.now().toIso8601String());
  }

  @override
  Future<({double lat, double lng, DateTime? updatedAt})?>
      getLastKnownLocation() async {
    await _prefs.reload();
    final lat = _prefs.getDouble(_keyLastLat);
    final lng = _prefs.getDouble(_keyLastLng);
    if (lat == null || lng == null) return null;
    final tsRaw = _prefs.getString(_keyLastGpsAt);
    return (
      lat: lat,
      lng: lng,
      updatedAt: tsRaw != null ? DateTime.tryParse(tsRaw) : null,
    );
  }
}
