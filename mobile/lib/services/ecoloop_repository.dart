import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'api_client.dart';

class EcoLoopRepository {
  EcoLoopRepository({required this.api, this.supabase});
  final ApiClient api;
  final SupabaseClient? supabase;
  String? get _token => supabase?.auth.currentSession?.accessToken;
  bool get isRemote => supabase != null;

  Future<void> _ensureSupabaseBackend() async {
    if (!isRemote) return;
    final health = await api.get('/health', token: _token);
    if (health['database'] != 'supabase') {
      throw const ApiException(
        'FastAPI is using SQLite. Configure its SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY to keep mobile records and climate analytics on the same database.',
      );
    }
  }

  double _num(Object? value) =>
      value is num ? value.toDouble() : double.tryParse('$value') ?? 0;

  String _mimeType(String filename) {
    final lower = filename.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    return 'image/jpeg';
  }

  Future<Map<String, dynamic>> classifyWasteImage({
    required Uint8List image,
    required String filename,
  }) => api.classify(bytes: image, filename: filename, token: _token);

  Future<Map<String, dynamic>> dashboard() async {
    if (supabase == null) return api.get('/api/dashboard');
    await _ensureSupabaseBackend();
    final waste = await supabase!.from('waste_records').select();
    final rescue = await supabase!.from('food_rescue_records').select();
    final organic = waste.where((r) => r['category'] == 'Organic');
    final diverted = waste.fold<double>(0, (s, r) => s + _num(r['weight_kg']));
    final rescued = rescue.fold<double>(0, (s, r) => s + _num(r['weight_kg']));
    final carbon =
        waste.fold<double>(0, (s, r) => s + _num(r['co2e_avoided_kg'])) +
        rescue.fold<double>(0, (s, r) => s + _num(r['co2e_avoided_kg']));
    final all = <Map<String, dynamic>>[
      ...waste.map((r) => {...r, 'kind': 'waste'}),
      ...rescue.map((r) => {...r, 'category': 'Food rescue', 'kind': 'rescue'}),
    ]..sort((a, b) => '${b['created_at']}'.compareTo('${a['created_at']}'));
    final months = <String, Map<String, dynamic>>{};
    for (final row in all) {
      final month = '${row['created_at']}'.substring(0, 7);
      final item = months.putIfAbsent(
        month,
        () => {
          'month': month,
          'diverted_kg': 0.0,
          'co2e_avoided_kg': 0.0,
          'contributions': 0,
        },
      );
      item['diverted_kg'] = _num(item['diverted_kg']) + _num(row['weight_kg']);
      item['co2e_avoided_kg'] =
          _num(item['co2e_avoided_kg']) + _num(row['co2e_avoided_kg']);
      item['contributions'] = (item['contributions'] as int) + 1;
    }
    final monthly = months.values.toList()
      ..sort((a, b) => '${a['month']}'.compareTo('${b['month']}'));
    return {
      'organic_diverted_kg': organic.fold<double>(
        0,
        (s, r) => s + _num(r['weight_kg']),
      ),
      'total_diverted_kg': diverted,
      'food_rescued_kg': rescued,
      'co2e_avoided_kg': carbon,
      'contributions': all.length,
      'monthly': monthly,
      'recent': waste.take(5).toList(),
      'rescue_recent': rescue.take(2).toList(),
      'mode': 'Private Supabase records + FastAPI analytics',
    };
  }

  Future<Map<String, dynamic>> analytics() async {
    if (supabase == null) return api.get('/api/analytics');
    final d = await dashboard();
    final rows = await supabase!
        .from('waste_records')
        .select('category,weight_kg');
    final categories = <String, double>{
      'Organic': 0,
      'Recyclable': 0,
      'Non-recyclable': 0,
    };
    for (final row in rows) {
      final k = '${row['category']}';
      categories[k] = (categories[k] ?? 0) + _num(row['weight_kg']);
    }
    return {
      'categories': categories,
      'monthly': d['monthly'],
      'co2e_avoided_kg': d['co2e_avoided_kg'],
    };
  }

