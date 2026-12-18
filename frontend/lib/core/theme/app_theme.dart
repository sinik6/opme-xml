// ignore_for_file: constant_identifier_names

import 'package:material_ui/material_ui.dart';

/// Paleta executiva Healthtech do Sistema OPME.
///
/// Projetada com contraste WCAG 2.2 AA para sessões prolongadas de auditoria
/// hospitalar, faturamento TISS e reconciliação financeira.
class AppColors {
  // Primary — Tinta Editorial (#111111) conforme HTML referência
  static const Color primary = Color(0xFF111111);
  static const Color primaryLight = Color(0xFFF5F5F3);
  static const Color primaryDark = Color(0xFF000000);
  static const Color primaryContainer = Color(0xFFE3E3DF);
  static const Color onPrimaryContainer = Color(0xFF111111);

  // Secondary — Grafite Editorial (#333333)
  static const Color secondary = Color(0xFF333333);
  static const Color secondaryLight = Color(0xFFD4D3CE);
  static const Color secondaryDark = Color(0xFF111111);
  static const Color secondaryContainer = Color(0xFFE3E3DF);
  static const Color onSecondaryContainer = Color(0xFF111111);

  // Tertiary — Pedra Muted (#575757)
  static const Color tertiary = Color(0xFF575757);
  static const Color tertiaryLight = Color(0xFF9E9D99);
  static const Color tertiaryDark = Color(0xFF333333);
  static const Color tertiaryContainer = Color(0xFFEBEAE6);
  static const Color onTertiaryContainer = Color(0xFF111111);

  // Status Semânticos — calibrados para contraste WCAG AA tanto em Light (#F5F5F3)
  // quanto em Dark (#0E0E0D), evitando texto/ícone invisível no fundo escuro.
  static const Color statusGlosaAplicada = Color(0xFFD9463E);
  static const Color statusGlosaAceita = Color(0xFF787670);
  static const Color statusGlosaNaoAceita = Color(0xFFD97706);
  static const Color statusEmRecurso = Color(0xFF3B82F6);
  static const Color statusRecuperadaParcial = Color(0xFF16A34A);
  static const Color statusRecuperadaTotal = Color(0xFF16A34A);
  static const Color statusEncerrada = Color(0xFF787670);

  // Superfícies Light — Papel Quente Editorial (#F5F5F3)
  static const Color surface = Color(0xFFF5F5F3);
  static const Color surfaceVariant = Color(0xFFEBEAE6);
  static const Color surfaceContainer = Color(0xFFFFFFFF);
  static const Color surfaceContainerHigh = Color(0xFFEBEAE6);

  // Superfícies Dark — Papel Grafite Editorial
  static const Color darkBackground = Color(0xFF0E0E0D);
  static const Color darkSurface = Color(0xFF0E0E0D);
  static const Color darkSurfaceContainer = Color(0xFF161614);
  static const Color darkSurfaceElevated = Color(0xFF1F1F1C);
  static const Color darkOutline = Color(0xFF454540);
  static const Color darkOutlineVariant = Color(0xFF2E2E2B);

  // Texto & Bordas Light (tokens exatos do HTML)
  static const Color onPrimary = Color(0xFFFFFFFF);
  static const Color onSurface = Color(0xFF111111);
  static const Color onSurfaceVariant = Color(0xFF575757);
  static const Color outline = Color(0xFF111111);
  static const Color outlineVariant = Color(0xFFD0D0CC);
  static const Color ruleSubtle = Color(0xFFE3E3DF);

  // Semânticas de Feedback (discretas — usadas só em erro/alerta/sucesso)
  static const Color error = Color(0xFFB91C1C);
  static const Color errorContainer = Color(0xFFFEE2E2);
  static const Color onErrorContainer = Color(0xFF7F1D1D);

  static const Color success = Color(0xFF15803D);
  static const Color successContainer = Color(0xFFDCFCE7);
  static const Color onSuccessContainer = Color(0xFF14532D);

