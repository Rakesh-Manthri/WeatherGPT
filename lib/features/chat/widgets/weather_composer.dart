import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import '../../../core/localization/language_picker_sheet.dart';
import '../../../core/localization/locale_service.dart';
import '../../../core/ui/weather_style.dart';
import 'weather_prompts.dart';

class WeatherComposer extends StatefulWidget {
  const WeatherComposer({
    super.key,
    required this.controller,
    required this.onSend,
    this.focusNode,
    this.onVoice,
    this.onToggleIncognito,
    this.incognito = false,
    this.busy = false,
    this.followUp = false,
    this.compact = false,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final ValueChanged<String> onSend;
  final VoidCallback? onVoice;
  final VoidCallback? onToggleIncognito;
  final bool incognito;
  final bool busy;
  final bool followUp;
  final bool compact;

  @override
  State<WeatherComposer> createState() => _WeatherComposerState();
}

class _WeatherComposerState extends State<WeatherComposer> {
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _isListening = false;
  bool _speechAvailable = false;
  String _initialTextBeforeSpeech = '';

  @override
  void dispose() {
    _speech.stop();
    super.dispose();
  }

  Future<void> _toggleListening() async {
    if (_isListening) {
      await _speech.stop();
      if (mounted) setState(() => _isListening = false);
      return;
    }

    if (!_speechAvailable) {
      try {
        _speechAvailable = await _speech.initialize(
          onStatus: (status) {
            debugPrint('Inline STT Status: $status');
            if (status == 'done' || status == 'notListening') {
              if (mounted) setState(() => _isListening = false);
            }
          },
          onError: (errorNotification) {
            debugPrint('Inline STT Error: ${errorNotification.errorMsg}');
            if (mounted) setState(() => _isListening = false);
          },
        );
      } catch (e) {
        debugPrint('Error initializing STT: $e');
        _speechAvailable = false;
      }
    }

    if (!mounted) return;
    if (_speechAvailable) {
      _initialTextBeforeSpeech = widget.controller.text;
      setState(() => _isListening = true);

      try {
        await _speech.listen(
          listenOptions: stt.SpeechListenOptions(
            localeId: LocaleService.currentLanguage.sttLocale,
            partialResults: true,
          ),
          onResult: (result) {
            if (mounted && _isListening) {
              final recognized = result.recognizedWords;
              if (recognized.isNotEmpty) {
                final newText = _initialTextBeforeSpeech.trim().isEmpty
                    ? recognized
                    : '$_initialTextBeforeSpeech $recognized';
                widget.controller.text = newText;
                widget.controller.selection = TextSelection.fromPosition(
                  TextPosition(offset: widget.controller.text.length),
                );
              }
            }
          },
        );
      } catch (e) {
        debugPrint('Error starting STT listen: $e');
        if (mounted) setState(() => _isListening = false);
      }
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Speech recognition not available or microphone permission denied',
            ),
            duration: Duration(seconds: 2),
          ),
        );
      }
    }
  }

  void _send(String text) {
    if (widget.busy || text.trim().isEmpty) return;
    if (_isListening) {
      _speech.stop();
      setState(() => _isListening = false);
    }
    widget.onSend(text.trim());
  }

  Future<void> _pickPrompt() async {
    FocusScope.of(context).unfocus();
    final prompt = await choosePrompt(context);
    if (mounted && prompt != null) _send(prompt);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: const Color(0xFFDADDD7)),
        borderRadius: BorderRadius.circular(23),
        boxShadow: const [
          BoxShadow(
            color: Color(0x090F3028),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
          BoxShadow(
            color: Color(0x080D2420),
            blurRadius: 3,
            offset: Offset(0, 1),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: widget.controller,
            focusNode: widget.focusNode,
            textInputAction: TextInputAction.send,
            textCapitalization: TextCapitalization.sentences,
            maxLines: widget.compact ? 1 : 4,
            minLines: 1,
            cursorColor: WeatherStyle.teal,
            onSubmitted: _send,
            decoration: InputDecoration(
              hintText: _isListening
                  ? 'Listening…'
                  : widget.followUp
                  ? 'Ask a follow-up…'
                  : 'Ask weather...',
              hintStyle: const TextStyle(color: WeatherStyle.muted),
              border: InputBorder.none,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 11,
                vertical: 10,
              ),
            ),
            style: const TextStyle(
              color: WeatherStyle.ink,
              fontSize: 17,
              height: 1.35,
              letterSpacing: -.3,
            ),
          ),
          if (!widget.compact && !widget.followUp) const SizedBox(height: 14),
          Row(
            children: [
              if (widget.onToggleIncognito != null) ...[
                IconButton(
                  tooltip: 'Explore questions',
                  onPressed: widget.busy ? null : _pickPrompt,
                  icon: const Icon(Icons.add_rounded, size: 24),
                ),
                const Expanded(child: _LanguageButton()),
                IconButton(
                  tooltip: widget.incognito
                      ? 'Turn off incognito'
                      : 'Start incognito chat',
                  isSelected: widget.incognito,
                  icon: const Icon(Icons.visibility_off_outlined, size: 21),
                  selectedIcon: const Icon(
                    Icons.visibility_off_rounded,
                    color: WeatherStyle.teal,
                    size: 21,
                  ),
                  onPressed: widget.onToggleIncognito,
                ),
              ] else
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Tooltip(
                      message: 'Explore questions',
                      child: TextButton.icon(
                        onPressed: widget.busy ? null : _pickPrompt,
                        icon: const Icon(Icons.add_rounded, size: 22),
                        label: const Text(
                          'Questions',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                ),
              IconButton(
                tooltip: _isListening ? 'Stop listening' : 'Ask by voice',
                onPressed: widget.busy ? null : _toggleListening,
                icon: Icon(
                  _isListening
                      ? Icons.stop_circle_outlined
                      : Icons.mic_none_rounded,
                  color: _isListening ? Colors.red : WeatherStyle.ink,
                ),
              ),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: widget.controller,
                builder: (context, value, _) {
                  final hasText = value.text.trim().isNotEmpty;
                  final voice =
                      !hasText && widget.onVoice != null && !_isListening;
                  return IconButton.filled(
                    style: IconButton.styleFrom(
                      backgroundColor: WeatherStyle.teal,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: WeatherStyle.line,
                    ),
                    tooltip: voice ? 'Voice assistant' : 'Send message',
                    onPressed: widget.busy
                        ? null
                        : voice
                        ? widget.onVoice
                        : hasText
                        ? () => _send(value.text)
                        : null,
                    icon: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 150),
                      child: voice
                          ? const Icon(
                              Icons.graphic_eq_rounded,
                              key: ValueKey('wave_btn'),
                            )
                          : const Icon(
                              Icons.arrow_upward_rounded,
                              key: ValueKey('enter_btn'),
                            ),
                    ),
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LanguageButton extends StatelessWidget {
  const _LanguageButton();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppLanguage>(
      valueListenable: LocaleService.currentLanguageNotifier,
      builder: (context, language, _) => LayoutBuilder(
        builder: (context, constraints) {
          final small = constraints.maxWidth < 100;
          return Align(
            alignment: Alignment.centerLeft,
            child: Tooltip(
              message: 'Language, ${language.englishName}',
              child: TextButton(
                style: TextButton.styleFrom(
                  padding: EdgeInsets.symmetric(horizontal: small ? 5 : 10),
                  backgroundColor: WeatherStyle.soft,
                  minimumSize: const Size(0, 36),
                  foregroundColor: WeatherStyle.teal,
                ),
                onPressed: () => LanguagePickerSheet.show(context),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.language_rounded, size: 17),
                    if (!small) ...[
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          language.name,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                    const Icon(Icons.expand_more_rounded, size: 16),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
