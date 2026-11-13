import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Paleta de cores do Sistema OPME
/// Baseada em tons hospitalares profissionais com identidade própria
class AppColors {
  // Primary - Azul hospitalar profundo (confiança, saúde)
  static const Color primary = Color(0xFF0D47A1);
  static const Color primaryLight = Color(0xFF1E88E5);
  static const Color primaryDark = Color(0xFF002171);
  static const Color primaryContainer = Color(0xFFE3F2FD);
  
  // Secondary - Verde esmeralda (sucesso, recuperação, glosa revertida)
  static const Color secondary = Color(0xFF00796B);
  static const Color secondaryLight = Color(0xFF26A69A);
  static const Color secondaryDark = Color(0xFF004D40);
  static const Color secondaryContainer = Color(0xFFE0F2F1);
  
  // Tertiary - Laranja/Âmbar (atenção, glosa aplicada, alertas)
  static const Color tertiary = Color(0xFFE65100);
  static const Color tertiaryLight = Color(0xFFFF9800);
  static const Color tertiaryDark = Color(0xFFBF360C);
  static const Color tertiaryContainer = Color(0xFFFFF3E0);
  
  // Status Colors
  static const Color statusGlosaAplicada = Color(0xFFD32F2F);      // Vermelho
  static const Color statusGlosaAceita = Color(0xFF757575);        // Cinza
  static const Color statusGlosaNaoAceita = Color(0xFFE65100);     // Laranja
  static const Color statusEmRecurso = Color(0xFF1E88E5);          // Azul
  static const Color statusRecuperadaParcial = Color(0xFF43A047);  // Verde claro
  static const Color statusRecuperadaTotal = Color(0xFF2E7D32);    // Verde escuro
  static const Color statusEncerrada = Color(0xFF546E7A);          // Azul acinzentado
  
  // Surface
  static const Color surface = Color(0xFFFAFAFA);
  static const Color surfaceVariant = Color(0xFFF5F5F5);
  static const Color surfaceContainer = Color(0xFFFFFFFF);
  
  // Text
  static const Color onPrimary = Color(0xFFFFFFFF);
  static const Color onSurface = Color(0xFF1A1A2E);
  static const Color onSurfaceVariant = Color(0xFF4A4A6A);
  static const Color outline = Color(0xFFE0E0E0);
  static const Color outlineVariant = Color(0xFFF0F0F0);
  
  // Error
  static const Color error = Color(0xFFC62828);
  static const Color errorContainer = Color(0xFFFDEDED);
  
  // Success
  static const Color success = Color(0xFF2E7D32);
  static const Color successContainer = Color(0xFFE8F5E9);
  
  // Warning
  static const Color warning = Color(0xFFF57F17);
  static const Color warningContainer = Color(0xFFFFF8E1);
  
  // Info
  static const Color info = Color(0xFF0277BD);
  static const Color infoContainer = Color(0xFFE1F5FE);
}

/// Tipografia do Sistema OPME
/// Usa Inter como fonte principal - limpa, legível, profissional
class AppTypography {
  static const String fontFamily = 'Inter';
  
  // Display
  static const TextStyle displayLarge = TextStyle(
    fontFamily: fontFamily,
    fontSize: 57,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.25,
    height: 1.12,
  );
  
  static const TextStyle displayMedium = TextStyle(
    fontFamily: fontFamily,
    fontSize: 45,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    height: 1.16,
  );
  
  static const TextStyle displaySmall = TextStyle(
    fontFamily: fontFamily,
    fontSize: 36,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    height: 1.22,
  );
  
  // Headline
  static const TextStyle headlineLarge = TextStyle(
    fontFamily: fontFamily,
    fontSize: 32,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
    height: 1.25,
  );
  
  static const TextStyle headlineMedium = TextStyle(
    fontFamily: fontFamily,
    fontSize: 28,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
    height: 1.29,
  );
  
  static const TextStyle headlineSmall = TextStyle(
    fontFamily: fontFamily,
    fontSize: 24,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
    height: 1.33,
  );
  
