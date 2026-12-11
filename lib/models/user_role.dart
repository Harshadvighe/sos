import 'dart:convert';

enum AppRole {
  user,
  hospital;

  String get label => switch (this) {
        AppRole.user => 'User',
        AppRole.hospital => 'Hospital',
      };

  static AppRole? fromString(String? value) {
    if (value == 'user') return AppRole.user;
    if (value == 'hospital') return AppRole.hospital;
    return null;
  }
}

class UserProfile {
  final String name;
  final String phone;
  final String? vehicleNumber;
  final String password;

  const UserProfile({
    required this.name,
    required this.phone,
    this.vehicleNumber,
    required this.password,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'phone': phone,
        'vehicleNumber': vehicleNumber,
        'password': password,
      };

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      name: (json['name'] as String?) ?? '',
      phone: (json['phone'] as String?) ?? '',
      vehicleNumber: json['vehicleNumber'] as String?,
      password: (json['password'] as String?) ?? '',
    );
  }
}

class HospitalProfile {
  final String hospitalName;
  final String registrationId;
  final String phone;
  final String email;
  final String address;
  final String city;
  final int ambulanceCount;
  final String emergencyType;
  final bool hasIcuAndTrauma;
  final double latitude;
  final double longitude;
  final String password;

  const HospitalProfile({
    required this.hospitalName,
    required this.registrationId,
    required this.phone,
    required this.email,
    required this.address,
    required this.city,
    required this.ambulanceCount,
    required this.emergencyType,
    required this.hasIcuAndTrauma,
    required this.latitude,
    required this.longitude,
    required this.password,
  });

  Map<String, dynamic> toJson() => {
        'hospitalName': hospitalName,
        'registrationId': registrationId,
        'phone': phone,
        'email': email,
        'address': address,
        'city': city,
        'ambulanceCount': ambulanceCount,
        'emergencyType': emergencyType,
        'hasIcuAndTrauma': hasIcuAndTrauma,
        'latitude': latitude,
        'longitude': longitude,
        'password': password,
      };

  factory HospitalProfile.fromJson(Map<String, dynamic> json) {
    return HospitalProfile(
      hospitalName: (json['hospitalName'] as String?) ?? '',
      registrationId: (json['registrationId'] as String?) ?? '',
      phone: (json['phone'] as String?) ?? '',
      email: (json['email'] as String?) ?? '',
      address: (json['address'] as String?) ?? '',
      city: (json['city'] as String?) ?? '',
      ambulanceCount: (json['ambulanceCount'] as num?)?.toInt() ?? 1,
      emergencyType:
          (json['emergencyType'] as String?) ?? 'Multi-Specialty Emergency',
      hasIcuAndTrauma: (json['hasIcuAndTrauma'] as bool?) ?? true,
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      password: (json['password'] as String?) ?? '',
    );
  }
}

class ActiveProfile {
  final AppRole role;
  final UserProfile? userProfile;
  final HospitalProfile? hospitalProfile;

  const ActiveProfile({
    required this.role,
    this.userProfile,
    this.hospitalProfile,
  });

  String get displayName => switch (role) {
        AppRole.user => userProfile?.name ?? 'User',
        AppRole.hospital => hospitalProfile?.hospitalName ?? 'Hospital',
      };

  String get phone => switch (role) {
        AppRole.user => userProfile?.phone ?? '',
        AppRole.hospital => hospitalProfile?.phone ?? '',
      };

  Map<String, dynamic> toJson() => {
        'role': role.name,
        'userProfile': userProfile?.toJson(),
        'hospitalProfile': hospitalProfile?.toJson(),
      };

  factory ActiveProfile.fromJson(Map<String, dynamic> json) {
    final role = AppRole.fromString(json['role'] as String?) ?? AppRole.user;
    return ActiveProfile(
      role: role,
      userProfile: json['userProfile'] != null
          ? UserProfile.fromJson(json['userProfile'] as Map<String, dynamic>)
          : null,
      hospitalProfile: json['hospitalProfile'] != null
          ? HospitalProfile.fromJson(
              json['hospitalProfile'] as Map<String, dynamic>,
            )
          : null,
    );
  }

  String toJsonString() => jsonEncode(toJson());

  factory ActiveProfile.fromJsonString(String raw) =>
      ActiveProfile.fromJson(jsonDecode(raw) as Map<String, dynamic>);
}
