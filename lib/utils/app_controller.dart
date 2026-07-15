import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AppAccentColor {
  const AppAccentColor({
    required this.id,
    required this.title,
    required this.color,
  });

  final String id;
  final String title;
  final Color color;
}

class AppController extends ChangeNotifier {
  AppController._();

  static final AppController instance = AppController._();

  static const MethodChannel _preferencesChannel = MethodChannel(
    'mentorix/app_preferences',
  );

  static const accentColors = <AppAccentColor>[
    AppAccentColor(
      id: 'navy',
      title: 'Темно-синій',
      color: Color(0xFF1D2A52),
    ),
    AppAccentColor(
      id: 'blue',
      title: 'Синій',
      color: Color(0xFF2563EB),
    ),
    AppAccentColor(
      id: 'cyan',
      title: 'Блакитний',
      color: Color(0xFF0891B2),
    ),
    AppAccentColor(
      id: 'teal',
      title: 'Бірюзовий',
      color: Color(0xFF0F766E),
    ),
    AppAccentColor(
      id: 'green',
      title: 'Зелений',
      color: Color(0xFF16A34A),
    ),
    AppAccentColor(
      id: 'lime',
      title: 'Лаймовий',
      color: Color(0xFF65A30D),
    ),
    AppAccentColor(
      id: 'yellow',
      title: 'Жовтий',
      color: Color(0xFFCA8A04),
    ),
    AppAccentColor(
      id: 'orange',
      title: 'Помаранчевий',
      color: Color(0xFFEA580C),
    ),
    AppAccentColor(
      id: 'red',
      title: 'Червоний',
      color: Color(0xFFDC2626),
    ),
    AppAccentColor(
      id: 'rose',
      title: 'Рожевий',
      color: Color(0xFFE11D48),
    ),
    AppAccentColor(
      id: 'pink',
      title: 'Малиновий',
      color: Color(0xFFDB2777),
    ),
    AppAccentColor(
      id: 'purple',
      title: 'Пурпуровий',
      color: Color(0xFF9333EA),
    ),
    AppAccentColor(
      id: 'violet',
      title: 'Фіолетовий',
      color: Color(0xFF7C3AED),
    ),
    AppAccentColor(
      id: 'indigo',
      title: 'Індиго',
      color: Color(0xFF4F46E5),
    ),
    AppAccentColor(
      id: 'slate',
      title: 'Сірий',
      color: Color(0xFF475569),
    ),
    AppAccentColor(
      id: 'brown',
      title: 'Коричневий',
      color: Color(0xFF795548),
    ),
  ];

  ThemeMode _themeMode = ThemeMode.light;
  int _accentColorIndex = 13;
  bool _isLoaded = false;

  ThemeMode get themeMode => _themeMode;
  int get accentColorIndex => _accentColorIndex;
  Color get accentColor => accentColors[_accentColorIndex].color;
  bool get isLoaded => _isLoaded;
  bool get isDarkMode => _themeMode == ThemeMode.dark;

  Future<void> load() async {
    try {
      final stored = await _preferencesChannel.invokeMapMethod<String, dynamic>(
        'loadPreferences',
      );
      _themeMode = stored?['themeMode'] == 'dark'
          ? ThemeMode.dark
          : ThemeMode.light;

      final storedColor = stored?['accentColor'];
      if (storedColor is num) {
        final colorValue = storedColor.toInt();
        final index = accentColors.indexWhere(
          (option) => option.color.value == colorValue,
        );
        if (index >= 0) _accentColorIndex = index;
      }
    } on MissingPluginException {

    } on PlatformException {

    } finally {
      _isLoaded = true;
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (mode != ThemeMode.light && mode != ThemeMode.dark) return;
    if (_themeMode == mode) return;

    _themeMode = mode;
    notifyListeners();
    await _save('setThemeMode', <String, Object?>{
      'value': mode == ThemeMode.dark ? 'dark' : 'light',
    });
  }

  Future<void> setAccentColorIndex(int index) async {
    final next = index.clamp(0, accentColors.length - 1).toInt();
    if (_accentColorIndex == next) return;

    _accentColorIndex = next;
    notifyListeners();
    await _save('setAccentColor', <String, Object?>{
      'value': accentColor.value,
    });
  }

  Future<void> _save(String method, Map<String, Object?> arguments) async {
    try {
      await _preferencesChannel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {

    } on PlatformException {

    }
  }
}