  static const Color warning = Color(0xFFB45309);
  static const Color warningContainer = Color(0xFFFEF3C7);
  static const Color onWarningContainer = Color(0xFF78350F);

  static const Color info = Color(0xFF333333);
  static const Color infoContainer = Color(0xFFE3E3DF);
  static const Color onInfoContainer = Color(0xFF111111);
}

/// Extensão tipada Material 3 para tokens semânticos (`success`, `warning`, `info`).
@immutable
class AppColorExtension extends ThemeExtension<AppColorExtension> {
  final Color success;
  final Color successContainer;
  final Color onSuccessContainer;
  final Color warning;
  final Color warningContainer;
  final Color onWarningContainer;
  final Color info;
  final Color infoContainer;
  final Color onInfoContainer;

  const AppColorExtension({
    required this.success,
    required this.successContainer,
    required this.onSuccessContainer,
    required this.warning,
    required this.warningContainer,
    required this.onWarningContainer,
    required this.info,
    required this.infoContainer,
    required this.onInfoContainer,
  });

  static const AppColorExtension light = AppColorExtension(
    success: AppColors.success,
    successContainer: AppColors.successContainer,
    onSuccessContainer: AppColors.onSuccessContainer,
    warning: AppColors.warning,
    warningContainer: AppColors.warningContainer,
    onWarningContainer: AppColors.onWarningContainer,
    info: AppColors.info,
    infoContainer: AppColors.infoContainer,
    onInfoContainer: AppColors.onInfoContainer,
  );

  static const AppColorExtension dark = AppColorExtension(
    success: Color(0xFF4ADE80),
    successContainer: Color(0xFF064E3B),
    onSuccessContainer: Color(0xFFD1FAE5),
    warning: Color(0xFFFBBF24),
    warningContainer: Color(0xFF78350F),
    onWarningContainer: Color(0xFFFEF3C7),
    info: Color(0xFF38BDF8),
    infoContainer: Color(0xFF0C4A6E),
    onInfoContainer: Color(0xFFE0F2FE),
  );

  @override
  AppColorExtension copyWith({
    Color? success,
    Color? successContainer,
    Color? onSuccessContainer,
    Color? warning,
    Color? warningContainer,
    Color? onWarningContainer,
    Color? info,
    Color? infoContainer,
    Color? onInfoContainer,
  }) {
    return AppColorExtension(
      success: success ?? this.success,
      successContainer: successContainer ?? this.successContainer,
      onSuccessContainer: onSuccessContainer ?? this.onSuccessContainer,
      warning: warning ?? this.warning,
      warningContainer: warningContainer ?? this.warningContainer,
      onWarningContainer: onWarningContainer ?? this.onWarningContainer,
      info: info ?? this.info,
      infoContainer: infoContainer ?? this.infoContainer,
      onInfoContainer: onInfoContainer ?? this.onInfoContainer,
    );
  }

  @override
  AppColorExtension lerp(ThemeExtension<AppColorExtension>? other, double t) {
    if (other is! AppColorExtension) return this;
    return AppColorExtension(
      success: Color.lerp(success, other.success, t)!,
      successContainer: Color.lerp(successContainer, other.successContainer, t)!,
      onSuccessContainer:
          Color.lerp(onSuccessContainer, other.onSuccessContainer, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningContainer: Color.lerp(warningContainer, other.warningContainer, t)!,
      onWarningContainer:
          Color.lerp(onWarningContainer, other.onWarningContainer, t)!,
      info: Color.lerp(info, other.info, t)!,
      infoContainer: Color.lerp(infoContainer, other.infoContainer, t)!,
      onInfoContainer: Color.lerp(onInfoContainer, other.onInfoContainer, t)!,
    );
  }
}

extension AppThemeDataExtension on ThemeData {
  AppColorExtension get appColors =>
      extension<AppColorExtension>() ??
      (brightness == Brightness.dark
          ? AppColorExtension.dark
          : AppColorExtension.light);
}

extension AppBuildContextThemeExtension on BuildContext {
  ThemeData get theme => Theme.of(this);
  ColorScheme get colorScheme => Theme.of(this).colorScheme;
  TextTheme get textTheme => Theme.of(this).textTheme;
  AppColorExtension get appColors => Theme.of(this).appColors;
  bool get isDarkMode => Theme.of(this).brightness == Brightness.dark;
}

/// Tipografia do Sistema OPME: `Inter` + `JetBrains Mono` (`tabularFigures`).
class AppTypography {
  static const String fontFamily = 'Inter';
  static const String monoFontFamily = 'JetBrains Mono';

