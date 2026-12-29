import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'native_bridge.dart';
import 'stt_models.dart';
import 'sermon_ai.dart';
import 'stt_transcript_store.dart';

/// Adapter over native secure key storage and audio chunk preparation.
abstract class SttNativeAdapter {
  Future<String?> getApiKey(String providerId);
  Future<SttPreparedAudio> prepareChunks(String uri, {required int maxChunkBytes});
  Future<void> cleanupChunks(String sessionDir);
}

class NativeBridgeSttAdapter implements SttNativeAdapter {
  const NativeBridgeSttAdapter(this._bridge);
  final NativeBridge _bridge;

  @override
  Future<String?> getApiKey(String providerId) => _bridge.sttGetKey(providerId);

  @override
  Future<SttPreparedAudio> prepareChunks(String uri, {required int maxChunkBytes}) =>
      _bridge.sttPrepareChunks(uri, maxChunkBytes: maxChunkBytes);

  @override
  Future<void> cleanupChunks(String sessionDir) =>
      _bridge.sttCleanupChunks(sessionDir);
}

typedef SttChunkBytesLoader = Future<Uint8List> Function(String path);

/// 5.26.189: Multi-provider Korean AI STT client with chunking, cancellation, and caching.
class SttService {
  SttService({
    http.Client? client,
    this.native,
    SttChunkBytesLoader? readChunkBytes,
    this.assemblyPollInterval = const Duration(seconds: 2),
    this.assemblyMaxPolls = 180,
    this.chunkMaxRetries = 2,
    this.chunkRetryDelay = const Duration(seconds: 1),
  })  : _client = client ?? http.Client(),
        _ownsClient = client == null,
        _readChunkBytes = readChunkBytes ?? _defaultReadBytes;

  final http.Client _client;
  final bool _ownsClient;
  final SttNativeAdapter? native;
  final SttChunkBytesLoader _readChunkBytes;
  final Duration assemblyPollInterval;
  final int assemblyMaxPolls;
  final int chunkMaxRetries;
  final Duration chunkRetryDelay;

  static bool isTransientError(Object error) {
    if (error is SttCancelledException) return false;
    if (error is TimeoutException || error is SocketException || error is http.ClientException) {
      return true;
    }
    if (error is SttException) {
      final msg = error.message;
      if (RegExp(r'\b(401|403|400|404)\b').hasMatch(msg) || msg.contains('API 키')) return false;
      return RegExp(r'\b(429|5\d\d)\b').hasMatch(msg) ||
          msg.contains('시간이 초과') ||
          msg.contains('연결') ||
          msg.contains('네트워크');
    }
    return false;
  }

  static Future<Uint8List> _defaultReadBytes(String path) => File(path).readAsBytes();

  /// 5.26.206: no STT HTTP call may hang forever on a stalled connection.
  static const Duration httpTimeout = Duration(minutes: 3);

  void dispose() {
    if (_ownsClient) _client.close();
  }

  static String stitchChunkTexts(List<String> parts) {
    final cleaned = <String>[];
    for (final raw in parts) {
      final t = raw.trim();
      if (t.isNotEmpty) cleaned.add(t);
    }
    return cleaned.join('\n\n');
  }

  /// Strips any accidental occurrence of [apiKey] from error strings before surfacing.
  static String sanitizeError(String raw, String apiKey) {
    var safe = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (apiKey.isNotEmpty && safe.contains(apiKey)) {
      safe = safe.replaceAll(apiKey, '[REDACTED]');
    }
    if (safe.length > 240) safe = '${safe.substring(0, 240)}…';
    return safe;
  }

