import 'dart:convert';
import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

const String _apiBaseUrlFromEnv = String.fromEnvironment('API_BASE_URL', defaultValue: '');
const String _googleWebClientIdFromEnv = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID', defaultValue: '');

String get apiBaseUrl {
  if (_apiBaseUrlFromEnv.isNotEmpty) return _apiBaseUrlFromEnv;
  if (kIsWeb) return '${Uri.base.scheme}//${Uri.base.host}:5000';
  if (defaultTargetPlatform == TargetPlatform.android) return 'http://10.163.47.133:5000';
  return 'http://localhost:5000';
}

class AppColors {
  static const bg = Color(0xFFF4F6F8);
  static const surface = Colors.white;
  static const primary = Color(0xFF0F766E);
  static const accent = Color(0xFFF59E0B);
  static const text = Color(0xFF0F172A);
  static const muted = Color(0xFF64748B);
  static const danger = Color(0xFFDC2626);
}

enum AuthRole { user, admin, delivery }

String _extractRoleFromToken(String token) {
  try {
    final parts = token.split('.');
    if (parts.length != 3) return 'user';
    final payload = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
    if (payload is Map<String, dynamic>) {
      final role = '${payload['role'] ?? 'user'}'.trim().toLowerCase();
      if (role == 'admin' || role == 'delivery' || role == 'user') return role;
    }
  } catch (_) {}
  return 'user';
}

void main() {
  runApp(const UserApp());
}

class UserApp extends StatefulWidget {
  const UserApp({super.key});

  @override
  State<UserApp> createState() => _UserAppState();
}

class _UserAppState extends State<UserApp> {
  String? _token;
  bool _isAdmin = false;
  bool _isDelivery = false;
  bool _isGuest = false;
  bool _locationReady = false;
  Position? _currentLocation;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'ApnaCart',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.primary,
          primary: AppColors.primary,
          secondary: AppColors.accent,
        ),
        scaffoldBackgroundColor: AppColors.bg,
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.transparent,
          foregroundColor: AppColors.text,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: false,
        ),
        cardTheme: CardThemeData(
          color: AppColors.surface,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFDDE3EA)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: AppColors.primary, width: 1.4),
          ),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        ),
      ),
      home: _isGuest
          ? GuestDashboard(
              onLoginTap: () => setState(() {
                _isGuest = false;
              }),
            )
          : _token == null
          ? !_locationReady
              ? LocationPermissionGate(
                  onLocationReady: (position) {
                    setState(() {
                      _currentLocation = position;
                      _locationReady = true;
                    });
                  },
                  onSkip: () {
                    setState(() {
                      _currentLocation = null;
                      _locationReady = true;
                    });
                  },
                )
              : AuthScreen(
                  currentLocation: _currentLocation,
                  onLoggedIn: (token) => setState(() {
                    _isGuest = false;
                    _token = token;
                    final role = _extractRoleFromToken(token);
                    _isAdmin = role == 'admin';
                    _isDelivery = role == 'delivery';
                  }),
                  onSkipLogin: () => setState(() {
                    _isGuest = true;
                  }),
                )
          : _isDelivery
              ? DeliveryHome(
                  token: _token!,
                  onLogout: () => setState(() {
                    _token = null;
                    _isAdmin = false;
                    _isDelivery = false;
                    _isGuest = false;
                  }),
                )
              : UserHome(
                  token: _token!,
                  isAdmin: _isAdmin,
                  onLogout: () => setState(() {
                    _token = null;
                    _isAdmin = false;
                    _isDelivery = false;
                    _isGuest = false;
                  }),
                ),
    );
  }
}

class ApiClient {
  ApiClient(this.token);

  final String token;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Authorization': token,
      };

  Future<dynamic> get(String path) async {
    final response = await http.get(
      Uri.parse('$apiBaseUrl$path'),
      headers: _headers,
    );
    return _parseResponse(response);
  }

  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    final response = await http.post(
      Uri.parse('$apiBaseUrl$path'),
      headers: _headers,
      body: jsonEncode(body),
    );
    return _parseResponse(response);
  }

  Future<dynamic> put(String path, Map<String, dynamic> body) async {
    final response = await http.put(
      Uri.parse('$apiBaseUrl$path'),
      headers: _headers,
      body: jsonEncode(body),
    );
    return _parseResponse(response);
  }

  Future<dynamic> delete(String path) async {
    final response = await http.delete(
      Uri.parse('$apiBaseUrl$path'),
      headers: _headers,
    );
    return _parseResponse(response);
  }

  dynamic _parseResponse(http.Response response) {
    dynamic body = {};
    if (response.body.isNotEmpty) {
      try {
        body = jsonDecode(response.body);
      } catch (_) {
        final preview = response.body.length > 120 ? '${response.body.substring(0, 120)}...' : response.body;
        throw Exception(
          'Non-JSON response from API (${response.statusCode}). '
          'Check backend URL/server. Response starts with: $preview',
        );
      }
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return body;
    }
    final msg = body is Map<String, dynamic> ? body['msg'] ?? 'Request failed' : 'Request failed';
    throw Exception(msg);
  }
}

class LocationPermissionGate extends StatefulWidget {
  const LocationPermissionGate({
    super.key,
    required this.onLocationReady,
    required this.onSkip,
  });

  final ValueChanged<Position> onLocationReady;
  final VoidCallback onSkip;

  @override
  State<LocationPermissionGate> createState() => _LocationPermissionGateState();
}

