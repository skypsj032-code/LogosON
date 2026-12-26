import 'dart:convert';

/// 5.26.189: Supported Korean-capable AI STT providers + OpenAI-compatible custom endpoint.
enum SttProviderId {
  openai('openai'),
  gemini('gemini'),
  groq('groq'),
  deepgram('deepgram'),
  assemblyai('assemblyai'),
  elevenlabs('elevenlabs'),
  clova('clova'),
  rtzrVito('rtzr_vito'),
  customOpenai('custom_openai');

  const SttProviderId(this.wireId);
  final String wireId;

  static SttProviderId fromWireId(String? raw) {
    for (final v in SttProviderId.values) {
      if (v.wireId == raw) return v;
    }
    return SttProviderId.openai;
  }
}

class SttProviderPreset {
  const SttProviderPreset({
    required this.id,
    required this.displayName,
    required this.shortName,
    required this.description,
    required this.defaultModel,
    required this.models,
    required this.defaultEndpoint,
    required this.keyHint,
    required this.maxChunkBytes,
    this.requiresCustomUrl = false,
    this.customUrlLabel = '',
    this.customUrlHint = '',
    this.allowCustomModel = false,
  });

  final SttProviderId id;
  final String displayName;
  final String shortName;
  final String description;
  final String defaultModel;
  final List<String> models;
  final String defaultEndpoint;
  final String keyHint;
  final int maxChunkBytes;
  final bool requiresCustomUrl;
  final String customUrlLabel;
  final String customUrlHint;
  final bool allowCustomModel;
}

class SttProviderPresets {
  const SttProviderPresets._();

  static const int _mb = 1024 * 1024;

  static const List<SttProviderPreset> all = [
    SttProviderPreset(
      id: SttProviderId.openai,
      displayName: 'OpenAI (Whisper / GPT-4o Transcribe)',
      shortName: 'OpenAI',
      description: '한국어 정확도가 높은 대표 STT. Whisper 및 GPT-4o Transcribe 지원.',
      defaultModel: 'gpt-4o-mini-transcribe',
      models: ['gpt-4o-mini-transcribe', 'gpt-4o-transcribe', 'whisper-1'],
      defaultEndpoint: 'https://api.openai.com/v1/audio/transcriptions',
      keyHint: 'sk-...',
      maxChunkBytes: 18 * _mb,
      allowCustomModel: true,
    ),
    SttProviderPreset(
      id: SttProviderId.gemini,
      displayName: 'Google Gemini',
      shortName: 'Gemini',
      description: '긴 한국어 설교 문맥 이해와 문장 정리에 강한 멀티모달 AI.',
      defaultModel: 'gemini-2.5-flash',
      models: ['gemini-2.5-flash', 'gemini-2.5-pro'],
      defaultEndpoint: 'https://generativelanguage.googleapis.com/v1beta/models',
      keyHint: 'AIza...',
      maxChunkBytes: 14 * _mb,
      allowCustomModel: true,
    ),
    SttProviderPreset(
      id: SttProviderId.groq,
      displayName: 'Groq Whisper',
      shortName: 'Groq',
      description: '초고속 Whisper v3 추론. 긴 녹음도 빠르게 받아쓰기 가능.',
      defaultModel: 'whisper-large-v3-turbo',
      models: ['whisper-large-v3-turbo', 'whisper-large-v3'],
      defaultEndpoint: 'https://api.groq.com/openai/v1/audio/transcriptions',
      keyHint: 'gsk_...',
      maxChunkBytes: 18 * _mb,
      allowCustomModel: true,
    ),
    SttProviderPreset(
      id: SttProviderId.deepgram,
      displayName: 'Deepgram (Nova)',
      shortName: 'Deepgram',
      description: '구두점·문단 자동 포맷을 지원하는 빠른 한국어 STT.',
      defaultModel: 'nova-3',
      models: ['nova-3', 'nova-2'],
      defaultEndpoint: 'https://api.deepgram.com/v1/listen',
      keyHint: 'Deepgram API Key',
      maxChunkBytes: 40 * _mb,
      allowCustomModel: true,
    ),
    SttProviderPreset(
      id: SttProviderId.assemblyai,
      displayName: 'AssemblyAI',
      shortName: 'AssemblyAI',
      description: '긴 오디오 업로드·비동기 처리에 안정적인 Universal-2 STT.',
      defaultModel: 'universal-2',
      models: ['universal-2', 'best'],
      defaultEndpoint: 'https://api.assemblyai.com/v2',
      keyHint: 'AssemblyAI API Key',
      maxChunkBytes: 40 * _mb,
      allowCustomModel: true,
    ),
    SttProviderPreset(
      id: SttProviderId.elevenlabs,
      displayName: 'ElevenLabs Scribe',
      shortName: 'ElevenLabs',
      description: '한국어 발음·억양 인식이 뛰어난 Scribe 음성 인식 모델.',
      defaultModel: 'scribe_v1',
      models: ['scribe_v1'],
      defaultEndpoint: 'https://api.elevenlabs.io/v1/speech-to-text',
      keyHint: 'sk_...',
      maxChunkBytes: 18 * _mb,
      allowCustomModel: true,
    ),
    SttProviderPreset(
      id: SttProviderId.clova,
      displayName: 'Naver Clova Speech',
      shortName: 'Clova Speech',
      description: '한국어·교회 용어에 강점. Clova 도메인 Invoke URL과 Secret Key 입력.',
      defaultModel: 'clova-sync',
      models: ['clova-sync'],
      defaultEndpoint: '',
      keyHint: 'Clova Secret Key',
      maxChunkBytes: 18 * _mb,
      requiresCustomUrl: true,
      customUrlLabel: 'Clova Invoke URL',
      customUrlHint: 'https://clovaspeech-gw.ncloud.com/external/v1/...',
    ),
    SttProviderPreset(
      id: SttProviderId.rtzrVito,
      displayName: 'RTZR VITO (sommers)',
      shortName: 'RTZR VITO',
      description: '리턴제로 VITO 한국어 음성 인식. Client ID와 Client Secret을 입력하면 sommers 모델로 받아써요.',
      defaultModel: 'sommers',
      models: ['sommers', 'whisper'],
      defaultEndpoint: 'https://openapi.vito.ai',
      keyHint: 'Client ID:Client Secret',
      maxChunkBytes: 18 * _mb,
    ),
    SttProviderPreset(
      id: SttProviderId.customOpenai,
      displayName: 'OpenAI 호환 커스텀 엔드포인트',
      shortName: '커스텀 STT',
      description: 'vLLM, Faster-Whisper, 사내 서버 등 OpenAI 호환 STT API 직접 연결.',
      defaultModel: 'whisper-1',
      models: ['whisper-1'],
      defaultEndpoint: '',
      keyHint: 'API Key (Bearer 토큰)',
      maxChunkBytes: 18 * _mb,
      requiresCustomUrl: true,
      customUrlLabel: 'Base URL 또는 전체 엔드포인트',
      customUrlHint: 'https://your-server.example.com/v1',
      allowCustomModel: true,
    ),
  ];

