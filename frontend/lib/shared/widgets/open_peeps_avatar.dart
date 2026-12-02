import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Estilos de cabelo inspirados na coleção Open Peeps (DiceBear).
enum PeepHair {
  short('Curto'),
  wavy('Ondulado'),
  long('Longo'),
  bun('Coque'),
  curly('Cacheado'),
  bangs('Franja'),
  quiff('Topete'),
  bald('Sem cabelo');

  final String label;
  const PeepHair(this.label);
}

/// Expressões faciais inspiradas em Open Peeps.
enum PeepFace {
  smile('Sorriso'),
  calm('Tranquilo'),
  cheerful('Alegre'),
  confident('Confiante'),
  wink('Piscando'),
  serious('Sério');

  final String label;
  const PeepFace(this.label);
}

/// Acessórios opcionais do avatar.
enum PeepAccessory {
  none('Nenhum'),
  roundGlasses('Óculos Redondos'),
  squareGlasses('Óculos Quadrados'),
  headphones('Fone');

  final String label;
  const PeepAccessory(this.label);
}

/// Paletas suaves para fundo, pele e roupa (estilo DiceBear Open Peeps).
class OpenPeepsPalette {
  OpenPeepsPalette._();

  static const List<Color> backgrounds = [
    Color(0xFFE2ECF8), // Azul Névoa
    Color(0xFFDDF3EC), // Menta Suave
    Color(0xFFEBE7F8), // Lavanda
    Color(0xFFFCEAE0), // Pêssego
    Color(0xFFF5EFE2), // Areia
    Color(0xFFE5E9EF), // Ardósia Clara
    Color(0xFFF9E4EC), // Rosa Pálido
    Color(0xFFE3F0E4), // Sálvia
  ];

  static const List<String> backgroundNames = [
    'Azul Névoa',
    'Menta',
    'Lavanda',
    'Pêssego',
    'Areia',
    'Ardósia',
    'Rosa',
    'Sálvia',
  ];

  static const List<Color> skins = [
    Color(0xFFFDE3D2),
    Color(0xFFF3C6A5),
    Color(0xFFD99B72),
    Color(0xFFA96E47),
    Color(0xFF6F4228),
  ];

  static const List<Color> clothings = [
    Color(0xFF1E4E8C), // Azul Clínico
    Color(0xFF0F766E), // Teal
    Color(0xFF475569), // Ardósia
    Color(0xFF6D28D9), // Violeta
    Color(0xFFB45309), // Âmbar
    Color(0xFF1F2937), // Grafite
  ];

  static const List<Color> hairColors = [
    Color(0xFF1E2430), // Preto Tinta
    Color(0xFF4A3123), // Castanho Escuro
    Color(0xFF7C4A2D), // Castanho Médio
    Color(0xFFC28E4E), // Louro
    Color(0xFF9A3412), // Ruivo
    Color(0xFF64748B), // Grisalho
  ];
}

/// Configuração serializável do avatar Open Peeps em SVG.
@immutable
class AvatarConfig {
  final PeepHair hair;
  final PeepFace face;
  final PeepAccessory accessory;
  final int skinIndex;
  final int bgIndex;
  final int clothingIndex;
  final int hairColorIndex;

  const AvatarConfig({
    this.hair = PeepHair.short,
    this.face = PeepFace.smile,
    this.accessory = PeepAccessory.none,
    this.skinIndex = 1,
    this.bgIndex = 0,
    this.clothingIndex = 0,
    this.hairColorIndex = 0,
  });

  /// Gera um avatar determinístico a partir de uma seed (estilo DiceBear).
  factory AvatarConfig.fromSeed(String seed) {
    var hash = 2166136261;
    for (final code in seed.codeUnits) {
      hash ^= code;
      hash = (hash * 16777619) & 0x7FFFFFFF;
    }
    int pick(int shift, int mod) => ((hash >> shift) & 0xFF) % mod;
    return AvatarConfig(
      hair: PeepHair.values[pick(0, PeepHair.values.length)],
      face: PeepFace.values[pick(4, PeepFace.values.length)],
      accessory: PeepAccessory.values[pick(8, PeepAccessory.values.length)],
      skinIndex: pick(12, OpenPeepsPalette.skins.length),
      bgIndex: pick(16, OpenPeepsPalette.backgrounds.length),
      clothingIndex: pick(20, OpenPeepsPalette.clothings.length),
      hairColorIndex: pick(24, OpenPeepsPalette.hairColors.length),
    );
  }