  // Title
  static const TextStyle titleLarge = TextStyle(
    fontFamily: fontFamily,
    fontSize: 22,
    fontWeight: FontWeight.w500,
    letterSpacing: 0,
    height: 1.27,
  );
  
  static const TextStyle titleMedium = TextStyle(
    fontFamily: fontFamily,
    fontSize: 16,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.15,
    height: 1.50,
  );
  
  static const TextStyle titleSmall = TextStyle(
    fontFamily: fontFamily,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.1,
    height: 1.43,
  );
  
  // Body
  static const TextStyle bodyLarge = TextStyle(
    fontFamily: fontFamily,
    fontSize: 16,
    fontWeight: FontWeight.w400,
    letterSpacing: 0.5,
    height: 1.50,
  );
  
  static const TextStyle bodyMedium = TextStyle(
    fontFamily: fontFamily,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    letterSpacing: 0.25,
    height: 1.43,
  );
  
  static const TextStyle bodySmall = TextStyle(
    fontFamily: fontFamily,
    fontSize: 12,
    fontWeight: FontWeight.w400,
    letterSpacing: 0.4,
    height: 1.33,
  );
  
  // Label
  static const TextStyle labelLarge = TextStyle(
    fontFamily: fontFamily,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.1,
    height: 1.43,
  );
  
  static const TextStyle labelMedium = TextStyle(
    fontFamily: fontFamily,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.5,
    height: 1.33,
  );
  
  static const TextStyle labelSmall = TextStyle(
    fontFamily: fontFamily,
    fontSize: 11,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.5,
    height: 1.45,
  );
  
  // Monospace para valores monetários
  static const TextStyle monetary = TextStyle(
    fontFamily: 'JetBrains Mono',
    fontSize: 14,
    fontWeight: FontWeight.w500,
    letterSpacing: 0,
    height: 1.43,
  );
  
  static const TextStyle monetaryLarge = TextStyle(
    fontFamily: 'JetBrains Mono',
    fontSize: 18,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
    height: 1.33,
  );
}

/// Espaçamentos do Sistema OPME
class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;
  static const double xxxl = 64;
}

/// Border Radius
class AppRadius {
  static const double none = 0;
  static const double sm = 4;
  static const double md = 8;
  static const double lg = 12;
  static const double xl = 16;
  static const double full = 9999;
}

/// Shadows
class AppShadows {
  static const List<BoxShadow> elevation1 = [
    BoxShadow(
      color: Color(0x14000000),
      blurRadius: 2,
      offset: Offset(0, 1),
    ),
  ];
  
  static const List<BoxShadow> elevation2 = [
    BoxShadow(
      color: Color(0x14000000),
      blurRadius: 4,
      offset: Offset(0, 2),
    ),
  ];
  
  static const List<BoxShadow> elevation3 = [
    BoxShadow(
      color: Color(0x14000000),
      blurRadius: 8,
      offset: Offset(0, 4),
    ),
  ];
  
  static const List<BoxShadow> elevation4 = [
    BoxShadow(
      color: Color(0x14000000),
      blurRadius: 16,
      offset: Offset(0, 8),
    ),
  ];
}