  static SttProviderPreset byId(SttProviderId id) {
    for (final preset in all) {
      if (preset.id == id) return preset;
    }
    return all.first;
  }

  static List<String> get allWireIds => [for (final p in all) p.id.wireId];

  /// Normalizes a user-entered OpenAI-compatible Base URL to a full
  /// `/v1/audio/transcriptions` (or `/audio/transcriptions`) endpoint.
  /// Throws [FormatException] if the URL is empty or not http/https.
  static Uri normalizeOpenAiEndpoint(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('커스텀 엔드포인트 URL을 입력해 주세요.');
    }
    final parsed = Uri.tryParse(trimmed);
    if (parsed == null ||
        !(parsed.scheme == 'https' || parsed.scheme == 'http') ||
        parsed.host.isEmpty) {
      throw const FormatException('올바른 http:// 또는 https:// URL을 입력해 주세요.');
    }
    var path = parsed.path;
    while (path.endsWith('/') && path.length > 1) {
      path = path.substring(0, path.length - 1);
    }
    if (path == '/') path = '';

    final lower = path.toLowerCase();
    final String finalPath;
    if (lower.endsWith('/audio/transcriptions')) {
      finalPath = path;
    } else if (lower.endsWith('/v1')) {
      finalPath = '$path/audio/transcriptions';
    } else {
      finalPath = '$path/v1/audio/transcriptions';
    }
    return parsed.replace(path: finalPath);
  }

  /// Normalizes a Naver Clova Speech Invoke URL so `/recognizer/upload` is appended
  /// when the user pastes only the domain Invoke URL.
  static Uri normalizeClovaEndpoint(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Clova Speech Invoke URL을 입력해 주세요.');
    }
    final parsed = Uri.tryParse(trimmed);
    if (parsed == null ||
        !(parsed.scheme == 'https' || parsed.scheme == 'http') ||
        parsed.host.isEmpty) {
      throw const FormatException('올바른 Clova Invoke URL을 입력해 주세요.');
    }
    var path = parsed.path;
    while (path.endsWith('/') && path.length > 1) {
      path = path.substring(0, path.length - 1);
    }
    if (path == '/') path = '';
    final finalPath = path.toLowerCase().endsWith('/recognizer/upload')
        ? path
        : '$path/recognizer/upload';
    return parsed.replace(path: finalPath);
  }
}