  factory AvatarConfig.random([math.Random? rng]) {
    final r = rng ?? math.Random();
    return AvatarConfig(
      hair: PeepHair.values[r.nextInt(PeepHair.values.length)],
      face: PeepFace.values[r.nextInt(PeepFace.values.length)],
      accessory: PeepAccessory.values[r.nextInt(PeepAccessory.values.length)],
      skinIndex: r.nextInt(OpenPeepsPalette.skins.length),
      bgIndex: r.nextInt(OpenPeepsPalette.backgrounds.length),
      clothingIndex: r.nextInt(OpenPeepsPalette.clothings.length),
      hairColorIndex: r.nextInt(OpenPeepsPalette.hairColors.length),
    );
  }

  factory AvatarConfig.fromJson(Map<String, dynamic> json) {
    T enumByName<T extends Enum>(List<T> values, Object? raw, T fallback) {
      if (raw is String) {
        for (final v in values) {
          if (v.name == raw) return v;
        }
      }
      return fallback;
    }

    int clampIdx(Object? raw, int len, int fallback) {
      final idx = raw is int ? raw : fallback;
      if (idx < 0 || idx >= len) return fallback;
      return idx;
    }

    return AvatarConfig(
      hair: enumByName(PeepHair.values, json['hair'], PeepHair.short),
      face: enumByName(PeepFace.values, json['face'], PeepFace.smile),
      accessory:
          enumByName(PeepAccessory.values, json['accessory'], PeepAccessory.none),
      skinIndex: clampIdx(json['skinIndex'], OpenPeepsPalette.skins.length, 1),
      bgIndex: clampIdx(json['bgIndex'], OpenPeepsPalette.backgrounds.length, 0),
      clothingIndex:
          clampIdx(json['clothingIndex'], OpenPeepsPalette.clothings.length, 0),
      hairColorIndex: clampIdx(
          json['hairColorIndex'], OpenPeepsPalette.hairColors.length, 0),
    );
  }

  Map<String, dynamic> toJson() => {
        'hair': hair.name,
        'face': face.name,
        'accessory': accessory.name,
        'skinIndex': skinIndex,
        'bgIndex': bgIndex,
        'clothingIndex': clothingIndex,
        'hairColorIndex': hairColorIndex,
      };

  AvatarConfig copyWith({
    PeepHair? hair,
    PeepFace? face,
    PeepAccessory? accessory,
    int? skinIndex,
    int? bgIndex,
    int? clothingIndex,
    int? hairColorIndex,
  }) {
    return AvatarConfig(
      hair: hair ?? this.hair,
      face: face ?? this.face,
      accessory: accessory ?? this.accessory,
      skinIndex: skinIndex ?? this.skinIndex,
      bgIndex: bgIndex ?? this.bgIndex,
      clothingIndex: clothingIndex ?? this.clothingIndex,
      hairColorIndex: hairColorIndex ?? this.hairColorIndex,
    );
  }

  Color get backgroundColor =>
      OpenPeepsPalette.backgrounds[bgIndex % OpenPeepsPalette.backgrounds.length];
  Color get skinColor =>
      OpenPeepsPalette.skins[skinIndex % OpenPeepsPalette.skins.length];
  Color get clothingColor =>
      OpenPeepsPalette.clothings[clothingIndex % OpenPeepsPalette.clothings.length];
  Color get hairColor =>
      OpenPeepsPalette.hairColors[hairColorIndex % OpenPeepsPalette.hairColors.length];