  static const List<FontFeature> tabularFeatures = [
    FontFeature.tabularFigures(),
  ];

  // Display — apenas para hero/empty states grandes
  static const TextStyle displayLarge = TextStyle(
    fontFamily: fontFamily,
    fontSize: 44,
    fontWeight: FontWeight.w700,
    letterSpacing: -1.0,
    height: 1.12,
  );

  static const TextStyle displayMedium = TextStyle(
    fontFamily: fontFamily,
    fontSize: 36,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.75,
    height: 1.16,
  );

  static const TextStyle displaySmall = TextStyle(
    fontFamily: fontFamily,
    fontSize: 28,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.5,
    height: 1.2,
  );

  // Headline — títulos de seção principais
  static const TextStyle headlineLarge = TextStyle(
    fontFamily: fontFamily,
    fontSize: 24,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.4,
    height: 1.25,
  );

  static const TextStyle headlineMedium = TextStyle(
    fontFamily: fontFamily,
    fontSize: 20,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
    height: 1.28,
  );

  static const TextStyle headlineSmall = TextStyle(
    fontFamily: fontFamily,
    fontSize: 18,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.2,
    height: 1.32,
  );

  // Title — títulos de card, headers de tabela
  static const TextStyle titleLarge = TextStyle(
    fontFamily: fontFamily,
    fontSize: 16,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.15,
    height: 1.35,
  );

  static const TextStyle titleMedium = TextStyle(
    fontFamily: fontFamily,
    fontSize: 14,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
    height: 1.4,
  );

  static const TextStyle titleSmall = TextStyle(
    fontFamily: fontFamily,
    fontSize: 12.5,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.05,
    height: 1.4,
  );

  // Body — texto corrido
  static const TextStyle bodyLarge = TextStyle(
    fontFamily: fontFamily,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    height: 1.5,
  );

  static const TextStyle bodyMedium = TextStyle(
    fontFamily: fontFamily,
    fontSize: 12.5,
    fontWeight: FontWeight.w400,
    letterSpacing: 0.05,
    height: 1.45,
  );

  static const TextStyle bodySmall = TextStyle(
    fontFamily: fontFamily,
    fontSize: 11,
    fontWeight: FontWeight.w400,
    letterSpacing: 0.1,
    height: 1.4,
  );

  // Label — botões, chips, labels de input
  static const TextStyle labelLarge = TextStyle(
    fontFamily: fontFamily,
    fontSize: 12.5,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.1,
    height: 1.4,
  );

  static const TextStyle labelMedium = TextStyle(
    fontFamily: fontFamily,
    fontSize: 11,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.2,
    height: 1.35,
  );

  static const TextStyle labelSmall = TextStyle(
    fontFamily: fontFamily,
    fontSize: 10,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.3,
    height: 1.35,
  );

  // Estilos Monospace com algarismos tabulares para alinhamento financeiro e códigos TUSS
  static const TextStyle monetarySmall = TextStyle(
    fontFamily: monoFontFamily,
    fontSize: 11,
    fontWeight: FontWeight.w500,
    letterSpacing: -0.2,
    height: 1.35,
    fontFeatures: tabularFeatures,
  );

  static const TextStyle monetary = TextStyle(
    fontFamily: monoFontFamily,
    fontSize: 12.5,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.2,
    height: 1.4,
    fontFeatures: tabularFeatures,
  );