/// Non-secret STT preferences. NEVER holds any API key.
class SttSettings {
  const SttSettings({
    this.providerId = SttProviderId.openai,
    this.model = 'gpt-4o-mini-transcribe',
    this.language = 'ko',
    this.customBaseUrl = '',
    this.clovaInvokeUrl = '',
    this.prompt = '',
  });

  final SttProviderId providerId;
  final String model;
  final String language;
  final String customBaseUrl;
  final String clovaInvokeUrl;
  final String prompt;

  SttProviderPreset get preset => SttProviderPresets.byId(providerId);

  String get effectiveModel {
    final m = model.trim();
    return m.isEmpty ? preset.defaultModel : m;
  }

  String get effectiveLanguage {
    final l = language.trim();
    return l.isEmpty ? 'ko' : l;
  }

  SttSettings copyWith({
    SttProviderId? providerId,
    String? model,
    String? language,
    String? customBaseUrl,
    String? clovaInvokeUrl,
    String? prompt,
  }) {
    return SttSettings(
      providerId: providerId ?? this.providerId,
      model: model ?? this.model,
      language: language ?? this.language,
      customBaseUrl: customBaseUrl ?? this.customBaseUrl,
      clovaInvokeUrl: clovaInvokeUrl ?? this.clovaInvokeUrl,
      prompt: prompt ?? this.prompt,
    );
  }

  Map<String, dynamic> toJson() => {
        'providerId': providerId.wireId,
        'model': model,
        'language': language,
        'customBaseUrl': customBaseUrl,
        'clovaInvokeUrl': clovaInvokeUrl,
        'prompt': prompt,
      };

  static SttSettings fromJson(Map<String, dynamic> json) {
    final provider = SttProviderId.fromWireId(json['providerId'] as String?);
    final preset = SttProviderPresets.byId(provider);
    final rawModel = (json['model'] as String?)?.trim() ?? '';
    return SttSettings(
      providerId: provider,
      model: rawModel.isEmpty ? preset.defaultModel : rawModel,
      language: (json['language'] as String?)?.trim().isNotEmpty == true
          ? (json['language'] as String).trim()
          : 'ko',
      customBaseUrl: (json['customBaseUrl'] as String?) ?? '',
      clovaInvokeUrl: (json['clovaInvokeUrl'] as String?) ?? '',
      prompt: (json['prompt'] as String?) ?? '',
    );
  }
}

class SttKeyStatus {
  const SttKeyStatus({required this.hasKey, required this.masked});

  final bool hasKey;
  final String masked;

  static const empty = SttKeyStatus(hasKey: false, masked: '');
}

class SttAudioChunk {
  const SttAudioChunk({
    required this.path,
    required this.mime,
    required this.bytes,
    this.startMs = 0,
    this.endMs = 0,
  });

  final String path;
  final String mime;
  final int bytes;
  final int startMs;
  final int endMs;
}

class SttPreparedAudio {
  const SttPreparedAudio({
    required this.sessionDir,
    required this.chunks,
    this.totalDurationMs = 0,
  });

  final String sessionDir;
  final List<SttAudioChunk> chunks;
  final int totalDurationMs;
}

enum SttStage {
  preparing,
  uploading,
  transcribing,
  polling,
  stitching,
  done,
}

class SttProgress {
  const SttProgress({
    required this.stage,
    required this.currentChunk,
    required this.totalChunks,
    required this.message,
  });

  final SttStage stage;
  final int currentChunk;
  final int totalChunks;
  final String message;

  double? get fraction {
    if (totalChunks <= 0) return null;
    if (stage == SttStage.done) return 1.0;
    return (currentChunk / totalChunks).clamp(0.0, 1.0);
  }
}

class SttCancelToken {
  bool _cancelled = false;
  bool get isCancelled => _cancelled;
  void cancel() {
    _cancelled = true;
  }
}

class SttCancelledException implements Exception {
  const SttCancelledException();
  @override
  String toString() => '변환이 취소되었습니다.';
}

class SttException implements Exception {
  const SttException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Completed speech-to-text transcript for a saved recording.
class SttTranscript {
  const SttTranscript({
    required this.recordingUri,
    required this.recordingTitle,
    required this.recordedAtSeconds,
    required this.providerId,
    required this.providerLabel,
    required this.model,
    required this.language,
    required this.text,
    required this.createdAtMs,
    this.chunkCount = 1,
    this.durationMs = 0,
  });

  final String recordingUri;
  final String recordingTitle;
  final int recordedAtSeconds;
  final SttProviderId providerId;
  final String providerLabel;
  final String model;
  final String language;
  final String text;
  final int createdAtMs;
  final int chunkCount;

  /// 5.26.207: source audio duration, used to validate AI timestamps (0 = unknown).
  final int durationMs;

  int get charCount => text.trim().length;