  String _hex(Color c) {
    final argb = c.toARGB32();
    return '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  /// Exporta o retrato atual como documento SVG vetorial (compatível Open Peeps).
  String toSvgString({int size = 128}) {
    final bg = _hex(backgroundColor);
    final skin = _hex(skinColor);
    final shirt = _hex(clothingColor);
    final hairHex = _hex(hairColor);
    const ink = '#1E2430';

    final hairBack = switch (hair) {
      PeepHair.long =>
        '<path d="M36 52 C32 82 32 104 40 112 L88 112 C96 104 96 82 92 52 Z" fill="$hairHex" stroke="$ink" stroke-width="3"/>',
      PeepHair.wavy =>
        '<path d="M35 54 C28 74 34 92 42 98 L86 98 C94 92 100 74 93 54 Z" fill="$hairHex" stroke="$ink" stroke-width="3"/>',
      PeepHair.bun =>
        '<circle cx="64" cy="22" r="13" fill="$hairHex" stroke="$ink" stroke-width="3"/>',
      PeepHair.curly =>
        '<circle cx="42" cy="40" r="14" fill="$hairHex" stroke="$ink" stroke-width="3"/><circle cx="86" cy="40" r="14" fill="$hairHex" stroke="$ink" stroke-width="3"/><circle cx="64" cy="28" r="16" fill="$hairHex" stroke="$ink" stroke-width="3"/>',
      _ => '',
    };

    final hairFront = switch (hair) {
      PeepHair.bald => '',
      PeepHair.short =>
        '<path d="M39 54 C39 31 89 31 89 54 C82 44 46 44 39 54 Z" fill="$hairHex" stroke="$ink" stroke-width="3" stroke-linejoin="round"/>',
      PeepHair.bangs =>
        '<path d="M38 56 C38 29 90 29 90 56 L84 48 L74 52 L64 46 L54 52 L44 48 Z" fill="$hairHex" stroke="$ink" stroke-width="3" stroke-linejoin="round"/>',
      PeepHair.quiff =>
        '<path d="M39 55 C36 30 62 20 82 30 C92 35 90 48 89 55 C76 42 52 44 39 55 Z" fill="$hairHex" stroke="$ink" stroke-width="3" stroke-linejoin="round"/>',
      _ =>
        '<path d="M39 55 C39 30 89 30 89 55 C77 42 51 42 39 55 Z" fill="$hairHex" stroke="$ink" stroke-width="3" stroke-linejoin="round"/>',
    };

    final mouth = switch (face) {
      PeepFace.smile =>
        '<path d="M55 76 Q64 84 73 76" fill="none" stroke="$ink" stroke-width="2.8" stroke-linecap="round"/>',
      PeepFace.cheerful =>
        '<path d="M53 75 Q64 87 75 75 Z" fill="#FFFFFF" stroke="$ink" stroke-width="2.6" stroke-linejoin="round"/>',
      PeepFace.calm =>
        '<path d="M57 78 Q64 81 71 78" fill="none" stroke="$ink" stroke-width="2.6" stroke-linecap="round"/>',
      PeepFace.confident =>
        '<path d="M56 78 Q66 82 74 74" fill="none" stroke="$ink" stroke-width="2.6" stroke-linecap="round"/>',
      PeepFace.wink =>
        '<path d="M55 76 Q64 84 73 76" fill="none" stroke="$ink" stroke-width="2.8" stroke-linecap="round"/>',
      PeepFace.serious =>
        '<line x1="57" y1="78" x2="71" y2="78" stroke="$ink" stroke-width="2.6" stroke-linecap="round"/>',
    };

    final eyes = face == PeepFace.wink
        ? '<circle cx="54" cy="60" r="2.8" fill="$ink"/><path d="M70 60 Q74 56 78 60" fill="none" stroke="$ink" stroke-width="2.6" stroke-linecap="round"/>'
        : '<circle cx="54" cy="60" r="2.8" fill="$ink"/><circle cx="74" cy="60" r="2.8" fill="$ink"/>';

    final acc = switch (accessory) {
      PeepAccessory.none => '',
      PeepAccessory.roundGlasses =>
        '<circle cx="54" cy="60" r="8" fill="none" stroke="$ink" stroke-width="2.4"/><circle cx="74" cy="60" r="8" fill="none" stroke="$ink" stroke-width="2.4"/><line x1="62" y1="60" x2="66" y2="60" stroke="$ink" stroke-width="2.4"/>',
      PeepAccessory.squareGlasses =>
        '<rect x="45" y="53" width="17" height="14" rx="3" fill="none" stroke="$ink" stroke-width="2.4"/><rect x="66" y="53" width="17" height="14" rx="3" fill="none" stroke="$ink" stroke-width="2.4"/><line x1="62" y1="59" x2="66" y2="59" stroke="$ink" stroke-width="2.4"/>',
      PeepAccessory.headphones =>
        '<path d="M36 62 C36 32 92 32 92 62" fill="none" stroke="$ink" stroke-width="4" stroke-linecap="round"/><rect x="31" y="56" width="8" height="16" rx="4" fill="$shirt" stroke="$ink" stroke-width="2.4"/><rect x="89" y="56" width="8" height="16" rx="4" fill="$shirt" stroke="$ink" stroke-width="2.4"/>',
    };

    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128" width="$size" height="$size">'
        '<circle cx="64" cy="64" r="64" fill="$bg"/>'
        '$hairBack'
        '<path d="M26 128 C28 100 44 92 64 92 C84 92 100 100 102 128 Z" fill="$shirt" stroke="$ink" stroke-width="3"/>'
        '<rect x="56" y="82" width="16" height="16" rx="6" fill="$skin" stroke="$ink" stroke-width="3"/>'
        '<circle cx="39" cy="64" r="5.5" fill="$skin" stroke="$ink" stroke-width="2.6"/>'
        '<circle cx="89" cy="64" r="5.5" fill="$skin" stroke="$ink" stroke-width="2.6"/>'
        '<rect x="40" y="36" width="48" height="54" rx="24" fill="$skin" stroke="$ink" stroke-width="3"/>'
        '$hairFront'
        '$eyes'
        '<path d="M64 62 L62 69 L66 70" fill="none" stroke="$ink" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/>'
        '$mouth'
        '$acc'
        '</svg>';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AvatarConfig &&
          hair == other.hair &&
          face == other.face &&
          accessory == other.accessory &&
          skinIndex == other.skinIndex &&
          bgIndex == other.bgIndex &&
          clothingIndex == other.clothingIndex &&
          hairColorIndex == other.hairColorIndex;

  @override
  int get hashCode => Object.hash(
        hair,
        face,
        accessory,
        skinIndex,
        bgIndex,
        clothingIndex,
        hairColorIndex,
      );
}

/// Gerenciador de estado persistido para o avatar personalizável do usuário.
class AvatarConfigNotifier extends StateNotifier<AvatarConfig> {
  static const _prefsKey = 'opme_avatar_config_v1';

  AvatarConfigNotifier() : super(const AvatarConfig()) {
    _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          state = AvatarConfig.fromJson(decoded);
        }
      }
    } catch (_) {
      // Fallback silencioso para o avatar padrão em ambientes de teste.
    }
  }

  Future<void> setConfig(AvatarConfig config) async {
    state = config;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(config.toJson()));
    } catch (_) {}
  }
}

