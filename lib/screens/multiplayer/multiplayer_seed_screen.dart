import 'dart:math';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/app_colors.dart';
import '../../core/app_themes.dart';
import '../../core/audio_haptic_helper.dart';
import '../../l10n/app_localizations.dart';
import '../../main.dart';
import '../game/game_screen.dart';

class MultiplayerSeedScreen extends ConsumerStatefulWidget {
  const MultiplayerSeedScreen({super.key});

  @override
  ConsumerState<MultiplayerSeedScreen> createState() =>
      _MultiplayerSeedScreenState();
}

class _MultiplayerSeedScreenState extends ConsumerState<MultiplayerSeedScreen> {
  static const _diffTags = {
    'easy': 'EZ',
    'medium': 'MD',
    'hard': 'HD',
    'master': 'MS',
    'expert': 'EX',
  };
  static const _tagDiffs = {
    'EZ': 'easy',
    'MD': 'medium',
    'HD': 'hard',
    'MS': 'master',
    'EX': 'expert',
  };
  static final _taggedCodeRe = RegExp(r'^(?:ROOM|AE)-(EZ|MD|HD|MS|EX)-(\d+)$');

  late int _codeNum;
  late String _roomCode;
  String _difficulty = 'medium';
  final _inputController = TextEditingController();
  String? _inputError;

  @override
  void initState() {
    super.initState();
    _generateNewRoomCode();
  }

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  void _generateNewRoomCode() {
    final rng = Random();
    _codeNum = rng.nextInt(899999) + 100000;
    _roomCode = 'ROOM-${_diffTags[_difficulty]}-$_codeNum';
    if (mounted) setState(() {});
  }

  void _selectDifficulty(String difficulty) {
    AudioHapticHelper.playClick();
    setState(() {
      _difficulty = difficulty;
      _roomCode = 'ROOM-${_diffTags[difficulty]}-$_codeNum';
    });
  }

  (String, int) _parseRoomCode(String code) {
    final upper = code.trim().toUpperCase();
    final match = _taggedCodeRe.firstMatch(upper);
    if (match != null) {
      final diff = _tagDiffs[match.group(1)!] ?? _difficulty;
      final parsed = int.tryParse(match.group(2)!);
      if (parsed != null && parsed > 0) return (diff, parsed);
    }
    final cleaned = upper.replaceAll('ROOM-', '').replaceAll('AE-', '');
    if (cleaned.isEmpty) return (_difficulty, 1);
    final parsed = int.tryParse(cleaned);
    if (parsed != null && parsed > 0) return (_difficulty, parsed);
    return (_difficulty, (cleaned.hashCode.abs() % 999999) + 1);
  }