class _LocationPermissionGateState extends State<LocationPermissionGate> with WidgetsBindingObserver {
  bool _loading = false;
  String? _error;
  bool _retryPermissionOnResume = false;
  bool _permissionDeniedForever = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _retryPermissionOnResume && !_loading) {
      _retryPermissionOnResume = false;
      _checkPermissionAfterSettings();
    }
  }

  Future<void> _checkPermissionAfterSettings() async {
    final permission = await Geolocator.checkPermission();
    if (!mounted) return;
    if (permission == LocationPermission.deniedForever || permission == LocationPermission.denied) {
      setState(() {
        _permissionDeniedForever = !kIsWeb && permission == LocationPermission.deniedForever;
        _error = kIsWeb
            ? 'Location is blocked in browser. Allow location for this site, then tap Retry.'
            : (_permissionDeniedForever
                ? 'Location is still denied. Enable it in app settings, then tap Continue.'
                : null);
      });
      return;
    }
    await _requestLocation(requestAlways: false);
  }

  Future<void> _requestLocation({required bool requestAlways}) async {
    setState(() {
      _loading = true;
      _error = null;
      _permissionDeniedForever = false;
    });
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        throw Exception('Location service is turned off. Please enable GPS and try again.');
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied) {
        throw Exception('Location permission denied.');
      }

      if (permission == LocationPermission.deniedForever) {
        if (!mounted) return;
        setState(() {
          _permissionDeniedForever = !kIsWeb;
          _error = kIsWeb
              ? 'Location is blocked in this browser. Use the browser lock icon near URL and allow location, then tap Retry.'
              : null;
          _loading = false;
        });
        return;
      }

      if (requestAlways && !kIsWeb && permission != LocationPermission.always) {
        permission = await Geolocator.requestPermission();
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 0,
        ),
      );

      if (!mounted) return;
      widget.onLocationReady(position);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Future<void> _openSettingsAndRetry() async {
    setState(() {
      _error = null;
    });

    if (kIsWeb) {
      setState(() {
        _error = 'App settings are not available on web. Please allow location in browser site settings.';
      });
      return;
    }

    final opened = await Geolocator.openAppSettings();
    if (!opened) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not open app settings on this device.';
      });
      return;
    }

    _retryPermissionOnResume = true;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Allow location in settings, then return to app.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFE8FBF7), Color(0xFFF4F6F8)],
          ),
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              margin: const EdgeInsets.all(20),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        CircleAvatar(
                          radius: 18,
                          backgroundColor: Color(0xFFE7F6F4),
                          child: Icon(Icons.location_on_rounded, color: AppColors.primary),
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Allow location access',
                            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.text),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'To provide nearby delivery and address autofill, ApnaCart needs your current location.',
                      style: TextStyle(color: AppColors.muted, height: 1.4),
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _loading ? null : () => _requestLocation(requestAlways: false),
                        child: Text(_loading ? 'Please wait...' : 'Allow only while using app'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: _loading ? null : widget.onSkip,
                        child: const Text('Skip for now'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (!kIsWeb) ...[
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton(
                          onPressed: _loading ? null : () => _requestLocation(requestAlways: true),
                          child: const Text('Allow all the time'),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: _loading ? null : _openSettingsAndRetry,
                        child: const Text('Open app settings'),
                      ),
                    ] else ...[
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton(
                          onPressed: _loading ? null : () => _requestLocation(requestAlways: false),
                          child: const Text('Retry location permission'),
                        ),
                      ),
                    ],
                    if (_permissionDeniedForever) ...[
                      const SizedBox(height: 8),
                      const Text(
                        'Location permission is permanently denied. Open app settings, allow location, come back, then tap Continue.',
                        style: TextStyle(color: Color(0xFF92400E)),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Text(_error!, style: const TextStyle(color: AppColors.danger)),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({
    super.key,
    required this.onLoggedIn,
    required this.onSkipLogin,
    this.currentLocation,
  });

  final ValueChanged<String> onLoggedIn;
  final VoidCallback onSkipLogin;
  final Position? currentLocation;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _nameFocus = FocusNode();
  final _phoneFocus = FocusNode();
  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();
  bool _isLogin = true;
  AuthRole _selectedRole = AuthRole.user;
  bool _obscurePassword = true;
  bool _loading = false;
  String? _error;
  bool _forceClassicLogin = false;
  late final AnimationController _iconWallController;
  late final GoogleSignIn _googleSignIn = GoogleSignIn(
    scopes: const ['email', 'profile'],
    clientId: kIsWeb && _googleWebClientIdFromEnv.isNotEmpty ? _googleWebClientIdFromEnv : null,
  );

  String get _roleLabel {
    switch (_selectedRole) {
      case AuthRole.admin:
        return 'Admin';
      case AuthRole.delivery:
        return 'Delivery Boy';
      case AuthRole.user:
        return 'User';
    }
  }

  bool _isFieldActive(FocusNode focus, TextEditingController controller) {
    return focus.hasFocus || controller.text.trim().isNotEmpty;
  }

  bool get _isAnyCredentialActive =>
      _isFieldActive(_nameFocus, _nameController) ||
      _isFieldActive(_phoneFocus, _phoneController) ||
      _isFieldActive(_emailFocus, _emailController) ||
      _isFieldActive(_passwordFocus, _passwordController);

  Widget _animatedCredentialField({
    required bool active,
    required Widget child,
  }) {
    return AnimatedScale(
      scale: active ? 1.015 : 1.0,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          boxShadow: active
              ? const [
                  BoxShadow(
                    color: Color(0x2214B8A6),
                    blurRadius: 14,
                    offset: Offset(0, 6),
                  ),
                ]
              : const [],
        ),
        child: child,
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _iconWallController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 21),
    )..repeat();
    final focusNodes = [_nameFocus, _phoneFocus, _emailFocus, _passwordFocus];
    for (final node in focusNodes) {
      node.addListener(() {
        if (mounted) setState(() {});
      });
    }
    final controllers = [_nameController, _phoneController, _emailController, _passwordController];
    for (final controller in controllers) {
      controller.addListener(() {
        if (mounted) setState(() {});
      });
    }
  }

  Map<String, dynamic> _decodeResponseBody(http.Response response) {
    final raw = response.body.trim();
    if (raw.isEmpty) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      return <String, dynamic>{'data': decoded};
    } catch (_) {
      throw Exception(
        'Server returned invalid response (${response.statusCode}). '
        'Ensure backend is running at $apiBaseUrl.',
      );
    }
  }

  Future<http.Response> _postWithFallback({
    required String primaryUrl,
    required Map<String, dynamic> payload,
    List<String> fallbackUrls = const [],
  }) async {
    final encoded = jsonEncode(payload);
    final headers = {'Content-Type': 'application/json'};
    http.Response response = await http.post(Uri.parse(primaryUrl), headers: headers, body: encoded);
    if (response.statusCode != 404) return response;

    for (final url in fallbackUrls) {
      response = await http.post(Uri.parse(url), headers: headers, body: encoded);
      if (response.statusCode != 404) return response;
    }
    return response;
  }

  Future<void> _handleForgotPassword() async {
    if (_selectedRole == AuthRole.user) {
      setState(() {
        _error = 'Forgot password is available for Admin and Delivery login.';
      });
      return;
    }

    final isDelivery = _selectedRole == AuthRole.delivery;
    final roleLabel = isDelivery ? 'Delivery' : 'Admin';

    final emailController = TextEditingController(text: _emailController.text.trim());
    final newPasswordController = TextEditingController();

    final shouldReset = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text('Reset $roleLabel Password'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(labelText: '$roleLabel Email'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: newPasswordController,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'New Password'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Reset')),
          ],
        );
      },
    );

    if (shouldReset != true) return;

    final email = emailController.text.trim();
    final newPassword = newPasswordController.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() {
        _error = 'Enter valid $roleLabel email for reset.';
      });
      return;
    }
    if (newPassword.length < 6) {
      setState(() {
        _error = 'New password must be at least 6 characters.';
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final resetUrl = isDelivery ? '$apiBaseUrl/api/delivery/dev/reset-password' : '$apiBaseUrl/api/auth/dev/reset-password';
      final response = await _postWithFallback(
        primaryUrl: resetUrl,
        fallbackUrls: isDelivery
            ? ['$apiBaseUrl/delivery/dev/reset-password']
            : ['$apiBaseUrl/auth/dev/reset-password'],
        payload: {
          'email': email,
          'newPassword': newPassword,
        },
      );
      final data = _decodeResponseBody(response);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(data['msg'] ?? data['error'] ?? 'Password reset failed');
      }
      if (!mounted) return;
      _passwordController.text = newPassword;
      _emailController.text = email;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${data['msg'] ?? 'Password reset successful'}')),
      );
      setState(() {
        _isLogin = true;
      });
    } catch (e) {
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      if (_isLogin) {
        final isDeliveryAuth = _selectedRole == AuthRole.delivery;
        final loginUrl = isDeliveryAuth ? '$apiBaseUrl/api/delivery/login' : '$apiBaseUrl/api/auth/login';
        final response = await _postWithFallback(
          primaryUrl: loginUrl,
          fallbackUrls: isDeliveryAuth ? ['$apiBaseUrl/delivery/login'] : ['$apiBaseUrl/auth/login'],
          payload: {
            'email': _emailController.text.trim(),
            'password': _passwordController.text.trim(),
          },
        );
        final data = _decodeResponseBody(response);
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw Exception(
            data['msg'] ??
                data['error'] ??
                'Login failed (${response.statusCode}) at $loginUrl',
          );
        }
        final token = '${data['token'] ?? ''}';
        if (token.isEmpty) throw Exception('Token not received');
        final tokenRole = _extractRoleFromToken(token);
        if (_selectedRole == AuthRole.admin && tokenRole != 'admin') {
          throw Exception('This account is not an admin account.');
        }
        if (_selectedRole == AuthRole.delivery && tokenRole != 'delivery') {
          throw Exception('This account is not a delivery account.');
        }
        if (_selectedRole == AuthRole.user && tokenRole != 'user') {
          throw Exception('Please use the correct role tab for this account.');
        }
        widget.onLoggedIn(token);
      } else {
        if (_selectedRole == AuthRole.delivery) {
          final registerUrl = '$apiBaseUrl/api/delivery/register';
          final registerResponse = await _postWithFallback(
            primaryUrl: registerUrl,
            fallbackUrls: ['$apiBaseUrl/delivery/register'],
            payload: {
              'name': _nameController.text.trim(),
              'phone': _phoneController.text.trim(),
              'email': _emailController.text.trim(),
              'password': _passwordController.text.trim(),
            },
          );
          final registerData = _decodeResponseBody(registerResponse);
          if (registerResponse.statusCode < 200 || registerResponse.statusCode >= 300) {
            throw Exception(
              registerData['msg'] ??
                  registerData['error'] ??
                  'Delivery registration failed (${registerResponse.statusCode}) at $registerUrl',
            );
          }
        } else {
          final role = _selectedRole == AuthRole.admin ? 'admin' : 'user';
          final registerUrl = '$apiBaseUrl/api/auth/register';
          final registerResponse = await _postWithFallback(
            primaryUrl: registerUrl,
            fallbackUrls: ['$apiBaseUrl/auth/register'],
            payload: {
              'name': _nameController.text.trim(),
              'email': _emailController.text.trim(),
              'password': _passwordController.text.trim(),
              'role': role,
            },
          );
          final registerData = _decodeResponseBody(registerResponse);
          if (registerResponse.statusCode < 200 || registerResponse.statusCode >= 300) {
            throw Exception(
              registerData['msg'] ??
                  registerData['error'] ??
                  '$role registration failed (${registerResponse.statusCode}) at $registerUrl',
            );
          }
        }
        setState(() {
          _isLogin = true;
        });
      }
    } catch (e) {
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Future<void> _continueWithGoogle() async {
    if (_selectedRole != AuthRole.user) {
      setState(() {
        _error = 'Google login is available only for User role.';
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final account = await _googleSignIn.signIn();
      if (account == null) {
        return;
      }
      final googleAuth = await account.authentication;
      final idToken = googleAuth.idToken;
      if (idToken == null || idToken.trim().isEmpty) {
        throw Exception('Google sign-in failed to return ID token.');
      }

      final googleUrl = '$apiBaseUrl/api/auth/google';
      final response = await _postWithFallback(
        primaryUrl: googleUrl,
        fallbackUrls: ['$apiBaseUrl/auth/google'],
        payload: {
          'idToken': idToken,
        },
      );
      final data = _decodeResponseBody(response);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(
          data['msg'] ??
              data['error'] ??
              'Google login failed (${response.statusCode}) at $googleUrl',
        );
      }

      final token = '${data['token'] ?? ''}';
      if (token.isEmpty) throw Exception('Token not received after Google login');
      final tokenRole = _extractRoleFromToken(token);
      if (tokenRole != 'user') {
        throw Exception('Google login is only allowed for user account role.');
      }
      widget.onLoggedIn(token);
    } catch (e) {
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Widget _buildMobileReferenceLogin(BuildContext context) {
    final products = <IconData>[
      Icons.shopping_basket_outlined,
      Icons.local_drink_outlined,
      Icons.icecream_outlined,
      Icons.rice_bowl_outlined,
      Icons.eco_outlined,
      Icons.coffee_outlined,
      Icons.spa_outlined,
      Icons.kitchen_outlined,
      Icons.lunch_dining_outlined,
    ];

    return Scaffold(
      backgroundColor: const Color(0xFFEFFAF9),
      body: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            bottom: 300,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final tile = (constraints.maxWidth - 60) / 3;
                final contentWidth = (tile * 3) + (14 * 2) + 20;

                Widget iconWall() {
                  return SizedBox(
                    width: contentWidth,
                    child: GridView.builder(
                      padding: const EdgeInsets.fromLTRB(10, 18, 10, 20),
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        mainAxisSpacing: 14,
                        crossAxisSpacing: 14,
                        mainAxisExtent: tile,
                      ),
                      itemCount: 24,
                      itemBuilder: (context, index) {
                        final icon = products[index % products.length];
                        return Container(
                          decoration: BoxDecoration(
                            color: const Color(0xFFE6F6F5),
                            borderRadius: BorderRadius.circular(22),
                          ),
                          child: Center(
                            child: Icon(icon, size: 38, color: const Color(0xFF0F766E)),
                          ),
                        );
                      },
                    ),
                  );
                }

                return ClipRect(
                  child: AnimatedBuilder(
                    animation: _iconWallController,
                    builder: (context, _) {
                      final shift = _iconWallController.value * contentWidth;
                      return Stack(
                        children: [
                          Transform.translate(
                            offset: Offset(-shift, 0),
                            child: iconWall(),
                          ),
                          Transform.translate(
                            offset: Offset(contentWidth - shift, 0),
                            child: iconWall(),
                          ),
                        ],
                      );
                    },
                  ),
                );
              },
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.only(top: 8, right: 14),
                child: OutlinedButton(
                  onPressed: widget.onSkipLogin,
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.95),
                    side: const BorderSide(color: Color(0xFFE2E8F0)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                  ),
                  child: const Text('Skip login'),
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                boxShadow: [
                  BoxShadow(
                    color: Color(0x1A0F172A),
                    blurRadius: 22,
                    offset: Offset(0, -6),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFACC15),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: const Center(
                        child: Text(
                          'ac',
                          style: TextStyle(
                            color: Color(0xFF111827),
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      "India's last minute app",
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        color: AppColors.text,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Log In or Sign Up',
                      style: TextStyle(fontSize: 16, color: AppColors.muted, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _phoneController,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        prefixText: '+91  ',
                        hintText: 'Enter mobile number',
                        prefixStyle: TextStyle(fontWeight: FontWeight.w700, color: AppColors.text),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _loading
                            ? null
                            : () {
                                setState(() {
                                  _forceClassicLogin = true;
                                  _error = 'Phone OTP login is not integrated yet. Use email/password or Google login.';
                                });
                              },
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF8D95A7),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 15),
                        ),
                        child: const Text('Continue'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text('OR', style: TextStyle(color: AppColors.muted, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _loading ? null : _continueWithGoogle,
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFEE445B),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 15),
                        ),
                        child: const Text(
                          'Continue with Google',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _loading
                          ? null
                          : () {
                              setState(() {
                                _forceClassicLogin = true;
                                _error = null;
                              });
                            },
                      child: const Text('Use email/password instead'),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 2),
                      Text(_error!, style: const TextStyle(color: AppColors.danger), textAlign: TextAlign.center),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _iconWallController.dispose();
    _nameFocus.dispose();
    _phoneFocus.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = _isLogin ? '$_roleLabel Login' : '$_roleLabel Registration';
    final subtitle = _isLogin
        ? 'Sign in securely as $_roleLabel.'
        : 'Create your $_roleLabel account with secure onboarding.';
    final screenWidth = MediaQuery.sizeOf(context).width;
    if (!_forceClassicLogin && _isLogin && _selectedRole == AuthRole.user) {
      return _buildMobileReferenceLogin(context);
    }
    final isWide = screenWidth >= 900;
    return Scaffold(
      body: Stack(
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFE7FBF5), Color(0xFFF8FAFC)],
              ),
            ),
          ),
          Positioned(
            top: -120,
            right: -80,
            child: Container(
              height: 280,
              width: 280,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF99F6E4).withValues(alpha: 0.45),
              ),
            ),
          ),
          Positioned(
            bottom: -100,
            left: -100,
            child: Container(
              height: 240,
              width: 240,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFFBFDBFE).withValues(alpha: 0.4),
              ),
            ),
          ),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: Flex(
                    direction: isWide ? Axis.horizontal : Axis.vertical,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: isWide ? 6 : 0,
                        child: Padding(
                          padding: EdgeInsets.only(
                            right: isWide ? 28 : 0,
                            bottom: isWide ? 0 : 20,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Row(
                                children: [
                                  CircleAvatar(
                                    radius: 24,
                                    backgroundColor: AppColors.primary,
                                    child: Icon(Icons.bolt, color: Colors.white),
                                  ),
                                  SizedBox(width: 12),
                                  Text(
                                    'ApnaCart',
                                    style: TextStyle(
                                      fontSize: 30,
                                      fontWeight: FontWeight.w900,
                                      color: AppColors.text,
                                      letterSpacing: -0.5,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 18),
                              Text(
                                'Smart groceries,\nzero waiting.',
                                style: TextStyle(
                                  fontSize: isWide ? 46 : 40,
                                  height: 1.04,
                                  fontWeight: FontWeight.w900,
                                  color: AppColors.text,
                                  letterSpacing: -1.0,
                                ),
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'From daily essentials to instant cravings, delivered in minutes with a premium checkout flow.',
                                style: TextStyle(
                                  color: AppColors.muted,
                                  fontSize: 16,
                                  height: 1.45,
                                ),
                              ),
                              const SizedBox(height: 20),
                              Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                children: const [
                                  _HeroPill(icon: Icons.local_shipping_outlined, label: '10-min delivery'),
                                  _HeroPill(icon: Icons.shield_outlined, label: 'Trusted quality'),
                                  _HeroPill(icon: Icons.discount_outlined, label: 'Daily deals'),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        flex: isWide ? 5 : 0,
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0.96, end: 1),
                          duration: const Duration(milliseconds: 280),
                          curve: Curves.easeOutCubic,
                          builder: (context, value, child) {
                            return Transform.scale(
                              scale: value,
                              child: Opacity(opacity: value, child: child),
                            );
                          },
                          child: AnimatedSlide(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            offset: _isAnyCredentialActive ? const Offset(0, -0.012) : Offset.zero,
                            child: AnimatedScale(
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutCubic,
                              scale: _isAnyCredentialActive ? 1.018 : 1.0,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOutCubic,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(26),
                                  boxShadow: _isAnyCredentialActive
                                      ? const [
                                          BoxShadow(
                                            color: Color(0x2A0F172A),
                                            blurRadius: 28,
                                            spreadRadius: 1,
                                            offset: Offset(0, 14),
                                          ),
                                        ]
                                      : const [
                                          BoxShadow(
                                            color: Color(0x1A0F172A),
                                            blurRadius: 14,
                                            offset: Offset(0, 6),
                                          ),
                                        ],
                                ),
                                child: Card(
                                  elevation: 0,
                                  clipBehavior: Clip.antiAlias,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
                                  child: AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 260),
                                    switchInCurve: Curves.easeOutBack,
                                    switchOutCurve: Curves.easeInCubic,
                                    transitionBuilder: (child, animation) {
                                      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutBack);
                                      return FadeTransition(
                                        opacity: animation,
                                        child: ScaleTransition(scale: Tween<double>(begin: 0.97, end: 1).animate(curved), child: child),
                                      );
                                    },
                                    child: Padding(
                                      key: ValueKey('auth-panel-${_isLogin ? 'login' : 'register'}-${_selectedRole.name}'),
                                      padding: const EdgeInsets.all(22),
                                      child: Form(
                                        key: _formKey,
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                    Container(
                                      padding: const EdgeInsets.all(4),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF1F5F9),
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: FilledButton(
                                              onPressed: _loading
                                                  ? null
                                                  : () => setState(() {
                                                        _isLogin = true;
                                                        _error = null;
                                                      }),
                                              style: FilledButton.styleFrom(
                                                backgroundColor: _isLogin ? AppColors.primary : Colors.transparent,
                                                foregroundColor: _isLogin ? Colors.white : AppColors.text,
                                                elevation: 0,
                                              ),
                                              child: const Text('Login'),
                                            ),
                                          ),
                                          Expanded(
                                            child: FilledButton(
                                              onPressed: _loading
                                                  ? null
                                                  : () => setState(() {
                                                        _isLogin = false;
                                                        _error = null;
                                                      }),
                                              style: FilledButton.styleFrom(
                                                backgroundColor: !_isLogin ? AppColors.primary : Colors.transparent,
                                                foregroundColor: !_isLogin ? Colors.white : AppColors.text,
                                                elevation: 0,
                                              ),
                                              child: const Text('Register'),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 20),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFE7F6F4),
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: const Text(
                                        'Trusted by 10k+ shoppers',
                                        style: TextStyle(
                                          color: AppColors.primary,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      title,
                                      style: const TextStyle(
                                        fontSize: 30,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.text,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(subtitle, style: const TextStyle(color: AppColors.muted)),
                                    if (widget.currentLocation != null) ...[
                                      const SizedBox(height: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFE7F6F4),
                                          borderRadius: BorderRadius.circular(999),
                                        ),
                                        child: Text(
                                          'Location: ${widget.currentLocation!.latitude.toStringAsFixed(5)}, ${widget.currentLocation!.longitude.toStringAsFixed(5)}',
                                          style: const TextStyle(
                                            color: AppColors.primary,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 16),
                                    Container(
                                      padding: const EdgeInsets.all(4),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF8FAFC),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(color: const Color(0xFFE2E8F0)),
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: _RoleChipButton(
                                              label: 'User',
                                              selected: _selectedRole == AuthRole.user,
                                              onTap: _loading
                                                  ? null
                                                  : () => setState(() {
                                                        _selectedRole = AuthRole.user;
                                                        _error = null;
                                                      }),
                                            ),
                                          ),
                                          Expanded(
                                            child: _RoleChipButton(
                                              label: 'Admin',
                                              selected: _selectedRole == AuthRole.admin,
                                              onTap: _loading
                                                  ? null
                                                  : () => setState(() {
                                                        _selectedRole = AuthRole.admin;
                                                        _error = null;
                                                      }),
                                            ),
                                          ),
                                          Expanded(
                                            child: _RoleChipButton(
                                              label: 'Delivery',
                                              selected: _selectedRole == AuthRole.delivery,
                                              onTap: _loading
                                                  ? null
                                                  : () => setState(() {
                                                        _selectedRole = AuthRole.delivery;
                                                        _error = null;
                                                      }),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    AnimatedSwitcher(
                                      duration: const Duration(milliseconds: 220),
                                      child: _isLogin
                                          ? const SizedBox.shrink()
                                          : Padding(
                                              key: const ValueKey('name-field'),
                                              padding: const EdgeInsets.only(bottom: 12),
                                              child: _animatedCredentialField(
                                                active: _isFieldActive(_nameFocus, _nameController),
                                                child: TextFormField(
                                                  controller: _nameController,
                                                  focusNode: _nameFocus,
                                                  decoration: const InputDecoration(
                                                    labelText: 'Full Name',
                                                    prefixIcon: Icon(Icons.person_outline),
                                                  ),
                                                  validator: (value) => (value == null || value.trim().isEmpty)
                                                      ? 'Enter name'
                                                      : null,
                                                ),
                                              ),
                                            ),
                                    ),
                                    AnimatedSwitcher(
                                      duration: const Duration(milliseconds: 220),
                                      child: (!_isLogin && _selectedRole == AuthRole.delivery)
                                          ? Padding(
                                              key: const ValueKey('phone-field'),
                                              padding: const EdgeInsets.only(bottom: 12),
                                              child: _animatedCredentialField(
                                                active: _isFieldActive(_phoneFocus, _phoneController),
                                                child: TextFormField(
                                                  controller: _phoneController,
                                                  focusNode: _phoneFocus,
                                                  keyboardType: TextInputType.phone,
                                                  decoration: const InputDecoration(
                                                    labelText: 'Phone Number',
                                                    prefixIcon: Icon(Icons.call_outlined),
                                                  ),
                                                  validator: (value) => (value == null || value.trim().length < 10)
                                                      ? 'Enter valid phone'
                                                      : null,
                                                ),
                                              ),
                                            )
                                          : const SizedBox.shrink(),
                                    ),
                                    _animatedCredentialField(
                                      active: _isFieldActive(_emailFocus, _emailController),
                                      child: TextFormField(
                                        controller: _emailController,
                                        focusNode: _emailFocus,
                                        keyboardType: TextInputType.emailAddress,
                                        decoration: const InputDecoration(
                                          labelText: 'Email',
                                          prefixIcon: Icon(Icons.alternate_email_rounded),
                                        ),
                                        validator: (value) =>
                                            (value == null || !value.contains('@')) ? 'Enter valid email' : null,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    _animatedCredentialField(
                                      active: _isFieldActive(_passwordFocus, _passwordController),
                                      child: TextFormField(
                                        controller: _passwordController,
                                        focusNode: _passwordFocus,
                                        obscureText: _obscurePassword,
                                        decoration: InputDecoration(
                                          labelText: 'Password',
                                          prefixIcon: const Icon(Icons.lock_outline),
                                          suffixIcon: IconButton(
                                            onPressed: () => setState(() {
                                              _obscurePassword = !_obscurePassword;
                                            }),
                                            icon: Icon(
                                              _obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                                            ),
                                          ),
                                        ),
                                        validator: (value) =>
                                            (value == null || value.length < 6) ? 'Min 6 characters' : null,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: TextButton(
                                        onPressed: _loading ? null : _handleForgotPassword,
                                        child: const Text('Forgot password?'),
                                      ),
                                    ),
                                    if (_error != null) ...[
                                      const SizedBox(height: 12),
                                      Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets.all(10),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFEE2E2),
                                          borderRadius: BorderRadius.circular(12),
                                        ),
                                        child: Text(
                                          _error!,
                                          style: const TextStyle(color: AppColors.danger),
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 18),
                                    SizedBox(
                                      width: double.infinity,
                                      child: FilledButton.icon(
                                        onPressed: _loading ? null : _submit,
                                        style: FilledButton.styleFrom(
                                          backgroundColor: AppColors.primary,
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(vertical: 14),
                                        ),
                                        icon: Icon(_isLogin ? Icons.login_rounded : Icons.person_add_alt_1),
                                        label: Text(_loading
                                            ? 'Please wait...'
                                            : _isLogin
                                                ? 'Continue as $_roleLabel'
                                                : _selectedRole == AuthRole.delivery
                                                    ? 'Register Delivery Boy'
                                                    : _selectedRole == AuthRole.admin
                                                        ? 'Create Admin Account'
                                                        : 'Create User Account'),
                                      ),
                                    ),
                                    if (_isLogin && _selectedRole == AuthRole.user) ...[
                                      const SizedBox(height: 14),
                                      const Row(
                                        children: [
                                          Expanded(child: Divider()),
                                          Padding(
                                            padding: EdgeInsets.symmetric(horizontal: 12),
                                            child: Text('OR', style: TextStyle(color: AppColors.muted)),
                                          ),
                                          Expanded(child: Divider()),
                                        ],
                                      ),
                                      const SizedBox(height: 14),
                                      SizedBox(
                                        width: double.infinity,
                                        child: OutlinedButton.icon(
                                          onPressed: _loading ? null : _continueWithGoogle,
                                          style: OutlinedButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(vertical: 14),
                                            side: const BorderSide(color: Color(0xFFD1D5DB)),
                                            foregroundColor: AppColors.text,
                                          ),
                                          icon: const CircleAvatar(
                                            radius: 11,
                                            backgroundColor: Colors.white,
                                            child: Text(
                                              'G',
                                              style: TextStyle(
                                                color: Color(0xFF4285F4),
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                          label: const Text('Continue with Google'),
                                        ),
                                      ),
                                    ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroPill extends StatelessWidget {
  const _HeroPill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0xFFD9E2EC)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: AppColors.primary),
          const SizedBox(width: 8),
          Text(
            label,
            style: const TextStyle(
              color: AppColors.text,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _RoleChipButton extends StatelessWidget {
  const _RoleChipButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: onTap,
      style: FilledButton.styleFrom(
        backgroundColor: selected ? AppColors.primary : Colors.transparent,
        foregroundColor: selected ? Colors.white : AppColors.text,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      child: Text(label),
    );
  }
}

class _MetricChip extends StatelessWidget {
  const _MetricChip({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class DeliveryHome extends StatefulWidget {
  const DeliveryHome({super.key, required this.token, required this.onLogout});

  final String token;
  final VoidCallback onLogout;

  @override
  State<DeliveryHome> createState() => _DeliveryHomeState();
}

class _DeliveryHomeState extends State<DeliveryHome> {
  bool _loading = true;
  String? _error;
  List<dynamic> _orders = const [];

  ApiClient get _api => ApiClient(widget.token);

  @override
  void initState() {
    super.initState();
    _loadOrders();
  }

  Future<void> _loadOrders() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final orders = await _api.get('/api/delivery/orders');
      setState(() {
        _orders = orders as List<dynamic>;
      });
    } catch (e) {
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Future<void> _setStatus(String orderId, String actionPath) async {
    try {
      await _api.put('/api/delivery/$actionPath/$orderId', {});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Order status updated')),
      );
      _loadOrders();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _updateLocation(String orderId) async {
    final latController = TextEditingController();
    final lngController = TextEditingController();

    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Update Location'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: latController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
              decoration: const InputDecoration(labelText: 'Latitude'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: lngController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
              decoration: const InputDecoration(labelText: 'Longitude'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
        ],
      ),
    );

    if (save != true) return;
    final lat = double.tryParse(latController.text.trim());
    final lng = double.tryParse(lngController.text.trim());
    if (lat == null || lng == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invalid latitude/longitude')),
      );
      return;
    }

    try {
      await _api.put('/api/delivery/location/$orderId', {'lat': lat, 'lng': lng});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Live location updated')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  String _addressSummary(Map<String, dynamic>? address) {
    if (address == null) return 'Address not available';
    final parts = <String>[
      '${address['addressLine'] ?? ''}'.trim(),
      '${address['landmark'] ?? ''}'.trim(),
      '${address['city'] ?? ''}'.trim(),
      '${address['state'] ?? ''}'.trim(),
      '${address['pincode'] ?? ''}'.trim(),
    ].where((e) => e.isNotEmpty).toList();
    return parts.isEmpty ? 'Address not available' : parts.join(', ');
  }

  bool _isActiveDeliveryOrder(String status) {
    final normalized = status.toLowerCase();
    return normalized != 'delivered' && normalized != 'cancelled';
  }

  @override
  Widget build(BuildContext context) {
    final activeOrders = _orders.where((raw) {
      final order = raw as Map<String, dynamic>;
      final status = '${order['orderStatus'] ?? 'placed'}';
      return _isActiveDeliveryOrder(status);
    }).toList();
    final shippedOrders = activeOrders.where((raw) {
      final order = raw as Map<String, dynamic>;
      return '${order['orderStatus'] ?? ''}'.toLowerCase() == 'shipped';
    }).length;
    final onWayOrders = activeOrders.where((raw) {
      final order = raw as Map<String, dynamic>;
      return '${order['orderStatus'] ?? ''}'.toLowerCase() == 'on-the-way';
    }).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Delivery Console'),
        actions: [
          IconButton(onPressed: _loadOrders, icon: const Icon(Icons.refresh), tooltip: 'Refresh'),
          IconButton(onPressed: widget.onLogout, icon: const Icon(Icons.logout), tooltip: 'Logout'),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!),
                      const SizedBox(height: 12),
                      FilledButton(onPressed: _loadOrders, child: const Text('Retry')),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _loadOrders,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          gradient: const LinearGradient(
                            colors: [Color(0xFF0F766E), Color(0xFF22C55E)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                        ),
                        child: const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Assigned Deliveries',
                              style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'Manage your assigned orders and live location updates.',
                              style: TextStyle(color: Colors.white70),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_orders.isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _MetricChip(
                                icon: Icons.assignment_turned_in_outlined,
                                label: 'Active ${activeOrders.length}',
                                color: const Color(0xFF0F766E),
                              ),
                              _MetricChip(
                                icon: Icons.local_shipping_outlined,
                                label: 'Shipped $shippedOrders',
                                color: const Color(0xFF1D4ED8),
                              ),
                              _MetricChip(
                                icon: Icons.route_outlined,
                                label: 'On way $onWayOrders',
                                color: const Color(0xFFEA580C),
                              ),
                            ],
                          ),
                        ),
                      if (_orders.isEmpty)
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              children: [
                                Container(
                                  height: 56,
                                  width: 56,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFE7F6F4),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: const Icon(Icons.inventory_2_outlined, color: AppColors.primary),
                                ),
                                const SizedBox(height: 8),
                                const Text(
                                  'No assigned orders right now',
                                  style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.text),
                                ),
                              ],
                            ),
                          ),
                        ),
                      for (final entry in _orders)
                        Builder(
                          builder: (context) {
                            final order = entry as Map<String, dynamic>;
                            final orderId = '${order['_id'] ?? ''}';
                            final status = '${order['orderStatus'] ?? 'placed'}';
                            final amount = '${order['totalAmount'] ?? 0}';
                            final location = order['trackingLocation'] as Map<String, dynamic>?;
                            final address = order['address'] as Map<String, dynamic>?;
                            final addressLocation = address?['location'] as Map<String, dynamic>?;
                            final lat = addressLocation?['lat'];
                            final lng = addressLocation?['lng'];
                            return Card(
                              margin: const EdgeInsets.only(bottom: 10),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Order #${orderId.length > 10 ? orderId.substring(0, 10) : orderId}',
                                      style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.text),
                                    ),
                                    const SizedBox(height: 5),
                                    Text('Status: $status'),
                                    Text('Amount: Rs $amount'),
                                    const SizedBox(height: 6),
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF8FAFC),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(color: const Color(0xFFE2E8F0)),
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          const Row(
                                            children: [
                                              Icon(Icons.location_on_outlined, size: 16, color: AppColors.primary),
                                              SizedBox(width: 6),
                                              Text(
                                                'Drop Details',
                                                style: TextStyle(
                                                  color: AppColors.text,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            'Name: ${address?['name'] ?? '-'}  Phone: ${address?['phone'] ?? '-'}',
                                            style: const TextStyle(color: AppColors.text, fontSize: 12),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            _addressSummary(address),
                                            style: const TextStyle(color: AppColors.muted, fontSize: 12),
                                          ),
                                          if (lat != null && lng != null)
                                            Padding(
                                              padding: const EdgeInsets.only(top: 4),
                                              child: Text(
                                                'Coordinates: $lat, $lng',
                                                style: const TextStyle(
                                                  color: AppColors.primary,
                                                  fontWeight: FontWeight.w600,
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    if (location != null)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 6),
                                        child: Text(
                                          'Live: ${location['lat']}, ${location['lng']}',
                                          style: const TextStyle(color: AppColors.muted),
                                        ),
                                      ),
                                    const SizedBox(height: 10),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        OutlinedButton(
                                          onPressed: () => _setStatus(orderId, 'picked'),
                                          child: const Text('Picked'),
                                        ),
                                        OutlinedButton(
                                          onPressed: () => _setStatus(orderId, 'onway'),
                                          child: const Text('On The Way'),
                                        ),
                                        OutlinedButton(
                                          onPressed: () => _setStatus(orderId, 'delivered'),
                                          child: const Text('Delivered'),
                                        ),
                                        FilledButton.tonal(
                                          onPressed: () => _updateLocation(orderId),
                                          child: const Text('Update Location'),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
    );
  }
}

class GuestDashboard extends StatefulWidget {
  const GuestDashboard({super.key, required this.onLoginTap});

  final VoidCallback onLoginTap;

  @override
  State<GuestDashboard> createState() => _GuestDashboardState();
}

class _GuestDashboardState extends State<GuestDashboard> {
  int _selectedTopTab = 0;
  bool _showBottomNav = true;
  String _selectedAddress = 'Digha Ghat, Patna Division, Patna, Bihar';
  String _selectedAddressDetail = 'Digha Ghat, Patna Division, Patna, Bihar, 800010, India';
  final List<String> _searchHints = const [
    'Search "healthy snacks"',
    'Search "fresh vegetables"',
    'Search "cold drinks"',
    'Search "atta, rice & dal"',
    'Search "bakery & biscuits"',
  ];
  int _searchHintIndex = 0;
  Timer? _searchHintTimer;

  @override
  void initState() {
    super.initState();
    _searchHintTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!mounted) return;
      setState(() {
        _searchHintIndex = (_searchHintIndex + 1) % _searchHints.length;
      });
    });
  }

  @override
  void dispose() {
    _searchHintTimer?.cancel();
    super.dispose();
  }

  Future<void> _openLocationSelector() async {
    final searchController = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      builder: (sheetContext) {
        return SafeArea(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                margin: const EdgeInsets.only(top: 34),
                decoration: const BoxDecoration(
                  color: Color(0xFFF3F4FA),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 22, 16, 28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Select delivery location',
                        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.text),
                      ),
                      const SizedBox(height: 14),
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: TextField(
                          controller: searchController,
                          decoration: const InputDecoration(
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            hintText: 'Search for area, street name...',
                            prefixIcon: Icon(Icons.search_rounded),
                            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      InkWell(
                        onTap: () {
                          setState(() {
                            _selectedAddress = 'Digha Ghat, Patna Division, Patna, Bihar';
                            _selectedAddressDetail = 'Digha Ghat, Patna Division, Patna, Bihar, 800010, India';
                          });
                          Navigator.of(sheetContext).pop();
                        },
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.my_location_rounded, color: Color(0xFF2F8F2F), size: 28),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Use current location',
                                      style: TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF2F8F2F),
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      _selectedAddressDetail,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: AppColors.muted),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Center(
                  child: InkWell(
                    onTap: () => Navigator.of(sheetContext).pop(),
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(0xFF0F172A),
                      ),
                      child: const Icon(Icons.close_rounded, color: Colors.white, size: 32),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
    searchController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final categoryTabs = <Map<String, dynamic>>[
      {'icon': Icons.grid_view_rounded, 'label': 'All'},
      {'icon': Icons.wb_sunny_outlined, 'label': 'Summer'},
      {'icon': Icons.headphones_outlined, 'label': 'Electronics'},
      {'icon': Icons.spa_outlined, 'label': 'Beauty'},
      {'icon': Icons.lightbulb_outline, 'label': 'Decor'},
      {'icon': Icons.child_friendly_outlined, 'label': 'Kids'},
      {'icon': Icons.card_giftcard_outlined, 'label': 'Gifting'},
      {'icon': Icons.shopping_cart_checkout_outlined, 'label': 'Imported'},
      {'icon': Icons.pets_outlined, 'label': 'Pet Care'},
      {'icon': Icons.local_hospital_outlined, 'label': 'Pharmacy'},
      {'icon': Icons.cleaning_services_outlined, 'label': 'Cleaning'},
      {'icon': Icons.kitchen_outlined, 'label': 'Kitchen'},
    ];

    final collections = <Map<String, dynamic>>[
      {'name': 'Vegetables & Fruits', 'more': '+69 more', 'color': Color(0xFFEAF7E7)},
      {'name': 'Oil, Ghee & Masala', 'more': '+110 more', 'color': Color(0xFFFFF5E5)},
      {'name': 'Dairy, Bread & Eggs', 'more': '+10 more', 'color': Color(0xFFFFEAF4)},
      {'name': 'Chips & Namkeen', 'more': '+308 more', 'color': Color(0xFFFFF1E1)},
      {'name': 'Bakery & Biscuits', 'more': '+124 more', 'color': Color(0xFFF2ECFF)},
      {'name': 'Atta, Rice & Dal', 'more': '+25 more', 'color': Color(0xFFFFEFE3)},
    ];

    final productCards = <Map<String, dynamic>>[
      {
        'name': 'Coriander Bunch',
        'unit': '100 g',
        'off': '17% OFF',
        'price': 'Rs 32',
        'mrp': 'Rs 39',
        'color': Color(0xFFEAF7E7),
        'icon': Icons.eco_outlined,
      },
      {
        'name': 'Onion (Pyaz)',
        'unit': '1 kg',
        'off': '18% OFF',
        'price': 'Rs 31',
        'mrp': 'Rs 46',
        'color': Color(0xFFFFE8E8),
        'icon': Icons.circle_outlined,
      },
      {
        'name': 'Green Chilli',
        'unit': '100 g',
        'off': '18% OFF',
        'price': 'Rs 13',
        'mrp': 'Rs 16',
        'color': Color(0xFFE5F8E6),
        'icon': Icons.grass_outlined,
      },
      {
        'name': 'Desi Tomato',
        'unit': '500 g',
        'off': '13% OFF',
        'price': 'Rs 20',
        'mrp': 'Rs 23',
        'color': Color(0xFFFFEEE2),
        'icon': Icons.brightness_1_outlined,
      },
    ];
    final groceryKitchen = <Map<String, dynamic>>[
      {'name': 'Vegetables & Fruits', 'icon': Icons.eco_outlined, 'color': Color(0xFFEAF7E7)},
      {'name': 'Atta, Rice & Dal', 'icon': Icons.rice_bowl_outlined, 'color': Color(0xFFFFEFE3)},
      {'name': 'Oil, Ghee & Masala', 'icon': Icons.oil_barrel_outlined, 'color': Color(0xFFFFF5E5)},
      {'name': 'Dairy, Bread & Eggs', 'icon': Icons.egg_alt_outlined, 'color': Color(0xFFFFEAF4)},
      {'name': 'Bakery & Biscuits', 'icon': Icons.breakfast_dining_outlined, 'color': Color(0xFFFFF1E1)},
      {'name': 'Dry Fruits & Cereals', 'icon': Icons.grain_outlined, 'color': Color(0xFFF7F3E9)},
      {'name': 'Chicken, Meat & Fish', 'icon': Icons.set_meal_outlined, 'color': Color(0xFFFFECEA)},
      {'name': 'Kitchenware & Appliances', 'icon': Icons.blender_outlined, 'color': Color(0xFFE8F7F7)},
    ];
    final snacksDrinks = <Map<String, dynamic>>[
      {'name': 'Chips & Namkeen', 'icon': Icons.cookie_outlined, 'color': Color(0xFFFFF1E1)},
      {'name': 'Sweets & Chocolates', 'icon': Icons.cake_outlined, 'color': Color(0xFFFFEAF4)},
      {'name': 'Drinks & Juices', 'icon': Icons.local_drink_outlined, 'color': Color(0xFFFFEEE2)},
      {'name': 'Tea, Coffee & Milk Drinks', 'icon': Icons.coffee_outlined, 'color': Color(0xFFE5F8E6)},
      {'name': 'Instant Food', 'icon': Icons.ramen_dining_outlined, 'color': Color(0xFFFFF5E5)},
      {'name': 'Sauces & Spreads', 'icon': Icons.liquor_outlined, 'color': Color(0xFFFFECEA)},
      {'name': 'Paan Corner', 'icon': Icons.spa_outlined, 'color': Color(0xFFEAF7E7)},
      {'name': 'Ice Creams & More', 'icon': Icons.icecream_outlined, 'color': Color(0xFFE8F7F7)},
    ];

    return Scaffold(
      backgroundColor: const Color(0xFFF4F5F7),
      bottomNavigationBar: AnimatedSwitcher(
        duration: const Duration(milliseconds: 240),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) {
          return SizeTransition(
            sizeFactor: animation,
            axisAlignment: -1,
            child: FadeTransition(opacity: animation, child: child),
          );
        },
        child: _showBottomNav
            ? NavigationBar(
                key: const ValueKey('guest-bottom-nav-visible'),
                selectedIndex: 0,
                onDestinationSelected: (_) {},
                backgroundColor: const Color(0xFFF7FBFA),
                indicatorColor: Colors.transparent,
                labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                height: 76,
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.home_outlined),
                    selectedIcon: _BottomSelectedIcon(icon: Icons.home_rounded),
                    label: 'Home',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.shopping_bag_outlined),
                    selectedIcon: _BottomSelectedIcon(icon: Icons.shopping_bag_rounded),
                    label: 'Order Again',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.grid_view_outlined),
                    selectedIcon: _BottomSelectedIcon(icon: Icons.grid_view_rounded),
                    label: 'Categories',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.print_outlined),
                    selectedIcon: _BottomSelectedIcon(icon: Icons.print_rounded),
                    label: 'Print',
                  ),
                ],
              )
            : const SizedBox.shrink(key: ValueKey('guest-bottom-nav-hidden')),
      ),
      body: NotificationListener<UserScrollNotification>(
        onNotification: (notification) {
          if (notification.metrics.pixels <= 0 && !_showBottomNav) {
            setState(() {
              _showBottomNav = true;
            });
            return false;
          }
          if (notification.direction == ScrollDirection.reverse && _showBottomNav) {
            setState(() {
              _showBottomNav = false;
            });
          } else if (notification.direction == ScrollDirection.forward && !_showBottomNav) {
            setState(() {
              _showBottomNav = true;
            });
          }
          return false;
        },
        child: CustomScrollView(
          slivers: [
          SliverToBoxAdapter(
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFFE8F7F3), Color(0xFFDDF2EC)],
                ),
              ),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'ApniDukan',
                                  style: TextStyle(
                                    fontSize: 40,
                                    fontWeight: FontWeight.w800,
                                    height: 0.95,
                                    letterSpacing: -0.5,
                                    color: Color(0xFF0F766E),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Material(
                                  color: Colors.white.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(10),
                                  child: InkWell(
                                    onTap: _openLocationSelector,
                                    borderRadius: BorderRadius.circular(10),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.location_on_outlined, size: 15, color: Color(0xFF0F766E)),
                                          const SizedBox(width: 5),
                                          Text(
                                            _selectedAddress,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w500,
                                              color: Color(0xFF0F766E),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          const Icon(Icons.keyboard_arrow_down_rounded, size: 17, color: Color(0xFF0F766E)),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Container(
                            margin: const EdgeInsets.only(top: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              shape: BoxShape.circle,
                              border: Border.all(color: const Color(0xFFE2E8F0)),
                            ),
                            child: IconButton(
                              onPressed: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => GuestAccountPage(onContinueTap: widget.onLoginTap),
                                  ),
                                );
                              },
                              iconSize: 21,
                              padding: const EdgeInsets.all(10),
                              icon: const Icon(Icons.person_rounded, color: Color(0xFF0F766E)),
                              tooltip: 'Login',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SliverPersistentHeader(
            pinned: true,
            delegate: _GuestPinnedHeaderDelegate(
              minExtent: 133,
              maxExtent: 133,
              child: Container(
                color: const Color(0xFFDDF2EC),
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
                child: Column(
                  children: [
                    Container(
                      height: 56,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        children: [
                          const SizedBox(width: 12),
                          const Icon(Icons.search_rounded, color: Color(0xFF0F766E)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ClipRect(
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 520),
                                switchInCurve: Curves.easeOutQuart,
                                switchOutCurve: Curves.easeInQuart,
                                transitionBuilder: (child, animation) {
                                  final isIncoming = child.key == ValueKey<int>(_searchHintIndex);
                                  if (isIncoming) {
                                    return SlideTransition(
                                      position: animation.drive(
                                        Tween<Offset>(
                                          begin: const Offset(0, 0.45),
                                          end: Offset.zero,
                                        ),
                                      ),
                                      child: FadeTransition(
                                        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
                                        child: child,
                                      ),
                                    );
                                  }
                                  return SlideTransition(
                                    position: animation.drive(
                                      Tween<Offset>(
                                        begin: const Offset(0, -0.45),
                                        end: Offset.zero,
                                      ),
                                    ),
                                    child: FadeTransition(
                                      opacity: CurvedAnimation(parent: animation, curve: Curves.easeIn),
                                      child: child,
                                    ),
                                  );
                                },
                                layoutBuilder: (currentChild, previousChildren) {
                                  return Stack(
                                    alignment: Alignment.centerLeft,
                                    children: <Widget>[
                                      ...previousChildren,
                                      if (currentChild != null) currentChild,
                                    ],
                                  );
                                },
                                child: Text(
                                  _searchHints[_searchHintIndex],
                                  key: ValueKey<int>(_searchHintIndex),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFF475569),
                                    fontSize: 15,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          const Icon(Icons.mic_rounded, color: Color(0xFF0F766E)),
                          const SizedBox(width: 12),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 58,
                      child: ScrollConfiguration(
                        behavior: const MaterialScrollBehavior().copyWith(overscroll: false),
                        child: ListView.builder(
                          scrollDirection: Axis.horizontal,
                          physics: const ClampingScrollPhysics(),
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          itemCount: categoryTabs.length,
                          itemBuilder: (context, i) {
                            return _GuestTopTab(
                              icon: categoryTabs[i]['icon'] as IconData,
                              label: categoryTabs[i]['label'] as String,
                              selected: _selectedTopTab == i,
                              onTap: () {
                                setState(() {
                                  _selectedTopTab = i;
                                });
                              },
                            );
                          },
                        ),
                      ),
                    ),
                    const Divider(height: 1, thickness: 1, color: Color(0xFFD7E4E0)),
                  ],
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            sliver: SliverToBoxAdapter(
              child: Text(
                'Bestsellers',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                    ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                childAspectRatio: 0.74,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final item = collections[index];
                  return _GuestCollectionCard(
                    title: item['name'] as String,
                    tileColor: item['color'] as Color,
                  );
                },
                childCount: collections.length,
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
            sliver: SliverToBoxAdapter(
              child: Text(
                'Great deals on fruits & vegetables',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 310,
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                scrollDirection: Axis.horizontal,
                itemCount: productCards.length,
                itemBuilder: (context, index) {
                  final product = productCards[index];
                  return _GuestDealCard(
                    title: product['name'] as String,
                    price: product['price'] as String,
                    mrp: product['mrp'] as String,
                    unit: product['unit'] as String,
                    offText: product['off'] as String,
                    tileColor: product['color'] as Color,
                    icon: product['icon'] as IconData,
                  );
                },
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Container(
                height: 48,
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F4F7),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: const Row(
                  children: [
                    SizedBox(width: 12),
                    CircleAvatar(radius: 13, backgroundColor: Color(0xFFFFE8E8), child: Icon(Icons.circle, size: 12, color: Color(0xFFEF4444))),
                    SizedBox(width: 6),
                    CircleAvatar(radius: 13, backgroundColor: Color(0xFFEAF7E7), child: Icon(Icons.eco, size: 12, color: Color(0xFF16A34A))),
                    SizedBox(width: 6),
                    CircleAvatar(radius: 13, backgroundColor: Color(0xFFE5F8E6), child: Icon(Icons.spa, size: 12, color: Color(0xFF15803D))),
                    SizedBox(width: 10),
                    Text(
                      'See all products',
                      style: TextStyle(
                        color: Color(0xFF2D3A7A),
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    SizedBox(width: 4),
                    Icon(Icons.chevron_right_rounded, color: Color(0xFF2D3A7A)),
                  ],
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            sliver: SliverToBoxAdapter(
              child: Text(
                'Grocery & Kitchen',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.72,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final item = groceryKitchen[index];
                  return _GuestMiniCategoryCard(
                    title: item['name'] as String,
                    icon: item['icon'] as IconData,
                    tileColor: item['color'] as Color,
                  );
                },
                childCount: groceryKitchen.length,
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
            sliver: SliverToBoxAdapter(
              child: Text(
                'Snacks & Drinks',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.72,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final item = snacksDrinks[index];
                  return _GuestMiniCategoryCard(
                    title: item['name'] as String,
                    icon: item['icon'] as IconData,
                    tileColor: item['color'] as Color,
                  );
                },
                childCount: snacksDrinks.length,
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
          ],
        ),
      ),
    );
  }
}

class _GuestPinnedHeaderDelegate extends SliverPersistentHeaderDelegate {
  _GuestPinnedHeaderDelegate({
    required this.minExtent,
    required this.maxExtent,
    required this.child,
  });

  @override
  final double minExtent;

  @override
  final double maxExtent;

  final Widget child;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    return child;
  }

  @override
  bool shouldRebuild(covariant _GuestPinnedHeaderDelegate oldDelegate) {
    return minExtent != oldDelegate.minExtent ||
        maxExtent != oldDelegate.maxExtent ||
        child != oldDelegate.child;
  }
}

class _BottomSelectedIcon extends StatelessWidget {
  const _BottomSelectedIcon({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: AppColors.primary),
        const SizedBox(height: 3),
        Container(
          width: 22,
          height: 3,
          decoration: BoxDecoration(
            color: AppColors.primary,
            borderRadius: BorderRadius.circular(99),
          ),
        ),
      ],
    );
  }
}

class _GuestTopTab extends StatelessWidget {
  const _GuestTopTab({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        height: 58,
        child: Padding(
          padding: const EdgeInsets.only(right: 20),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Icon(icon, color: selected ? AppColors.primary : const Color(0xFF3F3F46)),
              const SizedBox(height: 1),
              Text(
                label,
                style: TextStyle(
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                  color: selected ? AppColors.primary : const Color(0xFF3F3F46),
                ),
              ),
              const SizedBox(height: 0),
              Container(
                height: 3,
                width: 36,
                decoration: BoxDecoration(
                  color: selected ? AppColors.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GuestCollectionCard extends StatelessWidget {
  const _GuestCollectionCard({
    required this.title,
    required this.tileColor,
  });

  final String title;
  final Color tileColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 4,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 6,
                mainAxisSpacing: 6,
              ),
              itemBuilder: (_, index) {
                return Container(
                  decoration: BoxDecoration(
                    color: tileColor,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.local_grocery_store_outlined, color: AppColors.primary),
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.text),
          ),
        ],
      ),
    );
  }
}

class _GuestDealCard extends StatelessWidget {
  const _GuestDealCard({
    required this.title,
    required this.price,
    required this.mrp,
    required this.unit,
    required this.offText,
    required this.tileColor,
    required this.icon,
  });

  final String title;
  final String price;
  final String mrp;
  final String unit;
  final String offText;
  final Color tileColor;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 170,
      margin: const EdgeInsets.only(right: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                height: 136,
                decoration: BoxDecoration(
                  color: tileColor,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Center(
                  child: Icon(icon, size: 52, color: AppColors.primary),
                ),
              ),
              Positioned(
                right: 8,
                bottom: -14,
                child: OutlinedButton(
                  onPressed: () {},
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF15803D),
                    side: const BorderSide(color: Color(0xFF15803D)),
                    minimumSize: const Size(82, 38),
                    backgroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('ADD', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Text(unit, style: const TextStyle(fontSize: 11, color: AppColors.muted, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(height: 1.15, fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.text),
          ),
          const SizedBox(height: 6),
          Text(offText, style: const TextStyle(fontSize: 14, color: Color(0xFF2563EB), fontWeight: FontWeight.w800)),
          const SizedBox(height: 1),
          Row(
            children: [
              Text(price, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.text)),
              const SizedBox(width: 4),
              Text(
                'MRP $mrp',
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.muted,
                  decoration: TextDecoration.lineThrough,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _GuestMiniCategoryCard extends StatelessWidget {
  const _GuestMiniCategoryCard({
    required this.title,
    required this.icon,
    required this.tileColor,
  });

  final String title;
  final IconData icon;
  final Color tileColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: tileColor,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Center(
              child: Icon(icon, size: 28, color: AppColors.primary),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          title,
          maxLines: 2,
          textAlign: TextAlign.center,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 11,
            height: 1.1,
            fontWeight: FontWeight.w600,
            color: AppColors.text,
          ),
        ),
      ],
    );
  }
}

class GuestAccountPage extends StatelessWidget {
  const GuestAccountPage({super.key, required this.onContinueTap});

  final VoidCallback onContinueTap;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF2F4FA),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconButton.filledTonal(
                    onPressed: () => Navigator.of(context).pop(),
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: AppColors.text,
                    ),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Center(
                child: CircleAvatar(
                  radius: 66,
                  backgroundColor: Colors.white,
                  child: Icon(Icons.person_rounded, size: 68, color: Color(0xFF2B2D33)),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Your account',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Log in to view your complete profile',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.muted, fontSize: 14),
              ),
              const SizedBox(height: 14),
              OutlinedButton(
                onPressed: () {
                  Navigator.of(context).pop();
                  onContinueTap();
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF2F8F2F),
                  side: const BorderSide(color: Color(0xFF2F8F2F), width: 1.6),
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                child: const Text(
                  'Continue',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: const [
                  Expanded(
                    child: _AccountQuickTile(
                      icon: Icons.shopping_basket_outlined,
                      label: 'Your orders',
                    ),
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: _AccountQuickTile(
                      icon: Icons.account_balance_wallet_outlined,
                      label: 'ApniDukan Money',
                    ),
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: _AccountQuickTile(
                      icon: Icons.forum_outlined,
                      label: 'Need help?',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _AccountSingleTile(
                leading: const Icon(Icons.wb_sunny_outlined, color: Color(0xFF334155)),
                title: 'Appearance',
                trailingText: 'LIGHT',
                onTap: () {},
              ),
              const SizedBox(height: 12),
              _AccountSection(
                heading: 'Your information',
                children: [
                  _AccountSingleTile(
                    leading: const Icon(Icons.menu_book_outlined, color: Color(0xFF334155)),
                    title: 'Address book',
                    onTap: () {},
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _AccountSection(
                heading: 'Other Information',
                children: [
                  _AccountSingleTile(
                    leading: const Icon(Icons.ios_share_outlined, color: Color(0xFF334155)),
                    title: 'Share the app',
                    onTap: () {},
                  ),
                  const Divider(height: 1, color: Color(0xFFEEF2F7)),
                  _AccountSingleTile(
                    leading: const Icon(Icons.menu_book_outlined, color: Color(0xFF334155)),
                    title: 'About us',
                    onTap: () {},
                  ),
                ],
              ),
              const SizedBox(height: 30),
              const Text(
                'apnidukan',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 36,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFFCCD1DB),
                  height: 0.9,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'v1.0.0',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: Color(0xFFA6ACB8),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccountQuickTile extends StatelessWidget {
  const _AccountQuickTile({
    required this.icon,
    required this.label,
  });

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 108,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 30, color: const Color(0xFF2B2D33)),
          const SizedBox(height: 8),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF2B2D33),
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _AccountSection extends StatelessWidget {
  const _AccountSection({
    required this.heading,
    required this.children,
  });

  final String heading;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 9),
            child: Text(
              heading,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: Color(0xFF2B2D33),
              ),
            ),
          ),
          const Divider(height: 1, color: Color(0xFFEEF2F7)),
          ...children,
        ],
      ),
    );
  }
}

class _AccountSingleTile extends StatelessWidget {
  const _AccountSingleTile({
    required this.leading,
    required this.title,
    required this.onTap,
    this.trailingText,
  });

  final Widget leading;
  final String title;
  final VoidCallback onTap;
  final String? trailingText;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF2B2D33),
                ),
              ),
            ),
            if (trailingText != null) ...[
              Text(
                trailingText!,
                style: const TextStyle(
                  fontSize: 14,
                  letterSpacing: 0.5,
                  color: Color(0xFF475569),
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 4),
            ],
            const Icon(Icons.chevron_right_rounded, color: Color(0xFF98A2B3)),
          ],
        ),
      ),
    );
  }
}

class UserHome extends StatefulWidget {
  const UserHome({super.key, required this.token, required this.isAdmin, required this.onLogout});

  final String token;
  final bool isAdmin;
  final VoidCallback onLogout;

  @override
  State<UserHome> createState() => _UserHomeState();
}

class _UserHomeState extends State<UserHome> {
  int _index = 0;
  Map<String, dynamic>? _profile;
  bool _profileLoading = true;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    try {
      final data = await ApiClient(widget.token).get('/api/user/me');
      if (!mounted) return;
      setState(() {
        _profile = data as Map<String, dynamic>;
        _profileLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _profileLoading = false;
      });
    }
  }

  String get _displayName {
    final name = '${_profile?['name'] ?? ''}'.trim();
    if (name.isNotEmpty) return name;
    return 'Guest User';
  }

  String get _displayEmail {
    final email = '${_profile?['email'] ?? ''}'.trim();
    if (email.isNotEmpty) return email;
    return 'No email';
  }

  String get _roleLabel {
    final role = '${_profile?['role'] ?? 'user'}'.trim().toLowerCase();
    if (role == 'admin') return 'Administrator';
    if (role == 'delivery') return 'Delivery Partner';
    return 'Customer';
  }

  String get _initials {
    final parts = _displayName.split(' ').where((e) => e.trim().isNotEmpty).toList();
    if (parts.isEmpty) return 'U';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first.substring(0, 1)}${parts.last.substring(0, 1)}'.toUpperCase();
  }

  Widget _drawerHeader() {
    if (_profileLoading) {
      return const SizedBox(
        height: 180,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 18),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF0B7E77), Color(0xFF22C55E)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -28,
            top: -34,
            child: Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.10),
                shape: BoxShape.circle,
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text(
                    'ApnaCart',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, color: Colors.white),
                    tooltip: 'Close',
                  ),
                ],
              ),
              CircleAvatar(
                radius: 30,
                backgroundColor: Colors.white.withValues(alpha: 0.22),
                child: Text(
                  _initials,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 21,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                _displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  height: 1,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _displayEmail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white70, fontSize: 14),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  _roleLabel,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _drawerNavTile({
    required IconData icon,
    required String title,
    required bool active,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Ink(
            decoration: BoxDecoration(
              color: active ? const Color(0xFFE7F6F4) : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: active ? const Color(0xFFBCE6DF) : const Color(0xFFE2E8F0),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: Row(
                children: [
                  Icon(icon, color: active ? AppColors.primary : const Color(0xFF334155)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        color: active ? AppColors.primary : AppColors.text,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                      ),
                    ),
                  ),
                  if (active)
                    const Icon(Icons.chevron_right, color: AppColors.primary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final api = ApiClient(widget.token);
    final pages = [
      ProductsTab(api: api),
      CartTab(api: api),
      OrdersTab(api: api),
    ];

    return Scaffold(
      drawer: Drawer(
        width: MediaQuery.of(context).size.width * 0.86,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(right: Radius.circular(26)),
        ),
        child: Container(
          color: const Color(0xFFF7FBFA),
          child: Column(
            children: [
              _drawerHeader(),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(left: 6, bottom: 8),
                        child: Text(
                          'Browse',
                          style: TextStyle(
                            color: AppColors.muted,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                      _drawerNavTile(
                        icon: Icons.storefront_outlined,
                        title: 'Products',
                        active: _index == 0,
                        onTap: () {
                          Navigator.pop(context);
                          setState(() {
                            _index = 0;
                          });
                        },
                      ),
                      _drawerNavTile(
                        icon: Icons.shopping_cart_outlined,
                        title: 'Cart',
                        active: _index == 1,
                        onTap: () {
                          Navigator.pop(context);
                          setState(() {
                            _index = 1;
                          });
                        },
                      ),
                      _drawerNavTile(
                        icon: Icons.local_shipping_outlined,
                        title: 'Orders',
                        active: _index == 2,
                        onTap: () {
                          Navigator.pop(context);
                          setState(() {
                            _index = 2;
                          });
                        },
                      ),
                      if (widget.isAdmin) ...[
                        const SizedBox(height: 8),
                        const Padding(
                          padding: EdgeInsets.only(left: 6, bottom: 8, top: 4),
                          child: Text(
                            'Admin Controls',
                            style: TextStyle(
                              color: AppColors.muted,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ),
                        _drawerNavTile(
                          icon: Icons.insights_outlined,
                          title: 'Admin Dashboard',
                          active: false,
                          onTap: () async {
                            Navigator.pop(context);
                            await Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => AdminDashboardPage(api: api)),
                            );
                          },
                        ),
                        _drawerNavTile(
                          icon: Icons.admin_panel_settings_outlined,
                          title: 'Admin Products',
                          active: false,
                          onTap: () async {
                            Navigator.pop(context);
                            await Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => AdminProductsPage(api: api)),
                            );
                          },
                        ),
                        _drawerNavTile(
                          icon: Icons.assignment_outlined,
                          title: 'Admin Orders',
                          active: false,
                          onTap: () async {
                            Navigator.pop(context);
                            await Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => AdminOrdersPage(api: api)),
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 14),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed: widget.onLogout,
                    icon: const Icon(Icons.logout, color: AppColors.danger),
                    label: const Text(
                      'Logout',
                      style: TextStyle(color: AppColors.text, fontWeight: FontWeight.w700),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFFFF1F2),
                      foregroundColor: AppColors.text,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        child: pages[_index],
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Color(0x1A0F172A),
              blurRadius: 16,
              offset: Offset(0, -4),
            ),
          ],
          border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
        ),
        child: SafeArea(
          top: false,
          child: NavigationBar(
            backgroundColor: Colors.white,
            elevation: 0,
            height: 74,
            selectedIndex: _index,
            indicatorColor: const Color(0xFFD8F2EE),
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            onDestinationSelected: (value) => setState(() {
              _index = value;
            }),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.storefront_outlined),
                selectedIcon: Icon(Icons.storefront_rounded),
                label: 'Products',
              ),
              NavigationDestination(
                icon: Icon(Icons.shopping_cart_outlined),
                selectedIcon: Icon(Icons.shopping_cart_rounded),
                label: 'Cart',
              ),
              NavigationDestination(
                icon: Icon(Icons.local_shipping_outlined),
                selectedIcon: Icon(Icons.local_shipping_rounded),
                label: 'Orders',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AdminDashboardPage extends StatefulWidget {
  const AdminDashboardPage({super.key, required this.api});

  final ApiClient api;

  @override
  State<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _data;
  String _range = 'day';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.api.get('/api/admin/analytics');
      if (!mounted) return;
      setState(() {
        _data = data as Map<String, dynamic>;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  double _asDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse('$value') ?? 0;
  }

  int _asInt(dynamic value) {
    if (value is int) return value;
    return int.tryParse('$value') ?? 0;
  }

  String _money(dynamic value) => 'Rs ${_asDouble(value).toStringAsFixed(0)}';

  Map<String, dynamic> get _totals => (_data?['totals'] as Map<String, dynamic>?) ?? {};

  Map<String, dynamic> get _currentSales {
    final map = (_data?['currentSales'] as Map<String, dynamic>?) ?? {};
    return (map[_range] as Map<String, dynamic>?) ?? {};
  }

  List<dynamic> get _trend {
    final trends = (_data?['trends'] as Map<String, dynamic>?) ?? {};
    return (trends[_range] as List<dynamic>?) ?? const [];
  }

  List<dynamic> get _recentOrders => (_data?['recentOrders'] as List<dynamic>?) ?? const [];

  String get _rangeLabel {
    switch (_range) {
      case 'week':
        return 'This Week';
      case 'month':
        return 'This Month';
      case 'year':
        return 'This Year';
      default:
        return 'Today';
    }
  }

  Widget _kpiCard({
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Container(
            height: 40,
            width: 40,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  value,
                  style: const TextStyle(
                    color: AppColors.text,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (_error != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Admin Dashboard')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!),
              const SizedBox(height: 10),
              FilledButton(onPressed: _load, child: const Text('Retry')),
            ],
          ),
        ),
      );
    }

    final maxTrendRevenue = _trend.fold<double>(0, (max, item) {
      final map = item as Map<String, dynamic>;
      final value = _asDouble(map['revenue']);
      return value > max ? value : max;
    });

    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin Sales Dashboard'),
        actions: [
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded), tooltip: 'Refresh'),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: const LinearGradient(
                  colors: [Color(0xFF0F766E), Color(0xFF22C55E)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _rangeLabel,
                    style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _money(_currentSales['revenue']),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Orders: ${_asInt(_currentSales['orders'])}',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Day'),
                  selected: _range == 'day',
                  onSelected: (_) => setState(() => _range = 'day'),
                ),
                ChoiceChip(
                  label: const Text('Week'),
                  selected: _range == 'week',
                  onSelected: (_) => setState(() => _range = 'week'),
                ),
                ChoiceChip(
                  label: const Text('Month'),
                  selected: _range == 'month',
                  onSelected: (_) => setState(() => _range = 'month'),
                ),
                ChoiceChip(
                  label: const Text('Year'),
                  selected: _range == 'year',
                  onSelected: (_) => setState(() => _range = 'year'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            GridView.count(
              crossAxisCount: 2,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 1.9,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                _kpiCard(
                  title: 'Total Revenue',
                  value: _money(_totals['revenue']),
                  icon: Icons.currency_rupee_rounded,
                  color: const Color(0xFF0F766E),
                ),
                _kpiCard(
                  title: 'All Orders',
                  value: '${_asInt(_totals['orders'])}',
                  icon: Icons.shopping_bag_outlined,
                  color: const Color(0xFF1D4ED8),
                ),
                _kpiCard(
                  title: 'Delivered',
                  value: '${_asInt(_totals['deliveredOrders'])}',
                  icon: Icons.check_circle_outline,
                  color: const Color(0xFF166534),
                ),
                _kpiCard(
                  title: 'Cancelled',
                  value: '${_asInt(_totals['cancelledOrders'])}',
                  icon: Icons.cancel_outlined,
                  color: AppColors.danger,
                ),
              ],
            ),
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Sales Trend',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
                    ),
                    const SizedBox(height: 10),
                    if (_trend.isEmpty)
                      const Text('No sales data available for this period.')
                    else
                      for (final item in _trend)
                        Builder(
                          builder: (context) {
                            final map = item as Map<String, dynamic>;
                            final revenue = _asDouble(map['revenue']);
                            final orders = _asInt(map['orders']);
                            final ratio = maxTrendRevenue <= 0 ? 0.0 : (revenue / maxTrendRevenue).clamp(0.0, 1.0);

                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${map['label'] ?? '-'}',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.text,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        '${_money(revenue)} | $orders orders',
                                        style: const TextStyle(
                                          color: AppColors.muted,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 5),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(999),
                                    child: LinearProgressIndicator(
                                      minHeight: 8,
                                      value: ratio,
                                      backgroundColor: const Color(0xFFE2E8F0),
                                      color: AppColors.primary,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Previous Orders',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
                    ),
                    const SizedBox(height: 8),
                    if (_recentOrders.isEmpty)
                      const Text('No recent orders.')
                    else
                      for (final raw in _recentOrders.take(12))
                        Builder(
                          builder: (context) {
                            final order = raw as Map<String, dynamic>;
                            final orderId = '${order['_id'] ?? ''}';
                            final shortId = orderId.length > 8 ? orderId.substring(0, 8) : orderId;
                            final customer = (order['user'] as Map<String, dynamic>?) ?? {};
                            final name = '${customer['name'] ?? 'Unknown'}';
                            final createdAt = DateTime.tryParse('${order['createdAt'] ?? ''}');
                            final dateLabel = createdAt == null
                                ? '-'
                                : '${createdAt.day.toString().padLeft(2, '0')}/${createdAt.month.toString().padLeft(2, '0')}/${createdAt.year}';

                            return Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: const Color(0xFFE2E8F0)),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    height: 38,
                                    width: 38,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFE7F6F4),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Icon(Icons.receipt_long_outlined, color: AppColors.primary),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Order #$shortId',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.text,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '$name | $dateLabel',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(color: AppColors.muted),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Status: ${order['orderStatus'] ?? 'placed'} | Payment: ${order['paymentStatus'] ?? 'pending'}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(color: AppColors.muted, fontSize: 12),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    _money(order['totalAmount']),
                                    style: const TextStyle(
                                      color: AppColors.primary,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AdminProductsPage extends StatefulWidget {
  const AdminProductsPage({super.key, required this.api});

  final ApiClient api;

  @override
  State<AdminProductsPage> createState() => _AdminProductsPageState();
}

class _AdminProductsPageState extends State<AdminProductsPage> {
  bool _loading = true;
  String? _error;
  List<dynamic> _products = const [];
  String _query = '';
  String _selectedCategory = 'All';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.api.get('/api/products');
      setState(() {
        _products = data as List<dynamic>;
      });
    } catch (e) {
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  List<String> get _categories {
    final values = <String>{'All'};
    for (final item in _products) {
      final map = item as Map<String, dynamic>;
      final category = '${map['category'] ?? ''}'.trim();
      if (category.isNotEmpty) values.add(category);
    }
    final sorted = values.where((e) => e != 'All').toList()..sort();
    return ['All', ...sorted];
  }

  int get _totalStock {
    var sum = 0;
    for (final item in _products) {
      final map = item as Map<String, dynamic>;
      sum += int.tryParse('${map['stock'] ?? 0}') ?? 0;
    }
    return sum;
  }

  List<dynamic> get _visibleProducts {
    final q = _query.trim().toLowerCase();
    return _products.where((item) {
      final map = item as Map<String, dynamic>;
      final category = '${map['category'] ?? ''}';
      if (_selectedCategory != 'All' && category != _selectedCategory) return false;
      if (q.isEmpty) return true;
      final name = '${map['name'] ?? ''}'.toLowerCase();
      return name.contains(q) || category.toLowerCase().contains(q);
    }).toList();
  }

  String _toDataUrl(Uint8List bytes, String ext) {
    final normalized = ext.toLowerCase();
    final mime = switch (normalized) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      _ => 'image/png',
    };
    return 'data:$mime;base64,${base64Encode(bytes)}';
  }

  Future<void> _pickImageToController(TextEditingController imageController, ValueNotifier<String> imageValue) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
      allowMultiple: false,
    );
    if (result == null || result.files.isEmpty) return;
    final file = result.files.single;
    final bytes = file.bytes;
    if (bytes == null) return;
    final ext = (file.extension ?? 'png').toLowerCase();
    final dataUrl = _toDataUrl(bytes, ext);
    imageController.text = dataUrl;
    imageValue.value = dataUrl;
  }

  Future<void> _openEditor({Map<String, dynamic>? product}) async {
    final nameController = TextEditingController(text: product?['name']?.toString() ?? '');
    final descriptionController = TextEditingController(text: product?['description']?.toString() ?? '');
    final categoryController = TextEditingController(text: product?['category']?.toString() ?? 'General');
    final priceController = TextEditingController(text: '${product?['price'] ?? ''}');
    final stockController = TextEditingController(text: '${product?['stock'] ?? ''}');
    final imageController = TextEditingController(text: product?['image']?.toString() ?? '');
    final imageValue = ValueNotifier<String>(imageController.text.trim());
    final formKey = GlobalKey<FormState>();
    final isEdit = product != null;

    final shouldSave = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(isEdit ? 'Edit Product' : 'Add Product'),
          content: SizedBox(
            width: 420,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      controller: nameController,
                      decoration: const InputDecoration(labelText: 'Name'),
                      validator: (value) => (value == null || value.trim().isEmpty) ? 'Name required' : null,
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: categoryController,
                      decoration: const InputDecoration(labelText: 'Category'),
                      validator: (value) => (value == null || value.trim().isEmpty) ? 'Category required' : null,
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: priceController,
                      decoration: const InputDecoration(labelText: 'Price'),
                      keyboardType: TextInputType.number,
                      validator: (value) =>
                          (num.tryParse((value ?? '').trim()) == null) ? 'Enter valid price' : null,
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: stockController,
                      decoration: const InputDecoration(labelText: 'Quantity/Stock'),
                      keyboardType: TextInputType.number,
                      validator: (value) =>
                          (int.tryParse((value ?? '').trim()) == null) ? 'Enter valid stock' : null,
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: imageController,
                      decoration: const InputDecoration(labelText: 'Photo URL'),
                      onChanged: (value) {
                        imageValue.value = value.trim();
                      },
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _pickImageToController(imageController, imageValue),
                          icon: const Icon(Icons.upload_file_outlined),
                          label: const Text('Upload From Device'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ValueListenableBuilder<String>(
                      valueListenable: imageValue,
                      builder: (context, value, _) {
                        if (value.isEmpty) return const SizedBox.shrink();
                        return ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.network(
                            value,
                            height: 130,
                            width: double.infinity,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) => Container(
                              height: 70,
                              alignment: Alignment.center,
                              color: const Color(0xFFF1F5F9),
                              child: const Text('Invalid image URL / data'),
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: descriptionController,
                      minLines: 2,
                      maxLines: 4,
                      decoration: const InputDecoration(labelText: 'Description'),
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                if (formKey.currentState?.validate() != true) return;
                Navigator.pop(context, true);
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );

    if (shouldSave != true) return;

    final body = <String, dynamic>{
      'name': nameController.text.trim(),
      'description': descriptionController.text.trim(),
      'price': num.parse(priceController.text.trim()),
      'category': categoryController.text.trim(),
      'stock': int.parse(stockController.text.trim()),
      'image': imageController.text.trim(),
    };

    try {
      if (isEdit) {
        await widget.api.put('/api/products/${product['_id']}', body);
      } else {
        await widget.api.post('/api/products/create', body);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(isEdit ? 'Product updated' : 'Product created')),
      );
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _deleteProduct(String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Product'),
        content: const Text('Are you sure you want to delete this product?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await widget.api.delete('/api/products/$id');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Product deleted')),
      );
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _changeStock(Map<String, dynamic> product, int delta) async {
    final currentStock = int.tryParse('${product['stock'] ?? 0}') ?? 0;
    final nextStock = currentStock + delta;
    if (nextStock < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Stock cannot be negative')),
      );
      return;
    }

    final body = <String, dynamic>{
      'name': '${product['name'] ?? ''}',
      'description': '${product['description'] ?? ''}',
      'price': num.tryParse('${product['price'] ?? 0}') ?? 0,
      'category': '${product['category'] ?? ''}',
      'stock': nextStock,
      'image': '${product['image'] ?? ''}',
    };

    try {
      await widget.api.put('/api/products/${product['_id']}', body);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Stock updated to $nextStock')),
      );
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  String _sectionForCategory(String category) {
    final lower = category.toLowerCase();
    if (RegExp(r'vegetable|fruit|atta|rice|dal|oil|ghee|masala|dairy|bread|bakery|meat|fish|chicken|kitchen')
        .hasMatch(lower)) {
      return 'Grocery & Kitchen';
    }
    if (RegExp(r'snack|drink|juice|tea|coffee|milk|chocolate|sweet|namkeen|beverage').hasMatch(lower)) {
      return 'Snacks & Drinks';
    }
    return 'Home & Care';
  }

  Map<String, List<String>> get _categorySections {
    final sections = <String, List<String>>{
      'Grocery & Kitchen': <String>[],
      'Snacks & Drinks': <String>[],
      'Home & Care': <String>[],
    };
    for (final category in _categories.where((c) => c != 'All')) {
      sections[_sectionForCategory(category)]!.add(category);
    }
    for (final key in sections.keys) {
      sections[key]!.sort();
    }
    return sections;
  }

  Map<String, dynamic>? _previewProductForCategory(String category) {
    for (final item in _products) {
      final map = item as Map<String, dynamic>;
      if ('${map['category'] ?? ''}' == category) return map;
    }
    return null;
  }

  Future<void> _showAdminProductDetails(Map<String, dynamic> product) async {
    final priceValue = num.tryParse('${product['price'] ?? 0}') ?? 0;
    final stockValue = num.tryParse('${product['stock'] ?? 0}') ?? 0;
    final imageUrl = '${product['image'] ?? ''}'.trim();
    final inStock = stockValue > 0;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final insets = MediaQuery.viewInsetsOf(sheetContext).bottom;
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, insets + 16),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    height: 180,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE7F6F4),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: imageUrl.isNotEmpty
                          ? Image.network(
                              imageUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) => const Center(
                                child: Icon(Icons.inventory_2_outlined, size: 42, color: AppColors.primary),
                              ),
                            )
                          : const Center(
                              child: Icon(Icons.inventory_2_outlined, size: 42, color: AppColors.primary),
                            ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '${product['name'] ?? ''}',
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE2E8F0),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text('${product['category'] ?? 'General'}'),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: inStock ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          inStock ? 'Qty ${stockValue.toInt()}' : 'Out of stock',
                          style: TextStyle(
                            color: inStock ? const Color(0xFF166534) : AppColors.danger,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Rs ${priceValue.toStringAsFixed(0)}',
                    style: const TextStyle(
                      color: AppColors.primary,
                      fontSize: 29,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${product['description'] ?? 'No description provided.'}',
                    style: const TextStyle(color: AppColors.muted, height: 1.35),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(sheetContext);
                            _openEditor(product: product);
                          },
                          icon: const Icon(Icons.edit_outlined),
                          label: const Text('Edit'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () async {
                            Navigator.pop(sheetContext);
                            await _deleteProduct('${product['_id']}');
                          },
                          icon: const Icon(Icons.delete_outline),
                          label: const Text('Delete'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            Navigator.pop(sheetContext);
                            await _changeStock(product, -1);
                          },
                          icon: const Icon(Icons.remove),
                          label: const Text('Minus Stock'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () async {
                            Navigator.pop(sheetContext);
                            await _changeStock(product, 1);
                          },
                          icon: const Icon(Icons.add),
                          label: const Text('Add Stock'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildAdminCategoryTile(String category, double tileWidth) {
    final preview = _previewProductForCategory(category);
    final imageUrl = '${preview?['image'] ?? ''}'.trim();
    return SizedBox(
      width: tileWidth,
      child: InkWell(
        onTap: () => setState(() {
          _selectedCategory = category;
        }),
        borderRadius: BorderRadius.circular(16),
        child: Column(
          children: [
            Container(
              height: tileWidth * 0.8,
              width: tileWidth,
              decoration: BoxDecoration(
                color: const Color(0xFFE7F2F2),
                borderRadius: BorderRadius.circular(16),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: imageUrl.isNotEmpty
                    ? Image.network(
                        imageUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) => const Icon(
                          Icons.inventory_2_outlined,
                          size: 30,
                          color: AppColors.primary,
                        ),
                      )
                    : const Icon(
                        Icons.inventory_2_outlined,
                        size: 30,
                        color: AppColors.primary,
                      ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              category,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, height: 1.2),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _visibleProducts;
    final categories = _categories;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin Product Studio'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(),
        icon: const Icon(Icons.add),
        label: const Text('New Product'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!),
                      const SizedBox(height: 10),
                      OutlinedButton(onPressed: _load, child: const Text('Retry')),
                    ],
                  ),
                )
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          gradient: const LinearGradient(
                            colors: [Color(0xFF0F766E), Color(0xFF22C55E)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Inventory Control',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${_products.length} products live | $_totalStock total stock',
                                    style: const TextStyle(color: Colors.white70),
                                  ),
                                ],
                              ),
                            ),
                            FilledButton.tonalIcon(
                              onPressed: _load,
                              icon: const Icon(Icons.refresh),
                              label: const Text('Sync'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                      child: TextField(
                        onChanged: (value) => setState(() {
                          _query = value;
                        }),
                        decoration: const InputDecoration(
                          hintText: 'Search product or category...',
                          prefixIcon: Icon(Icons.search),
                        ),
                      ),
                    ),
                    SizedBox(
                      height: 46,
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                        scrollDirection: Axis.horizontal,
                        itemCount: categories.length,
                        separatorBuilder: (context, index) => const SizedBox(width: 8),
                        itemBuilder: (context, index) {
                          final category = categories[index];
                          final selected = category == _selectedCategory;
                          return ChoiceChip(
                            label: Text(category),
                            selected: selected,
                            onSelected: (_) => setState(() {
                              _selectedCategory = category;
                            }),
                          );
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final tilePerRow = constraints.maxWidth >= 900 ? 6 : constraints.maxWidth >= 620 ? 5 : 4;
                          const spacing = 10.0;
                          final tileWidth = (constraints.maxWidth - ((tilePerRow - 1) * spacing)) / tilePerRow;
                          final sections = _categorySections.entries.where((e) => e.value.isNotEmpty).toList();
                          if (sections.isEmpty) return const SizedBox.shrink();

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final section in sections) ...[
                                Text(
                                  section.key,
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: spacing,
                                  runSpacing: 12,
                                  children: [
                                    for (final category in section.value)
                                      _buildAdminCategoryTile(category, tileWidth),
                                  ],
                                ),
                                const SizedBox(height: 12),
                              ],
                            ],
                          );
                        },
                      ),
                    ),
                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: _load,
                        child: filtered.isEmpty
                            ? ListView(
                                children: const [
                                  SizedBox(height: 60),
                                  Center(child: Text('No products matched your filter')),
                                ],
                              )
                            : ListView.builder(
                                padding: const EdgeInsets.fromLTRB(14, 4, 14, 90),
                                itemCount: filtered.length,
                                itemBuilder: (context, index) {
                                  final product = filtered[index] as Map<String, dynamic>;
                                  final imageUrl = '${product['image'] ?? ''}'.trim();
                                  return InkWell(
                                    onTap: () => _showAdminProductDetails(product),
                                    borderRadius: BorderRadius.circular(18),
                                    child: Card(
                                      margin: const EdgeInsets.only(bottom: 10),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                                      child: Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                ClipRRect(
                                                  borderRadius: BorderRadius.circular(12),
                                                  child: imageUrl.isNotEmpty
                                                      ? Image.network(
                                                          imageUrl,
                                                          width: 52,
                                                          height: 52,
                                                          fit: BoxFit.cover,
                                                          errorBuilder: (context, error, stackTrace) =>
                                                              const Icon(Icons.inventory_2_outlined, size: 36),
                                                        )
                                                      : const Icon(Icons.inventory_2_outlined, size: 36),
                                                ),
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment: CrossAxisAlignment.start,
                                                    children: [
                                                      Text(
                                                        '${product['name'] ?? ''}',
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                        style: const TextStyle(
                                                          fontSize: 17,
                                                          fontWeight: FontWeight.w700,
                                                        ),
                                                      ),
                                                      const SizedBox(height: 4),
                                                      Wrap(
                                                        spacing: 8,
                                                        runSpacing: 8,
                                                        children: [
                                                          Container(
                                                            padding: const EdgeInsets.symmetric(
                                                              horizontal: 10,
                                                              vertical: 4,
                                                            ),
                                                            decoration: BoxDecoration(
                                                              color: const Color(0xFFE2E8F0),
                                                              borderRadius: BorderRadius.circular(999),
                                                            ),
                                                            child: Text('${product['category'] ?? 'General'}'),
                                                          ),
                                                          Container(
                                                            padding: const EdgeInsets.symmetric(
                                                              horizontal: 10,
                                                              vertical: 4,
                                                            ),
                                                            decoration: BoxDecoration(
                                                              color: const Color(0xFFDCFCE7),
                                                              borderRadius: BorderRadius.circular(999),
                                                            ),
                                                            child: Text('Qty ${product['stock'] ?? 0}'),
                                                          ),
                                                        ],
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                PopupMenuButton<String>(
                                                  icon: const Icon(Icons.more_vert),
                                                  onSelected: (value) {
                                                    if (value == 'edit') _openEditor(product: product);
                                                    if (value == 'delete') _deleteProduct('${product['_id']}');
                                                  },
                                                  itemBuilder: (context) => const [
                                                    PopupMenuItem(value: 'edit', child: Text('Edit Product')),
                                                    PopupMenuItem(value: 'delete', child: Text('Delete Product')),
                                                  ],
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 10),
                                            Row(
                                              children: [
                                                Text(
                                                  'Rs ${product['price'] ?? 0}',
                                                  style: const TextStyle(
                                                    color: AppColors.primary,
                                                    fontSize: 22,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                                const Spacer(),
                                                OutlinedButton.icon(
                                                  onPressed: () => _changeStock(product, -1),
                                                  icon: const Icon(Icons.remove),
                                                  label: const Text('Minus'),
                                                ),
                                                const SizedBox(width: 8),
                                                FilledButton.icon(
                                                  onPressed: () => _changeStock(product, 1),
                                                  icon: const Icon(Icons.add),
                                                  label: const Text('Add'),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ),
                  ],
                ),
    );
  }
}

class AdminOrdersPage extends StatefulWidget {
  const AdminOrdersPage({super.key, required this.api});

  final ApiClient api;

  @override
  State<AdminOrdersPage> createState() => _AdminOrdersPageState();
}

class _AdminOrdersPageState extends State<AdminOrdersPage> {
  bool _loading = true;
  String? _error;
  List<dynamic> _orders = const [];
  List<dynamic> _deliveryUsers = const [];
  static const List<String> _statuses = [
    'placed',
    'packed',
    'shipped',
    'picked',
    'on-the-way',
    'delivered',
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.api.get('/api/admin/orders'),
        widget.api.get('/api/admin/delivery-boys'),
      ]);
      setState(() {
        _orders = results[0] as List<dynamic>;
        _deliveryUsers = results[1] as List<dynamic>;
      });
    } catch (e) {
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  String _shortOrderId(dynamic idValue) {
    final id = '$idValue';
    return id.length > 8 ? id.substring(0, 8) : id;
  }

  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'delivered':
        return const Color(0xFF166534);
      case 'on-the-way':
      case 'shipped':
        return const Color(0xFF1D4ED8);
      case 'cancelled':
        return AppColors.danger;
      case 'packed':
      case 'picked':
        return const Color(0xFF92400E);
      default:
        return const Color(0xFF0F766E);
    }
  }

  Color _paymentColor(String payment) {
    switch (payment.toLowerCase()) {
      case 'paid':
        return const Color(0xFF166534);
      case 'refunded':
        return const Color(0xFF7C3AED);
      case 'failed':
        return AppColors.danger;
      default:
        return const Color(0xFF92400E);
    }
  }

  double _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse('$value') ?? 0;
  }

  bool _isActiveOrder(String status) {
    final normalized = status.toLowerCase();
    return normalized != 'delivered' && normalized != 'cancelled';
  }

  List<Map<String, dynamic>> _buildAssignmentBoardRows() {
    final deliveryById = <String, Map<String, dynamic>>{};
    for (final raw in _deliveryUsers) {
      final user = raw as Map<String, dynamic>;
      final id = '${user['_id'] ?? ''}';
      if (id.isEmpty) continue;
      deliveryById[id] = user;
    }

    final rows = <String, Map<String, dynamic>>{};
    for (final raw in _orders) {
      final order = raw as Map<String, dynamic>;
      final status = '${order['orderStatus'] ?? 'placed'}';
      if (!_isActiveOrder(status)) continue;

      final assignedRaw = order['assignedDeliveryBoy'];
      final assigned = assignedRaw is Map<String, dynamic> ? assignedRaw : null;
      final id = assigned?['_id']?.toString() ?? (assignedRaw is String ? assignedRaw : '');
      if (id.isEmpty) continue;

      final fallback = deliveryById[id];
      final name = '${assigned?['name'] ?? fallback?['name'] ?? 'Delivery Partner'}';
      final email = '${assigned?['email'] ?? fallback?['email'] ?? '-'}';
      final phone = '${assigned?['phone'] ?? fallback?['phone'] ?? '-'}';
      final source = '${fallback?['source'] ?? 'delivery_boy'}';
      final shortId = _shortOrderId(order['_id']);

      final row = rows.putIfAbsent(
        id,
        () => {
          'id': id,
          'name': name,
          'email': email,
          'phone': phone,
          'source': source,
          'orderIds': <String>[],
          'statuses': <String>{},
        },
      );
      (row['orderIds'] as List<String>).add(shortId);
      (row['statuses'] as Set<String>).add(status);
    }

    final output = rows.values.toList();
    output.sort((a, b) => (b['orderIds'] as List<String>).length.compareTo((a['orderIds'] as List<String>).length));
    return output;
  }

  String _addressSummary(Map<String, dynamic>? address) {
    if (address == null) return 'Address not available';
    final parts = <String>[
      '${address['addressLine'] ?? ''}'.trim(),
      '${address['landmark'] ?? ''}'.trim(),
      '${address['city'] ?? ''}'.trim(),
      '${address['state'] ?? ''}'.trim(),
      '${address['pincode'] ?? ''}'.trim(),
    ].where((e) => e.isNotEmpty).toList();
    return parts.isEmpty ? 'Address not available' : parts.join(', ');
  }

  Future<void> _showOrderDetails(Map<String, dynamic> order) async {
    final address = order['address'] as Map<String, dynamic>?;
    final addressLocation = address?['location'] as Map<String, dynamic>?;
    final lat = addressLocation?['lat'];
    final lng = addressLocation?['lng'];
    final payloadText = [
      'Order ID: ${order['_id'] ?? '-'}',
      'Customer: ${(order['user'] as Map<String, dynamic>?)?['name'] ?? '-'}',
      'Phone: ${address?['phone'] ?? '-'}',
      'Address: ${_addressSummary(address)}',
      if (lat != null && lng != null) 'Coordinates: $lat, $lng',
    ].join('\n');

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Delivery Details',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.text),
                ),
                const SizedBox(height: 10),
                Text('Customer: ${(order['user'] as Map<String, dynamic>?)?['name'] ?? '-'}'),
                Text('Phone: ${address?['phone'] ?? '-'}'),
                const SizedBox(height: 8),
                Text(
                  _addressSummary(address),
                  style: const TextStyle(color: AppColors.text),
                ),
                if (lat != null && lng != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Coordinates: $lat, $lng',
                    style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(this.context);
                        await Clipboard.setData(ClipboardData(text: payloadText));
                        if (!mounted) return;
                        messenger.showSnackBar(
                          const SnackBar(content: Text('Details copied')),
                        );
                      },
                      icon: const Icon(Icons.copy_outlined),
                      label: const Text('Copy Details'),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.icon(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.check_circle_outline),
                      label: const Text('Done'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _updateStatus(String orderId, String status) async {
    try {
      await widget.api.put('/api/admin/order/status/$orderId', {'status': status});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Order status set to $status')),
      );
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _assignDelivery(String orderId, String deliveryBoyId, {String? source}) async {
    try {
      await widget.api.put('/api/admin/order/assign/$orderId', {
        'deliveryBoyId': deliveryBoyId,
        if (source != null) 'source': source,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Delivery user assigned')),
      );
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _cancelOrder(String orderId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel Order'),
        content: const Text('This will cancel order and restore stock. Continue?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('No')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Yes')),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await widget.api.put('/api/admin/order/cancel/$orderId', {});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Order cancelled')),
      );
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final partnerCount = _deliveryUsers.length;
    final assignmentRows = _buildAssignmentBoardRows();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin Orders Panel'),
        actions: [
          IconButton(
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!),
                      const SizedBox(height: 10),
                      OutlinedButton(onPressed: _load, child: const Text('Retry')),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 20),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          gradient: const LinearGradient(
                            colors: [Color(0xFF0F766E), Color(0xFF16A34A)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x220F172A),
                              blurRadius: 12,
                              offset: Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            Container(
                              height: 46,
                              width: 46,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.22),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(Icons.assignment_turned_in_outlined, color: Colors.white),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Order Operations',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 20,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${_orders.length} active records | $partnerCount delivery partners',
                                    style: const TextStyle(color: Colors.white70),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Delivery Workboard',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.text),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Who is handling what right now',
                              style: TextStyle(color: AppColors.muted, fontSize: 12),
                            ),
                            const SizedBox(height: 10),
                            if (assignmentRows.isEmpty)
                              const Text(
                                'No active assignments yet.',
                                style: TextStyle(color: AppColors.muted),
                              ),
                            ...assignmentRows.map((row) {
                              final orderIds = row['orderIds'] as List<String>;
                              final statuses = row['statuses'] as Set<String>;
                              return Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: const Color(0xFFE2E8F0)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        const Icon(Icons.delivery_dining, size: 18, color: AppColors.primary),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            '${row['name']} (${row['source']})',
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.text,
                                            ),
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFE7F6F4),
                                            borderRadius: BorderRadius.circular(999),
                                          ),
                                          child: Text(
                                            '${orderIds.length} orders',
                                            style: const TextStyle(
                                              color: AppColors.primary,
                                              fontWeight: FontWeight.w700,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${row['email']}  |  ${row['phone']}',
                                      style: const TextStyle(color: AppColors.muted, fontSize: 12),
                                    ),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        ...orderIds.map(
                                          (id) => Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFE2E8F0),
                                              borderRadius: BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              '#$id',
                                              style: const TextStyle(
                                                fontSize: 11,
                                                color: AppColors.text,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        ),
                                        ...statuses.map(
                                          (status) => Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: _statusColor(status).withValues(alpha: 0.12),
                                              borderRadius: BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              status,
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: _statusColor(status),
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              );
                            }),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_orders.isEmpty)
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              children: [
                                Container(
                                  height: 54,
                                  width: 54,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFE7F6F4),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: const Icon(Icons.inventory_2_outlined, color: AppColors.primary),
                                ),
                                const SizedBox(height: 8),
                                const Text(
                                  'No orders available',
                                  style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.text),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ..._orders.asMap().entries.map((entry) {
                      final index = entry.key;
                      final order = _orders[index] as Map<String, dynamic>;
                      final orderId = '${order['_id'] ?? ''}';
                      final user = order['user'] as Map<String, dynamic>?;
                      final assignedRaw = order['assignedDeliveryBoy'];
                      final assigned = assignedRaw is Map<String, dynamic> ? assignedRaw : null;
                      final address = order['address'] as Map<String, dynamic>?;
                      final currentStatus = '${order['orderStatus'] ?? 'placed'}';
                      final currentDeliveryId =
                          assigned?['_id']?.toString() ?? (assignedRaw is String ? assignedRaw : null);
                      final matchingDeliveryEntry = _deliveryUsers.cast<Map<String, dynamic>?>().firstWhere(
                            (entry) => '${entry?['_id'] ?? ''}' == (currentDeliveryId ?? ''),
                            orElse: () => null,
                          );
                      final currentDeliveryValue = matchingDeliveryEntry == null
                          ? null
                          : '${matchingDeliveryEntry['_id']}|${matchingDeliveryEntry['source'] ?? 'delivery_boy'}';
                      final hasDeliveryUsers = _deliveryUsers.isNotEmpty;
                      final paymentStatus = '${order['paymentStatus'] ?? 'pending'}';
                      final statusColor = _statusColor(currentStatus);
                      final paymentColor = _paymentColor(paymentStatus);
                      final assignedLabel = assigned == null
                          ? 'Not Assigned'
                          : '${assigned['name'] ?? 'Delivery Partner'}';
                      final items = (order['items'] as List<dynamic>? ?? const []);
                      final subtotal = items.fold<double>(0, (sum, raw) {
                        final item = raw as Map<String, dynamic>;
                        final qty = _toDouble(item['quantity']);
                        final unitPrice = _toDouble(item['price']) > 0
                            ? _toDouble(item['price'])
                            : _toDouble((item['product'] as Map<String, dynamic>?)?['price']);
                        return sum + (qty * unitPrice);
                      });
                      final grandTotal = _toDouble(order['totalAmount']) > 0
                          ? _toDouble(order['totalAmount'])
                          : subtotal;

                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Order #${_shortOrderId(orderId)}',
                                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: statusColor.withValues(alpha: 0.13),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      currentStatus,
                                      style: TextStyle(
                                        color: statusColor,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Customer: ${user?['name'] ?? 'Unknown'} (${user?['email'] ?? '-'})',
                                style: const TextStyle(color: AppColors.text),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _addressSummary(address),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: AppColors.muted),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFE2E8F0),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      'Amount: Rs ${order['totalAmount'] ?? 0}',
                                      style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.text),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: paymentColor.withValues(alpha: 0.13),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      'Payment: $paymentStatus',
                                      style: TextStyle(color: paymentColor, fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFE7F6F4),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      'Delivery: $assignedLabel',
                                      style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: const Color(0xFFE2E8F0)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Row(
                                      children: [
                                        Icon(Icons.receipt_long_outlined, size: 18, color: AppColors.primary),
                                        SizedBox(width: 6),
                                        Text(
                                          'Invoice',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.text,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    if (items.isEmpty)
                                      const Text(
                                        'No invoice items found.',
                                        style: TextStyle(color: AppColors.muted, fontSize: 12),
                                      ),
                                    ...items.map((raw) {
                                      final item = raw as Map<String, dynamic>;
                                      final product = item['product'] as Map<String, dynamic>?;
                                      final name = '${item['name'] ?? product?['name'] ?? 'Item'}';
                                      final qty = _toDouble(item['quantity']);
                                      final unitPrice = _toDouble(item['price']) > 0
                                          ? _toDouble(item['price'])
                                          : _toDouble(product?['price']);
                                      final lineTotal = qty * unitPrice;
                                      return Padding(
                                        padding: const EdgeInsets.only(bottom: 4),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                '$name x${qty.toStringAsFixed(qty % 1 == 0 ? 0 : 1)}',
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(color: AppColors.text),
                                              ),
                                            ),
                                            Text(
                                              'Rs ${lineTotal.toStringAsFixed(0)}',
                                              style: const TextStyle(
                                                color: AppColors.text,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    }),
                                    const Divider(height: 14),
                                    Row(
                                      children: [
                                        const Text(
                                          'Total',
                                          style: TextStyle(
                                            color: AppColors.text,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const Spacer(),
                                        Text(
                                          'Rs ${grandTotal.toStringAsFixed(0)}',
                                          style: const TextStyle(
                                            color: AppColors.primary,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              LayoutBuilder(
                                builder: (context, constraints) {
                                  final compact = constraints.maxWidth < 520;
                                  if (compact) {
                                    return Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Text('Status', style: TextStyle(fontWeight: FontWeight.w700)),
                                        const SizedBox(height: 8),
                                        DropdownButtonFormField<String>(
                                          isExpanded: true,
                                          initialValue: _statuses.contains(currentStatus) ? currentStatus : _statuses.first,
                                          items: _statuses
                                              .map(
                                                (value) => DropdownMenuItem<String>(
                                                  value: value,
                                                  child: Text(value),
                                                ),
                                              )
                                              .toList(),
                                          onChanged: (value) {
                                            if (value == null || value == currentStatus) return;
                                            _updateStatus(orderId, value);
                                          },
                                          decoration: const InputDecoration(
                                            border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
                                            contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                        const Text('Delivery', style: TextStyle(fontWeight: FontWeight.w700)),
                                        const SizedBox(height: 8),
                                        DropdownButtonFormField<String>(
                                          isExpanded: true,
                                          initialValue: currentDeliveryValue,
                                          items: _deliveryUsers
                                              .map(
                                                (entry) => DropdownMenuItem<String>(
                                                  value: '${entry['_id']}|${entry['source'] ?? 'delivery_boy'}',
                                                  child: Text(
                                                    '${entry['name']} (${entry['email']})',
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ),
                                              )
                                              .toList(),
                                          disabledHint: const Text('No delivery partners found'),
                                          onChanged: (value) {
                                            if (value == null || value == currentDeliveryValue) return;
                                            final parts = value.split('|');
                                            final id = parts.isNotEmpty ? parts[0] : '';
                                            final source = parts.length > 1 ? parts[1] : 'delivery_boy';
                                            if (id.isEmpty) return;
                                            _assignDelivery(orderId, id, source: source);
                                          },
                                          decoration: const InputDecoration(
                                            hintText: 'Assign delivery partner',
                                            border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
                                            contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                          ),
                                        ),
                                      ],
                                    );
                                  }
                                  return Column(
                                    children: [
                                      Row(
                                        children: [
                                          const Text('Status', style: TextStyle(fontWeight: FontWeight.w700)),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: DropdownButtonFormField<String>(
                                              isExpanded: true,
                                              initialValue: _statuses.contains(currentStatus) ? currentStatus : _statuses.first,
                                              items: _statuses
                                                  .map(
                                                    (value) => DropdownMenuItem<String>(
                                                      value: value,
                                                      child: Text(value),
                                                    ),
                                                  )
                                                  .toList(),
                                              onChanged: (value) {
                                                if (value == null || value == currentStatus) return;
                                                _updateStatus(orderId, value);
                                              },
                                              decoration: const InputDecoration(
                                                border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
                                                contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      Row(
                                        children: [
                                          const Text('Delivery', style: TextStyle(fontWeight: FontWeight.w700)),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: DropdownButtonFormField<String>(
                                              isExpanded: true,
                                              initialValue: currentDeliveryValue,
                                              items: _deliveryUsers
                                                  .map(
                                                    (entry) => DropdownMenuItem<String>(
                                                      value: '${entry['_id']}|${entry['source'] ?? 'delivery_boy'}',
                                                      child: Text(
                                                        '${entry['name']} (${entry['email']})',
                                                        overflow: TextOverflow.ellipsis,
                                                      ),
                                                    ),
                                                  )
                                                  .toList(),
                                              disabledHint: const Text('No delivery partners found'),
                                              onChanged: (value) {
                                                if (value == null || value == currentDeliveryValue) return;
                                                final parts = value.split('|');
                                                final id = parts.isNotEmpty ? parts[0] : '';
                                                final source = parts.length > 1 ? parts[1] : 'delivery_boy';
                                                if (id.isEmpty) return;
                                                _assignDelivery(orderId, id, source: source);
                                              },
                                              decoration: const InputDecoration(
                                                hintText: 'Assign delivery partner',
                                                border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
                                                contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  );
                                },
                              ),
                              if (!hasDeliveryUsers)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: LayoutBuilder(
                                    builder: (context, constraints) {
                                      final compact = constraints.maxWidth < 430;
                                      if (compact) {
                                        return Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            const Row(
                                              children: [
                                                Icon(Icons.info_outline, size: 16, color: AppColors.muted),
                                                SizedBox(width: 6),
                                                Expanded(
                                                  child: Text(
                                                    'No delivery partners available. Register a delivery account.',
                                                    style: TextStyle(color: AppColors.muted, fontSize: 12),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 4),
                                            Align(
                                              alignment: Alignment.centerRight,
                                              child: TextButton(
                                                onPressed: _load,
                                                child: const Text('Refresh'),
                                              ),
                                            ),
                                          ],
                                        );
                                      }
                                      return Row(
                                        children: [
                                          const Icon(Icons.info_outline, size: 16, color: AppColors.muted),
                                          const SizedBox(width: 6),
                                          const Expanded(
                                            child: Text(
                                              'No delivery partners available. Register a delivery account and refresh.',
                                              style: TextStyle(color: AppColors.muted, fontSize: 12),
                                            ),
                                          ),
                                          TextButton(
                                            onPressed: _load,
                                            child: const Text('Refresh'),
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                                ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                alignment: WrapAlignment.end,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: () => _showOrderDetails(order),
                                    icon: const Icon(Icons.description_outlined),
                                    label: const Text('Details'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () => _cancelOrder(orderId),
                                    icon: const Icon(Icons.cancel_outlined, color: AppColors.danger),
                                    label: const Text('Cancel Order'),
                                    style: OutlinedButton.styleFrom(
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                    ],
                  ),
                ),
    );
  }
}

class ProductsTab extends StatefulWidget {
  const ProductsTab({super.key, required this.api});

  final ApiClient api;

  @override
  State<ProductsTab> createState() => _ProductsTabState();
}

class _ProductsTabState extends State<ProductsTab> {
  bool _loading = true;
  String? _error;
  List<dynamic> _products = const [];
  String _searchInput = '';
  String _searchQuery = '';
  String _selectedSection = 'All Sections';
  String _selectedCategory = 'All';
  String _sortBy = 'relevance';
  bool _onlyInStock = false;
  bool _onlyDiscounted = false;
  final Map<String, int> _localCartQty = <String, int>{};
  Timer? _searchDebounce;
  Timer? _searchHintTimer;
  int _searchHintIndex = 0;
  final ScrollController _sidebarScrollController = ScrollController();
  final ScrollController _productScrollController = ScrollController();
  final PageController _bannerController = PageController(viewportFraction: 1);
  Timer? _bannerTimer;
  int _bannerIndex = 0;
  static const List<String> _searchHints = [
    'chocolate',
    'milk',
    'atta',
    'cold drink',
    'breakfast mix',
    'chips',
  ];
  static const List<Map<String, String>> _banners = [
    {
      'title': 'Super Saver Deals',
      'subtitle': 'Fast delivery. Better prices. Premium experience.',
      'offer': 'Flat 20% OFF',
      'tag': 'Use: SAVE20',
    },
    {
      'title': 'Fresh Arrival Picks',
      'subtitle': 'Daily farm-fresh essentials, handpicked for you.',
      'offer': 'Buy 2 Get 1',
      'tag': 'On Fruits',
    },
    {
      'title': 'Weekend Mega Offers',
      'subtitle': 'Extra savings on groceries, dairy, fruits and more.',
      'offer': 'Up to Rs 150 OFF',
      'tag': 'Orders above Rs 999',
    },
  ];

  @override
  void initState() {
    super.initState();
    _startBannerAutoScroll();
    _startSearchHintRotation();
    _load();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchHintTimer?.cancel();
    _bannerTimer?.cancel();
    _bannerController.dispose();
    _sidebarScrollController.dispose();
    _productScrollController.dispose();
    super.dispose();
  }

  void _startBannerAutoScroll() {
    _bannerTimer?.cancel();
    _bannerTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted || !_bannerController.hasClients) return;
      final next = (_bannerIndex + 1) % _banners.length;
      _bannerController.animateToPage(
        next,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeInOutCubic,
      );
      setState(() {
        _bannerIndex = next;
      });
    });
  }

  void _startSearchHintRotation() {
    _searchHintTimer?.cancel();
    _searchHintTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!mounted) return;
      setState(() {
        _searchHintIndex = (_searchHintIndex + 1) % _searchHints.length;
      });
    });
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.api.get('/api/products');
      setState(() {
        _products = data as List<dynamic>;
      });
    } catch (e) {
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  List<String> get _categories {
    final values = <String>{'All'};
    for (final item in _products) {
      final map = item as Map<String, dynamic>;
      final category = '${map['category'] ?? ''}'.trim();
      if (category.isNotEmpty) values.add(category);
    }
    final list = values.toList();
    if (list.length > 1) {
      final rest = list.where((e) => e != 'All').toList()..sort();
      return ['All', ...rest];
    }
    return list;
  }

  List<dynamic> get _visibleProducts {
    final query = _searchQuery.trim().toLowerCase();
    final filtered = _products.where((item) {
      final map = item as Map<String, dynamic>;
      final category = '${map['category'] ?? ''}';
      if (_selectedCategory != 'All' && category != _selectedCategory) return false;
      if (_selectedCategory == 'All' &&
          _selectedSection != 'All Sections' &&
          _sectionForCategory(category) != _selectedSection) {
        return false;
      }
      final stock = num.tryParse('${map['stock'] ?? 0}') ?? 0;
      if (_onlyInStock && stock <= 0) return false;
      if (_onlyDiscounted && _discountPercent(map) == 0) return false;
      if (query.isEmpty) return true;
      final name = '${map['name'] ?? ''}'.toLowerCase();
      final description = '${map['description'] ?? ''}'.toLowerCase();
      return name.contains(query) || description.contains(query);
    }).toList();

    filtered.sort((a, b) {
      final mapA = a as Map<String, dynamic>;
      final mapB = b as Map<String, dynamic>;
      final priceA = num.tryParse('${mapA['price'] ?? 0}') ?? 0;
      final priceB = num.tryParse('${mapB['price'] ?? 0}') ?? 0;
      final nameA = '${mapA['name'] ?? ''}'.toLowerCase();
      final nameB = '${mapB['name'] ?? ''}'.toLowerCase();
      final discountA = _discountPercent(mapA);
      final discountB = _discountPercent(mapB);

      switch (_sortBy) {
        case 'price_low':
          return priceA.compareTo(priceB);
        case 'price_high':
          return priceB.compareTo(priceA);
        case 'discount':
          return discountB.compareTo(discountA);
        case 'name':
          return nameA.compareTo(nameB);
        default:
          return 0;
      }
    });
    return filtered;
  }

  void _onSearchChanged(String value) {
    setState(() {
      _searchInput = value;
    });
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 220), () {
      if (!mounted) return;
      setState(() {
        _searchQuery = _searchInput;
      });
    });
  }

  Future<void> _addToCart(String productId) async {
    try {
      await widget.api.post('/api/cart/add', {'productId': productId});
      if (mounted) {
        setState(() {
          _localCartQty[productId] = (_localCartQty[productId] ?? 0) + 1;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Added to cart')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  void _resetDashboardView() {
    setState(() {
      _selectedSection = 'All Sections';
      _selectedCategory = 'All';
      _searchInput = '';
      _searchQuery = '';
      _sortBy = 'relevance';
      _onlyInStock = false;
      _onlyDiscounted = false;
    });
    if (_sidebarScrollController.hasClients) {
      _sidebarScrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
    if (_productScrollController.hasClients) {
      _productScrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  String _sectionForCategory(String category) {
    final lower = category.toLowerCase();
    if (RegExp(r'vegetable|fruit|atta|rice|dal|oil|ghee|masala|dairy|bread|bakery|meat|fish|chicken|kitchen')
        .hasMatch(lower)) {
      return 'Grocery & Kitchen';
    }
    if (RegExp(r'snack|drink|juice|tea|coffee|milk|chocolate|sweet|namkeen|beverage').hasMatch(lower)) {
      return 'Snacks & Drinks';
    }
    return 'Home & Care';
  }

  Map<String, List<String>> get _categorySections {
    final sections = <String, List<String>>{
      'Grocery & Kitchen': <String>[],
      'Snacks & Drinks': <String>[],
      'Home & Care': <String>[],
    };
    for (final category in _categories.where((c) => c != 'All')) {
      sections[_sectionForCategory(category)]!.add(category);
    }
    for (final key in sections.keys) {
      sections[key]!.sort();
    }
    return sections;
  }

  List<String> get _sectionOrder {
    final sections = _categorySections;
    final ordered = <String>['All Sections'];
    for (final section in const ['Grocery & Kitchen', 'Snacks & Drinks', 'Home & Care']) {
      if ((sections[section] ?? const <String>[]).isNotEmpty) ordered.add(section);
    }
    return ordered;
  }

  List<String> get _categoriesForActiveSection {
    if (_selectedSection == 'All Sections') {
      return _categories.where((c) => c != 'All').toList();
    }
    return _categorySections[_selectedSection] ?? const <String>[];
  }

  Map<String, dynamic>? _previewProductForCategory(String category) {
    for (final item in _products) {
      final map = item as Map<String, dynamic>;
      if ('${map['category'] ?? ''}' == category) return map;
    }
    return null;
  }

  Future<void> _showProductDetails(Map<String, dynamic> product) async {
    final priceValue = num.tryParse('${product['price'] ?? 0}') ?? 0;
    final stockValue = num.tryParse('${product['stock'] ?? 0}') ?? 0;
    final imageUrl = '${product['image'] ?? ''}'.trim();
    final inStock = stockValue > 0;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final bottomInset = MediaQuery.viewInsetsOf(sheetContext).bottom;
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, bottomInset + 16),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    height: 180,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE7F6F4),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: imageUrl.isNotEmpty
                          ? Image.network(
                              imageUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) => const Center(
                                child: Icon(Icons.inventory_2_outlined, size: 44, color: AppColors.primary),
                              ),
                            )
                          : const Center(
                              child: Icon(Icons.inventory_2_outlined, size: 44, color: AppColors.primary),
                            ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '${product['name'] ?? ''}',
                    style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: AppColors.text),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE2E8F0),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text('${product['category'] ?? 'General'}'),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: inStock ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          inStock ? 'In stock: ${stockValue.toInt()}' : 'Out of stock',
                          style: TextStyle(
                            color: inStock ? const Color(0xFF166534) : AppColors.danger,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Rs ${priceValue.toStringAsFixed(0)}',
                    style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: AppColors.primary),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${product['description'] ?? 'Fresh product delivered quickly.'}',
                    style: const TextStyle(color: AppColors.muted, height: 1.35),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: inStock
                          ? () async {
                              Navigator.pop(sheetContext);
                              await _addToCart('${product['_id']}');
                            }
                          : null,
                      icon: const Icon(Icons.add_shopping_cart_outlined),
                      label: const Text('Add To Cart'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  IconData _sectionIcon(String section) {
    switch (section) {
      case 'Grocery & Kitchen':
        return Icons.local_grocery_store_outlined;
      case 'Snacks & Drinks':
        return Icons.local_cafe_outlined;
      case 'Home & Care':
        return Icons.home_repair_service_outlined;
      default:
        return Icons.apps_outlined;
    }
  }

  List<Color> _sectionGradient(String section) {
    switch (section) {
      case 'Grocery & Kitchen':
        return const [Color(0xFF0F766E), Color(0xFF22C55E)];
      case 'Snacks & Drinks':
        return const [Color(0xFF1D4ED8), Color(0xFF06B6D4)];
      case 'Home & Care':
        return const [Color(0xFF7C3AED), Color(0xFFEC4899)];
      default:
        return const [Color(0xFF334155), Color(0xFF64748B)];
    }
  }

  Widget _buildCategoryTile(String category, {double tileWidth = 108}) {
    final preview = _previewProductForCategory(category);
    final imageUrl = '${preview?['image'] ?? ''}'.trim();
    return SizedBox(
      width: tileWidth,
      child: InkWell(
        onTap: () => setState(() {
          _selectedSection = _sectionForCategory(category);
          _selectedCategory = category;
        }),
        borderRadius: BorderRadius.circular(16),
        child: Column(
          children: [
            Container(
              height: tileWidth * 0.8,
              width: tileWidth,
              decoration: BoxDecoration(
                color: const Color(0xFFE7F2F2),
                borderRadius: BorderRadius.circular(16),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: imageUrl.isNotEmpty
                    ? Image.network(
                        imageUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) => const Icon(
                          Icons.inventory_2_outlined,
                          size: 30,
                          color: AppColors.primary,
                        ),
                      )
                    : const Icon(
                        Icons.inventory_2_outlined,
                        size: 30,
                        color: AppColors.primary,
                      ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              category,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, height: 1.2),
            ),
          ],
        ),
      ),
    );
  }

  static const List<Map<String, dynamic>> _dashboardOptions = [
    {'title': 'Paan Corner', 'icon': Icons.smoking_rooms_outlined, 'k': ['paan', 'mouth freshener']},
    {'title': 'Dairy, Bread & Eggs', 'icon': Icons.egg_alt_outlined, 'k': ['dairy', 'bread', 'egg', 'milk']},
    {'title': 'Fruits & Vegetables', 'icon': Icons.eco_outlined, 'k': ['fruit', 'vegetable']},
    {'title': 'Cold Drinks & Juices', 'icon': Icons.local_drink_outlined, 'k': ['drink', 'juice', 'cold']},
    {'title': 'Snacks & Munchies', 'icon': Icons.cookie_outlined, 'k': ['snack', 'chips', 'munchies']},
    {'title': 'Breakfast & Instant Food', 'icon': Icons.ramen_dining_outlined, 'k': ['breakfast', 'instant']},
    {'title': 'Sweet Tooth', 'icon': Icons.icecream_outlined, 'k': ['sweet', 'chocolate', 'dessert']},
    {'title': 'Bakery & Biscuits', 'icon': Icons.bakery_dining_outlined, 'k': ['bakery', 'biscuit']},
    {'title': 'Tea, Coffee & Milk Drinks', 'icon': Icons.coffee_outlined, 'k': ['tea', 'coffee', 'milk']},
    {'title': 'Atta, Rice & Dal', 'icon': Icons.grain_outlined, 'k': ['atta', 'rice', 'dal']},
    {'title': 'Masala, Oil & More', 'icon': Icons.local_fire_department_outlined, 'k': ['masala', 'oil']},
    {'title': 'Sauces & Spreads', 'icon': Icons.soup_kitchen_outlined, 'k': ['sauce', 'spread']},
    {'title': 'Chicken, Meat & Fish', 'icon': Icons.set_meal_outlined, 'k': ['chicken', 'meat', 'fish']},
    {'title': 'Organic & Healthy Living', 'icon': Icons.spa_outlined, 'k': ['organic', 'healthy']},
    {'title': 'Baby Care', 'icon': Icons.child_care_outlined, 'k': ['baby', 'pampers']},
    {'title': 'Pharma & Wellness', 'icon': Icons.medication_outlined, 'k': ['pharma', 'wellness', 'medicine']},
    {'title': 'Cleaning Essentials', 'icon': Icons.cleaning_services_outlined, 'k': ['cleaning']},
    {'title': 'Home & Office', 'icon': Icons.home_work_outlined, 'k': ['home', 'office']},
    {'title': 'Personal Care', 'icon': Icons.self_improvement_outlined, 'k': ['personal care']},
    {'title': 'Pet Care', 'icon': Icons.pets_outlined, 'k': ['pet']},
  ];

  List<dynamic> _productsByKeywords(List<String> keywords, {int limit = 10}) {
    final normalized = keywords.map((e) => e.toLowerCase()).toList();
    final matched = _products.where((raw) {
      final product = raw as Map<String, dynamic>;
      final blob = '${product['name'] ?? ''} ${product['description'] ?? ''} ${product['category'] ?? ''}'
          .toLowerCase();
      return normalized.any(blob.contains);
    }).toList();
    final selected = <dynamic>[];
    final seen = <String>{};

    for (final item in matched) {
      final id = '${(item as Map<String, dynamic>)['_id'] ?? item['name'] ?? ''}';
      if (seen.add(id)) selected.add(item);
      if (selected.length >= limit) return selected;
    }

    for (final raw in _products) {
      final item = raw as Map<String, dynamic>;
      final id = '${item['_id'] ?? item['name'] ?? ''}';
      if (seen.add(id)) selected.add(item);
      if (selected.length >= limit) break;
    }

    return selected;
  }

  String? _findCategoryByKeywords(List<String> keywords) {
    final normalized = keywords.map((e) => e.toLowerCase()).toList();
    for (final category in _categories.where((c) => c != 'All')) {
      final c = category.toLowerCase();
      if (normalized.any(c.contains)) return category;
    }
    return null;
  }

  void _openDashboardOption(Map<String, dynamic> option) {
    final keywords = (option['k'] as List<dynamic>? ?? const []).map((e) => '$e').toList();
    final match = _findCategoryByKeywords(keywords);
    setState(() {
      _selectedSection = 'All Sections';
      _selectedCategory = match ?? 'All';
      _searchInput = match == null && keywords.isNotEmpty ? keywords.first : '';
      _searchQuery = _searchInput;
    });
  }

  Widget _mobileDashboardOptionTile(Map<String, dynamic> option, double tileWidth) {
    final products = _productsByKeywords((option['k'] as List<dynamic>).map((e) => '$e').toList(), limit: 1);
    final preview = products.isNotEmpty ? products.first as Map<String, dynamic> : null;
    final imageUrl = '${preview?['image'] ?? ''}'.trim();
    final itemCount = _productsByKeywords((option['k'] as List<dynamic>).map((e) => '$e').toList(), limit: 999).length;
    return SizedBox(
      width: tileWidth,
      child: InkWell(
        onTap: () => _openDashboardOption(option),
        borderRadius: BorderRadius.circular(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: tileWidth * 0.66,
              width: tileWidth,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFF2F8FF), Color(0xFFEAF4F3)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFDCE5EB)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x110F172A),
                    blurRadius: 10,
                    offset: Offset(0, 3),
                  ),
                ],
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: imageUrl.isNotEmpty
                          ? Image.network(
                              imageUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  Icon(option['icon'] as IconData, color: AppColors.primary, size: 34),
                            )
                          : Icon(option['icon'] as IconData, color: AppColors.primary, size: 34),
                    ),
                  ),
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.86),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '$itemCount+',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '${option['title'] ?? ''}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 15,
                height: 1.15,
                fontWeight: FontWeight.w800,
                color: AppColors.text,
              ),
            ),
            const SizedBox(height: 2),
            const Text(
              'Fast delivery',
              style: TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }

  Widget _mobileSectionRow({
    required String title,
    required List<dynamic> products,
    required VoidCallback onSeeAll,
  }) {
    if (products.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.text),
              ),
            ),
            TextButton(onPressed: onSeeAll, child: const Text('see all')),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 252,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: products.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final product = products[index] as Map<String, dynamic>;
              final imageUrl = '${product['image'] ?? ''}'.trim();
              final priceValue = num.tryParse('${product['price'] ?? 0}') ?? 0;
              return SizedBox(
                width: 172,
                child: InkWell(
                  onTap: () => _showProductDetails(product),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          height: 92,
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: imageUrl.isNotEmpty
                                ? Image.network(
                                    imageUrl,
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, _, _) =>
                                        const Icon(Icons.inventory_2_outlined, color: AppColors.primary),
                                  )
                                : const Icon(Icons.inventory_2_outlined, color: AppColors.primary),
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Row(
                          children: [
                            Icon(Icons.timer_outlined, size: 12, color: Color(0xFF166534)),
                            SizedBox(width: 4),
                            Text('15 MINS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${product['name'] ?? ''}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                        ),
                        const Spacer(),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Rs ${priceValue.toStringAsFixed(0)}',
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 24 / 1.2),
                              ),
                            ),
                            OutlinedButton(
                              onPressed: () => _addToCart('${product['_id']}'),
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: Color(0xFF16A34A)),
                                foregroundColor: const Color(0xFF15803D),
                                minimumSize: const Size(76, 34),
                              ),
                              child: const Text('ADD'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCommerceHeaderBar(double width) {
    final compact = width < 980;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    InkWell(
                      onTap: _resetDashboardView,
                      borderRadius: BorderRadius.circular(8),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                        child: Text(
                          'ApnaCart',
                          style: TextStyle(fontSize: 34 / 1.7, fontWeight: FontWeight.w900, color: AppColors.primary),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Delivery in 10 minutes', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                          SizedBox(height: 2),
                          Text('J4P2+CMX, Road No. 6, Vikash...', maxLines: 1, overflow: TextOverflow.ellipsis),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        onChanged: _onSearchChanged,
                        decoration: InputDecoration(
                          hintText: 'Search "${_searchHints[_searchHintIndex]}"',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: _searchInput.isEmpty
                              ? null
                              : IconButton(onPressed: () => _onSearchChanged(''), icon: const Icon(Icons.close)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    InkWell(
                      onTap: _openAccountPanel,
                      borderRadius: BorderRadius.circular(10),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Account', style: TextStyle(fontSize: 20 / 1.3, fontWeight: FontWeight.w600)),
                            SizedBox(width: 4),
                            Icon(Icons.keyboard_arrow_down_rounded, size: 20),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.icon(
                      onPressed: null,
                      icon: const Icon(Icons.shopping_cart_outlined, color: Colors.white),
                      label: const Text('Cart', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      style: FilledButton.styleFrom(
                        disabledBackgroundColor: const Color(0xFF16A34A),
                        disabledForegroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ],
                ),
              ],
            )
          : Row(
              children: [
                InkWell(
                  onTap: _resetDashboardView,
                  borderRadius: BorderRadius.circular(8),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Text(
                      'ApnaCart',
                      style: TextStyle(fontSize: 48 / 1.8, fontWeight: FontWeight.w900, color: AppColors.primary),
                    ),
                  ),
                ),
                const SizedBox(width: 24),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Delivery in 10 minutes', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 28 / 1.5)),
                      SizedBox(height: 2),
                      Text('J4P2+CMX, Road No. 6, Vikash...', maxLines: 1, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
                SizedBox(
                  width: 520,
                  child: TextField(
                    onChanged: _onSearchChanged,
                    decoration: InputDecoration(
                      hintText: 'Search "${_searchHints[_searchHintIndex]}"',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _searchInput.isEmpty
                          ? null
                          : IconButton(onPressed: () => _onSearchChanged(''), icon: const Icon(Icons.close)),
                    ),
                  ),
                ),
                const SizedBox(width: 18),
                InkWell(
                  onTap: _openAccountPanel,
                  borderRadius: BorderRadius.circular(10),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Account', style: TextStyle(fontSize: 28 / 1.6, fontWeight: FontWeight.w600)),
                        SizedBox(width: 4),
                        Icon(Icons.keyboard_arrow_down_rounded, size: 22),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                FilledButton.icon(
                  onPressed: null,
                  icon: const Icon(Icons.shopping_cart_outlined, color: Colors.white),
                  label: const Text('Cart', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  style: FilledButton.styleFrom(
                    disabledBackgroundColor: const Color(0xFF16A34A),
                    disabledForegroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ],
            ),
    );
  }

  Future<void> _openAccountPanel() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        final bottomInset = MediaQuery.viewInsetsOf(sheetContext).bottom;
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(18, 6, 18, bottomInset + 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      height: 44,
                      width: 44,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE7F6F4),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.person_outline, color: AppColors.primary),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('My Account', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 21)),
                          SizedBox(height: 2),
                          Text('Quick access to profile and orders', style: TextStyle(color: AppColors.muted)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Divider(height: 1),
                const SizedBox(height: 8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.receipt_long_outlined),
                  title: const Text('My Orders'),
                  subtitle: const Text('Track, cancel, and manage your orders'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Use the Orders tab below to view your orders')),
                    );
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.location_on_outlined),
                  title: const Text('Saved Addresses'),
                  subtitle: const Text('Manage delivery addresses'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Address management is available during checkout')),
                    );
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.privacy_tip_outlined),
                  title: const Text('Account Privacy'),
                  subtitle: const Text('Security and privacy controls'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Privacy settings will be available soon')),
                    );
                  },
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Use logout from side menu')),
                      );
                    },
                    icon: const Icon(Icons.logout_rounded, color: AppColors.danger),
                    label: const Text('Log Out', style: TextStyle(color: AppColors.text, fontWeight: FontWeight.w700)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.text,
                      side: const BorderSide(color: Color(0xFFE2E8F0)),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  int _discountPercent(Map<String, dynamic> product) {
    final seed = '${product['_id'] ?? product['name'] ?? ''}'.hashCode.abs();
    final options = [0, 5, 7, 10, 12, 15, 17];
    return options[seed % options.length];
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!),
            const SizedBox(height: 12),
            ElevatedButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }

    final filtered = _visibleProducts;
    final width = MediaQuery.sizeOf(context).width;
    final showDashboardLanding =
        _searchQuery.trim().isEmpty && _selectedCategory == 'All' && _selectedSection == 'All Sections';
    final dashboardColumns =
        width >= 1700 ? 10 : width >= 1450 ? 9 : width >= 1260 ? 8 : width >= 1080 ? 7 : width >= 920 ? 6 : 4;
    final rawTileWidth = ((width - 32) - ((dashboardColumns - 1) * 10)) / dashboardColumns;
    final tileWidth = rawTileWidth.clamp(132.0, 178.0);
    final dailyGroceries = _productsByKeywords(
      ['milk', 'bread', 'egg', 'fruit', 'vegetable', 'atta', 'rice', 'dal', 'oil', 'masala'],
      limit: 24,
    );
    final dairyBreadEggs = _productsByKeywords(['dairy', 'bread', 'egg', 'milk'], limit: 24);
    final snacksMunchies = _productsByKeywords(['snack', 'chips', 'munchies', 'biscuit'], limit: 24);
    final drinksJuices = _productsByKeywords(['drink', 'juice', 'cola', 'water'], limit: 24);
    // Use one consistent dashboard flow across screen sizes so UI does not
    // unexpectedly switch when browser devtools/emulation changes viewport.
    final crossAxisCount = width >= 1400 ? 5 : width >= 1100 ? 4 : width >= 800 ? 3 : 2;

    return RefreshIndicator(
      onRefresh: _load,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: _buildCommerceHeaderBar(width),
          ),
          if (showDashboardLanding)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE7F6F4),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Text(
                            'Explore',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Text(
                          'Shop By Category',
                          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: AppColors.text),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () => setState(() {
                            _selectedSection = 'All Sections';
                            _selectedCategory = 'All';
                          }),
                          child: const Text('see all', style: TextStyle(fontWeight: FontWeight.w700)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 12,
                      children: [
                        for (final option in _dashboardOptions) _mobileDashboardOptionTile(option, tileWidth),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _mobileSectionRow(
                      title: 'Daily Groceries',
                      products: dailyGroceries,
                      onSeeAll: () => setState(() {
                        _searchInput = 'grocery';
                        _searchQuery = 'grocery';
                      }),
                    ),
                    const SizedBox(height: 14),
                    _mobileSectionRow(
                      title: 'Dairy, Bread & Eggs',
                      products: dairyBreadEggs,
                      onSeeAll: () => setState(() {
                        _searchInput = 'dairy';
                        _searchQuery = 'dairy';
                      }),
                    ),
                    const SizedBox(height: 14),
                    _mobileSectionRow(
                      title: 'Snacks & Munchies',
                      products: snacksMunchies,
                      onSeeAll: () => setState(() {
                        _searchInput = 'snack';
                        _searchQuery = 'snack';
                      }),
                    ),
                    const SizedBox(height: 14),
                    _mobileSectionRow(
                      title: 'Cold Drinks & Juices',
                      products: drinksJuices,
                      onSeeAll: () => setState(() {
                        _searchInput = 'drink';
                        _searchQuery = 'drink';
                      }),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            SliverToBoxAdapter(
              child: SizedBox(
                height: 98,
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
                  scrollDirection: Axis.horizontal,
                  itemCount: _sectionOrder.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (context, index) {
                    final section = _sectionOrder[index];
                    final selected = section == _selectedSection;
                    final colors = _sectionGradient(section);
                    final count = section == 'All Sections'
                        ? _categories.where((c) => c != 'All').length
                        : (_categorySections[section] ?? const <String>[]).length;
                    return InkWell(
                      onTap: () => setState(() {
                        _selectedSection = section;
                        _selectedCategory = 'All';
                      }),
                      borderRadius: BorderRadius.circular(20),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        width: 205,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          gradient: LinearGradient(
                            colors: selected
                                ? colors
                                : [colors.first.withValues(alpha: 0.10), colors.last.withValues(alpha: 0.08)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          border: Border.all(
                            color: selected ? Colors.transparent : const Color(0xFFD8E3E8),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: selected ? Colors.white.withValues(alpha: 0.2) : Colors.white,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                _sectionIcon(section),
                                color: selected ? Colors.white : AppColors.primary,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    section,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: selected ? Colors.white : AppColors.text,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '$count categories',
                                    style: TextStyle(
                                      color: selected ? Colors.white70 : AppColors.muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _selectedSection,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 138,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _categoriesForActiveSection.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 10),
                        itemBuilder: (context, index) {
                          final category = _categoriesForActiveSection[index];
                          return _buildCategoryTile(category);
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (_products.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No products found in database yet.'),
                  ),
                ),
              ),
            ),
          if (!showDashboardLanding && _products.isNotEmpty && filtered.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        const Icon(Icons.search_off, size: 36, color: AppColors.muted),
                        const SizedBox(height: 8),
                        const Text('No products matched your filters.'),
                        const SizedBox(height: 8),
                        OutlinedButton(
                          onPressed: () => setState(() {
                            _searchInput = '';
                            _searchQuery = '';
                            _selectedSection = 'All Sections';
                            _selectedCategory = 'All';
                          }),
                          child: const Text('Clear Filters'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (!showDashboardLanding && filtered.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              sliver: SliverGrid.builder(
                itemCount: filtered.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossAxisCount,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  mainAxisExtent: 268,
                ),
                itemBuilder: (context, index) {
                  final product = filtered[index] as Map<String, dynamic>;
                  final priceValue = num.tryParse('${product['price'] ?? 0}') ?? 0;
                  final stockValue = num.tryParse('${product['stock'] ?? 0}') ?? 0;
                  final inStock = stockValue > 0;
                  final imageUrl = '${product['image'] ?? ''}'.trim();
                  return InkWell(
                    onTap: () => _showProductDetails(product),
                    borderRadius: BorderRadius.circular(20),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              height: 88,
                              width: double.infinity,
                              decoration: BoxDecoration(
                                color: const Color(0xFFE7F6F4),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Stack(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(16),
                                    child: imageUrl.isNotEmpty
                                        ? Image.network(
                                            imageUrl,
                                            fit: BoxFit.cover,
                                            width: double.infinity,
                                            height: double.infinity,
                                            errorBuilder: (context, error, stackTrace) => const Center(
                                              child: Icon(
                                                Icons.inventory_2_outlined,
                                                size: 34,
                                                color: AppColors.primary,
                                              ),
                                            ),
                                          )
                                        : const Center(
                                            child: Icon(
                                              Icons.inventory_2_outlined,
                                              size: 34,
                                              color: AppColors.primary,
                                            ),
                                          ),
                                  ),
                                  Positioned(
                                    top: 8,
                                    right: 8,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFEF3C7),
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: const Text(
                                        'Deal',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF92400E),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '${product['name'] ?? ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: AppColors.text,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${product['category'] ?? 'General'}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: AppColors.muted, fontSize: 12),
                            ),
                            const Spacer(),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Rs ${priceValue.toStringAsFixed(0)}',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                ),
                                FilledButton(
                                  onPressed: inStock ? () => _addToCart('${product['_id']}') : null,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: AppColors.primary,
                                    foregroundColor: Colors.white,
                                    minimumSize: const Size(80, 38),
                                  ),
                                  child: const Text('Add'),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: inStock ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                inStock ? 'In stock: ${stockValue.toInt()}' : 'Out of stock',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: inStock ? const Color(0xFF166534) : AppColors.danger,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _HoverLift extends StatefulWidget {
  const _HoverLift({required this.child});

  final Widget child;

  @override
  State<_HoverLift> createState() => _HoverLiftState();
}

class _HoverLiftState extends State<_HoverLift> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: AnimatedScale(
        scale: _hovering ? 1.015 : 1,
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

class CartTab extends StatefulWidget {
  const CartTab({super.key, required this.api});

  final ApiClient api;

  @override
  State<CartTab> createState() => _CartTabState();
}

class _CartTabState extends State<CartTab> {
  bool _loading = true;
  String? _error;
  List<dynamic> _items = const [];
  List<dynamic> _addresses = const [];
  String? _selectedAddressId;
  String _selectedPaymentMethod = 'cod';
  static const List<Map<String, String>> _paymentOptions = [
    {
      'id': 'cod',
      'title': 'Cash on Delivery',
      'subtitle': 'Pay when your order arrives',
    },
    {
      'id': 'upi',
      'title': 'UPI',
      'subtitle': 'PhonePe, GPay, Paytm and others',
    },
    {
      'id': 'card',
      'title': 'Credit / Debit Card',
      'subtitle': 'Visa, Mastercard, RuPay',
    },
    {
      'id': 'netbanking',
      'title': 'Net Banking',
      'subtitle': 'Pay through your bank account',
    },
  ];

  double _cartTotal() {
    return _items.fold<double>(0, (sum, item) {
      final product = item['product'] as Map<String, dynamic>? ?? {};
      final price = num.tryParse('${product['price'] ?? 0}')?.toDouble() ?? 0;
      final qty = num.tryParse('${item['quantity'] ?? 0}')?.toDouble() ?? 0;
      return sum + (price * qty);
    });
  }

  String _paymentLabel(String id) {
    for (final option in _paymentOptions) {
      if (option['id'] == id) return option['title'] ?? id.toUpperCase();
    }
    return id.toUpperCase();
  }

  String _shortOrderId(dynamic raw) {
    final id = '${raw ?? ''}';
    if (id.isEmpty) return '-';
    return id.length > 8 ? id.substring(0, 8) : id;
  }

  Future<bool> _confirmOnlinePayment(double total) async {
    final upiController = TextEditingController();
    final cardController = TextEditingController();
    final expiryController = TextEditingController();
    final cvvController = TextEditingController();
    final bankController = TextEditingController();

    try {
      final paid = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (sheetContext) {
          final insets = MediaQuery.viewInsetsOf(sheetContext).bottom;
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, insets + 14),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Complete Payment',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_paymentLabel(_selectedPaymentMethod)} | Rs ${total.toStringAsFixed(2)}',
                      style: const TextStyle(color: AppColors.muted),
                    ),
                    const SizedBox(height: 12),
                    if (_selectedPaymentMethod == 'upi')
                      TextField(
                        controller: upiController,
                        decoration: const InputDecoration(
                          labelText: 'UPI ID',
                          hintText: 'name@upi',
                          prefixIcon: Icon(Icons.qr_code_2_rounded),
                        ),
                      ),
                    if (_selectedPaymentMethod == 'card') ...[
                      TextField(
                        controller: cardController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Card Number',
                          prefixIcon: Icon(Icons.credit_card_outlined),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: expiryController,
                              decoration: const InputDecoration(labelText: 'Expiry (MM/YY)'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: cvvController,
                              keyboardType: TextInputType.number,
                              obscureText: true,
                              decoration: const InputDecoration(labelText: 'CVV'),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (_selectedPaymentMethod == 'netbanking')
                      TextField(
                        controller: bankController,
                        decoration: const InputDecoration(
                          labelText: 'Bank Name',
                          prefixIcon: Icon(Icons.account_balance_outlined),
                        ),
                      ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(sheetContext, false),
                            child: const Text('Cancel'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () {
                              final upi = upiController.text.trim();
                              final card = cardController.text.trim();
                              final expiry = expiryController.text.trim();
                              final cvv = cvvController.text.trim();
                              final bank = bankController.text.trim();

                              String? error;
                              if (_selectedPaymentMethod == 'upi' && !upi.contains('@')) {
                                error = 'Enter a valid UPI ID';
                              } else if (_selectedPaymentMethod == 'card' &&
                                  (card.length < 12 || expiry.isEmpty || cvv.length < 3)) {
                                error = 'Enter valid card details';
                              } else if (_selectedPaymentMethod == 'netbanking' && bank.isEmpty) {
                                error = 'Enter bank name';
                              }

                              if (error != null) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(error)),
                                );
                                return;
                              }
                              Navigator.pop(sheetContext, true);
                            },
                            icon: const Icon(Icons.lock_outline),
                            label: Text('Pay Rs ${total.toStringAsFixed(0)}'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
      return paid == true;
    } finally {
      upiController.dispose();
      cardController.dispose();
      expiryController.dispose();
      cvvController.dispose();
      bankController.dispose();
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final cart = await widget.api.get('/api/cart');
      final addresses = await widget.api.get('/api/address');
      setState(() {
        _items = (cart['items'] ?? []) as List<dynamic>;
        _addresses = addresses as List<dynamic>;
        final ids = _addresses.map((e) => '${e['_id']}').toSet();
        if (_addresses.isEmpty) {
          _selectedAddressId = null;
        } else if (_selectedAddressId == null || !ids.contains('$_selectedAddressId')) {
          _selectedAddressId = '${_addresses.first['_id']}';
        }
      });
    } catch (e) {
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Future<void> _updateQuantity(String productId, int quantity) async {
    if (quantity < 1) return;
    await widget.api.put('/api/cart/update', {'productId': productId, 'quantity': quantity});
    _load();
  }

  Future<void> _remove(String productId) async {
    await widget.api.delete('/api/cart/remove/$productId');
    _load();
  }

  Future<void> _addAddress() async {
    final nameController = TextEditingController();
    final phoneController = TextEditingController();
    final lineController = TextEditingController();
    final landmarkController = TextEditingController();
    final cityController = TextEditingController();
    final stateController = TextEditingController();
    final pinController = TextEditingController();
    final latController = TextEditingController(text: '15.6235');
    final lngController = TextEditingController(text: '76.9048');
    try {
      final saved = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: AppColors.surface,
        builder: (sheetContext) {
          final keyboardInset = MediaQuery.of(sheetContext).viewInsets.bottom;
          final safeBottomPadding = keyboardInset.isFinite
              ? (keyboardInset < 0 ? 14.0 : keyboardInset + 14.0)
              : 14.0;
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                8,
                16,
                safeBottomPadding,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        gradient: const LinearGradient(
                          colors: [Color(0xFF0F766E), Color(0xFF22C55E)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                      child: const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Add Delivery Address',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Save a complete address for smooth checkout and precise tracking.',
                            style: TextStyle(color: Colors.white70),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text('Contact Details', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.text)),
                    const SizedBox(height: 8),
                    TextField(
                      controller: nameController,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Full Name',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: phoneController,
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Phone Number',
                        prefixIcon: Icon(Icons.call_outlined),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text('Address Details', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.text)),
                    const SizedBox(height: 8),
                    TextField(
                      controller: lineController,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'House / Street / Area',
                        prefixIcon: Icon(Icons.home_outlined),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: landmarkController,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Landmark (Optional)',
                        prefixIcon: Icon(Icons.place_outlined),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: cityController,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(labelText: 'City'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: stateController,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(labelText: 'State'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: pinController,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Pincode',
                        prefixIcon: Icon(Icons.pin_drop_outlined),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text('Location Coordinates', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.text)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: latController,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                            decoration: const InputDecoration(labelText: 'Latitude'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: lngController,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                            decoration: const InputDecoration(labelText: 'Longitude'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(sheetContext, false),
                            child: const Text('Cancel'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () => Navigator.pop(sheetContext, true),
                            icon: const Icon(Icons.check_circle_outline),
                            label: const Text('Save Address'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );

      if (saved != true) return;

      final name = nameController.text.trim();
      final phone = phoneController.text.trim();
      final addressLine = lineController.text.trim();
      final city = cityController.text.trim();
      final state = stateController.text.trim();
      final pincode = pinController.text.trim();
      final landmark = landmarkController.text.trim();
      final lat = double.tryParse(latController.text.trim());
      final lng = double.tryParse(lngController.text.trim());

      if (name.isEmpty || phone.isEmpty || addressLine.isEmpty || city.isEmpty || state.isEmpty || pincode.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please fill all required address fields')),
        );
        return;
      }
      if (lat == null || lng == null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please enter valid latitude and longitude')),
        );
        return;
      }

      try {
        await widget.api.post('/api/address/add', {
          'name': name,
          'phone': phone,
          'addressLine': addressLine,
          'city': city,
          'state': state,
          'pincode': pincode,
          'landmark': landmark,
          'location': {
            'lat': lat,
            'lng': lng,
          },
        });

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Address saved successfully')),
          );
        }
        _load();
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', 'Address save failed: '))),
        );
      }
    } finally {
      nameController.dispose();
      phoneController.dispose();
      lineController.dispose();
      landmarkController.dispose();
      cityController.dispose();
      stateController.dispose();
      pinController.dispose();
      latController.dispose();
      lngController.dispose();
    }
  }

  Future<void> _placeOrder() async {
    if (_selectedAddressId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add and select an address first')),
      );
      return;
    }
    if (_items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Your cart is empty')),
      );
      return;
    }
    final total = _cartTotal();
    if (_selectedPaymentMethod != 'cod') {
      final paid = await _confirmOnlinePayment(total);
      if (!paid) return;
    }
    try {
      final response = await widget.api.post('/api/order/create', {
        'addressId': _selectedAddressId,
        'paymentMethod': _selectedPaymentMethod,
      });
      var orderId = '-';
      if (response is Map<String, dynamic>) {
        final order = response['order'];
        if (order is Map<String, dynamic> && order['_id'] != null) {
          orderId = '${order['_id']}';
        } else if (response['_id'] != null) {
          orderId = '${response['_id']}';
        } else if (response['orderId'] != null) {
          orderId = '${response['orderId']}';
        }
      }
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => _OrderSuccessPage(
            orderId: _shortOrderId(orderId),
            amount: total,
            paymentMethod: _paymentLabel(_selectedPaymentMethod),
          ),
        ),
      );
      if (!mounted) return;
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', 'Order failed: '))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!),
            const SizedBox(height: 12),
            ElevatedButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }

    final total = _cartTotal();

    final availableAddressIds = _addresses.map((address) => '${address['_id']}').toSet();
    final selectedAddressValue =
        (_selectedAddressId != null && availableAddressIds.contains(_selectedAddressId))
            ? _selectedAddressId
            : (_addresses.isNotEmpty ? '${_addresses.first['_id']}' : null);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              gradient: const LinearGradient(
                colors: [Color(0xFF0F766E), Color(0xFF22C55E)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.shopping_cart_checkout, color: Colors.white),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Checkout Zone',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Review items, select address, and place your order.',
                        style: TextStyle(color: Colors.white70),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (_items.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  children: [
                    Container(
                      height: 64,
                      width: 64,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE7F6F4),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(Icons.remove_shopping_cart_outlined, color: AppColors.primary, size: 30),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Your cart is empty',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.text),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Add products from the discover tab to continue.',
                      style: TextStyle(color: AppColors.muted),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          for (final item in _items)
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Container(
                      height: 50,
                      width: 50,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE7F6F4),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.inventory_2_outlined, color: AppColors.primary),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            (item['product']?['name'] ?? 'Item').toString(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                              color: AppColors.text,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Rs ${item['product']?['price'] ?? 0}',
                            style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            onPressed: () => _updateQuantity(item['product']['_id'], item['quantity'] - 1),
                            icon: const Icon(Icons.remove, color: AppColors.primary),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                            visualDensity: VisualDensity.compact,
                          ),
                          Text('${item['quantity']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                          IconButton(
                            onPressed: () => _updateQuantity(item['product']['_id'], item['quantity'] + 1),
                            icon: const Icon(Icons.add, color: AppColors.primary),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => _remove(item['product']['_id']),
                      icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                      tooltip: 'Remove',
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 12),
          const Text(
            'Delivery Address',
            style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.text, fontSize: 17),
          ),
          const SizedBox(height: 8),
          if (_addresses.isEmpty)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Text('No address found', style: TextStyle(color: AppColors.muted)),
            ),
          if (_addresses.isNotEmpty)
            DropdownButtonFormField<String>(
              initialValue: selectedAddressValue,
              items: _addresses
                  .map(
                    (address) => DropdownMenuItem<String>(
                      value: '${address['_id']}',
                      child: Text('${address['name']} - ${address['city']}'),
                    ),
                  )
                  .toList(),
              onChanged: (value) => setState(() {
                _selectedAddressId = value;
              }),
              decoration: const InputDecoration(border: OutlineInputBorder()),
            ),
          if (_items.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text(
              'Payment Method',
              style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.text, fontSize: 17),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                children: _paymentOptions.map((option) {
                  final id = option['id']!;
                  final selected = _selectedPaymentMethod == id;
                  IconData icon;
                  switch (id) {
                    case 'upi':
                      icon = Icons.qr_code_2_rounded;
                      break;
                    case 'card':
                      icon = Icons.credit_card_outlined;
                      break;
                    case 'netbanking':
                      icon = Icons.account_balance_outlined;
                      break;
                    default:
                      icon = Icons.payments_outlined;
                  }
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      color: selected ? const Color(0xFFE7F6F4) : const Color(0xFFF8FAFC),
                      border: Border.all(
                        color: selected ? AppColors.primary : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: ListTile(
                      onTap: () => setState(() => _selectedPaymentMethod = id),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                      leading: Icon(icon, color: selected ? AppColors.primary : AppColors.muted),
                      title: Text(
                        option['title']!,
                        style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.text),
                      ),
                      subtitle: Text(
                        option['subtitle']!,
                        style: const TextStyle(color: AppColors.muted, fontSize: 12),
                      ),
                      trailing: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        height: 24,
                        width: 24,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: selected ? AppColors.primary : Colors.transparent,
                          border: Border.all(
                            color: selected ? AppColors.primary : const Color(0xFFCBD5E1),
                            width: 1.5,
                          ),
                        ),
                        child: selected
                            ? const Icon(Icons.check, size: 14, color: Colors.white)
                            : null,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              FilledButton.tonalIcon(
                onPressed: _addAddress,
                icon: const Icon(Icons.add_location_alt),
                label: const Text('Add Address'),
              ),
              const Spacer(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text('Total', style: TextStyle(color: AppColors.muted)),
                  Text(
                    'Rs ${total.toStringAsFixed(2)}',
                    style: const TextStyle(
                      color: AppColors.text,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _items.isEmpty ? null : _placeOrder,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              icon: const Icon(Icons.check_circle_outline),
              label: const Text('Place Order'),
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderSuccessPage extends StatelessWidget {
  const _OrderSuccessPage({
    required this.orderId,
    required this.amount,
    required this.paymentMethod,
  });

  final String orderId;
  final double amount;
  final String paymentMethod;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFFECFDF5), Color(0xFFF8FAFC)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
            child: Column(
              children: [
                const Spacer(),
                Container(
                  height: 92,
                  width: 92,
                  decoration: BoxDecoration(
                    color: const Color(0xFFD1FAE5),
                    borderRadius: BorderRadius.circular(46),
                  ),
                  child: const Icon(Icons.check_circle, color: Color(0xFF059669), size: 56),
                ),
                const SizedBox(height: 18),
                const Text(
                  'Payment Successful',
                  style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: AppColors.text),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Your order has been placed successfully.',
                  style: TextStyle(color: AppColors.muted, fontSize: 16),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    children: [
                      _successRow('Order ID', '#$orderId'),
                      const SizedBox(height: 8),
                      _successRow('Amount', 'Rs ${amount.toStringAsFixed(2)}'),
                      const SizedBox(height: 8),
                      _successRow('Payment', paymentMethod),
                    ],
                  ),
                ),
                const Spacer(),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => Navigator.pop(context),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: const Icon(Icons.shopping_bag_outlined),
                    label: const Text('Continue Shopping'),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      final messenger = ScaffoldMessenger.of(context);
                      Navigator.pop(context);
                      messenger.showSnackBar(
                        const SnackBar(content: Text('Open Orders tab to track this order.')),
                      );
                    },
                    icon: const Icon(Icons.local_shipping_outlined),
                    label: const Text('Track In Orders'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _successRow(String label, String value) {
    return Row(
      children: [
        Text(label, style: const TextStyle(color: AppColors.muted)),
        const Spacer(),
        Text(
          value,
          style: const TextStyle(color: AppColors.text, fontWeight: FontWeight.w800),
        ),
      ],
    );
  }
}

class OrdersTab extends StatefulWidget {
  const OrdersTab({super.key, required this.api});

  final ApiClient api;

  @override
  State<OrdersTab> createState() => _OrdersTabState();
}

class _OrdersTabState extends State<OrdersTab> {
  bool _loading = true;
  String? _error;
  List<dynamic> _orders = const [];

  Color _statusColor(String status) {
    final value = status.toLowerCase();
    if (value.contains('delivered')) return const Color(0xFF166534);
    if (value.contains('cancel')) return AppColors.danger;
    if (value.contains('ship') || value.contains('out')) return const Color(0xFF1D4ED8);
    return const Color(0xFF92400E);
  }

  int _statusStepIndex(String status) {
    final value = status.toLowerCase();
    if (value.contains('cancel')) return -1;
    if (value.contains('delivered')) return 4;
    if (value.contains('on-the-way') || value.contains('out')) return 3;
    if (value.contains('ship')) return 2;
    if (value.contains('pack') || value.contains('pick')) return 1;
    return 0;
  }

  String _dateLabel(dynamic value) {
    final parsed = DateTime.tryParse('${value ?? ''}');
    if (parsed == null) return '-';
    final d = parsed.day.toString().padLeft(2, '0');
    final m = parsed.month.toString().padLeft(2, '0');
    return '$d/$m/${parsed.year}';
  }

  int _itemCount(Map<String, dynamic> order) {
    final items = (order['items'] as List<dynamic>?) ?? const [];
    var count = 0;
    for (final raw in items) {
      final item = raw as Map<String, dynamic>;
      count += int.tryParse('${item['quantity'] ?? 1}') ?? 1;
    }
    return count;
  }

  String _shortOrderId(dynamic raw) {
    final id = '${raw ?? ''}';
    return id.length > 8 ? id.substring(0, 8) : id;
  }

  double? _asCoordinate(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse('${value ?? ''}');
  }

  String _staticMapUrl(double lat, double lng) {
    final latText = lat.toStringAsFixed(6);
    final lngText = lng.toStringAsFixed(6);
    return 'https://staticmap.openstreetmap.de/staticmap.php?center=$latText,$lngText&zoom=15&size=800x260&markers=$latText,$lngText,red-pushpin';
  }

  double _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse('${value ?? ''}') ?? 0;
  }

  Future<void> _showOrderItems(Map<String, dynamic> order) async {
    final items = (order['items'] as List<dynamic>?) ?? const [];
    final orderId = _shortOrderId(order['_id']);

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) {
        final total = _toDouble(order['totalAmount']);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Order Items #$orderId',
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.text),
                ),
                const SizedBox(height: 10),
                if (items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('No items found for this order.', style: TextStyle(color: AppColors.muted)),
                  ),
                if (items.isNotEmpty)
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.of(context).size.height * 0.52,
                    ),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: items.length,
                      separatorBuilder: (_, index) => const Divider(height: 12),
                      itemBuilder: (context, index) {
                        final item = items[index] as Map<String, dynamic>;
                        final product = item['product'] as Map<String, dynamic>?;
                        final name = '${item['name'] ?? product?['name'] ?? 'Item'}';
                        final qty = _toDouble(item['quantity']);
                        final unitPrice = _toDouble(item['price']) > 0
                            ? _toDouble(item['price'])
                            : _toDouble(product?['price']);
                        final lineTotal = qty * unitPrice;
                        return Row(
                          children: [
                            Expanded(
                              child: Text(
                                '$name x${qty.toStringAsFixed(qty % 1 == 0 ? 0 : 1)}',
                                style: const TextStyle(color: AppColors.text, fontWeight: FontWeight.w600),
                              ),
                            ),
                            Text(
                              'Rs ${lineTotal.toStringAsFixed(0)}',
                              style: const TextStyle(color: AppColors.text, fontWeight: FontWeight.w800),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Text('Total', style: TextStyle(color: AppColors.text, fontWeight: FontWeight.w800)),
                    const Spacer(),
                    Text(
                      'Rs ${total.toStringAsFixed(0)}',
                      style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w900, fontSize: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.check_circle_outline),
                    label: const Text('Done'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final orders = await widget.api.get('/api/order/my');
      setState(() {
        _orders = orders as List<dynamic>;
      });
    } catch (e) {
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!),
            const SizedBox(height: 12),
            ElevatedButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }

    final activeCount = _orders.where((raw) {
      final order = raw as Map<String, dynamic>;
      final status = '${order['orderStatus'] ?? ''}'.toLowerCase();
      return status != 'delivered' && status != 'cancelled';
    }).length;
    final deliveredCount = _orders.where((raw) {
      final order = raw as Map<String, dynamic>;
      return '${order['orderStatus'] ?? ''}'.toLowerCase() == 'delivered';
    }).length;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              gradient: const LinearGradient(
                colors: [Color(0xFF0F766E), Color(0xFF22C55E)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x220F172A),
                  blurRadius: 12,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Order Journey',
                  style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Track every order with real-time delivery progress.',
                  style: TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _MetricChip(
                      icon: Icons.shopping_bag_outlined,
                      label: '${_orders.length} total',
                      color: Colors.white,
                    ),
                    _MetricChip(
                      icon: Icons.local_shipping_outlined,
                      label: '$activeCount active',
                      color: Colors.white,
                    ),
                    _MetricChip(
                      icon: Icons.check_circle_outline,
                      label: '$deliveredCount delivered',
                      color: Colors.white,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (_orders.isEmpty)
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Container(
                      width: 62,
                      height: 62,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE7F6F4),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(Icons.inventory_2_outlined, color: AppColors.primary),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'No orders yet',
                      style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.text, fontSize: 18),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Your placed orders will appear here with live status.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.muted),
                    ),
                  ],
                ),
              ),
            ),
          ..._orders.map((raw) {
            final order = raw as Map<String, dynamic>;
            final location = order['trackingLocation'] as Map<String, dynamic>?;
            final assignedRaw = order['assignedDeliveryBoy'];
            final assigned = assignedRaw is Map<String, dynamic> ? assignedRaw : null;
            final address = order['address'] as Map<String, dynamic>?;
            final status = '${order['orderStatus'] ?? 'Pending'}';
            final statusColor = _statusColor(status);
            final statusStep = _statusStepIndex(status);
            final orderId = '${order['_id'] ?? ''}';
            final shortOrderId = orderId.length > 8 ? orderId.substring(0, 8) : orderId;
            final payment = '${order['paymentStatus'] ?? 'Unpaid'}';
            final paymentColor = payment.toLowerCase() == 'paid' ? const Color(0xFF166534) : const Color(0xFF92400E);
            final city = '${address?['city'] ?? ''}'.trim();
            final pincode = '${address?['pincode'] ?? ''}'.trim();
            final placeLabel = [city, pincode].where((e) => e.isNotEmpty).join(' • ');
            final deliveryName = assigned != null
                ? '${assigned['name'] ?? 'Delivery Partner'}'
                : (assignedRaw is String && assignedRaw.trim().isNotEmpty ? 'Assigned (#${_shortOrderId(assignedRaw)})' : 'Pending assignment');
            final itemCount = _itemCount(order);
            final lat = _asCoordinate(location?['lat']);
            final lng = _asCoordinate(location?['lng']);

            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFE2E8F0)),
                boxShadow: const [
                  BoxShadow(color: Color(0x110F172A), blurRadius: 10, offset: Offset(0, 4)),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Order #$shortOrderId',
                          style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.text, fontSize: 20),
                        ),
                      ),
                      Text(
                        _dateLabel(order['createdAt']),
                        style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _MetricChip(icon: Icons.flag_outlined, label: status, color: statusColor),
                      _MetricChip(icon: Icons.account_balance_wallet_outlined, label: payment, color: paymentColor),
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => _showOrderItems(order),
                        child: _MetricChip(
                          icon: Icons.inventory_2_outlined,
                          label: '$itemCount items',
                          color: AppColors.text,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      children: [
                        for (var i = 0; i < 5; i++) ...[
                          Icon(
                            i <= statusStep ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                            size: 14,
                            color: i <= statusStep ? AppColors.primary : const Color(0xFF94A3B8),
                          ),
                          if (i != 4)
                            Expanded(
                              child: Divider(
                                thickness: 1.2,
                                color: i < statusStep ? AppColors.primary.withValues(alpha: 0.5) : const Color(0xFFCBD5E1),
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Icon(Icons.local_shipping_outlined, size: 16, color: AppColors.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Delivery Partner: $deliveryName',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: AppColors.text, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                  if (placeLabel.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        children: [
                          const Icon(Icons.location_on_outlined, size: 16, color: AppColors.muted),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              placeLabel,
                              style: const TextStyle(color: AppColors.muted),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Text(
                        'Amount: Rs ${order['totalAmount'] ?? 0}',
                        style: const TextStyle(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w800,
                          fontSize: 18,
                        ),
                      ),
                      const Spacer(),
                      if (lat != null && lng != null)
                        Text(
                          'Live $lat, $lng',
                          style: const TextStyle(color: AppColors.muted, fontSize: 12),
                        ),
                    ],
                  ),
                  if (lat != null && lng != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Stack(
                          children: [
                            AspectRatio(
                              aspectRatio: 2.2,
                              child: Image.network(
                                _staticMapUrl(lat, lng),
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) => Container(
                                  color: const Color(0xFFF1F5F9),
                                  alignment: Alignment.center,
                                  child: const Text(
                                    'Map preview unavailable',
                                    style: TextStyle(color: AppColors.muted),
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              left: 10,
                              top: 10,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.62),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: const Row(
                                  children: [
                                    Icon(Icons.location_on, color: Colors.white, size: 13),
                                    SizedBox(width: 4),
                                    Text(
                                      'Live delivery map',
                                      style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}