  /// End-to-end transcription for a saved recording in 보관함.
  Future<SttTranscript> transcribeRecording({
    required String recordingUri,
    required String recordingTitle,
    required int recordedAtSeconds,
    required SttSettings settings,
    SttTranscriptStore? cacheStore,
    SttChunkProgressStore? chunkProgressStore,
    SttCancelToken? cancelToken,
    void Function(SttProgress progress)? onProgress,
  }) async {
    final native = this.native;
    if (native == null) {
      throw const SttException('네이티브 오디오 준비 모듈을 사용할 수 없습니다.');
    }
    _checkCancelled(cancelToken);

    final preset = settings.preset;
    var apiKey = (await native.getApiKey(preset.id.wireId))?.trim() ?? '';
    final usesVito = preset.id == SttProviderId.rtzrVito ||
        (preset.id == SttProviderId.customOpenai &&
            RtzrVitoCredentials.isVitoUrl(settings.customBaseUrl));
    if (usesVito) {
      apiKey = await _resolveVitoCredentials(native, apiKey, preset.id);
    }
    if (apiKey.isEmpty) {
      throw SttException('${preset.shortName} API 키가 등록되어 있지 않아요. 설정에서 먼저 입력해 주세요.');
    }

    onProgress?.call(const SttProgress(
      stage: SttStage.preparing,
      currentChunk: 0,
      totalChunks: 1,
      message: '오디오 파일을 준비하는 중…',
    ));

    SttPreparedAudio? prepared;
    try {
      prepared = await native.prepareChunks(
        recordingUri,
        maxChunkBytes: preset.maxChunkBytes,
      );
      _checkCancelled(cancelToken);

      final chunks = prepared.chunks;
      if (chunks.isEmpty) {
        throw const SttException('변환할 오디오 데이터를 찾지 못했어요.');
      }

      // 5.26.207: resume long (1h+) transcriptions from the last completed chunk.
      SttChunkProgress? progress;
      if (chunkProgressStore != null) {
        final saved = chunkProgressStore.load(recordingUri);
        if (saved != null &&
            saved.completed.isNotEmpty &&
            saved.matches(
              providerId: preset.id.wireId,
              model: settings.effectiveModel,
              chunks: chunks,
            )) {
          progress = saved;
        } else {
          progress = SttChunkProgress.start(
            recordingUri: recordingUri,
            providerId: preset.id.wireId,
            model: settings.effectiveModel,
            chunks: chunks,
          );
        }
      }

      final parts = <String>[];
      for (var i = 0; i < chunks.length; i++) {
        _checkCancelled(cancelToken);
        final resumed = progress?.completed[i];
        if (resumed != null) {
          parts.add(resumed);
          onProgress?.call(SttProgress(
            stage: SttStage.transcribing,
            currentChunk: i + 1,
            totalChunks: chunks.length,
            message: '이전에 변환한 구간 ${i + 1} / ${chunks.length} 이어받는 중…',
          ));
          continue;
        }
        final chunk = chunks[i];
        final stepLabel = chunks.length > 1
            ? '음성 구간 ${i + 1} / ${chunks.length} 변환 중…'
            : '${preset.shortName}로 음성을 텍스트로 변환하는 중…';
        onProgress?.call(SttProgress(
          stage: SttStage.transcribing,
          currentChunk: i,
          totalChunks: chunks.length,
          message: stepLabel,
        ));
        final bytes = await _readChunkBytes(chunk.path);
        _checkCancelled(cancelToken);
        String? partText;
        Object? lastError;
        for (var attempt = 0; attempt <= chunkMaxRetries; attempt++) {
          _checkCancelled(cancelToken);
          try {
            partText = await transcribeChunkBytes(
              bytes: bytes,
              fileName: _fileNameForChunk(chunk.path, chunk.mime, i),
              mimeType: chunk.mime,
              settings: settings,
              apiKey: apiKey,
              cancelToken: cancelToken,
              onPoll: (pollAttempt) {
                onProgress?.call(SttProgress(
                  stage: SttStage.polling,
                  currentChunk: i,
                  totalChunks: chunks.length,
                  message: chunks.length > 1
                      ? '구간 ${i + 1}/${chunks.length} 변환 결과 대기 중… ($pollAttempt)'
                      : '변환 결과를 기다리는 중… ($pollAttempt)',
                ));
              },
            );
            break;
          } catch (e) {
            if (e is SttCancelledException) rethrow;
            lastError = e;
            final canRetry = attempt < chunkMaxRetries && isTransientError(e);
            if (!canRetry) break;
            onProgress?.call(SttProgress(
              stage: SttStage.transcribing,
              currentChunk: i,
              totalChunks: chunks.length,
              message: chunks.length > 1
                  ? '구간 ${i + 1}/${chunks.length} 일시 오류로 재시도 중… (${attempt + 1}/$chunkMaxRetries)'
                  : '일시 오류로 재시도 중… (${attempt + 1}/$chunkMaxRetries)',
            ));
            if (chunkRetryDelay > Duration.zero) {
              await Future<void>.delayed(chunkRetryDelay * (attempt + 1));
            }
          }
        }
        if (partText == null) {
          final savedCount = progress?.completed.length ?? 0;
          final base = lastError is SttException
              ? lastError.message
              : sanitizeError('$lastError', apiKey);
          if (savedCount > 0 && chunks.length > 1) {
            throw SttException('$base (구간 $savedCount/${chunks.length}개 저장됨 · 다시 누르면 이어서 진행돼요)');
          }
          if (lastError is SttException) throw lastError;
          throw SttException(base);
        }
        parts.add(partText);
        if (progress != null && chunkProgressStore != null) {
          progress = progress.withChunk(i, partText);
          await chunkProgressStore.save(progress);
        }
      }

      onProgress?.call(SttProgress(
        stage: SttStage.stitching,
        currentChunk: chunks.length,
        totalChunks: chunks.length,
        message: '변환 결과를 정리하는 중…',
      ));

      final fullText = SermonTerminologyCorrector.correct(stitchChunkTexts(parts));
      if (fullText.isEmpty) {
        throw const SttException('인식된 음성이 없어요. 녹음 상태를 확인해 주세요.');
      }

      final transcript = SttTranscript(
        recordingUri: recordingUri,
        recordingTitle: recordingTitle,
        recordedAtSeconds: recordedAtSeconds,
        providerId: preset.id,
        providerLabel: preset.shortName,
        model: settings.effectiveModel,
        language: settings.effectiveLanguage,
        text: fullText,
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
        chunkCount: chunks.length,
        durationMs: prepared.totalDurationMs,
      );
      if (cacheStore != null) {
        await cacheStore.saveTranscript(transcript);
      }
      if (chunkProgressStore != null) {
        await chunkProgressStore.clear(recordingUri);
      }
      onProgress?.call(SttProgress(
        stage: SttStage.done,
        currentChunk: chunks.length,
        totalChunks: chunks.length,
        message: '변환 완료',
      ));
      return transcript;
    } finally {
      if (prepared != null && prepared.sessionDir.isNotEmpty) {
        unawaited(native.cleanupChunks(prepared.sessionDir).catchError((Object _) {}));
      }
    }
  }