final avatarConfigProvider =
    StateNotifierProvider<AvatarConfigNotifier, AvatarConfig>(
  (ref) => AvatarConfigNotifier(),
);

/// Painter vetorial Open Peeps (traço nanquim + camadas SVG) em coordenadas 128x128.
class OpenPeepsPainter extends CustomPainter {
  final AvatarConfig config;
  final Color? overrideBackground;

  const OpenPeepsPainter({
    required this.config,
    this.overrideBackground,
  });

  static const Color _ink = Color(0xFF1E2430);

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width, size.height) / 128.0;
    canvas.save();
    canvas.scale(scale, scale);

    final bgPaint = Paint()
      ..color = overrideBackground ?? config.backgroundColor
      ..style = PaintingStyle.fill;
    canvas.drawRect(const Rect.fromLTWH(0, 0, 128, 128), bgPaint);

    final inkStroke = Paint()
      ..color = _ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final thinInkStroke = Paint()
      ..color = _ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final hairFill = Paint()
      ..color = config.hairColor
      ..style = PaintingStyle.fill;

    final skinFill = Paint()
      ..color = config.skinColor
      ..style = PaintingStyle.fill;

    final shirtFill = Paint()
      ..color = config.clothingColor
      ..style = PaintingStyle.fill;

    // 1. Camada traseira do cabelo (para estilos longos/coque/cacheados)
    _drawHairBack(canvas, hairFill, inkStroke);

    // 2. Ombros / Camisa
    final shirtPath = Path()
      ..moveTo(24, 130)
      ..cubicTo(27, 99, 44, 92, 64, 92)
      ..cubicTo(84, 92, 101, 99, 104, 130)
      ..close();
    canvas.drawPath(shirtPath, shirtFill);
    canvas.drawPath(shirtPath, inkStroke);

    // Detalhe gola
    final collarPath = Path()
      ..moveTo(52, 93)
      ..quadraticBezierTo(64, 104, 76, 93);
    canvas.drawPath(collarPath, thinInkStroke);

    // 3. Pescoço
    final neckRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(56, 81, 16, 17),
      const Radius.circular(6),
    );
    canvas.drawRRect(neckRect, skinFill);
    canvas.drawRRect(neckRect, inkStroke);

    // 4. Orelhas
    canvas.drawCircle(const Offset(39, 64), 5.5, skinFill);
    canvas.drawCircle(const Offset(39, 64), 5.5, thinInkStroke);
    canvas.drawCircle(const Offset(89, 64), 5.5, skinFill);
    canvas.drawCircle(const Offset(89, 64), 5.5, thinInkStroke);

    // 5. Cabeça
    final headRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(40, 36, 48, 54),
      const Radius.circular(24),
    );
    canvas.drawRRect(headRect, skinFill);
    canvas.drawRRect(headRect, inkStroke);

    // 6. Sobrancelhas & Olhos
    _drawFace(canvas, thinInkStroke);

    // 7. Camada frontal do cabelo
    _drawHairFront(canvas, hairFill, inkStroke);

    // 8. Acessórios (óculos / fone)
    _drawAccessory(canvas, shirtFill, thinInkStroke);

    canvas.restore();
  }

  void _drawHairBack(Canvas canvas, Paint fill, Paint stroke) {
    switch (config.hair) {
      case PeepHair.long:
        final p = Path()
          ..moveTo(36, 52)
          ..cubicTo(31, 84, 32, 106, 40, 114)
          ..lineTo(88, 114)
          ..cubicTo(96, 106, 97, 84, 92, 52)
          ..close();
        canvas.drawPath(p, fill);
        canvas.drawPath(p, stroke);
      case PeepHair.wavy:
        final p = Path()
          ..moveTo(35, 54)
          ..cubicTo(27, 75, 34, 93, 42, 99)
          ..lineTo(86, 99)
          ..cubicTo(94, 93, 101, 75, 93, 54)
          ..close();
        canvas.drawPath(p, fill);
        canvas.drawPath(p, stroke);
      case PeepHair.bun:
        canvas.drawCircle(const Offset(64, 22), 13, fill);
        canvas.drawCircle(const Offset(64, 22), 13, stroke);
      case PeepHair.curly:
        for (final c in const [
          Offset(42, 41),
          Offset(86, 41),
          Offset(64, 28),
          Offset(48, 30),
          Offset(80, 30),
        ]) {
          canvas.drawCircle(c, 13, fill);
          canvas.drawCircle(c, 13, stroke);
        }
      default:
        break;
    }
  }

  void _drawHairFront(Canvas canvas, Paint fill, Paint stroke) {
    switch (config.hair) {
      case PeepHair.bald:
        // Brilho sutil no topo da cabeça
        final shine = Paint()
          ..color = Colors.white.withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round;
        canvas.drawArc(
          const Rect.fromLTWH(50, 41, 20, 10),
          math.pi * 1.1,
          math.pi * 0.55,
          false,
          shine,
        );
      case PeepHair.short:
        final p = Path()
          ..moveTo(39, 54)
          ..cubicTo(39, 30, 89, 30, 89, 54)
          ..quadraticBezierTo(64, 42, 39, 54)
          ..close();
        canvas.drawPath(p, fill);
        canvas.drawPath(p, stroke);
      case PeepHair.bangs:
        final p = Path()
          ..moveTo(38, 56)
          ..cubicTo(38, 28, 90, 28, 90, 56)
          ..lineTo(83, 48)
          ..lineTo(74, 52)
          ..lineTo(64, 46)
          ..lineTo(54, 52)
          ..lineTo(45, 48)
          ..close();
        canvas.drawPath(p, fill);
        canvas.drawPath(p, stroke);
      case PeepHair.quiff:
        final p = Path()
          ..moveTo(39, 55)
          ..cubicTo(35, 30, 62, 18, 82, 29)
          ..cubicTo(92, 34, 90, 48, 89, 55)
          ..quadraticBezierTo(64, 41, 39, 55)
          ..close();
        canvas.drawPath(p, fill);
        canvas.drawPath(p, stroke);
      case PeepHair.wavy:
      case PeepHair.long:
      case PeepHair.bun:
      case PeepHair.curly:
        final p = Path()
          ..moveTo(39, 55)
          ..cubicTo(39, 30, 89, 30, 89, 55)
          ..quadraticBezierTo(64, 40, 39, 55)
          ..close();
        canvas.drawPath(p, fill);
        canvas.drawPath(p, stroke);
    }
  }

  void _drawFace(Canvas canvas, Paint stroke) {
    final eyeFill = Paint()
      ..color = _ink
      ..style = PaintingStyle.fill;

    // Sobrancelhas
    final browY = config.face == PeepFace.serious ? 53.0 : 51.0;
    canvas.drawLine(Offset(49, browY), Offset(59, browY - 1), stroke);
    canvas.drawLine(Offset(69, browY - 1), Offset(79, browY), stroke);

    // Olhos
    canvas.drawCircle(const Offset(54, 60), 2.8, eyeFill);
    if (config.face == PeepFace.wink) {
      final wink = Path()
        ..moveTo(70, 60)
        ..quadraticBezierTo(74, 56, 78, 60);
      canvas.drawPath(wink, stroke);
    } else {
      canvas.drawCircle(const Offset(74, 60), 2.8, eyeFill);
    }

    // Nariz estilo Open Peeps
    final nose = Path()
      ..moveTo(64, 61)
      ..lineTo(62, 69)
      ..lineTo(66, 70);
    canvas.drawPath(nose, stroke);

    // Boca
    switch (config.face) {
      case PeepFace.smile:
      case PeepFace.wink:
        final mouth = Path()
          ..moveTo(55, 76)
          ..quadraticBezierTo(64, 84, 73, 76);
        canvas.drawPath(mouth, stroke);
      case PeepFace.cheerful:
        final mouth = Path()
          ..moveTo(53, 75)
          ..quadraticBezierTo(64, 88, 75, 75)
          ..close();
        canvas.drawPath(
          mouth,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.fill,
        );
        canvas.drawPath(mouth, stroke);
      case PeepFace.calm:
        final mouth = Path()
          ..moveTo(57, 78)
          ..quadraticBezierTo(64, 81, 71, 78);
        canvas.drawPath(mouth, stroke);
      case PeepFace.confident:
        final mouth = Path()
          ..moveTo(56, 78)
          ..quadraticBezierTo(66, 82, 74, 74);
        canvas.drawPath(mouth, stroke);
      case PeepFace.serious:
        canvas.drawLine(const Offset(57, 78), const Offset(71, 78), stroke);
    }
  }

  void _drawAccessory(Canvas canvas, Paint shirtFill, Paint stroke) {
    switch (config.accessory) {
      case PeepAccessory.none:
        break;
      case PeepAccessory.roundGlasses:
        canvas.drawCircle(const Offset(54, 60), 8, stroke);
        canvas.drawCircle(const Offset(74, 60), 8, stroke);
        canvas.drawLine(const Offset(62, 60), const Offset(66, 60), stroke);
        canvas.drawLine(const Offset(40, 59), const Offset(46, 60), stroke);
        canvas.drawLine(const Offset(82, 60), const Offset(88, 59), stroke);
      case PeepAccessory.squareGlasses:
        final left = RRect.fromRectAndRadius(
          const Rect.fromLTWH(45, 53, 17, 14),
          const Radius.circular(3),
        );
        final right = RRect.fromRectAndRadius(
          const Rect.fromLTWH(66, 53, 17, 14),
          const Radius.circular(3),
        );
        canvas.drawRRect(left, stroke);
        canvas.drawRRect(right, stroke);
        canvas.drawLine(const Offset(62, 59), const Offset(66, 59), stroke);
      case PeepAccessory.headphones:
        final band = Paint()
          ..color = _ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.0
          ..strokeCap = StrokeCap.round;
        final arc = Path()
          ..moveTo(35, 62)
          ..cubicTo(35, 30, 93, 30, 93, 62);
        canvas.drawPath(arc, band);
        final leftCup = RRect.fromRectAndRadius(
          const Rect.fromLTWH(31, 56, 8, 16),
          const Radius.circular(4),
        );
        final rightCup = RRect.fromRectAndRadius(
          const Rect.fromLTWH(89, 56, 8, 16),
          const Radius.circular(4),
        );
        canvas.drawRRect(leftCup, shirtFill);
        canvas.drawRRect(leftCup, stroke);
        canvas.drawRRect(rightCup, shirtFill);
        canvas.drawRRect(rightCup, stroke);
    }
  }

  @override
  bool shouldRepaint(covariant OpenPeepsPainter oldDelegate) =>
      oldDelegate.config != config ||
      oldDelegate.overrideBackground != overrideBackground;
}