  Future<Map<String, dynamic>> submitWaste({
    required String category,
    required double weightKg,
    required String description,
    String? communityZone,
    double? latitude,
    double? longitude,
    Uint8List? image,
    String? filename,
    String? mimeType,
    Map<String, dynamic>? aiClassification,
  }) async {
    if (supabase == null) {
      var prediction = aiClassification;
      if (prediction == null && image != null && filename != null) {
        prediction = await api.classify(
          bytes: image,
          filename: filename,
          category: category,
        );
      }
      return api.post('/api/waste', {
        'category': category,
        'weight_kg': weightKg,
        'description': description,
        'community_zone': ?communityZone,
        'latitude': ?latitude,
        'longitude': ?longitude,
        'image_name': ?prediction?['image_name'],
      });
    }
    await _ensureSupabaseBackend();
    final token = _token;
    final user = supabase!.auth.currentUser;
    if (token == null || user == null) {
      throw const ApiException('Sign in to save a contribution.');
    }
    String? imagePath;
    if (image != null && filename != null) {
      final safe = filename.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      imagePath = '${user.id}/${DateTime.now().microsecondsSinceEpoch}_$safe';
      await supabase!.storage
          .from('waste-images')
          .uploadBinary(
            imagePath,
            image,
            fileOptions: FileOptions(
              contentType: mimeType ?? _mimeType(filename),
            ),
          );
      aiClassification ??= await api.classify(
        bytes: image,
        filename: filename,
        category: category,
        token: token,
      );
    }
    final impact = await api.post('/api/climate/impact', {
      'category': category,
      'weight_kg': weightKg,
      'rescued': false,
    }, token: token);
    final row = await supabase!
        .from('waste_records')
        .insert({
          'user_id': user.id,
          'category': category,
          'weight_kg': weightKg,
          'description': description,
          'community_zone': communityZone,
          'latitude': latitude,
          'longitude': longitude,
          'image_path': imagePath,
          'co2e_avoided_kg': impact['co2e_avoided_kg'],
        })
        .select()
        .single();
    return {
      'item': {...row, ...impact},
      'classification':
          aiClassification ?? {'mode': 'manual', 'category': category},
    };
  }

  Future<Map<String, dynamic>> addFoodRescue({
    required double weightKg,
    required String description,
  }) async {
    if (supabase == null) {
      return api.post('/api/food-rescue', {
        'weight_kg': weightKg,
        'description': description,
      });
    }
    await _ensureSupabaseBackend();
    final user = supabase!.auth.currentUser!;
    final impact = await api.post('/api/climate/impact', {
      'category': 'Organic',
      'weight_kg': weightKg,
      'rescued': true,
    }, token: _token);
    final row = await supabase!
        .from('food_rescue_records')
        .insert({
          'user_id': user.id,
          'weight_kg': weightKg,
          'description': description,
          'co2e_avoided_kg': impact['co2e_avoided_kg'],
        })
        .select()
        .single();
    return {
      'item': {...row, ...impact},
      'impact': impact,
    };
  }

  Future<Map<String, dynamic>> climateTwin() async {
    await _ensureSupabaseBackend();
    return api.get('/api/climate/twin', token: _token);
  }

  Future<Map<String, dynamic>> hotspots() async {
    await _ensureSupabaseBackend();
    return api.get('/api/intelligence/hotspots', token: _token);
  }

  Future<Map<String, dynamic>> recommendations() async {
    await _ensureSupabaseBackend();
    return api.get('/api/climate/recommendations', token: _token);
  }

  Future<Map<String, dynamic>> simulate({
    required double organicIncrease,
    required double rescueIncrease,
    required double compostIncrease,
  }) => api.post('/api/intelligence/simulate', {
    'organic_diversion_increase_pct': organicIncrease,
    'food_rescue_increase_pct': rescueIncrease,
    'compost_participation_increase_pct': compostIncrease,
  }, token: _token);
  Future<Map<String, dynamic>> activity() async {
    await _ensureSupabaseBackend();
    return api.get('/api/community/activity', token: _token);
  }

  Future<Map<String, dynamic>> profile() async {
    if (supabase == null) {
      return {'display_name': 'EcoLoop Demo', 'community_area': 'Local demo'};
    }
    final row = await supabase!
        .from('profiles')
        .select()
        .eq('id', supabase!.auth.currentUser!.id)
        .maybeSingle();
    return row ?? {'display_name': '', 'community_area': ''};
  }

  Future<void> updateProfile(String name, String area) async {
    if (supabase == null) return;
    await supabase!
        .from('profiles')
        .update({'display_name': name, 'community_area': area})
        .eq('id', supabase!.auth.currentUser!.id);
  }
}
