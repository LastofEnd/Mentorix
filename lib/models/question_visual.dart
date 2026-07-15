import 'dart:convert';
import 'dart:typed_data';

class QuestionVisual {
  const QuestionVisual({
    required this.type,
    this.id,
    this.title,
    this.value,
    this.altText,
    this.mimeType,
    this.fileName,
    this.bytes,
    this.headers = const [],
    this.rows = const [],
  });

  final int? id;
  final String type;
  final String? title;
  final String? value;
  final String? altText;
  final String? mimeType;
  final String? fileName;
  final Uint8List? bytes;
  final List<String> headers;
  final List<List<String>> rows;

  bool get hasEmbeddedImage => bytes != null && bytes!.isNotEmpty;

  factory QuestionVisual.fromMap(Map<String, Object?> map) {
    final rawRows = map['rows'];
    return QuestionVisual(
      id: _intValue(map['id']),
      type: '${map['type'] ?? map['kind'] ?? 'text'}'.trim().toLowerCase(),
      title: _nullableText(map['title']),
      value: _nullableText(
        map['value'] ??
            map['text'] ??
            map['text_content'] ??
            map['formula'] ??
            map['path'] ??
            map['url'] ??
            map['source_uri'],
      ),
      altText: _nullableText(map['altText'] ?? map['alt_text']),
      mimeType: _nullableText(map['mimeType'] ?? map['mime_type']),
      fileName: _nullableText(map['fileName'] ?? map['file_name']),
      bytes: _readBytes(map),
      headers: _stringList(map['headers']),
      rows: rawRows is List
          ? rawRows
              .whereType<List>()
              .map((row) => row.map((cell) => '$cell').toList())
              .toList()
          : const [],
    );
  }

  Map<String, Object?> toMap({bool includeBytes = true}) {
    return {
      'type': type,
      if (title != null && title!.isNotEmpty) 'title': title,
      if (value != null && value!.isNotEmpty) 'value': value,
      if (altText != null && altText!.isNotEmpty) 'altText': altText,
      if (mimeType != null && mimeType!.isNotEmpty) 'mimeType': mimeType,
      if (fileName != null && fileName!.isNotEmpty) 'fileName': fileName,
      if (includeBytes && hasEmbeddedImage) 'dataBase64': base64Encode(bytes!),
      if (headers.isNotEmpty) 'headers': headers,
      if (rows.isNotEmpty) 'rows': rows,
    };
  }

  static List<QuestionVisual> listFromJson(String? source) {
    if (source == null || source.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(source);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((item) => QuestionVisual.fromMap(item.cast<String, Object?>()))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static String listToJson(List<Map<String, Object?>> visuals) {
    return jsonEncode(visuals);
  }

  static Uint8List? _readBytes(Map<String, Object?> map) {
    final direct = map['bytes'];
    if (direct is Uint8List) return direct;
    if (direct is List<int>) return Uint8List.fromList(direct);

    final raw = _nullableText(
      map['dataBase64'] ?? map['data_base64'] ?? map['base64'] ?? map['dataUri'] ?? map['data_uri'],
    );
    if (raw == null) return null;
    try {
      final payload = raw.startsWith('data:') && raw.contains(',')
          ? raw.substring(raw.indexOf(',') + 1)
          : raw;
      return base64Decode(payload);
    } catch (_) {
      return null;
    }
  }

  static String? _nullableText(Object? value) {
    if (value == null) return null;
    final text = '$value'.trim();
    return text.isEmpty ? null : text;
  }

  static List<String> _stringList(Object? value) {
    if (value is List) return value.map((item) => '$item').toList();
    return const [];
  }

  static int? _intValue(Object? value) {
    if (value is int) return value;
    return int.tryParse('$value');
  }
}
