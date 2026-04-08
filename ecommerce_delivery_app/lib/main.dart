import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

const String _apiBaseUrlFromEnv = String.fromEnvironment('API_BASE_URL', defaultValue: '');

String get apiBaseUrl {
  if (_apiBaseUrlFromEnv.isNotEmpty) return _apiBaseUrlFromEnv;
  if (kIsWeb) return '${Uri.base.scheme}//${Uri.base.host}:5000';
  if (defaultTargetPlatform == TargetPlatform.android) return 'http://10.0.2.2:5000';
  return 'http://localhost:5000';
}

void main() {
  runApp(const DeliveryApp());
}

class DeliveryApp extends StatelessWidget {
  const DeliveryApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'ApnaCart Delivery',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0F766E)),
      ),
      home: const DeliveryHomePage(),
    );
  }
}

class DeliveryHomePage extends StatefulWidget {
  const DeliveryHomePage({super.key});

  @override
  State<DeliveryHomePage> createState() => _DeliveryHomePageState();
}

class _DeliveryHomePageState extends State<DeliveryHomePage> {
  final _registerName = TextEditingController();
  final _registerPhone = TextEditingController();
  final _registerEmail = TextEditingController();
  final _registerPassword = TextEditingController();
  final _loginEmail = TextEditingController();
  final _loginPassword = TextEditingController();

  final _latController = TextEditingController();
  final _lngController = TextEditingController();

  String? _token;
  Map<String, dynamic>? _deliveryProfile;
  String _message = '';
  bool _busy = false;
  List<dynamic> _orders = [];

