import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// Penyedia AI: hanya OpenRouter (model ":free" tanpa saldo). Gemini dihapus
/// karena tidak ada tingkat gratis yang bisa diandalkan. Tetap enum supaya
/// penyedia lain berformat OpenAI (chat/completions) mudah ditambah lagi.
enum AiProvider {
  openRouter('OpenRouter', 'https://openrouter.ai/api/v1');

  const AiProvider(this.label, this.baseUrl);

  final String label;
  final String baseUrl;
}

/// Satu bahan hasil identifikasi model (dipakai saat tidak ada kotak YOLO, dan untuk "extra").
class DetectedItem {
  DetectedItem({
    required this.catalogId,
    required this.label,
    required this.count,
    required this.unit,
    required this.confidence,
    this.box,
  });

  final String? catalogId;
  final String label;
  final double count;
  final String unit;
  final double confidence;

  /// [ymin, xmin, ymax, xmax] skala 0-1000, atau null bila tidak valid/tidak ada.
  final List<int>? box;

  static List<int>? _parseBox(Object? raw) {
    if (raw is! List || raw.length != 4) return null;
    final v = raw.map((e) => e is num ? e.round() : -1).toList();
    if (v.any((e) => e < 0 || e > 1000)) return null;
    if (v[0] >= v[2] || v[1] >= v[3]) return null;
    return v;
  }

  factory DetectedItem.fromJson(Map<String, dynamic> j) => DetectedItem(
        catalogId: j['catalog_id'] as String?,
        label: (j['label'] as String?)?.trim() ?? '',
        count: (j['count'] as num?)?.toDouble() ?? 1,
        unit: j['unit'] as String? ?? 'buah',
        confidence: ((j['confidence'] as num?)?.toDouble() ?? 0.5)
            .clamp(0, 1)
            .toDouble(),
        box: _parseBox(j['box']),
      );
}

class AiException implements Exception {
  AiException(this.message, {this.retryable = false});

  /// Pesan untuk pengguna (bahasa Indonesia).
  final String message;
  final bool retryable;

  @override
  String toString() => message;
}

class AiClient {
  AiClient({required this.provider, required String apiKey, Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              baseUrl: provider.baseUrl,
              connectTimeout: const Duration(seconds: 5),
              receiveTimeout: const Duration(seconds: 12),
              headers: {
                'Authorization': 'Bearer $apiKey',
                if (provider == AiProvider.openRouter) 'X-Title': 'SmartPantry',
              },
            ));

  final AiProvider provider;
  final Dio _dio;

  /// Kirim foto (JPEG terkompres) + prompt, kembalikan teks jawaban model.
  /// Untuk set-of-mark, [jpeg] adalah foto yang sudah diberi kotak bernomor (lihat set_of_mark.dart).
  Future<String> ask({
    required Uint8List jpeg,
    required String systemPrompt,
    required String userText,
    required String model,
    List<String> fallbackModels = const [],
  }) async {
    final body = <String, dynamic>{
      'model': model,
      if (provider == AiProvider.openRouter && fallbackModels.isNotEmpty)
        'models': [model, ...fallbackModels],
      'temperature': 0,
      'response_format': {'type': 'json_object'},
      'messages': [
        {'role': 'system', 'content': systemPrompt},
        {
          'role': 'user',
          'content': [
            {'type': 'text', 'text': userText},
            {
              'type': 'image_url',
              'image_url': {
                'url': 'data:image/jpeg;base64,${base64Encode(jpeg)}'
              },
            },
          ],
        },
      ],
    };

    try {
      final res = await _dio.post<Map<String, dynamic>>('/chat/completions',
          data: body);
      final choices = res.data?['choices'];
      Object? content;
      if (choices is List && choices.isNotEmpty) {
        final first = choices.first;
        if (first is Map && first['message'] is Map) {
          content = (first['message'] as Map)['content'];
        }
      }
      if (content is! String) {
        throw AiException('Jawaban model kosong.', retryable: true);
      }
      return content;
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  /// Mode tanpa YOLO: LLM mencari sendiri bahan + kotaknya.
  Future<List<DetectedItem>> identify({
    required Uint8List jpeg,
    required String systemPrompt,
    required String model,
    List<String> fallbackModels = const [],
  }) async =>
      parseItems(await ask(
        jpeg: jpeg,
        systemPrompt: systemPrompt,
        userText: 'Kenali bahan di foto.',
        model: model,
        fallbackModels: fallbackModels,
      ));

  /// Ambil JSON dari teks model (tahan terhadap teks tambahan / blok ```json).
  static List<DetectedItem> parseItems(String content) {
    final start = content.indexOf('{');
    final end = content.lastIndexOf('}');
    if (start < 0 || end <= start) {
      throw AiException('Format jawaban model tidak dikenali.',
          retryable: true);
    }
    final decoded = jsonDecode(content.substring(start, end + 1));
    final items = decoded is Map<String, dynamic> ? decoded['items'] : null;
    if (items is! List) return const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(DetectedItem.fromJson)
        .where((d) => d.label.isNotEmpty || d.catalogId != null)
        .toList();
  }

  AiException _mapError(DioException e) {
    final code = e.response?.statusCode;
    if (code == 401 || code == 403) {
      return AiException(
          'Kunci API tidak valid. Salin ulang dari halaman key ${provider.label}.');
    }
    if (code == 429) {
      return AiException(
          'Kuota gratis hari ini habis atau terlalu banyak permintaan. Coba lagi nanti atau isi manual.',
          retryable: true);
    }
    if (e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.connectionTimeout) {
      return AiException('Model terlalu lama merespons.', retryable: true);
    }
    if (e.type == DioExceptionType.connectionError) {
      return AiException(
          'Tidak ada koneksi internet. Bahan tetap bisa ditambah manual.');
    }
    // Jangan sertakan header/permintaan di pesan: berisi API key.
    return AiException(
        'Layanan AI sedang bermasalah (${code ?? 'tanpa kode'}).',
        retryable: true);
  }
}
