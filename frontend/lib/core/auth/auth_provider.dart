import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../network/api_client.dart';

/// Permissões RBAC efetivas do usuário autenticado (`/api/v1/auth/usuarios/me/`).
@immutable
class UserPermissions {
  final bool podeEditar;
  final bool podeImportar;
  final bool isAdmin;

  const UserPermissions({
    required this.podeEditar,
    required this.podeImportar,
    required this.isAdmin,
  });

  factory UserPermissions.fromJson(
    Map<String, dynamic>? json, {
    String perfilFallback = 'consulta',
  }) {
    if (json != null) {
      return UserPermissions(
        podeEditar: json['pode_editar'] == true,
        podeImportar: json['pode_importar'] == true,
        isAdmin: json['is_admin'] == true,
      );
    }
    final isAdm = perfilFallback == 'administrador';
    final canWrite = isAdm || perfilFallback == 'faturamento_glosa';
    return UserPermissions(
      podeEditar: canWrite,
      podeImportar: canWrite,
      isAdmin: isAdm,
    );
  }
}

/// Modelo leve de Unidade Hospitalar para o seletor global (`CONST-012`) e filtros.
@immutable
class UnidadeOption {
  final int id;
  final String nome;
  final String? sigla;
  final String? cnes;

  const UnidadeOption({
    required this.id,
    required this.nome,
    this.sigla,
    this.cnes,
  });

  factory UnidadeOption.fromJson(Map<String, dynamic> json) {
    final rawId = json['id'];
    final id = rawId is int ? rawId : int.tryParse(rawId?.toString() ?? '') ?? 0;
    return UnidadeOption(
      id: id,
      nome: json['nome']?.toString() ?? 'Unidade #$id',
      sigla: json['sigla']?.toString() ?? json['codigo']?.toString(),
      cnes: json['cnes']?.toString(),
    );
  }
}

/// Modelo do usuário autenticado retornado por `GET /api/v1/auth/usuarios/me/`.
@immutable
class MeUser {
  final int id;
  final String username;
  final String email;
  final String firstName;
  final String lastName;
  final String perfil;
  final String perfilDisplay;
  final List<int> unidades;
  final List<String> unidadesNomes;
  final String telefone;
  final UserPermissions permissoes;

  const MeUser({
    required this.id,
    required this.username,
    required this.email,
    required this.firstName,
    required this.lastName,
    required this.perfil,
    required this.perfilDisplay,
    required this.unidades,
    required this.unidadesNomes,
    required this.telefone,
    required this.permissoes,
  });

  factory MeUser.fromJson(Map<String, dynamic> json) {
    final rawId = json['id'];
    final id = rawId is int ? rawId : int.tryParse(rawId?.toString() ?? '') ?? 0;
    final perfil = json['perfil']?.toString() ?? 'consulta';

    final rawUnidades = json['unidades'];
    final unidadesList = <int>[];
    if (rawUnidades is List) {
      for (final item in rawUnidades) {
        final parsed = item is int ? item : int.tryParse(item?.toString() ?? '');
        if (parsed != null) unidadesList.add(parsed);
      }
    }

    final rawNomes = json['unidades_nomes'];
    final nomesList = rawNomes is List
        ? rawNomes.map((e) => e.toString()).toList()
        : <String>[];

    final rawPermissoes = json['permissoes'];
    final permsMap = rawPermissoes is Map
        ? Map<String, dynamic>.from(rawPermissoes)
        : null;

    return MeUser(
      id: id,
      username: json['username']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      firstName: json['first_name']?.toString() ?? '',
      lastName: json['last_name']?.toString() ?? '',
      perfil: perfil,
      perfilDisplay: json['perfil_display']?.toString() ?? _defaultPerfilLabel(perfil),
      unidades: unidadesList,
      unidadesNomes: nomesList,
      telefone: json['telefone']?.toString() ?? '',
      permissoes: UserPermissions.fromJson(permsMap, perfilFallback: perfil),
    );
  }

  static String _defaultPerfilLabel(String perfil) {
    switch (perfil) {
      case 'administrador':
        return 'Administrador';
      case 'faturamento_glosa':
        return 'Faturamento/Glosa';
      case 'consulta':
        return 'Consulta';
      default:
        return perfil;
    }
  }