/// Abre o diálogo de personalização do ícone de perfil (Open Peeps / DiceBear SVG).
Future<void> showAvatarCustomizerDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final initial = ref.read(avatarConfigProvider);
  await showDialog<void>(
    context: context,
    builder: (ctx) => _AvatarCustomizerDialog(
      initial: initial,
      onSave: (config) => ref.read(avatarConfigProvider.notifier).setConfig(config),
    ),
  );
}

class _AvatarCustomizerDialog extends StatefulWidget {
  final AvatarConfig initial;
  final ValueChanged<AvatarConfig> onSave;

  const _AvatarCustomizerDialog({
    required this.initial,
    required this.onSave,
  });

  @override
  State<_AvatarCustomizerDialog> createState() =>
      _AvatarCustomizerDialogState();
}

class _AvatarCustomizerDialogState extends State<_AvatarCustomizerDialog> {
  late AvatarConfig _draft;

  static const _quickSeeds = [
    'auditor-1',
    'faturamento-2',
    'gestor-3',
    'analista-4',
    'opme-5',
    'tiss-6',
  ];

  @override
  void initState() {
    super.initState();
    _draft = widget.initial;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.face_retouching_natural_rounded, size: 22),
          const SizedBox(width: 10),
          const Expanded(child: Text('Personalizar Ícone de Perfil (SVG)')),
          TextButton.icon(
            onPressed: () => setState(() => _draft = AvatarConfig.random()),
            icon: const Icon(Icons.casino_outlined, size: 18),
            label: const Text('Aleatório'),
          ),
        ],
      ),
      content: SizedBox(
        width: 540,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Preview + Presets rápidos
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: cs.outlineVariant),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 84,
                      height: 84,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: cs.outlineVariant, width: 2),
                      ),
                      child: ClipOval(
                        child: CustomPaint(
                          painter: OpenPeepsPainter(config: _draft),
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Presets Open Peeps',
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: _quickSeeds.map((seed) {
                              final preset = AvatarConfig.fromSeed(seed);
                              final selected = _draft == preset;
                              return InkWell(
                                borderRadius: BorderRadius.circular(20),
                                onTap: () => setState(() => _draft = preset),
                                child: Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: selected
                                          ? cs.primary
                                          : cs.outlineVariant,
                                      width: selected ? 2.5 : 1,
                                    ),
                                  ),
                                  child: ClipOval(
                                    child: CustomPaint(
                                      painter: OpenPeepsPainter(config: preset),
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _buildSectionTitle(theme, 'Cabelo'),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: PeepHair.values.map((h) {
                  return ChoiceChip(
                    label: Text(h.label),
                    selected: _draft.hair == h,
                    onSelected: (_) =>
                        setState(() => _draft = _draft.copyWith(hair: h)),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              _buildSectionTitle(theme, 'Expressão'),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: PeepFace.values.map((f) {
                  return ChoiceChip(
                    label: Text(f.label),
                    selected: _draft.face == f,
                    onSelected: (_) =>
                        setState(() => _draft = _draft.copyWith(face: f)),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              _buildSectionTitle(theme, 'Acessório'),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: PeepAccessory.values.map((a) {
                  return ChoiceChip(
                    label: Text(a.label),
                    selected: _draft.accessory == a,
                    onSelected: (_) =>
                        setState(() => _draft = _draft.copyWith(accessory: a)),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              _buildColorRow(
                theme,
                cs,
                title: 'Fundo',
                colors: OpenPeepsPalette.backgrounds,
                selectedIndex: _draft.bgIndex,
                onSelect: (i) =>
                    setState(() => _draft = _draft.copyWith(bgIndex: i)),
              ),
              const SizedBox(height: 12),
              _buildColorRow(
                theme,
                cs,
                title: 'Tom de Pele',
                colors: OpenPeepsPalette.skins,
                selectedIndex: _draft.skinIndex,
                onSelect: (i) =>
                    setState(() => _draft = _draft.copyWith(skinIndex: i)),
              ),
              const SizedBox(height: 12),
              _buildColorRow(
                theme,
                cs,
                title: 'Cor do Cabelo',
                colors: OpenPeepsPalette.hairColors,
                selectedIndex: _draft.hairColorIndex,
                onSelect: (i) =>
                    setState(() => _draft = _draft.copyWith(hairColorIndex: i)),
              ),
              const SizedBox(height: 12),
              _buildColorRow(
                theme,
                cs,
                title: 'Roupa',
                colors: OpenPeepsPalette.clothings,
                selectedIndex: _draft.clothingIndex,
                onSelect: (i) =>
                    setState(() => _draft = _draft.copyWith(clothingIndex: i)),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            widget.onSave(_draft);
            Navigator.of(context).pop();
          },
          child: const Text('Salvar Ícone'),
        ),
      ],
    );
  }

  Widget _buildSectionTitle(ThemeData theme, String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        title,
        style: theme.textTheme.labelMedium?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildColorRow(
    ThemeData theme,
    ColorScheme cs, {
    required String title,
    required List<Color> colors,
    required int selectedIndex,
    required ValueChanged<int> onSelect,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 110,
          child: Text(
            title,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: List.generate(colors.length, (i) {
              final selected = i == selectedIndex;
              return InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => onSelect(i),
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: colors[i],
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected ? cs.primary : cs.outlineVariant,
                      width: selected ? 2.5 : 1,
                    ),
                  ),
                  child: selected
                      ? Icon(
                          Icons.check_rounded,
                          size: 14,
                          color: colors[i].computeLuminance() > 0.55
                              ? const Color(0xFF1E2430)
                              : Colors.white,
                        )
                      : null,
                ),
              );
            }),
          ),
        ),
      ],
    );
  }
}