/// Tema Claro
ThemeData lightTheme = ThemeData(
  useMaterial3: true,
  brightness: Brightness.light,
  colorScheme: ColorScheme.light(
    primary: AppColors.primary,
    onPrimary: AppColors.onPrimary,
    primaryContainer: AppColors.primaryContainer,
    onPrimaryContainer: AppColors.onSurface,
    secondary: AppColors.secondary,
    onSecondary: AppColors.onPrimary,
    secondaryContainer: AppColors.secondaryContainer,
    onSecondaryContainer: AppColors.onSurface,
    tertiary: AppColors.tertiary,
    onTertiary: AppColors.onPrimary,
    tertiaryContainer: AppColors.tertiaryContainer,
    onTertiaryContainer: AppColors.onSurface,
    error: AppColors.error,
    onError: AppColors.onPrimary,
    errorContainer: AppColors.errorContainer,
    onErrorContainer: AppColors.onSurface,
    surface: AppColors.surface,
    onSurface: AppColors.onSurface,
    onSurfaceVariant: AppColors.onSurfaceVariant,
    outline: AppColors.outline,
    outlineVariant: AppColors.outlineVariant,
  ),
  textTheme: TextTheme(
    displayLarge: AppTypography.displayLarge,
    displayMedium: AppTypography.displayMedium,
    displaySmall: AppTypography.displaySmall,
    headlineLarge: AppTypography.headlineLarge,
    headlineMedium: AppTypography.headlineMedium,
    headlineSmall: AppTypography.headlineSmall,
    titleLarge: AppTypography.titleLarge,
    titleMedium: AppTypography.titleMedium,
    titleSmall: AppTypography.titleSmall,
    bodyLarge: AppTypography.bodyLarge,
    bodyMedium: AppTypography.bodyMedium,
    bodySmall: AppTypography.bodySmall,
    labelLarge: AppTypography.labelLarge,
    labelMedium: AppTypography.labelMedium,
    labelSmall: AppTypography.labelSmall,
  ),
  appBarTheme: AppBarTheme(
    centerTitle: false,
    elevation: 0,
    scrolledUnderElevation: 1,
    backgroundColor: AppColors.surface,
    foregroundColor: AppColors.onSurface,
    surfaceTintColor: AppColors.primary,
    titleTextStyle: AppTypography.headlineSmall.copyWith(
      color: AppColors.onSurface,
    ),
  ),
  cardTheme: CardTheme(
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.lg),
      side: BorderSide(color: AppColors.outlineVariant, width: 1),
    ),
    color: AppColors.surfaceContainer,
    surfaceTintColor: Colors.transparent,
    shadowColor: AppShadows.elevation1.first.color,
  ),
  elevatedButtonTheme: ElevatedButtonThemeData(
    style: ElevatedButton.styleFrom(
      elevation: 0,
      backgroundColor: AppColors.primary,
      foregroundColor: AppColors.onPrimary,
      padding: EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
      textStyle: AppTypography.labelLarge,
    ),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      foregroundColor: AppColors.primary,
      side: BorderSide(color: AppColors.primary, width: 1.5),
      padding: EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
      textStyle: AppTypography.labelLarge,
    ),
  ),
  textButtonTheme: TextButtonThemeData(
    style: TextButton.styleFrom(
      foregroundColor: AppColors.primary,
      padding: EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
      textStyle: AppTypography.labelLarge,
    ),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: AppColors.surfaceContainer,
    contentPadding: EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.md),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: BorderSide(color: AppColors.outline),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: BorderSide(color: AppColors.outline),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: BorderSide(color: AppColors.primary, width: 2),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: BorderSide(color: AppColors.error),
    ),
    labelStyle: AppTypography.bodyMedium.copyWith(color: AppColors.onSurfaceVariant),
    hintStyle: AppTypography.bodyMedium.copyWith(color: AppColors.onSurfaceVariant.withOpacity(0.6)),
    errorStyle: AppTypography.bodySmall.copyWith(color: AppColors.error),
  ),
  dataTableTheme: DataTableThemeData(
    headingRowColor: WidgetStateProperty.resolveWith((states) => AppColors.primaryContainer),
    headingTextStyle: AppTypography.labelLarge.copyWith(color: AppColors.onSurface, fontWeight: FontWeight.w600),
    dataRowMinHeight: 48,
    dataRowMaxHeight: 56,
    horizontalMargin: AppSpacing.md,
    columnSpacing: AppSpacing.md,
    dividerThickness: 1,
    decoration: BoxDecoration(
      border: Border.all(color: AppColors.outlineVariant),
      borderRadius: BorderRadius.circular(AppRadius.md),
    ),
  ),
  chipTheme: ChipThemeData(
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.full)),
    labelStyle: AppTypography.labelSmall,
    side: BorderSide(color: AppColors.outline),
    backgroundColor: AppColors.surfaceVariant,
    selectedColor: AppColors.primaryContainer,
    disabledColor: AppColors.surfaceVariant.withOpacity(0.5),
  ),
  dividerTheme: DividerThemeData(
    color: AppColors.outlineVariant,
    thickness: 1,
    space: 1,
  ),
  listTileTheme: ListTileThemeData(
    contentPadding: EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs),
    titleTextStyle: AppTypography.bodyLarge,
    subtitleTextStyle: AppTypography.bodyMedium.copyWith(color: AppColors.onSurfaceVariant),
    leadingAndTrailingTextStyle: AppTypography.bodyMedium,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
  ),
  tabBarTheme: TabBarTheme(
    labelStyle: AppTypography.labelLarge,
    unselectedLabelStyle: AppTypography.labelLarge,
    labelColor: AppColors.primary,
    unselectedLabelColor: AppColors.onSurfaceVariant,
    indicator: BoxDecoration(
      border: Border(
        bottom: BorderSide(color: AppColors.primary, width: 3),
      ),
    ),
    dividerColor: Colors.transparent,
  ),
  bottomNavigationBarTheme: BottomNavigationBarThemeData(
    elevation: 8,
    selectedItemColor: AppColors.primary,
    unselectedItemColor: AppColors.onSurfaceVariant,
    selectedLabelStyle: AppTypography.labelSmall,
    unselectedLabelStyle: AppTypography.labelSmall,
    type: BottomNavigationBarType.fixed,
    backgroundColor: AppColors.surfaceContainer,
  ),
  navigationBarTheme: NavigationBarThemeData(
    elevation: 8,
    indicatorColor: AppColors.primaryContainer,
    labelTextStyle: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.selected)) {
        return AppTypography.labelSmall.copyWith(color: AppColors.primary);
      }
      return AppTypography.labelSmall.copyWith(color: AppColors.onSurfaceVariant);
    }),
    backgroundColor: AppColors.surfaceContainer,
  ),
);