  String get nomeCompleto {
    final full = '$firstName $lastName'.trim();
    if (full.isNotEmpty) return full;
    if (username.isNotEmpty) return username;
    return email;
  }

  String get iniciais {
    final parts = nomeCompleto.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2) {
      return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
    }
    if (parts.length == 1 && parts.first.isNotEmpty) {
      final word = parts.first;
      return word.substring(0, word.length >= 2 ? 2 : 1).toUpperCase();
    }
    return 'OP';
  }

  bool get podeEditar => permissoes.podeEditar;
  bool get podeImportar => permissoes.podeImportar;
  bool get isAdmin => permissoes.isAdmin;

  List<UnidadeOption> get unidadesOptions {
    final list = <UnidadeOption>[];
    for (var i = 0; i < unidades.length; i++) {
      final uid = unidades[i];
      final nome = i < unidadesNomes.length ? unidadesNomes[i] : 'Unidade #$uid';
      list.add(UnidadeOption(id: uid, nome: nome));
    }
    return list;
  }
}

/// Alias compatível com SPEC 3.3 (`UsuarioMe` e `MeUser`).
typedef UsuarioMe = MeUser;

const Object _sentinel = Object();

/// Estado global de autenticação e sessão RBAC.
@immutable
class AuthState {
  final bool isInitialized;
  final bool isAuthenticated;
  final bool isLoading;
  final MeUser? user;
  final String? accessToken;
  final String? errorMessage;

  const AuthState({
    this.isInitialized = false,
    this.isAuthenticated = false,
    this.isLoading = false,
    this.user,
    this.accessToken,
    this.errorMessage,
  });

  bool get isLoggedIn => isAuthenticated;
  bool get podeEditar => user?.podeEditar ?? false;
  bool get podeImportar => user?.podeImportar ?? false;
  bool get isAdmin => user?.isAdmin ?? false;

  AuthState copyWith({
    bool? isInitialized,
    bool? isAuthenticated,
    bool? isLoading,
    Object? user = _sentinel,
    Object? accessToken = _sentinel,
    Object? errorMessage = _sentinel,
  }) {
    return AuthState(
      isInitialized: isInitialized ?? this.isInitialized,
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      isLoading: isLoading ?? this.isLoading,
      user: identical(user, _sentinel) ? this.user : user as MeUser?,
      accessToken: identical(accessToken, _sentinel)
          ? this.accessToken
          : accessToken as String?,
      errorMessage: identical(errorMessage, _sentinel)
          ? this.errorMessage
          : errorMessage as String?,
    );
  }
}

/// Gerenciador de autenticação reativo com restauração de sessão e perfil `/me/`.
class AuthNotifier extends StateNotifier<AuthState> {
  final Ref _ref;