  void _playRoom(String code) {
    AudioHapticHelper.playClick();
    final (difficulty, seed) = _parseRoomCode(code);
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => GameScreen(
          level: seed,
          isRandom: true,
          randomDifficulty: difficulty,
          randomSeed: seed,
        ),
      ),
    );
  }

  void _copyRoomCode() {
    AudioHapticHelper.playClick();
    final l10n = AppLocalizations.of(context)!;
    Clipboard.setData(ClipboardData(text: _roomCode));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.roomCodeCopied(_roomCode)),
        backgroundColor: AppColors.surfaceLight,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final progress = ref.watch(progressRepositoryProvider);
    final themeColors = AppThemes.getThemeColors(progress.selectedTheme);
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: themeColors.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          l10n.multiplayerTitle,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            color: themeColors.textPrimary,
            letterSpacing: 2,
          ),
        ),
        centerTitle: true,
      ),
      body: Container(
        decoration: BoxDecoration(gradient: themeColors.bgGradient),
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: themeColors.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: themeColors.accentColor.withValues(alpha: 0.4),
                    width: 1.5,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.groups_rounded,
                          color: themeColors.accentColor,
                          size: 24,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          l10n.hostRoomTitle,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: themeColors.textPrimary,
                            letterSpacing: 1.5,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      l10n.hostRoomDesc,
                      style: TextStyle(
                        fontSize: 13,
                        color: themeColors.textSecondary,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final entry in [
                          ('easy', l10n.difficultyEasy),
                          ('medium', l10n.difficultyMedium),
                          ('hard', l10n.difficultyHard),
                          ('master', l10n.difficultyMaster),
                          ('expert', l10n.difficultyExpert),
                        ])
                          ChoiceChip(
                            label: Text(entry.$2),
                            selected: _difficulty == entry.$1,
                            onSelected: (_) => _selectDifficulty(entry.$1),
                            selectedColor: themeColors.accentColor,
                            backgroundColor: themeColors.surfaceLight,
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: _difficulty == entry.$1
                                  ? Colors.black
                                  : themeColors.textPrimary,
                            ),
                            side: BorderSide.none,
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: themeColors.surfaceLight,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                _roomCode,
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                  color: themeColors.accentColor,
                                  letterSpacing: 1.5,
                                ),
                              ),
                            ),
                          ),
                          Row(
                            children: [
                              IconButton(
                                icon: Icon(
                                  Icons.refresh,
                                  color: themeColors.textSecondary,
                                ),
                                tooltip: l10n.tooltipNewCode,
                                onPressed: () {
                                  AudioHapticHelper.playClick();
                                  _generateNewRoomCode();
                                },
                              ),
                              IconButton(
                                icon: Icon(
                                  Icons.copy,
                                  color: themeColors.textPrimary,
                                ),
                                tooltip: l10n.tooltipCopyCode,
                                onPressed: _copyRoomCode,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: themeColors.accentColor,
                        foregroundColor: Colors.black,
                        minimumSize: const Size(double.infinity, 50),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () => _playRoom(_roomCode),
                      icon: const Icon(Icons.play_arrow_rounded, size: 24),
                      label: Text(
                        l10n.startMatch,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: themeColors.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: themeColors.surfaceLight,
                    width: 1.5,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.meeting_room_rounded,
                          color: themeColors.accentColor,
                          size: 24,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          l10n.joinRoomTitle,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: themeColors.textPrimary,
                            letterSpacing: 1.5,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      l10n.joinRoomDesc,
                      style: TextStyle(
                        fontSize: 13,
                        color: themeColors.textSecondary,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _inputController,
                      style: TextStyle(
                        color: themeColors.textPrimary,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.5,
                      ),
                      decoration: InputDecoration(
                        hintText: l10n.joinRoomHint,
                        hintStyle: TextStyle(
                          color: themeColors.textMuted,
                          letterSpacing: 1.0,
                        ),
                        filled: true,
                        fillColor: themeColors.surfaceLight,
                        errorText: _inputError,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(
                            color: themeColors.accentColor,
                            width: 1.5,
                          ),
                        ),
                        suffixIcon: IconButton(
                          icon: Icon(
                            Icons.paste,
                            color: themeColors.textSecondary,
                          ),
                          onPressed: () async {
                            final data = await Clipboard.getData('text/plain');
                            if (data?.text != null) {
                              _inputController.text = data!.text!;
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: themeColors.surfaceLight,
                        foregroundColor: themeColors.textPrimary,
                        minimumSize: const Size(double.infinity, 50),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(
                            color: themeColors.accentColor,
                            width: 1.5,
                          ),
                        ),
                      ),
                      onPressed: () {
                        final text = _inputController.text.trim();
                        if (text.isEmpty) {
                          setState(() {
                            _inputError = l10n.joinRoomErrorEmpty;
                          });
                          return;
                        }
                        setState(() {
                          _inputError = null;
                        });
                        _playRoom(text);
                      },
                      icon: const Icon(Icons.sports_esports_rounded, size: 24),
                      label: Text(
                        l10n.joinMatch,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