  SttTranscript copyWith({String? text}) {
    return SttTranscript(
      recordingUri: recordingUri,
      recordingTitle: recordingTitle,
      recordedAtSeconds: recordedAtSeconds,
      providerId: providerId,
      providerLabel: providerLabel,
      model: model,
      language: language,
      text: text ?? this.text,
      createdAtMs: createdAtMs,
      chunkCount: chunkCount,
      durationMs: durationMs,
    );
  }

  String formattedDate() {
    final sec = recordedAtSeconds > 0 ? recordedAtSeconds : (createdAtMs ~/ 1000);
    final dt = DateTime.fromMillisecondsSinceEpoch(sec * 1000);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
  }

  String toPlainText() {
    final buf = StringBuffer()
      ..writeln(recordingTitle)
      ..writeln('녹음일: ${formattedDate()}')
      ..writeln('변환 AI: $providerLabel ($model)')
      ..writeln()
      ..writeln(text.trim());
    return buf.toString();
  }

  String toMarkdown() {
    final buf = StringBuffer()
      ..writeln('# $recordingTitle')
      ..writeln()
      ..writeln('- 녹음일: ${formattedDate()}')
      ..writeln('- 변환 AI: $providerLabel ($model)')
      ..writeln('- 글자 수: $charCount자')
      ..writeln()
      ..writeln('---')
      ..writeln()
      ..writeln(text.trim());
    return buf.toString();
  }

  String safeExportFileName(String extension) {
    final cleanExt = extension.replaceFirst(RegExp(r'^\.+'), '').toLowerCase();
    final stem = recordingTitle
        .replaceAll(RegExp(r'\.(m4a|mp3|mp4|wav|aac|ogg|webm)$', caseSensitive: false), '')
        .replaceAll(RegExp(r'[\\/:*?"<>|\r\n]'), '_')
        .trim();
    final baseName = stem.isEmpty ? 'logoson_transcript' : stem;
    final capped = baseName.length > 80 ? baseName.substring(0, 80) : baseName;
    return '$capped.$cleanExt';
  }

  Map<String, dynamic> toJson() => {
        'recordingUri': recordingUri,
        'recordingTitle': recordingTitle,
        'recordedAtSeconds': recordedAtSeconds,
        'providerId': providerId.wireId,
        'providerLabel': providerLabel,
        'model': model,
        'language': language,
        'text': text,
        'createdAtMs': createdAtMs,
        'chunkCount': chunkCount,
        if (durationMs > 0) 'durationMs': durationMs,
      };

  static SttTranscript? fromJson(Map<String, dynamic> json) {
    final uri = (json['recordingUri'] as String?) ?? '';
    final text = (json['text'] as String?) ?? '';
    if (uri.isEmpty || text.isEmpty) return null;
    final provider = SttProviderId.fromWireId(json['providerId'] as String?);
    final preset = SttProviderPresets.byId(provider);
    return SttTranscript(
      recordingUri: uri,
      recordingTitle: (json['recordingTitle'] as String?) ?? '저장 파일',
      recordedAtSeconds: (json['recordedAtSeconds'] as num?)?.toInt() ?? 0,
      providerId: provider,
      providerLabel: (json['providerLabel'] as String?) ?? preset.shortName,
      model: (json['model'] as String?) ?? preset.defaultModel,
      language: (json['language'] as String?) ?? 'ko',
      text: text,
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
      chunkCount: (json['chunkCount'] as num?)?.toInt() ?? 1,
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
    );
  }

  static String encodeMap(Map<String, SttTranscript> items) =>
      jsonEncode({for (final e in items.entries) e.key: e.value.toJson()});
}

/// 5.26.199: RTZR VITO credentials. Users may paste `client_id:client_secret`
/// (or one per line); otherwise the stored value is treated as the secret only.
class RtzrVitoCredentials {
  const RtzrVitoCredentials(this.clientId, this.clientSecret);

  final String clientId;
  final String clientSecret;

  bool get isComplete => clientId.isNotEmpty && clientSecret.isNotEmpty;

  static RtzrVitoCredentials parse(String raw, {String fallbackId = ''}) {
    final text = raw.trim();
    if (text.isEmpty) return RtzrVitoCredentials(fallbackId.trim(), '');
    for (final sep in [':', '\n', '|']) {
      final i = text.indexOf(sep);
      if (i > 0 && i < text.length - sep.length) {
        return RtzrVitoCredentials(
          text.substring(0, i).trim(),
          text.substring(i + sep.length).trim(),
        );
      }
    }
    return RtzrVitoCredentials(fallbackId.trim(), text);
  }

  static bool isVitoUrl(String url) {
    final uri = Uri.tryParse(url.trim());
    final host = uri?.host.toLowerCase() ?? '';
    return host == 'openapi.vito.ai' || host.endsWith('.vito.ai');
  }
}