/// Tema Escuro
ThemeData darkTheme = ThemeData(
  useMaterial3: true,
  brightness: Brightness.dark,
  colorScheme: ColorScheme.dark(
    primary: AppColors.primaryLight,
    onPrimary: AppColors.onPrimary,
    primaryContainer: AppColors.primaryDark,
    onPrimaryContainer: AppColors.onPrimary,
    secondary: AppColors.secondaryLight,
    onSecondary: AppColors.onPrimary,
    secondaryContainer: AppColors.secondaryDark,
    onSecondaryContainer: AppColors.onPrimary,
    tertiary: AppColors.tertiaryLight,
    onTertiary: AppColors.onPrimary,
    tertiaryContainer: AppColors.tertiaryDark,
    onTertiaryContainer: AppColors.onPrimary,
    error: AppColors.error,
    onError: AppColors.onPrimary,
    errorContainer: AppColors.errorContainer,
    onErrorContainer: AppColors.onPrimary,
    surface: Color(0xFF121212),
    onSurface: Color(0xFFE0E0E0),
    onSurfaceVariant: Color(0xFFB0B0B0),
    outline: Color(0xFF404040),
    outlineVariant: Color(0xFF303030),
  ),
  textTheme: TextTheme(
    displayLarge: AppTypography.displayLarge.copyWith(color: Colors.white),
    displayMedium: AppTypography.displayMedium.copyWith(color: Colors.white),
    displaySmall: AppTypography.displaySmall.copyWith(color: Colors.white),
    headlineLarge: AppTypography.headlineLarge.copyWith(color: Colors.white),
    headlineMedium: AppTypography.headlineMedium.copyWith(color: Colors.white),
    headlineSmall: AppTypography.headlineSmall.copyWith(color: Colors.white),
    titleLarge: AppTypography.titleLarge.copyWith(color: Colors.white),
    titleMedium: AppTypography.titleMedium.copyWith(color: Colors.white),
    titleSmall: AppTypography.titleSmall.copyWith(color: Colors.white),
    bodyLarge: AppTypography.bodyLarge.copyWith(color: Colors.white),
    bodyMedium: AppTypography.bodyMedium.copyWith(color: Colors.white),
    bodySmall: AppTypography.bodySmall.copyWith(color: Colors.white70),
    labelLarge: AppTypography.labelLarge.copyWith(color: Colors.white),
    labelMedium: AppTypography.labelMedium.copyWith(color: Colors.white70),
    labelSmall: AppTypography.labelSmall.copyWith(color: Colors.white70),
  ),
  appBarTheme: AppBarTheme(
    centerTitle: false,
    elevation: 0,
    scrolledUnderElevation: 1,
    backgroundColor: Color(0xFF1E1E1E),
    foregroundColor: Colors.white,
    surfaceTintColor: AppColors.primaryLight,
    titleTextStyle: AppTypography.headlineSmall.copyWith(color: Colors.white),
  ),
  cardTheme: CardTheme(
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.lg),
      side: BorderSide(color: Color(0xFF404040), width: 1),
    ),
    color: Color(0xFF1E1E1E),
    surfaceTintColor: Colors.transparent,
    shadowColor: Colors.black54,
  ),
  elevatedButtonTheme: ElevatedButtonThemeData(
    style: ElevatedButton.styleFrom(
      elevation: 0,
      backgroundColor: AppColors.primaryLight,
      foregroundColor: AppColors.onPrimary,
      padding: EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
      textStyle: AppTypography.labelLarge,
    ),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      foregroundColor: AppColors.primaryLight,
      side: BorderSide(color: AppColors.primaryLight, width: 1.5),
      padding: EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
      textStyle: AppTypography.labelLarge,
    ),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: Color(0xFF2C2C2C),
    contentPadding: EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.md),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: BorderSide(color: Color(0xFF404040)),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: BorderSide(color: Color(0xFF404040)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: BorderSide(color: AppColors.primaryLight, width: 2),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: BorderSide(color: AppColors.error),
    ),
    labelStyle: AppTypography.bodyMedium.copyWith(color: Colors.white70),
    hintStyle: AppTypography.bodyMedium.copyWith(color: Colors.white54),
    errorStyle: AppTypography.bodySmall.copyWith(color: AppColors.error),
  ),
  dataTableTheme: DataTableThemeData(
    headingRowColor: WidgetStateProperty.resolveWith((states) => AppColors.primaryDark),
    headingTextStyle: AppTypography.labelLarge.copyWith(color: Colors.white, fontWeight: FontWeight.w600),
    dataRowMinHeight: 48,
    dataRowMaxHeight: 56,
    horizontalMargin: AppSpacing.md,
    columnSpacing: AppSpacing.md,
    dividerThickness: 1,
    decoration: BoxDecoration(
      border: Border.all(color: Color(0xFF404040)),
      borderRadius: BorderRadius.circular(AppRadius.md),
    ),
  ),
  chipTheme: ChipThemeData(
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.full)),
    labelStyle: AppTypography.labelSmall,
    side: BorderSide(color: Color(0xFF404040)),
    backgroundColor: Color(0xFF2C2C2C),
    selectedColor: AppColors.primaryDark,
    disabledColor: Color(0xFF2C2C2C).withOpacity(0.5),
  ),
  dividerTheme: DividerThemeData(
    color: Color(0xFF404040),
    thickness: 1,
    space: 1,
  ),
  bottomNavigationBarTheme: BottomNavigationBarThemeData(
    elevation: 8,
    selectedItemColor: AppColors.primaryLight,
    unselectedItemColor: Colors.white70,
    selectedLabelStyle: AppTypography.labelSmall,
    unselectedLabelStyle: AppTypography.labelSmall,
    type: BottomNavigationBarType.fixed,
    backgroundColor: Color(0xFF1E1E1E),
  ),
  navigationBarTheme: NavigationBarThemeData(
    elevation: 8,
    indicatorColor: AppColors.primaryDark,
    labelTextStyle: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.selected)) {
        return AppTypography.labelSmall.copyWith(color: AppColors.primaryLight);
      }
      return AppTypography.labelSmall.copyWith(color: Colors.white70);
    }),
    backgroundColor: Color(0xFF1E1E1E),
  ),
);