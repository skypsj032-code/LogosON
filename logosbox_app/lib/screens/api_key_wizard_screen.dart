import '../widgets/mini_player_dock.dart';
import '../widgets/logos_motion.dart';
import '../widgets/tab_swipe_navigation.dart';
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';
import '../services/sermon_ai.dart';
import '../services/stt_models.dart';
import '../services/stt_service.dart';
import '../services/stt_transcript_store.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';
import 'sermon_review_screen.dart' show openExternalUrl, showLogosSnack;

/// 5.26.207: live key check. The key is sent only in a request header and is
/// never logged; error text is sanitized before display.
class ApiKeyConnectionTester {
  const ApiKeyConnectionTester({this.client});
  final http.Client? client;

  Future<String> test(SttProviderId provider, String key) async {
    final k = key.trim();
    if (k.isEmpty) return 'API 키를 먼저 입력하거나 저장해 주세요.';
    final c = client ?? http.Client();
    try {
      final http.Response resp;
      switch (provider) {
        case SttProviderId.gemini:
          resp = await c.get(
            Uri.parse('https://generativelanguage.googleapis.com/v1beta/models?pageSize=1'),
            headers: {'x-goog-api-key': k},
          ).timeout(const Duration(seconds: 15));
        case SttProviderId.groq:
          resp = await c.get(
            Uri.parse('https://api.groq.com/openai/v1/models'),
            headers: {'Authorization': 'Bearer $k'},
          ).timeout(const Duration(seconds: 15));
        case SttProviderId.openai:
          resp = await c.get(
            Uri.parse('https://api.openai.com/v1/models'),
            headers: {'Authorization': 'Bearer $k'},
          ).timeout(const Duration(seconds: 15));
        default:
          return '이 제공자는 받아쓰기 설정 화면에서 확인해 주세요.';
      }
      final name = SttProviderPresets.byId(provider).shortName;
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        return '연결 성공! $name 키를 바로 사용할 수 있어요.';
      }
      if (resp.statusCode == 400 || resp.statusCode == 401 || resp.statusCode == 403) {
        return '연결 실패: $name 키가 올바르지 않거나 권한이 없어요. 키를 다시 복사해 주세요.';
      }
      if (resp.statusCode == 429) {
        return '연결은 됐지만 $name 사용량 한도에 걸렸어요. 잠시 후 다시 시도해 주세요.';
      }
      return '연결 실패: $name 서버 응답 코드 ${resp.statusCode}';
    } on TimeoutException {
      return '연결 시간이 초과됐어요. 네트워크 상태를 확인해 주세요.';
    } catch (e) {
      return '연결하지 못했어요: ${SttService.sanitizeError(e.toString(), k)}';
    } finally {
      if (client == null) c.close();
    }
  }
}

/// 5.26.207: 30-second API key onboarding wizard.
class ApiKeyWizardScreen extends StatefulWidget {
  const ApiKeyWizardScreen({super.key, this.tester});
  final ApiKeyConnectionTester? tester;

  @override
  State<ApiKeyWizardScreen> createState() => _ApiKeyWizardScreenState();
}