  /// Transcribes a single audio chunk using the configured provider.
  Future<String> transcribeChunkBytes({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    required SttSettings settings,
    required String apiKey,
    SttCancelToken? cancelToken,
    void Function(int pollAttempt)? onPoll,
  }) async {
    _checkCancelled(cancelToken);
    if (apiKey.trim().isEmpty) {
      throw const SttException('API 키가 비어 있습니다.');
    }
    switch (settings.providerId) {
      case SttProviderId.openai:
        return _transcribeOpenAiCompatible(
          endpoint: Uri.parse(settings.preset.defaultEndpoint),
          bytes: bytes,
          fileName: fileName,
          settings: settings,
          apiKey: apiKey,
          cancelToken: cancelToken,
        );
      case SttProviderId.groq:
        return _transcribeOpenAiCompatible(
          endpoint: Uri.parse(settings.preset.defaultEndpoint),
          bytes: bytes,
          fileName: fileName,
          settings: settings,
          apiKey: apiKey,
          cancelToken: cancelToken,
        );
      case SttProviderId.rtzrVito:
        return _transcribeRtzrVito(
          bytes: bytes,
          fileName: fileName,
          settings: settings,
          apiKey: apiKey,
          cancelToken: cancelToken,
          onPoll: onPoll,
        );
      case SttProviderId.customOpenai:
        // 5.26.199: VITO is not OpenAI-compatible; route it to the VITO API.
        if (RtzrVitoCredentials.isVitoUrl(settings.customBaseUrl)) {
          return _transcribeRtzrVito(
            bytes: bytes,
            fileName: fileName,
            settings: settings,
            apiKey: apiKey,
            cancelToken: cancelToken,
            onPoll: onPoll,
          );
        }
        final endpoint = SttProviderPresets.normalizeOpenAiEndpoint(settings.customBaseUrl);
        return _transcribeOpenAiCompatible(
          endpoint: endpoint,
          bytes: bytes,
          fileName: fileName,
          settings: settings,
          apiKey: apiKey,
          cancelToken: cancelToken,
        );
      case SttProviderId.gemini:
        return _transcribeGemini(
          bytes: bytes,
          mimeType: mimeType,
          settings: settings,
          apiKey: apiKey,
          cancelToken: cancelToken,
        );
      case SttProviderId.deepgram:
        return _transcribeDeepgram(
          bytes: bytes,
          mimeType: mimeType,
          settings: settings,
          apiKey: apiKey,
          cancelToken: cancelToken,
        );
      case SttProviderId.assemblyai:
        return _transcribeAssemblyAi(
          bytes: bytes,
          settings: settings,
          apiKey: apiKey,
          cancelToken: cancelToken,
          onPoll: onPoll,
        );
      case SttProviderId.elevenlabs:
        return _transcribeElevenLabs(
          bytes: bytes,
          fileName: fileName,
          settings: settings,
          apiKey: apiKey,
          cancelToken: cancelToken,
        );
      case SttProviderId.clova:
        return _transcribeClova(
          bytes: bytes,
          fileName: fileName,
          settings: settings,
          apiKey: apiKey,
          cancelToken: cancelToken,
        );
    }
  }