  static const TextStyle monetaryLarge = TextStyle(
    fontFamily: monoFontFamily,
    fontSize: 16,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.4,
    height: 1.3,
    fontFeatures: tabularFeatures,
  );

  static const TextStyle monetaryHero = TextStyle(
    fontFamily: monoFontFamily,
    fontSize: 20,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.6,
    height: 1.2,
    fontFeatures: tabularFeatures,
  );

  static const TextStyle code = TextStyle(
    fontFamily: monoFontFamily,
    fontSize: 11.5,
    fontWeight: FontWeight.w500,
    letterSpacing: 0,
    height: 1.4,
    fontFeatures: tabularFeatures,
  );
}

/// Constantes globais de espaçamento — escala 4px base.
const double AppSpacingXs = 4;
const double AppSpacingSm = 8;
const double AppSpacingMd = 16;
const double AppSpacingLg = 24;
const double AppSpacingXl = 32;
const double AppSpacingXxl = 48;
const double AppSpacingXxxl = 64;

/// Constantes globais de raio de borda — geometria editorial reta (0px).
const double AppRadiusNone = 0;
const double AppRadiusSm = 0;
const double AppRadiusMd = 0;
const double AppRadiusLg = 0;
const double AppRadiusXl = 0;
const double AppRadiusFull = 9999;

/// Classes auxiliares semânticas para espaçamento e bordas.
class AppSpacing {
  static const double xs = AppSpacingXs;
  static const double sm = AppSpacingSm;
  static const double md = AppSpacingMd;
  static const double lg = AppSpacingLg;
  static const double xl = AppSpacingXl;
  static const double xxl = AppSpacingXxl;
  static const double xxxl = AppSpacingXxxl;

  /// Gutter horizontal responsivo compartilhado entre `AppShell` e todas as telas
  /// para manter bordas esquerda/direita rigorosamente alinhadas (equal edges).
  static double pageHorizontal(double width) {
    if (width >= 1200) return 48.0;
    if (width >= 720) return 28.0;
    return 16.0;
  }

  /// `EdgeInsets` padrão de página alinhado ao cabeçalho editorial.
  static EdgeInsets pageInsets(
    BuildContext context, {
    double top = AppSpacingLg,
    double bottom = AppSpacingXl,
  }) {
    final h = pageHorizontal(MediaQuery.sizeOf(context).width);
    return EdgeInsets.fromLTRB(h, top, h, bottom);
  }
}

class AppRadius {
  static const double none = AppRadiusNone;
  static const double sm = AppRadiusSm;
  static const double md = AppRadiusMd;
  static const double lg = AppRadiusLg;
  static const double xl = AppRadiusXl;
  static const double full = AppRadiusFull;
}

class AppShadows {
  // Elevação 1 — cards em repouso (tinta editorial quente, sem azulado)
  static const List<BoxShadow> elevation1 = [
    BoxShadow(
      color: Color(0x0A111111),
      blurRadius: 3,
      offset: Offset(0, 1),
    ),
    BoxShadow(
      color: Color(0x05111111),
      blurRadius: 2,
      offset: Offset(0, 1),
    ),
  ];

  // Elevação 2 — hover de card interativo (lift 2px)
  static const List<BoxShadow> elevation2 = [
    BoxShadow(
      color: Color(0x12111111),
      blurRadius: 10,
      offset: Offset(0, 4),
    ),
    BoxShadow(
      color: Color(0x08111111),
      blurRadius: 4,
      offset: Offset(0, 2),
    ),
  ];

  // Elevação 3 — dropdowns, menus, modais
  static const List<BoxShadow> elevation3 = [
    BoxShadow(
      color: Color(0x18111111),
      blurRadius: 20,
      offset: Offset(0, 8),
    ),
  ];