  @override
  void dispose() {
    _registerName.dispose();
    _registerPhone.dispose();
    _registerEmail.dispose();
    _registerPassword.dispose();
    _loginEmail.dispose();
    _loginPassword.dispose();
    _latController.dispose();
    _lngController.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _jsonOrMessage(http.Response response) async {
    if (response.body.isEmpty) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) return decoded;
      return <String, dynamic>{'data': decoded};
    } catch (_) {
      return <String, dynamic>{'msg': response.body};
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

  Future<void> _register() async {
    if (_registerName.text.isEmpty ||
        _registerPhone.text.isEmpty ||
        _registerEmail.text.isEmpty ||
        _registerPassword.text.isEmpty) {
      setState(() => _message = 'Fill all register fields.');
      return;
    }
    setState(() => _busy = true);
    try {
      final registerUrl = '$apiBaseUrl/api/delivery/register';
      final response = await _postWithFallback(
        primaryUrl: registerUrl,
        fallbackUrls: ['$apiBaseUrl/delivery/register'],
        payload: {
          'name': _registerName.text.trim(),
          'phone': _registerPhone.text.trim(),
          'email': _registerEmail.text.trim(),
          'password': _registerPassword.text,
        },
      );
      final data = await _jsonOrMessage(response);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        setState(() => _message = data['msg']?.toString() ?? 'Delivery registration successful.');
      } else {
        setState(() => _message = data['msg']?.toString() ?? 'Register failed (${response.statusCode}) at $registerUrl');
      }
    } catch (e) {
      setState(() => _message = 'Register failed: $e');
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _login() async {
    if (_loginEmail.text.isEmpty || _loginPassword.text.isEmpty) {
      setState(() => _message = 'Enter email and password.');
      return;
    }
    setState(() => _busy = true);
    try {
      final loginUrl = '$apiBaseUrl/api/delivery/login';
      final response = await _postWithFallback(
        primaryUrl: loginUrl,
        fallbackUrls: ['$apiBaseUrl/delivery/login'],
        payload: {
          'email': _loginEmail.text.trim(),
          'password': _loginPassword.text,
        },
      );
      final data = await _jsonOrMessage(response);
      if (response.statusCode >= 200 && response.statusCode < 300 && data['token'] != null) {
        setState(() {
          _token = data['token'] as String?;
          final profile = (data['deliveryBoy'] ?? data['user']);
          _deliveryProfile = profile is Map<String, dynamic> ? profile : null;
          _message = data['msg']?.toString() ?? 'Login successful';
        });
        await _fetchOrders();
      } else {
        setState(() => _message = data['msg']?.toString() ?? 'Login failed (${response.statusCode}) at $loginUrl');
      }
    } catch (e) {
      setState(() => _message = 'Login failed: $e');
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _fetchOrders() async {
    if (_token == null) return;
    setState(() => _busy = true);
    try {
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/delivery/orders'),
        headers: {'Authorization': _token!},
      );
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body);
        setState(() {
          _orders = decoded is List ? decoded : [];
          if (_deliveryProfile == null && _orders.isNotEmpty) {
            final first = _orders.first;
            if (first is Map<String, dynamic>) {
              final assigned = first['assignedDeliveryBoy'];
              if (assigned is Map<String, dynamic>) {
                _deliveryProfile = assigned;
              }
            }
          }
          _message = 'Loaded ${_orders.length} assigned orders.';
        });
      } else {
        final data = await _jsonOrMessage(response);
        setState(() => _message = data['msg']?.toString() ?? 'Failed to load orders');
      }
    } catch (e) {
      setState(() => _message = 'Load orders failed: $e');
    } finally {
      setState(() => _busy = false);
    }
  }

  bool _isActiveStatus(String status) {
    final normalized = status.toLowerCase();
    return normalized != 'delivered' && normalized != 'cancelled';
  }

  String _shortOrderId(dynamic raw) {
    final id = '${raw ?? ''}';
    return id.length > 8 ? id.substring(0, 8) : id;
  }

  Future<void> _updateOrderStatus(String orderId, String action) async {
    if (_token == null) return;
    setState(() => _busy = true);
    try {
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/delivery/$action/$orderId'),
        headers: {
          'Authorization': _token!,
          'Content-Type': 'application/json',
        },
      );
      final data = await _jsonOrMessage(response);
      setState(() => _message = data['msg']?.toString() ?? 'Order updated.');
      await _fetchOrders();
    } catch (e) {
      setState(() => _message = 'Order update failed: $e');
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _updateLocation(String orderId) async {
    if (_token == null) return;
    final lat = double.tryParse(_latController.text.trim());
    final lng = double.tryParse(_lngController.text.trim());
    if (lat == null || lng == null) {
      setState(() => _message = 'Enter valid latitude and longitude.');
      return;
    }

    setState(() => _busy = true);
    try {
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/delivery/location/$orderId'),
        headers: {
          'Authorization': _token!,
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'lat': lat, 'lng': lng}),
      );
      final data = await _jsonOrMessage(response);
      setState(() => _message = data['msg']?.toString() ?? 'Location updated.');
    } catch (e) {
      setState(() => _message = 'Location update failed: $e');
    } finally {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeOrders = _orders.where((raw) {
      final order = raw as Map<String, dynamic>;
      final status = '${order['orderStatus'] ?? ''}';
      return _isActiveStatus(status);
    }).toList();
    final historyOrders = _orders.where((raw) {
      final order = raw as Map<String, dynamic>;
      final status = '${order['orderStatus'] ?? ''}';
      return !_isActiveStatus(status);
    }).toList();
    final shippedCount = activeOrders.where((raw) {
      final order = raw as Map<String, dynamic>;
      return '${order['orderStatus'] ?? ''}'.toLowerCase() == 'shipped';
    }).length;
    final onWayCount = activeOrders.where((raw) {
      final order = raw as Map<String, dynamic>;
      return '${order['orderStatus'] ?? ''}'.toLowerCase() == 'on-the-way';
    }).length;
    final deliveredCount = _orders.where((raw) {
      final order = raw as Map<String, dynamic>;
      return '${order['orderStatus'] ?? ''}'.toLowerCase() == 'delivered';
    }).length;
    final partnerName = (_deliveryProfile?['name'] ?? _loginEmail.text.trim()).toString();
    final partnerEmail = (_deliveryProfile?['email'] ?? _loginEmail.text.trim()).toString();
    final partnerPhone = (_deliveryProfile?['phone'] ?? '-').toString();

    return Scaffold(
      appBar: AppBar(
        title: const Text('ApnaCart Delivery'),
        actions: [
          IconButton(
            onPressed: _token == null || _busy ? null : _fetchOrders,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Backend: $apiBaseUrl', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 12),
          if (_message.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFE6F4EA),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(_message),
            ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Register Delivery Boy'),
                  const SizedBox(height: 8),
                  TextField(controller: _registerName, decoration: const InputDecoration(labelText: 'Name')),
                  TextField(controller: _registerPhone, decoration: const InputDecoration(labelText: 'Phone')),
                  TextField(controller: _registerEmail, decoration: const InputDecoration(labelText: 'Email')),
                  TextField(
                    controller: _registerPassword,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Password'),
                  ),
                  const SizedBox(height: 8),
                  ElevatedButton(
                    onPressed: _busy ? null : _register,
                    child: const Text('Register'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Login'),
                  const SizedBox(height: 8),
                  TextField(controller: _loginEmail, decoration: const InputDecoration(labelText: 'Email')),
                  TextField(
                    controller: _loginPassword,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Password'),
                  ),
                  const SizedBox(height: 8),
                  ElevatedButton(
                    onPressed: _busy ? null : _login,
                    child: const Text('Login and Load Orders'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (_token != null) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF0F766E), Color(0xFF16A34A)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Row(
                children: [
                  Icon(Icons.assignment_ind_outlined, color: Colors.white),
                  SizedBox(width: 8),
                  Text(
                    'My Workboard',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 18),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$partnerName | $partnerEmail',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 2),
                  Text('Phone: $partnerPhone', style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _statChip('Active ${activeOrders.length}', const Color(0xFF0F766E)),
                      _statChip('Shipped $shippedCount', const Color(0xFF1D4ED8)),
                      _statChip('On way $onWayCount', const Color(0xFFEA580C)),
                      _statChip('Delivered $deliveredCount', const Color(0xFF166534)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Text('Assigned Orders', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            if (activeOrders.isEmpty) const Text('No active assigned orders.'),
            ...activeOrders.map((order) {
              final id = order['_id']?.toString() ?? '';
              final status = order['orderStatus']?.toString() ?? 'unknown';
              final amount = order['totalAmount']?.toString() ?? '-';
              final items = order['items'] as List<dynamic>? ?? [];
              final user = order['user'] as Map<String, dynamic>?;
              final customer = user?['name']?.toString() ?? 'Customer';
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Order #${_shortOrderId(id)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text('Customer: $customer'),
                      Text('Status: $status'),
                      Text('Amount: $amount'),
                      Text('Items: ${items.length}'),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton(
                            onPressed: _busy ? null : () => _updateOrderStatus(id, 'picked'),
                            child: const Text('Picked'),
                          ),
                          OutlinedButton(
                            onPressed: _busy ? null : () => _updateOrderStatus(id, 'onway'),
                            child: const Text('On The Way'),
                          ),
                          OutlinedButton(
                            onPressed: _busy ? null : () => _updateOrderStatus(id, 'delivered'),
                            child: const Text('Delivered'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _latController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                        decoration: const InputDecoration(labelText: 'Latitude'),
                      ),
                      TextField(
                        controller: _lngController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                        decoration: const InputDecoration(labelText: 'Longitude'),
                      ),
                      const SizedBox(height: 8),
                      ElevatedButton(
                        onPressed: _busy ? null : () => _updateLocation(id),
                        child: const Text('Update Live Location'),
                      ),
                    ],
                  ),
                ),
              );
            }),
            const SizedBox(height: 12),
            const Text('Order History', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            if (historyOrders.isEmpty)
              const Text('No completed/cancelled orders yet.')
            else
              ...historyOrders.map((order) {
                final id = order['_id']?.toString() ?? '';
                final status = order['orderStatus']?.toString() ?? 'unknown';
                final amount = order['totalAmount']?.toString() ?? '-';
                final items = order['items'] as List<dynamic>? ?? [];
                final user = order['user'] as Map<String, dynamic>?;
                final customer = user?['name']?.toString() ?? 'Customer';
                final color = status.toLowerCase() == 'delivered' ? const Color(0xFF166534) : const Color(0xFF92400E);
                return Card(
                  color: const Color(0xFFF8FAFC),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          height: 36,
                          width: 36,
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(Icons.history, size: 18, color: color),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Order #${_shortOrderId(id)}',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 2),
                              Text('Customer: $customer', style: const TextStyle(color: Color(0xFF475569))),
                              Text('Amount: Rs $amount | Items: ${items.length}', style: const TextStyle(color: Color(0xFF475569))),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            status,
                            style: TextStyle(color: color, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _statChip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }
}