class _ApiKeyWizardScreenState extends State<ApiKeyWizardScreen> with WidgetsBindingObserver {
  final TextEditingController _keyCtrl = TextEditingController();
  final TextEditingController _receiveCtrl = TextEditingController();
  SttProviderId _provider = SttProviderId.gemini;
  String? _detectedLabel;
  String? _testResult;
  bool _testing = false;
  bool _saving = false;
  String? _sharePayload;
  SttProviderId? _shareProvider;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _detectClipboard(silent: true));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _keyCtrl.dispose();
    _receiveCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _detectClipboard(silent: true);
  }

  Future<void> _detectClipboard({bool silent = false}) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = data?.text ?? '';
    final payload = ApiKeyQrPayload.decode(text);
    if (payload != null) {
      setState(() {
        _provider = payload.provider;
        _keyCtrl.text = payload.key;
        _detectedLabel = '가족 전송 코드에서 ${SttProviderPresets.byId(payload.provider).shortName} 키를 찾았어요.';
        _testResult = null;
      });
      return;
    }
    final found = detectApiKeyFromClipboard(text);
    if (found == null) {
      if (!silent) showLogosSnack(context, '클립보드에서 API 키(AIza…, gsk_…, sk-…)를 찾지 못했어요.');
      return;
    }
    if (_keyCtrl.text.trim() == found.key && _provider == found.provider) return;
    setState(() {
      _provider = found.provider;
      _keyCtrl.text = found.key;
      _detectedLabel =
          '클립보드에서 ${SttProviderPresets.byId(found.provider).shortName} 키를 찾아 제공자와 기본 모델(${found.defaultModel})을 자동으로 골랐어요.';
      _testResult = null;
    });
  }

  Future<void> _save() async {
    final key = _keyCtrl.text.trim();
    if (key.isEmpty) {
      showLogosSnack(context, 'API 키를 입력해 주세요.');
      return;
    }
    setState(() => _saving = true);
    try {
      final bridge = AppStateScope.of(context).nativeBridge;
      final ok = await bridge.sttSaveKey(_provider.wireId, key);
      if (ok) {
        final store = await SttTranscriptStore.open();
        final preset = SttProviderPresets.byId(_provider);
        await store.saveSettings(store.loadSettings().copyWith(
          providerId: _provider,
          model: preset.defaultModel,
        ));
      }
      if (!mounted) return;
      showLogosSnack(
        context,
        ok ? '${SttProviderPresets.byId(_provider).shortName} 키를 기기 보안 저장소에 저장했어요.' : 'API 키를 저장하지 못했어요.',
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _test() async {
    if (_testing) return;
    setState(() {
      _testing = true;
      _testResult = null;
    });
    var key = _keyCtrl.text.trim();
    if (key.isEmpty) {
      key = (await AppStateScope.of(context).nativeBridge.sttGetKey(_provider.wireId))?.trim() ?? '';
    }
    final result = await (widget.tester ?? const ApiKeyConnectionTester()).test(_provider, key);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _testResult = result;
    });
  }

  Future<void> _prepareShare() async {
    final bridge = AppStateScope.of(context).nativeBridge;
    for (final p in [SttProviderId.gemini, SttProviderId.groq, SttProviderId.openai]) {
      final key = (await bridge.sttGetKey(p.wireId))?.trim() ?? '';
      if (key.isNotEmpty) {
        if (!mounted) return;
        setState(() {
          _sharePayload = ApiKeyQrPayload(p, key).encode();
          _shareProvider = p;
        });
        return;
      }
    }
    if (mounted) showLogosSnack(context, '저장된 Gemini · Groq · OpenAI 키가 없어요. 먼저 키를 저장해 주세요.');
  }

  Future<void> _applyReceived() async {
    final raw = _receiveCtrl.text.trim();
    final payload = ApiKeyQrPayload.decode(raw);
    final detected = payload == null ? detectApiKeyFromClipboard(raw) : null;
    final provider = payload?.provider ?? detected?.provider;
    final key = payload?.key ?? detected?.key;
    if (provider == null || key == null) {
      showLogosSnack(context, '전송 코드나 API 키를 알아보지 못했어요.');
      return;
    }
    final ok = await AppStateScope.of(context).nativeBridge.sttSaveKey(provider.wireId, key);
    if (!mounted) return;
    if (ok) _receiveCtrl.clear();
    showLogosSnack(
      context,
      ok ? '${SttProviderPresets.byId(provider).shortName} 키를 받아 보안 저장소에 저장했어요.' : 'API 키를 저장하지 못했어요.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final preset = SttProviderPresets.byId(_provider);
    return SwipeBackRegion(
      child: Scaffold(
      backgroundColor: c.canvas,
      body: Column(
        children: [
          SanctuaryHeader(
            title: '30초 API 키 연동',
            onBack: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MiniPlayerClearance.of(context)),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SanctuaryCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text('1. 무료 키 받기', style: TextStyle(fontWeight: FontWeight.w800, color: c.ink)),
                              const SizedBox(height: 6),
                              Text(
                                'Google AI Studio에서 Google 계정으로 로그인하면 Gemini API 키를 무료로 만들 수 있어요. 만든 키를 복사한 뒤 앱으로 돌아오세요.',
                                style: TextStyle(fontSize: 13.5, height: 1.5, color: c.secondary),
                              ),
                              const SizedBox(height: 10),
                              FilledButton.icon(
                                key: const ValueKey('wizard-open-aistudio'),
                                onPressed: () => openExternalUrl(ZeroKeyPromptBuilder.aiStudioKeyUrl),
                                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                                label: const Text('Google AI Studio 키 발급 열기'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        SanctuaryCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text('2. 키 붙여넣기 · 자동 감지', style: TextStyle(fontWeight: FontWeight.w800, color: c.ink)),
                              const SizedBox(height: 10),
                              OutlinedButton.icon(
                                key: const ValueKey('wizard-detect-clipboard'),
                                onPressed: () => _detectClipboard(),
                                icon: const Icon(Icons.content_paste_rounded, size: 18),
                                label: const Text('클립보드에서 키 찾기'),
                              ),
                              if (_detectedLabel != null) ...[
                                const SizedBox(height: 8),
                                Text(
                                  _detectedLabel!,
                                  key: const ValueKey('wizard-detected-label'),
                                  style: TextStyle(fontSize: 13, color: c.accent),
                                ),
                              ],
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                children: [
                                  for (final p in [SttProviderId.gemini, SttProviderId.groq, SttProviderId.openai])
                                    SanctuaryFilterChip(
                                      key: ValueKey('wizard-provider-${p.wireId}'),
                                      label: SttProviderPresets.byId(p).shortName,
                                      selected: _provider == p,
                                      onTap: () => setState(() {
                                        _provider = p;
                                        _testResult = null;
                                      }),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '선택된 AI: ${preset.shortName} · 기본 모델 ${preset.defaultModel}',
                                key: const ValueKey('wizard-selected-provider'),
                                style: TextStyle(fontSize: 12.5, color: c.secondary),
                              ),
                              const SizedBox(height: 10),
                              TextField(
                                key: const ValueKey('wizard-key-input'),
                                controller: _keyCtrl,
                                obscureText: true,
                                autocorrect: false,
                                enableSuggestions: false,
                                decoration: InputDecoration(
                                  labelText: 'API 키',
                                  hintText: preset.keyHint,
                                  border: const OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: 10),
                              FilledButton.icon(
                                key: const ValueKey('wizard-save-key'),
                                onPressed: _saving ? null : _save,
                                icon: const Icon(Icons.lock_rounded, size: 18),
                                label: const Text('보안 저장소에 저장'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        SanctuaryCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text('3. 연결 테스트', style: TextStyle(fontWeight: FontWeight.w800, color: c.ink)),
                              const SizedBox(height: 10),
                              OutlinedButton.icon(
                                key: const ValueKey('wizard-test-connection'),
                                onPressed: _testing ? null : _test,
                                icon: MorphingIcon(
                                  busy: _testing,
                                  size: 18,
                                  icon: const Icon(Icons.wifi_tethering_rounded, size: 18),
                                ),
                                label: Text(_testing ? '확인 중…' : '연결 테스트'),
                              ),
                              if (_testResult != null) ...[
                                const SizedBox(height: 8),
                                Text(
                                  _testResult!,
                                  key: const ValueKey('wizard-test-result'),
                                  style: TextStyle(fontSize: 13.5, color: c.ink),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        SanctuaryCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text('가족·어르신 폰으로 키 전달', style: TextStyle(fontWeight: FontWeight.w800, color: c.ink)),
                              const SizedBox(height: 6),
                              Text(
                                '저장된 키를 전송 코드로 만들어 가족에게 보여 주거나 복사해 전달할 수 있어요. 받는 폰에서는 코드를 붙여넣으면 보안 저장소에 저장돼요. 키는 기기 안에서만 다뤄요.',
                                style: TextStyle(fontSize: 13, height: 1.5, color: c.secondary),
                              ),
                              const SizedBox(height: 10),
                              OutlinedButton.icon(
                                key: const ValueKey('wizard-make-transfer-code'),
                                onPressed: _prepareShare,
                                icon: const Icon(Icons.qr_code_rounded, size: 18),
                                label: const Text('내 키 전송 코드 만들기'),
                              ),
                              if (_sharePayload != null) ...[
                                const SizedBox(height: 10),
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: c.surfaceMuted,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: SelectableText(
                                    _sharePayload!,
                                    key: const ValueKey('wizard-transfer-code'),
                                    style: TextStyle(fontFamily: 'monospace', fontSize: 13, color: c.ink),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '${SttProviderPresets.byId(_shareProvider ?? _provider).shortName} 키 전송 코드예요. 다른 사람에게 보이지 않게 전달해 주세요.',
                                  style: TextStyle(fontSize: 12, color: c.tertiary),
                                ),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    key: const ValueKey('wizard-copy-transfer-code'),
                                    onPressed: () async {
                                      await Clipboard.setData(ClipboardData(text: _sharePayload!));
                                      if (context.mounted) showLogosSnack(context, '전송 코드를 복사했어요.');
                                    },
                                    icon: const Icon(Icons.copy_rounded, size: 17),
                                    label: const Text('전송 코드 복사'),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 8),
                              TextField(
                                key: const ValueKey('wizard-receive-input'),
                                controller: _receiveCtrl,
                                obscureText: true,
                                autocorrect: false,
                                enableSuggestions: false,
                                decoration: const InputDecoration(
                                  labelText: '받은 전송 코드 붙여넣기',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: 8),
                              FilledButton.tonal(
                                key: const ValueKey('wizard-apply-received'),
                                onPressed: _applyReceived,
                                child: const Text('받은 키 저장'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
    );
  }
}