  /// Builds `client_id:client_secret` for VITO from the provider key and the
  /// dedicated `rtzr_vito_id` / `rtzr_vito_secret` entries when present.
  Future<String> _resolveVitoCredentials(
    SttNativeAdapter native,
    String primary,
    SttProviderId provider,
  ) async {
    final parsed = RtzrVitoCredentials.parse(primary);
    if (parsed.isComplete) return '${parsed.clientId}:${parsed.clientSecret}';
    final id = (await native.getApiKey('rtzr_vito_id'))?.trim() ?? '';
    final secret = (await native.getApiKey('rtzr_vito_secret'))?.trim() ?? '';
    if (id.isNotEmpty && secret.isNotEmpty) return '$id:$secret';
    if (provider != SttProviderId.rtzrVito) {
      final vito = (await native.getApiKey('rtzr_vito'))?.trim() ?? '';
      final v = RtzrVitoCredentials.parse(vito);
      if (v.isComplete) return '${v.clientId}:${v.clientSecret}';
    }
    if (parsed.clientSecret.isNotEmpty && id.isNotEmpty) return '$id:${parsed.clientSecret}';
    return primary;
  }

  String? _vitoToken;
  int _vitoTokenExpireAt = 0;

  Future<String> _transcribeRtzrVito({
    required Uint8List bytes,
    required String fileName,
    required SttSettings settings,
    required String apiKey,
    SttCancelToken? cancelToken,
    void Function(int pollAttempt)? onPoll,
  }) async {
    final creds = RtzrVitoCredentials.parse(apiKey);
    if (!creds.isComplete) {
      throw const SttException(
        'RTZR VITO는 Client ID와 Client Secret이 모두 필요해요. 설정에서 ‘Client ID:Client Secret’ 형식으로 입력해 주세요.',
      );
    }
    const base = 'https://openapi.vito.ai';
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    var token = _vitoToken ?? '';
    if (token.isEmpty || _vitoTokenExpireAt - 60 <= nowSec) {
      final auth = await _client.post(
        Uri.parse('$base/v1/authenticate'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: {
          'client_id': creds.clientId,
          'client_secret': creds.clientSecret,
        },
      ).timeout(httpTimeout);
      _checkCancelled(cancelToken);
      if (auth.statusCode < 200 || auth.statusCode >= 300) {
        throw SttException(
          'RTZR VITO 인증에 실패했어요 (HTTP ${auth.statusCode}). Client ID와 Client Secret을 확인해 주세요.',
          statusCode: auth.statusCode,
        );
      }
      final authJson = _decodeJsonMap(auth.body);
      token = (authJson['access_token'] as String?) ?? '';
      if (token.isEmpty) {
        throw const SttException('RTZR VITO 인증 토큰을 받지 못했어요.');
      }
      _vitoToken = token;
      _vitoTokenExpireAt = (authJson['expire_at'] as num?)?.toInt() ?? (nowSec + 3600);
    }

    final model = settings.effectiveModel.toLowerCase().contains('whisper') ? 'whisper' : 'sommers';
    final lang = settings.effectiveLanguage.toLowerCase();
    final config = <String, dynamic>{
      'model_name': model,
      'use_diarization': false,
      'domain': 'GENERAL',
    };
    if (lang == 'ko' || lang == 'ja') {
      config['language'] = lang;
    } else if (model == 'whisper') {
      config['language'] = 'detect';
    }

    final req = http.MultipartRequest('POST', Uri.parse('$base/v1/transcribe'))
      ..headers['Authorization'] = 'Bearer $token'
      ..fields['config'] = jsonEncode(config)
      ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: fileName));
    final submit = await _sendMultipart(req, creds.clientSecret, cancelToken);
    final jobId = (_decodeJsonMap(submit.body)['id'] as String?) ?? '';
    if (jobId.isEmpty) {
      throw const SttException('RTZR VITO 변환 작업 ID를 받지 못했어요.');
    }

