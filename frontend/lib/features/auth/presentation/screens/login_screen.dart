import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:opme_frontend/core/auth/auth_provider.dart';
import 'package:opme_frontend/core/theme/app_theme.dart';
import 'package:opme_frontend/shared/widgets/animations.dart';

/// Tela executiva de autenticação do Sistema OPME (`SPEC.md` 3.3 / `AC-07`).
///
/// Desktop (`>= 920px`): layout split-screen institucional com `AppColors.brandGradient`
/// e destaques animados `FadeSlideIn`.
/// Mobile / Compacto (`< 920px`): card centralizado responsivo.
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
    GoRouter.maybeOf(context)?.go('/dashboard');
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWideDesktop = constraints.maxWidth >= 920;

          if (isWideDesktop) {
            return Row(
              children: [
                Expanded(
                  flex: 11,
                  child: _buildInstitutionalPanel(context),
                ),
                Expanded(
                  flex: 10,
                  child: Stack(
                    children: [
                      Positioned(
                        top: AppSpacingLg,
                        right: AppSpacingLg,
                        child: _buildThemeToggle(context, isDark, cs),
                      ),
                      Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacingXxl,
                            vertical: AppSpacingXl,
                          ),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 430),
                            child: FadeSlideIn(
                              duration: const Duration(milliseconds: 280),
                              child: _buildLoginFormCard(
                                context,
                                authState: authState,
                                showBrandLogo: false,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          }

          return SafeArea(
            child: Stack(
              children: [
                Positioned(
                  top: AppSpacingSm,
                  right: AppSpacingMd,
                  child: _buildThemeToggle(context, isDark, cs),
                ),
                Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacingLg,
                      vertical: AppSpacingMd,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: FadeSlideIn(
                        duration: const Duration(milliseconds: 240),
                        child: _buildLoginFormCard(
                          context,
                          authState: authState,
                          showBrandLogo: true,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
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
          backgroundColor: cs.surfaceContainerLow,
        ),
        icon: Icon(
          isDark ? Icons.light_mode_rounded : Icons.dark_mode_outlined,
          size: 19,
          color: isDark ? AppColors.tertiaryLight : cs.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _buildInstitutionalPanel(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      decoration: const BoxDecoration(
        gradient: AppColors.brandGradient,
      ),
      child: Stack(
        children: [
          Positioned(
            top: -90,
            right: -70,
            child: Container(
              width: 320,
              height: 320,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.05),
              ),
            ),
          ),
          Positioned(
            bottom: -110,
            left: -60,
            child: Container(
              width: 380,
              height: 380,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.04),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacingXxl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FadeSlideIn(
                    duration: const Duration(milliseconds: 240),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(AppRadiusMd),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.24),
                            ),
                          ),
                          child: const Icon(
                            Icons.local_hospital_rounded,
                            color: Colors.white,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: AppSpacingMd),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Sistema OPME',
                              style: theme.textTheme.titleLarge?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Plataforma Executiva de Contas & Glosas TISS',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: Colors.white.withValues(alpha: 0.8),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  FadeSlideIn(
                    delay: const Duration(milliseconds: 60),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(AppRadiusFull),
                            ),
                            child: Text(
                              'GOVERNANÇA FINANCEIRA HOSPITALAR',
                              style: AppTypography.labelSmall.copyWith(
                                color: Colors.white,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpacingLg),
                          Text(
                            'Auditoria precisa de contas médicas, OPME e recursos de glosa.',
                            style: AppTypography.displaySmall.copyWith(
                              color: Colors.white,
                              height: 1.18,
                            ),
                          ),
                          const SizedBox(height: AppSpacingMd),
                          Text(
                            'Conferência matemática integral de planilhas e demonstrativos XML TISS com rastreabilidade ponta a ponta por unidade hospitalar.',
                            style: theme.textTheme.bodyLarge?.copyWith(
                              color: Colors.white.withValues(alpha: 0.86),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacingXl),
                  const FadeSlideIn(
                    delay: Duration(milliseconds: 120),
                    child: Column(
                      children: [
                        _InstitutionalFeatureTile(
                          icon: Icons.calculate_outlined,
                          title: 'Integridade Monetária Decimal',
                          subtitle:
                              'Zero descarte de linhas e conciliação exata entre arquivo importado e banco PostgreSQL.',
                        ),
                        SizedBox(height: AppSpacingMd),
                        _InstitutionalFeatureTile(
                          icon: Icons.auto_awesome_mosaic_outlined,
                          title: 'Classificação Inteligente OPME',
                          subtitle:
                              'Identificação determinística de agregados MAT/MED/OPME, materiais, medicamentos e taxas.',
                        ),
                        SizedBox(height: AppSpacingMd),
                        _InstitutionalFeatureTile(
                          icon: Icons.verified_user_outlined,
                          title: 'Segurança RBAC & Conformidade LGPD',
                          subtitle:
                              'Isolamento rigoroso multi-unidade, pseudonimização criptográfica e trilha completa de auditoria.',
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Text(
                    'Kora Saúde · Hub Norte — Ambiente Auditado WCAG 2.2 AA',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: Colors.white.withValues(alpha: 0.72),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoginFormCard(
    BuildContext context, {
    required AuthState authState,
    required bool showBrandLogo,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final errorMsg = authState.errorMessage;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadiusXl),
        side: BorderSide(color: cs.outlineVariant),
      ),
      child: Padding(
        padding: EdgeInsets.all(showBrandLogo ? AppSpacingLg : AppSpacingXl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showBrandLogo) ...[
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      gradient: AppColors.brandGradient,
                      borderRadius: BorderRadius.circular(AppRadiusMd),
                    ),
                    child: const Icon(
                      Icons.medical_services_outlined,
                      size: 22,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: AppSpacingMd),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sistema OPME',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: cs.onSurface,
                          ),
                        ),
                        Text(
                          'Contas Médicas, OPME e Glosas',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacingLg),
            ] else ...[
              Text(
                'Acesso ao Painel',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Utilize suas credenciais corporativas para acessar sua unidade.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacingXl),
            ],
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
                    color: cs.error.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      color: cs.error,
                      size: 20,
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
                      constraints: const BoxConstraints(),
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
                      prefixIcon: Icon(Icons.alternate_email_rounded),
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
                      prefixIcon: const Icon(Icons.lock_outline_rounded),
                      suffixIcon: IconButton(
                        tooltip:
                            _obscurePassword ? 'Mostrar senha' : 'Ocultar senha',
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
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
                      padding: const EdgeInsets.symmetric(vertical: 15),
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
                                height: 18,
                                width: 18,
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
            const SizedBox(height: AppSpacingMd),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.shield_outlined,
                  size: 14,
                  color: cs.onSurfaceVariant.withValues(alpha: 0.75),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Sessão protegida JWT · Kora Hub Norte v1.0',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant.withValues(alpha: 0.75),
                    ),
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _InstitutionalFeatureTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _InstitutionalFeatureTile({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      constraints: const BoxConstraints(maxWidth: 520),
      padding: const EdgeInsets.all(AppSpacingMd),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(AppRadiusLg),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.16),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(AppRadiusMd),
            ),
            child: Icon(icon, color: Colors.white, size: 20),
          ),
          const SizedBox(width: AppSpacingMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: Colors.white.withValues(alpha: 0.82),
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