  AuthNotifier(this._ref) : super(const AuthState()) {
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedAccess = prefs.getString('access_token');
      if (savedAccess == null || savedAccess.isEmpty) {
        if (mounted) {
          state = const AuthState(isInitialized: true, isAuthenticated: false);
        }
        return;
      }

      final api = _ref.read(apiClientProvider);
      final meJson = await api.getMe();
      final meUser = MeUser.fromJson(meJson);
      _syncDefaultUnidadeForUser(meUser);

      if (mounted) {
        state = AuthState(
          isInitialized: true,
          isAuthenticated: true,
          user: meUser,
          accessToken: prefs.getString('access_token') ?? savedAccess,
        );
      }
    } catch (_) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('access_token');
      await prefs.remove('refresh_token');
      if (mounted) {
        state = const AuthState(isInitialized: true, isAuthenticated: false);
      }
    }
  }

  /// Autentica usuário por e-mail e senha, persiste tokens e carrega `/usuarios/me/`.
  Future<bool> login(String email, String password) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final api = _ref.read(apiClientProvider);
      final tokens = await api.login(email, password);
      final access = tokens['access']?.toString();
      final refresh = tokens['refresh']?.toString();

      if (access == null || access.isEmpty) {
        throw StateError('Resposta de autenticação inválida.');
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('access_token', access);
      if (refresh != null && refresh.isNotEmpty) {
        await prefs.setString('refresh_token', refresh);
      }

      final meJson = await api.getMe();
      final meUser = MeUser.fromJson(meJson);
      _syncDefaultUnidadeForUser(meUser);

      if (mounted) {
        state = AuthState(
          isInitialized: true,
          isAuthenticated: true,
          isLoading: false,
          user: meUser,
          accessToken: access,
        );
      }
      return true;
    } catch (e) {
      final message = ApiClient.extractErrorMessage(
        e,
        fallback: 'Credenciais inválidas ou conta inativa. Verifique e-mail e senha.',
      );
      if (mounted) {
        state = AuthState(
          isInitialized: true,
          isAuthenticated: false,
          isLoading: false,
          errorMessage: message,
        );
      }
      return false;
    }
  }

  /// Recarrega dados do perfil atual (`/api/v1/auth/usuarios/me/`).
  Future<void> refreshProfile() async {
    if (!state.isAuthenticated) return;
    try {
      final api = _ref.read(apiClientProvider);
      final meJson = await api.getMe();
      final meUser = MeUser.fromJson(meJson);
      _syncDefaultUnidadeForUser(meUser);
      if (mounted) {
        state = state.copyWith(user: meUser, errorMessage: null);
      }
    } catch (_) {
      // Mantém perfil em cache caso haja oscilação transitória de rede.
    }
  }

  /// Encerra sessão revogando o refresh token no backend (`/api/v1/auth/logout/`) e limpando armazenamento local.
  Future<void> logout() async {
    state = state.copyWith(isLoading: true);
    try {
      final api = _ref.read(apiClientProvider);
      await api.logout();
    } finally {
      if (mounted) {
        state = const AuthState(isInitialized: true, isAuthenticated: false);
      }
    }
  }

  /// Acionado automaticamente quando o interceptor `401` esgota o refresh token.
  void handleSessionExpired() {
    if (!mounted) return;
    if (state.isAuthenticated) {
      state = const AuthState(
        isInitialized: true,
        isAuthenticated: false,
        errorMessage: 'Sua sessão expirou. Faça login novamente.',
      );
    }
  }

  void clearError() {
    if (state.errorMessage != null) {
      state = state.copyWith(errorMessage: null);
    }
  }

  void _syncDefaultUnidadeForUser(MeUser user) {
    final unidadeNotifier = _ref.read(selectedUnidadeIdProvider.notifier);
    unidadeNotifier.reconcileWithUser(user);
  }
}

final authProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  final notifier = AuthNotifier(ref);
  ref.listen<int>(sessionExpiredSignalProvider, (prev, next) {
    if (prev != next) {
      notifier.handleSessionExpired();
    }
  });
  return notifier;
});

/// `Listenable` (`ValueNotifier<int>`) para `GoRouter.refreshListenable` sem recriar instância do router.
final authRefreshListenableProvider = Provider<ValueNotifier<int>>((ref) {
  final notifier = ValueNotifier<int>(0);
  ref.listen<AuthState>(authProvider, (prev, next) {
    if (prev?.isAuthenticated != next.isAuthenticated ||
        prev?.isInitialized != next.isInitialized ||
        prev?.user?.perfil != next.user?.perfil) {
      notifier.value++;
    }
  });
  ref.onDispose(notifier.dispose);
  return notifier;
});

// -----------------------------------------------------------------------------
// Seletor Global de Unidade (`CONST-012`)
// -----------------------------------------------------------------------------

class SelectedUnidadeNotifier extends StateNotifier<int?> {
  static const String _prefsKey = 'selected_unidade_id';

  SelectedUnidadeNotifier() : super(null) {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getInt(_prefsKey);
    if (saved != null && mounted) {
      state = saved;
    }
  }

  Future<void> selectUnidade(int? unidadeId) async {
    state = unidadeId;
    final prefs = await SharedPreferences.getInstance();
    if (unidadeId == null) {
      await prefs.remove(_prefsKey);
    } else {
      await prefs.setInt(_prefsKey, unidadeId);
    }
  }