  // Elevação 4 — drawers, sidebars
  static const List<BoxShadow> elevation4 = [
    BoxShadow(
      color: Color(0x22111111),
      blurRadius: 32,
      offset: Offset(0, 14),
    ),
  ];
}

/// Construtor central do Design System Material 3 OPME.
class AppTheme {
  static final ThemeData lightTheme = buildTheme(brightness: Brightness.light);
  static final ThemeData darkTheme = buildTheme(brightness: Brightness.dark);

  /// Cache de temas por `(brightness, compact)`.
  ///
  /// Um `ThemeData` só depende destes dois fatores; recriá-lo a cada build
  /// (ex.: toggle de tema ou de modo compacto) invalida a árvore inteira e
  /// congela a UI com tabelas grandes. Memoizar garante identidade estável.
  static final Map<(Brightness, bool), ThemeData> _cache = {};

  static ThemeData buildTheme({
    required Brightness brightness,
    bool compact = false,
  }) {
    final key = (brightness, compact);
    final cached = _cache[key];
    if (cached != null) return cached;

    final theme = _buildTheme(brightness: brightness, compact: compact);
    _cache[key] = theme;
    return theme;
  }

  static ThemeData _buildTheme({
    required Brightness brightness,
    required bool compact,
  }) {
    final isDark = brightness == Brightness.dark;
    final visualDensity =
        compact ? const VisualDensity(horizontal: -2, vertical: -2) : VisualDensity.standard;

    final colorScheme = isDark
        ? const ColorScheme.dark(
            primary: Color(0xFFF5F5F3),
            onPrimary: Color(0xFF111111),
            primaryContainer: Color(0xFF262623),
            onPrimaryContainer: Color(0xFFF5F5F3),
            secondary: Color(0xFFD4D3CE),
            onSecondary: Color(0xFF111111),
            secondaryContainer: Color(0xFF222220),
            onSecondaryContainer: Color(0xFFF5F5F3),
            tertiary: Color(0xFF9E9D99),
            onTertiary: Color(0xFF111111),
            tertiaryContainer: Color(0xFF222220),
            onTertiaryContainer: Color(0xFFF5F5F3),
            error: Color(0xFFF87171),
            onError: Color(0xFF450A0A),
            errorContainer: Color(0xFF7F1D1D),
            onErrorContainer: Color(0xFFFEE2E2),
            surface: AppColors.darkSurface,
            onSurface: Color(0xFFF5F5F3),
            surfaceContainerLowest: AppColors.darkBackground,
            surfaceContainerLow: AppColors.darkSurfaceContainer,
            surfaceContainer: AppColors.darkSurfaceContainer,
            surfaceContainerHigh: AppColors.darkSurfaceElevated,
            surfaceContainerHighest: Color(0xFF262623),
            onSurfaceVariant: Color(0xFF9E9D99),
            outline: AppColors.darkOutline,
            outlineVariant: AppColors.darkOutlineVariant,
          )
        : const ColorScheme.light(
            primary: AppColors.primary,
            onPrimary: AppColors.onPrimary,
            primaryContainer: AppColors.primaryContainer,
            onPrimaryContainer: AppColors.onPrimaryContainer,
            secondary: AppColors.secondary,
            onSecondary: AppColors.onPrimary,
            secondaryContainer: AppColors.secondaryContainer,
            onSecondaryContainer: AppColors.onSecondaryContainer,
            tertiary: AppColors.tertiary,
            onTertiary: AppColors.onPrimary,
            tertiaryContainer: AppColors.tertiaryContainer,
            onTertiaryContainer: AppColors.onTertiaryContainer,
            error: AppColors.error,
            onError: AppColors.onPrimary,
            errorContainer: AppColors.errorContainer,
            onErrorContainer: AppColors.onErrorContainer,
            surface: AppColors.surface,
            onSurface: AppColors.onSurface,
            surfaceContainerLowest: Color(0xFFFFFFFF),
            surfaceContainerLow: Color(0xFFF5F5F3),
            surfaceContainer: AppColors.surfaceContainer,
            surfaceContainerHigh: AppColors.surfaceContainerHigh,
            surfaceContainerHighest: Color(0xFFE3E3DF),
            onSurfaceVariant: AppColors.onSurfaceVariant,
            outline: AppColors.outline,
            outlineVariant: AppColors.outlineVariant,
          );

    final textColor = colorScheme.onSurface;
    final mutedColor = colorScheme.onSurfaceVariant;
    final cardBg = isDark ? AppColors.darkSurfaceContainer : AppColors.surfaceContainer;
    final scaffoldBg = isDark ? AppColors.darkBackground : AppColors.surface;
    final borderSubtle = colorScheme.outlineVariant;

    final textTheme = TextTheme(
      displayLarge: AppTypography.displayLarge.copyWith(color: textColor),
      displayMedium: AppTypography.displayMedium.copyWith(color: textColor),
      displaySmall: AppTypography.displaySmall.copyWith(color: textColor),
      headlineLarge: AppTypography.headlineLarge.copyWith(color: textColor),
      headlineMedium: AppTypography.headlineMedium.copyWith(color: textColor),
      headlineSmall: AppTypography.headlineSmall.copyWith(color: textColor),
      titleLarge: AppTypography.titleLarge.copyWith(color: textColor),
      titleMedium: AppTypography.titleMedium.copyWith(color: textColor),
      titleSmall: AppTypography.titleSmall.copyWith(color: textColor),
      bodyLarge: AppTypography.bodyLarge.copyWith(color: textColor),
      bodyMedium: AppTypography.bodyMedium.copyWith(color: textColor),
      bodySmall: AppTypography.bodySmall.copyWith(color: mutedColor),
      labelLarge: AppTypography.labelLarge.copyWith(color: textColor),
      labelMedium: AppTypography.labelMedium.copyWith(color: mutedColor),
      labelSmall: AppTypography.labelSmall.copyWith(color: mutedColor),
    );

    final vPad = compact ? 10.0 : 12.0;
    final hPad = compact ? 12.0 : 16.0;

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      visualDensity: visualDensity,
      fontFamily: AppTypography.fontFamily,
      scaffoldBackgroundColor: scaffoldBg,
      colorScheme: colorScheme,
      textTheme: textTheme,
      extensions: <ThemeExtension<dynamic>>[
        isDark ? AppColorExtension.dark : AppColorExtension.light,
      ],
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: cardBg,
        foregroundColor: textColor,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: AppTypography.titleLarge.copyWith(color: textColor),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: cardBg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadiusLg),
          side: BorderSide(color: borderSubtle, width: 1),
        ),
      ),
      dialogTheme: DialogThemeData(
        elevation: 0,
        backgroundColor: cardBg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadiusXl),
          side: BorderSide(color: borderSubtle),
        ),
      ),
      // UM PAR DE BOTÕES: Filled (ação primária) + Outlined (secundária)
      // TextButton apenas para ações terciárias/links — touch target >= 44px no modo padrão
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          backgroundColor: colorScheme.primary,
          foregroundColor: colorScheme.onPrimary,
          padding: EdgeInsets.symmetric(horizontal: AppSpacingLg, vertical: vPad),
          minimumSize: Size(0, compact ? 38 : 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadiusMd),
          ),
          textStyle: AppTypography.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colorScheme.primary,
          side: BorderSide(color: colorScheme.outline, width: 1.1),
          padding: EdgeInsets.symmetric(horizontal: AppSpacingLg, vertical: vPad),
          minimumSize: Size(0, compact ? 38 : 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadiusMd),
          ),
          textStyle: AppTypography.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colorScheme.primary,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacingMd,
            vertical: AppSpacingSm,
          ),
          minimumSize: Size(0, compact ? 38 : 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadiusSm),
          ),
          textStyle: AppTypography.labelLarge,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? AppColors.darkSurfaceElevated : Colors.white,
        isDense: compact,
        contentPadding: EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadiusMd),
          borderSide: BorderSide(color: borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadiusMd),
          borderSide: BorderSide(color: borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadiusMd),
          borderSide: BorderSide(color: colorScheme.primary, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadiusMd),
          borderSide: BorderSide(color: colorScheme.error, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadiusMd),
          borderSide: BorderSide(color: colorScheme.error, width: 1.8),
        ),
        labelStyle: AppTypography.bodyMedium.copyWith(color: mutedColor),
        hintStyle: AppTypography.bodyMedium.copyWith(
          color: mutedColor.withValues(alpha: 0.72),
        ),
        errorStyle: AppTypography.bodySmall.copyWith(color: colorScheme.error),
        floatingLabelBehavior: FloatingLabelBehavior.auto,
      ),
      dataTableTheme: DataTableThemeData(
        headingRowHeight: compact ? 40 : 44,
        dataRowMinHeight: compact ? 38 : 44,
        dataRowMaxHeight: compact ? 46 : 54,
        horizontalMargin: AppSpacingMd,
        columnSpacing: AppSpacingLg,
        dividerThickness: 1,
        headingRowColor: WidgetStatePropertyAll(
          isDark ? AppColors.darkSurfaceElevated : AppColors.surfaceVariant,
        ),
        headingTextStyle: AppTypography.labelMedium.copyWith(
          color: mutedColor,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
        ),
        dataTextStyle: AppTypography.bodyMedium.copyWith(color: textColor),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadiusFull),
        ),
        labelStyle: AppTypography.labelMedium.copyWith(color: textColor),
        side: BorderSide(color: colorScheme.outlineVariant),
        backgroundColor: isDark ? AppColors.darkSurfaceElevated : AppColors.surfaceVariant,
        selectedColor: colorScheme.primaryContainer,
        checkmarkColor: colorScheme.onPrimaryContainer,
      ),
      dividerTheme: DividerThemeData(
        color: borderSubtle,
        thickness: 1,
        space: 1,
      ),
      tabBarTheme: TabBarThemeData(
        labelStyle: AppTypography.labelLarge,
        unselectedLabelStyle: AppTypography.labelLarge.copyWith(
          fontWeight: FontWeight.w500,
        ),
        labelColor: colorScheme.primary,
        unselectedLabelColor: mutedColor,
        indicatorSize: TabBarIndicatorSize.tab,
        indicator: UnderlineTabIndicator(
          borderSide: BorderSide(color: colorScheme.primary, width: 2.5),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
        ),
        dividerColor: borderSubtle,
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: cardBg,
        indicatorColor: colorScheme.primaryContainer,
        selectedIconTheme: IconThemeData(
          color: colorScheme.onPrimaryContainer,
          size: 22,
        ),
        unselectedIconTheme: IconThemeData(
          color: mutedColor,
          size: 21,
        ),
        selectedLabelTextStyle: AppTypography.labelMedium.copyWith(
          color: colorScheme.primary,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelTextStyle: AppTypography.labelMedium.copyWith(
          color: mutedColor,
        ),
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: cardBg,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(right: Radius.circular(AppRadiusXl)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? AppColors.darkSurfaceElevated : AppColors.primary,
        contentTextStyle: AppTypography.bodyMedium.copyWith(
          color: isDark ? const Color(0xFFF5F5F3) : Colors.white,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadiusMd),
          side: isDark
              ? const BorderSide(color: AppColors.darkOutline)
              : BorderSide.none,
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: isDark
              ? AppColors.darkSurfaceElevated.withValues(alpha: 0.96)
              : AppColors.primary.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(AppRadiusSm),
          border: isDark ? Border.all(color: AppColors.darkOutline) : null,
        ),
        textStyle: AppTypography.bodySmall.copyWith(
          color: isDark ? const Color(0xFFF5F5F3) : Colors.white,
        ),
      ),
    );
  }
}

/// Instâncias globais para retrocompatibilidade e testes (`widget_test.dart`).
final ThemeData lightTheme = AppTheme.lightTheme;
final ThemeData darkTheme = AppTheme.darkTheme;