    final pollUri = Uri.parse('$base/v1/transcribe/${Uri.encodeComponent(jobId)}');
    for (var attempt = 1; attempt <= assemblyMaxPolls; attempt++) {
      _checkCancelled(cancelToken);
      onPoll?.call(attempt);
      final poll = await _client.get(pollUri, headers: {'Authorization': 'Bearer $token'}).timeout(httpTimeout);
      _checkCancelled(cancelToken);
      _ensureOk(poll, creds.clientSecret);
      final json = _decodeJsonMap(poll.body);
      final status = (json['status'] as String?) ?? '';
      if (status == 'completed') {
        return parseRtzrVitoResponse(poll.body);
      }
      if (status == 'failed') {
        throw const SttException('RTZR VITO 변환에 실패했어요. 잠시 후 다시 시도해 주세요.');
      }
      await Future<void>.delayed(assemblyPollInterval);
    }
    throw const SttException('RTZR VITO 변환 시간이 초과되었습니다.');
  }

  static String parseRtzrVitoResponse(String body) {
    final map = _decodeJsonMap(body);
    final results = map['results'];
    if (results is! Map) return '';
    final utterances = results['utterances'];
    if (utterances is! List) return '';
    final texts = <String>[];
    for (final u in utterances) {
      if (u is Map && u['msg'] is String) {
        final t = (u['msg'] as String).trim();
        if (t.isNotEmpty) texts.add(t);
      }
    }
    return texts.join(' ').trim();
  }

  Future<String> _transcribeOpenAiCompatible({
    required Uri endpoint,
    required Uint8List bytes,
    required String fileName,
    required SttSettings settings,
    required String apiKey,
    SttCancelToken? cancelToken,
  }) async {
    final req = http.MultipartRequest('POST', endpoint)
      ..headers['Authorization'] = 'Bearer $apiKey'
      ..fields['model'] = settings.effectiveModel;
    final lang = settings.effectiveLanguage;
    if (lang.isNotEmpty && lang != 'auto') {
      req.fields['language'] = lang;
    }
    if (settings.prompt.trim().isNotEmpty) {
      req.fields['prompt'] = settings.prompt.trim();
    }
    req.files.add(http.MultipartFile.fromBytes('file', bytes, filename: fileName));

    final resp = await _sendMultipart(req, apiKey, cancelToken);
    return parseOpenAiResponse(resp.body);
  }

  Future<String> _transcribeGemini({
    required Uint8List bytes,
    required String mimeType,
    required SttSettings settings,
    required String apiKey,
    SttCancelToken? cancelToken,
  }) async {
    final model = Uri.encodeComponent(settings.effectiveModel);
    final endpoint = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
    );
    final langHint = settings.effectiveLanguage == 'ko'
        ? '한국어'
        : settings.effectiveLanguage;
    final extra = settings.prompt.trim().isEmpty
        ? ''
        : ' 참고 문맥: ${settings.prompt.trim()}';
    final instruction =
        '이 오디오($langHint 설교/음성 녹음)를 누락이나 요약 없이 자연스러운 문단과 구두점으로 정확하게 받아써 주세요. '
        '부가 설명 없이 받아쓰기 본문만 출력하세요.$extra';

    final payload = {
      'contents': [
        {
          'parts': [
            {'text': instruction},
            {
              'inline_data': {
                'mime_type': mimeType.isEmpty ? 'audio/mp4' : mimeType,
                'data': base64Encode(bytes),
              },
            },
          ],
        },
      ],
    };

    final resp = await _postJson(
      endpoint,
      headers: {
        'Content-Type': 'application/json',
        'x-goog-api-key': apiKey,
      },
      body: jsonEncode(payload),
      apiKey: apiKey,
      cancelToken: cancelToken,
    );
    return parseGeminiResponse(resp.body);
  }

  Future<String> _transcribeDeepgram({
    required Uint8List bytes,
    required String mimeType,
    required SttSettings settings,
    required String apiKey,
    SttCancelToken? cancelToken,
  }) async {
    final params = <String, String>{
      'model': settings.effectiveModel,
      'smart_format': 'true',
      'punctuate': 'true',
    };
    final lang = settings.effectiveLanguage;
    if (lang.isNotEmpty && lang != 'auto') {
      params['language'] = lang;
    } else {
      params['detect_language'] = 'true';
    }
    final endpoint = Uri.parse('https://api.deepgram.com/v1/listen')
        .replace(queryParameters: params);

    final resp = await _client.post(
      endpoint,
      headers: {
        'Authorization': 'Token $apiKey',
        'Content-Type': mimeType.isEmpty ? 'audio/mp4' : mimeType,
      },
      body: bytes,
    ).timeout(httpTimeout);
    _checkCancelled(cancelToken);
    _ensureOk(resp, apiKey);
    return parseDeepgramResponse(resp.body);
  }

  Future<String> _transcribeAssemblyAi({
    required Uint8List bytes,
    required SttSettings settings,
    required String apiKey,
    SttCancelToken? cancelToken,
    void Function(int pollAttempt)? onPoll,
  }) async {
    // 1. Upload audio binary
    final uploadResp = await _client.post(
      Uri.parse('https://api.assemblyai.com/v2/upload'),
      headers: {
        'Authorization': apiKey,
        'Content-Type': 'application/octet-stream',
      },
      body: bytes,
    ).timeout(httpTimeout);
    _checkCancelled(cancelToken);
    _ensureOk(uploadResp, apiKey);
    final uploadJson = _decodeJsonMap(uploadResp.body);
    final uploadUrl = (uploadJson['upload_url'] as String?) ?? '';
    if (uploadUrl.isEmpty) {
      throw const SttException('AssemblyAI 오디오 업로드 주소를 받지 못했어요.');
    }

    // 2. Create transcript job
    final createPayload = <String, dynamic>{
      'audio_url': uploadUrl,
      'speech_model': settings.effectiveModel,
    };
    final lang = settings.effectiveLanguage;
    if (lang.isNotEmpty && lang != 'auto') {
      createPayload['language_code'] = lang;
    } else {
      createPayload['language_detection'] = true;
    }

    final createResp = await _postJson(
      Uri.parse('https://api.assemblyai.com/v2/transcript'),
      headers: {
        'Authorization': apiKey,
        'Content-Type': 'application/json',
      },
      body: jsonEncode(createPayload),
      apiKey: apiKey,
      cancelToken: cancelToken,
    );
    final createJson = _decodeJsonMap(createResp.body);
    final transcriptId = (createJson['id'] as String?) ?? '';
    if (transcriptId.isEmpty) {
      throw const SttException('AssemblyAI 변환 작업 ID를 받지 못했어요.');
    }

    // 3. Poll until completed or error
    final pollUri = Uri.parse(
      'https://api.assemblyai.com/v2/transcript/${Uri.encodeComponent(transcriptId)}',
    );
    for (var attempt = 1; attempt <= assemblyMaxPolls; attempt++) {
      _checkCancelled(cancelToken);
      onPoll?.call(attempt);
      final pollResp = await _client.get(
        pollUri,
        headers: {'Authorization': apiKey},
      ).timeout(httpTimeout);
      _checkCancelled(cancelToken);
      _ensureOk(pollResp, apiKey);
      final pollJson = _decodeJsonMap(pollResp.body);
      final status = (pollJson['status'] as String?) ?? '';
      if (status == 'completed') {
        return parseAssemblyAiResponse(pollResp.body);
      }
      if (status == 'error') {
        final err = (pollJson['error'] as String?) ?? '변환에 실패했습니다.';
        throw SttException('AssemblyAI 오류: ${sanitizeError(err, apiKey)}');
      }
      await Future<void>.delayed(assemblyPollInterval);
    }
    throw const SttException('AssemblyAI 변환 시간이 초과되었습니다.');
  }

  Future<String> _transcribeElevenLabs({
    required Uint8List bytes,
    required String fileName,
    required SttSettings settings,
    required String apiKey,
    SttCancelToken? cancelToken,
  }) async {
    final endpoint = Uri.parse('https://api.elevenlabs.io/v1/speech-to-text');
    final req = http.MultipartRequest('POST', endpoint)
      ..headers['xi-api-key'] = apiKey
      ..fields['model_id'] = settings.effectiveModel;
    final lang = settings.effectiveLanguage;
    if (lang.isNotEmpty && lang != 'auto') {
      req.fields['language_code'] = lang;
    }
    req.files.add(http.MultipartFile.fromBytes('file', bytes, filename: fileName));

    final resp = await _sendMultipart(req, apiKey, cancelToken);
    return parseElevenLabsResponse(resp.body);
  }

  Future<String> _transcribeClova({
    required Uint8List bytes,
    required String fileName,
    required SttSettings settings,
    required String apiKey,
    SttCancelToken? cancelToken,
  }) async {
    final endpoint = SttProviderPresets.normalizeClovaEndpoint(settings.clovaInvokeUrl);
    final lang = settings.effectiveLanguage;
    final clovaLang = switch (lang.toLowerCase()) {
      'ko' || 'ko-kr' => 'ko-KR',
      'en' || 'en-us' => 'en-US',
      'ja' || 'ja-jp' => 'ja',
      _ => lang,
    };
    final paramsJson = jsonEncode({
      'language': clovaLang,
      'completion': 'sync',
    });
    final req = http.MultipartRequest('POST', endpoint)
      ..headers['X-CLOVASPEECH-API-KEY'] = apiKey
      ..fields['params'] = paramsJson
      ..files.add(http.MultipartFile.fromBytes('media', bytes, filename: fileName));

    final resp = await _sendMultipart(req, apiKey, cancelToken);
    return parseClovaResponse(resp.body);
  }

  Future<http.Response> _sendMultipart(
    http.MultipartRequest req,
    String apiKey,
    SttCancelToken? cancelToken,
  ) async {
    final streamed = await _client.send(req).timeout(httpTimeout);
    final resp = await http.Response.fromStream(streamed).timeout(httpTimeout);
    _checkCancelled(cancelToken);
    _ensureOk(resp, apiKey);
    return resp;
  }

  Future<http.Response> _postJson(
    Uri endpoint, {
    required Map<String, String> headers,
    required String body,
    required String apiKey,
    SttCancelToken? cancelToken,
  }) async {
    final resp =
        await _client.post(endpoint, headers: headers, body: body).timeout(httpTimeout);
    _checkCancelled(cancelToken);
    _ensureOk(resp, apiKey);
    return resp;
  }

  void _checkCancelled(SttCancelToken? token) {
    if (token?.isCancelled == true) {
      throw const SttCancelledException();
    }
  }

  void _ensureOk(http.Response resp, String apiKey) {
    if (resp.statusCode >= 200 && resp.statusCode < 300) return;
    String detail = '';
    try {
      final decoded = jsonDecode(resp.body);
      if (decoded is Map) {
        final err = decoded['error'];
        if (err is Map && err['message'] is String) {
          detail = err['message'] as String;
        } else if (err is String) {
          detail = err;
        } else if (decoded['message'] is String) {
          detail = decoded['message'] as String;
        } else if (decoded['detail'] is String) {
          detail = decoded['detail'] as String;
        }
      }
    } catch (_) {
      detail = resp.body;
    }
    final safeDetail = sanitizeError(detail, apiKey);
    if (resp.statusCode == 401 || resp.statusCode == 403) {
      throw SttException(
        'API 키 인증에 실패했어요 (HTTP ${resp.statusCode}). 키와 권한을 확인해 주세요.',
        statusCode: resp.statusCode,
      );
    }
    throw SttException(
      safeDetail.isEmpty
          ? 'STT 요청에 실패했어요 (HTTP ${resp.statusCode}).'
          : 'STT 요청 실패 (HTTP ${resp.statusCode}): $safeDetail',
      statusCode: resp.statusCode,
    );
  }

  static Map<String, dynamic> _decodeJsonMap(String body) {
    final decoded = jsonDecode(body);
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    throw const SttException('STT 응답 형식이 올바르지 않습니다.');
  }

  // ---- Provider response parsers (public for unit testing) ----

  static String parseOpenAiResponse(String body) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return '';
    try {
      final map = _decodeJsonMap(trimmed);
      return ((map['text'] as String?) ?? '').trim();
    } catch (_) {
      return trimmed;
    }
  }

  static String parseGeminiResponse(String body) {
    final map = _decodeJsonMap(body);
    final candidates = map['candidates'];
    if (candidates is! List || candidates.isEmpty) return '';
    final first = candidates.first;
    if (first is! Map) return '';
    final content = first['content'];
    if (content is! Map) return '';
    final parts = content['parts'];
    if (parts is! List) return '';
    final texts = <String>[];
    for (final p in parts) {
      if (p is Map && p['text'] is String) {
        final t = (p['text'] as String).trim();
        if (t.isNotEmpty) texts.add(t);
      }
    }
    return texts.join('\n').trim();
  }

  static String parseDeepgramResponse(String body) {
    final map = _decodeJsonMap(body);
    final results = map['results'];
    if (results is! Map) return '';
    final channels = results['channels'];
    if (channels is! List || channels.isEmpty) return '';
    final first = channels.first;
    if (first is! Map) return '';
    final alts = first['alternatives'];
    if (alts is! List || alts.isEmpty) return '';
    final alt = alts.first;
    if (alt is! Map) return '';
    final paragraphs = alt['paragraphs'];
    if (paragraphs is Map && paragraphs['transcript'] is String) {
      final pt = (paragraphs['transcript'] as String).trim();
      if (pt.isNotEmpty) return pt;
    }
    return ((alt['transcript'] as String?) ?? '').trim();
  }

  static String parseAssemblyAiResponse(String body) {
    final map = _decodeJsonMap(body);
    return ((map['text'] as String?) ?? '').trim();
  }

  static String parseElevenLabsResponse(String body) {
    final map = _decodeJsonMap(body);
    return ((map['text'] as String?) ?? '').trim();
  }

  static String parseClovaResponse(String body) {
    final map = _decodeJsonMap(body);
    final direct = (map['text'] as String?)?.trim() ?? '';
    if (direct.isNotEmpty) return direct;
    final segments = map['segments'];
    if (segments is List) {
      final texts = <String>[];
      for (final seg in segments) {
        if (seg is Map && seg['text'] is String) {
          final t = (seg['text'] as String).trim();
          if (t.isNotEmpty) texts.add(t);
        }
      }
      return texts.join(' ').trim();
    }
    return '';
  }

  static String _fileNameForChunk(String path, String mimeType, int index) {
    final baseName = path.split(RegExp(r'[/\\]')).last;
    if (baseName.contains('.')) return baseName;
    final ext = switch (mimeType) {
      'audio/mpeg' => 'mp3',
      'audio/wav' || 'audio/x-wav' => 'wav',
      'audio/ogg' => 'ogg',
      'audio/webm' => 'webm',
      _ => 'm4a',
    };
    return 'chunk_$index.$ext';
  }
}