  /// Garante que usuários não-admin nunca fiquem com uma unidade sem permissão selecionada.
  Future<void> reconcileWithUser(MeUser user) async {
    if (user.isAdmin) return;
    if (user.unidades.length == 1) {
      await selectUnidade(user.unidades.first);
      return;
    }
    if (state != null && !user.unidades.contains(state)) {
      await selectUnidade(user.unidades.isNotEmpty ? user.unidades.first : null);
    }
  }
}

final selectedUnidadeIdProvider =
    StateNotifierProvider<SelectedUnidadeNotifier, int?>((ref) {
  return SelectedUnidadeNotifier();
});

/// Alias semântico compatível com `SPEC.md` Seção 3.3.
final unidadeSelecionadaProvider = selectedUnidadeIdProvider;

/// Carrega lista de unidades acessíveis pelo usuário autenticado para o seletor global e filtros.
final unidadesDisponiveisProvider =
    FutureProvider<List<UnidadeOption>>((ref) async {
  final auth = ref.watch(authProvider);
  if (!auth.isAuthenticated) {
    return const <UnidadeOption>[];
  }
  try {
    final api = ref.watch(apiClientProvider);
    final res = await api.getUnidades(ativo: true);
    final rawList = res['results'] as List? ?? const [];
    final parsed = rawList
        .whereType<Map>()
        .map((m) => UnidadeOption.fromJson(Map<String, dynamic>.from(m)))
        .where((u) => u.id > 0)
        .toList();
    if (parsed.isNotEmpty) {
      if (auth.user != null && !auth.user!.isAdmin) {
        final allowed = auth.user!.unidades.toSet();
        return parsed.where((u) => allowed.contains(u.id)).toList();
      }
      return parsed;
    }
  } catch (_) {
    // Fallback seguro usando unidades vindas em /usuarios/me/
  }
  return auth.user?.unidadesOptions ?? const <UnidadeOption>[];
});

// -----------------------------------------------------------------------------
// Preferências Persistidas de Interface (`themeMode`, `compactMode`, `pageSize`)
// -----------------------------------------------------------------------------

class ThemeModeNotifier extends StateNotifier<ThemeMode> {
  static const String _prefsKey = 'opme_theme_mode';

  ThemeModeNotifier() : super(ThemeMode.light) {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (!mounted || raw == null) return;
    switch (raw) {
      case 'dark':
        state = ThemeMode.dark;
        break;
      case 'system':
        state = ThemeMode.system;
        break;
      default:
        state = ThemeMode.light;
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, mode.name);
  }

  Future<void> toggleTheme({Brightness? currentPlatformBrightness}) async {
    final effectiveDark = state == ThemeMode.dark ||
        (state == ThemeMode.system &&
            currentPlatformBrightness == Brightness.dark);
    await setThemeMode(effectiveDark ? ThemeMode.light : ThemeMode.dark);
  }
}

final themeModeProvider =
    StateNotifierProvider<ThemeModeNotifier, ThemeMode>((ref) {
  return ThemeModeNotifier();
});

class CompactModeNotifier extends StateNotifier<bool> {
  static const String _prefsKey = 'opme_compact_mode';

  CompactModeNotifier() : super(false) {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getBool(_prefsKey);
    if (saved != null && mounted) {
      state = saved;
    }
  }

  Future<void> setCompactMode(bool value) async {
    state = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefsKey, value);
  }

  Future<void> toggle() => setCompactMode(!state);
}

final compactModeProvider =
    StateNotifierProvider<CompactModeNotifier, bool>((ref) {
  return CompactModeNotifier();
});

class PageSizeNotifier extends StateNotifier<int> {
  static const String _prefsKey = 'opme_page_size';

  PageSizeNotifier() : super(50) {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getInt(_prefsKey);
    if (saved != null && mounted) {
      state = saved.clamp(10, 200);
    }
  }

  Future<void> setPageSize(int pageSize) async {
    final clamped = pageSize.clamp(10, 200);
    state = clamped;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_prefsKey, clamped);
  }
}

final pageSizeProvider = StateNotifierProvider<PageSizeNotifier, int>((ref) {
  return PageSizeNotifier();
});
