import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:opme_frontend/core/auth/auth_provider.dart';
import 'package:opme_frontend/core/theme/app_theme.dart';
import 'package:opme_frontend/shared/widgets/animations.dart';

/// Tela de autenticação do Sistema OPME (`SPEC.md` 3.3 / `AC-07`).
///
/// Layout limpo e centralizado com fundo em tons suaves quase imperceptíveis,
/// exibindo apenas o formulário de login e senha.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    ref.read(authProvider.notifier).clearError();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    FocusScope.of(context).unfocus();

    final success = await ref.read(authProvider.notifier).login(
          _emailController.text.trim(),
          _passwordController.text,
        );

    if (!mounted || !success) return;
    GoRouter.maybeOf(context)?.go('/contas');
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final baseBg = theme.scaffoldBackgroundColor;

    return Scaffold(
      backgroundColor: baseBg,
      body: SafeArea(
        child: Stack(
          children: [
            Positioned(
              top: AppSpacingMd,
              left: AppSpacingLg,
              child: RichText(
                text: TextSpan(
                  style: TextStyle(
                    fontFamily: AppTypography.fontFamily,
                    fontSize: 18,
                    letterSpacing: -0.5,
                    color: cs.onSurface,
                  ),
                  children: [
                    const TextSpan(
                      text: 'OPME',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    TextSpan(
                      text: '/XML',
                      style: TextStyle(
                        fontWeight: FontWeight.w400,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              top: AppSpacingMd,
              right: AppSpacingMd,
              child: _buildThemeToggle(context, isDark, cs),
            ),
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacingLg,
                  vertical: AppSpacingXxl,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: FadeSlideIn(
                    duration: const Duration(milliseconds: 220),
                    child: _buildLoginFormCard(
                      context,
                      authState: authState,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildThemeToggle(BuildContext context, bool isDark, ColorScheme cs) {
    return Tooltip(
      message: isDark ? 'Ativar modo claro' : 'Ativar modo escuro',
      child: IconButton.outlined(
        onPressed: () {
          ref.read(themeModeProvider.notifier).toggleTheme(
                currentPlatformBrightness:
                    MediaQuery.platformBrightnessOf(context),
              );
        },
        style: IconButton.styleFrom(
          side: BorderSide(color: cs.outlineVariant),
          backgroundColor: cs.surfaceContainer,
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        ),
        icon: Icon(
          isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
          size: 19,
          color: cs.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _buildLoginFormCard(
    BuildContext context, {
    required AuthState authState,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final errorMsg = authState.errorMessage;

    return Container(
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? cs.surfaceContainer,
        border: Border(
          top: BorderSide(color: cs.onSurface, width: 2),
          left: BorderSide(color: cs.outlineVariant),
          right: BorderSide(color: cs.outlineVariant),
          bottom: BorderSide(color: cs.outlineVariant),
        ),
        boxShadow: AppShadows.elevation1,
      ),
      padding: const EdgeInsets.all(AppSpacingXl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'AUDITORIA FINANCEIRA TISS',
            style: TextStyle(
              fontFamily: AppTypography.fontFamily,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.8,
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Sistema OPME',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w600,
              letterSpacing: -0.6,
              color: cs.onSurface,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Acesso restrito para conferência de contas, itens e glosas.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacingLg),
          Divider(color: cs.outlineVariant, height: 1),
          const SizedBox(height: AppSpacingLg),
          if (errorMsg != null && errorMsg.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacingMd,
                vertical: 12,
              ),
              margin: const EdgeInsets.only(bottom: AppSpacingMd),
              decoration: BoxDecoration(
                color: cs.errorContainer,
                borderRadius: BorderRadius.circular(AppRadiusMd),
                border: Border.all(
                  color: cs.error.withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    color: cs.error,
                    size: 19,
                  ),
                  const SizedBox(width: AppSpacingSm + 2),
                  Expanded(
                    child: Text(
                      errorMsg,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onErrorContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: cs.onErrorContainer,
                    ),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 32, minHeight: 32),
                    tooltip: 'Fechar alerta',
                    onPressed: () =>
                        ref.read(authProvider.notifier).clearError(),
                  ),
                ],
              ),
            ),
          Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _emailController,
                  enabled: !authState.isLoading,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  textInputAction: TextInputAction.next,
                  onChanged: (_) {
                    if (authState.errorMessage != null) {
                      ref.read(authProvider.notifier).clearError();
                    }
                  },
                  decoration: const InputDecoration(
                    labelText: 'E-mail corporativo',
                    hintText: 'analista@hospital.com.br',
                    prefixIcon: Icon(Icons.alternate_email_rounded, size: 19),
                  ),
                  validator: (value) {
                    final trimmed = value?.trim() ?? '';
                    if (trimmed.isEmpty) {
                      return 'Informe o e-mail corporativo';
                    }
                    if (!trimmed.contains('@') || !trimmed.contains('.')) {
                      return 'Informe um e-mail válido';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: AppSpacingMd),
                TextFormField(
                  controller: _passwordController,
                  enabled: !authState.isLoading,
                  obscureText: _obscurePassword,
                  autofillHints: const [AutofillHints.password],
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) => _handleLogin(),
                  decoration: InputDecoration(
                    labelText: 'Senha',
                    hintText: '••••••••',
                    prefixIcon:
                        const Icon(Icons.lock_outline_rounded, size: 19),
                    suffixIcon: IconButton(
                      tooltip:
                          _obscurePassword ? 'Mostrar senha' : 'Ocultar senha',
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 19,
                      ),
                      onPressed: () => setState(
                        () => _obscurePassword = !_obscurePassword,
                      ),
                    ),
                  ),
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Informe a senha de acesso';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: AppSpacingLg),
                FilledButton(
                  onPressed: authState.isLoading ? null : _handleLogin,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadiusMd),
                    ),
                  ),
                  child: authState.isLoading
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              height: 16,
                              width: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: cs.onPrimary,
                              ),
                            ),
                            const SizedBox(width: 10),
                            const Text('Autenticando...'),
                          ],
                        )
                      : const Text('Entrar'),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacingLg),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ExcludeSemantics(
                child: Icon(
                  Icons.shield_outlined,
                  size: 13,
                  color: cs.onSurfaceVariant.withValues(alpha: 0.8),
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Sessão protegida JWT · Sistema OPME v1.0',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant.withValues(alpha: 0.8),
                  ),
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
