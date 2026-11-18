import 'package:decimal/decimal.dart';
import 'package:intl/intl.dart';

/// Formatadores determinísticos para o Sistema OPME.
///
/// Cumpre estritamente `CONST-001` e `INV-01`:
/// - Valores monetários e decimais da API (`"45000.00"`, `"81.48"`, `"427.8"`)
///   são interpretados via `Decimal` exato sem multiplicação indevida por 100x.
/// - Strings em formato pt-BR (`"45.000,00"`, `"R$ 1.234,56"`) também são
///   normalizadas sem perda de precisão.
/// - Formatação monetária produz espaço simples `'R$ 1.234,56'` (sem espaço duplo).
class CurrencyFormatter {
  static final RegExp _isoNumericPattern = RegExp(r'^[+-]?\d+(\.\d+)?$');
  static final RegExp _multiDotThousandsPattern = RegExp(r'^[+-]?\d{1,3}(\.\d{3}){2,}$');

  /// Converte qualquer entrada (`Decimal`, `num`, `String` ISO ou pt-BR, `null`)
  /// para [Decimal] exato sem inflação 100x.
  static Decimal toDecimal(dynamic value) {
    if (value == null) return Decimal.zero;
    if (value is Decimal) return value;
    if (value is int) return Decimal.fromInt(value);
    if (value is num) {
      if (value.isNaN || value.isInfinite) return Decimal.zero;
      return Decimal.tryParse(value.toString()) ?? Decimal.zero;
    }
    if (value is String) {
      return parse(value);
    }
    return Decimal.zero;
  }

  /// Parse seguro de string monetária/numérica (ISO `"45000.00"` ou pt-BR `"45.000,00"`)
  /// para [Decimal] exato.
  static Decimal parse(String value) {
    var clean = value
        .replaceAll('R\$', '')
        .replaceAll('%', '')
        .replaceAll('\u00A0', '')
        .trim()
        .replaceAll(' ', '');

    if (clean.isEmpty) return Decimal.zero;

    // Formato pt-BR explícito: contém vírgula como separador decimal
    if (clean.contains(',')) {
      final normalized = clean.replaceAll('.', '').replaceAll(',', '.');
      return Decimal.tryParse(normalized) ?? Decimal.zero;
    }

    // Formato ISO/API padrão: zero ou um ponto decimal ("45000.00", "81.48", "427.8")
    if (_isoNumericPattern.hasMatch(clean)) {
      return Decimal.tryParse(clean) ?? Decimal.zero;
    }

    // Inteiro pt-BR com múltiplos pontos de milhar sem centavos ("1.234.567")
    if (_multiDotThousandsPattern.hasMatch(clean)) {
      return Decimal.tryParse(clean.replaceAll('.', '')) ?? Decimal.zero;
    }

    return Decimal.tryParse(clean) ?? Decimal.zero;
  }

  /// Formata valor monetário para exibição em Real brasileiro (`R$ 1.234,56`).
  static String format(dynamic value) {
    final dec = toDecimal(value);
    final isNegative = dec < Decimal.zero;
    final absFixed = dec.abs().toStringAsFixed(2);
    final parts = absFixed.split('.');
    final intFormatted = _groupThousands(parts[0]);
    final fracPart = parts.length > 1 ? parts[1] : '00';
    return isNegative ? '-R\$ $intFormatted,$fracPart' : 'R\$ $intFormatted,$fracPart';
  }

  /// Formata valor monetário de forma compacta para gráficos e KPIs (`R$ 1,23 mi`, `R$ 45,0 mil`).
  static String formatCompact(dynamic value) {
    final dec = toDecimal(value);
    if (dec == Decimal.zero) return 'R\$ 0';

    final isNegative = dec < Decimal.zero;
    final absVal = dec.abs().toDouble();
    final sign = isNegative ? '-' : '';

    if (absVal >= 1e9) {
      return '${sign}R\$ ${_formatFixedPtBr(absVal / 1e9, 2)} bi';
    }
    if (absVal >= 1e6) {
      return '${sign}R\$ ${_formatFixedPtBr(absVal / 1e6, 2)} mi';
    }
    if (absVal >= 1e3) {
      final decimals = absVal >= 1e5 ? 0 : 1;
      return '${sign}R\$ ${_formatFixedPtBr(absVal / 1e3, decimals)} mil';
    }
    return format(dec);
  }

  /// Formata para campos de input (sem `R$`, com separador de milhar e vírgula decimal: `45.000,00`).
  static String formatForInput(dynamic value) {
    final dec = toDecimal(value);
    final isNegative = dec < Decimal.zero;
    final absFixed = dec.abs().toStringAsFixed(2);
    final parts = absFixed.split('.');
    final intFormatted = _groupThousands(parts[0]);
    final fracPart = parts.length > 1 ? parts[1] : '00';
    return isNegative ? '-$intFormatted,$fracPart' : '$intFormatted,$fracPart';
  }

  static String _groupThousands(String digits) {
    if (digits.length <= 3) return digits;
    final buffer = StringBuffer();
    final firstGroupLen = digits.length % 3;
    if (firstGroupLen > 0) {
      buffer.write(digits.substring(0, firstGroupLen));
    }
    for (var i = firstGroupLen; i < digits.length; i += 3) {
      if (buffer.isNotEmpty) buffer.write('.');
      buffer.write(digits.substring(i, i + 3));
    }
    return buffer.toString();
  }

  static String _formatFixedPtBr(double value, int fractionDigits) {
    final fixed = value.toStringAsFixed(fractionDigits);
    final parts = fixed.split('.');
    final intPart = _groupThousands(parts[0]);
    if (fractionDigits <= 0 || parts.length < 2) return intPart;
    return '$intPart,${parts[1]}';
  }
}

class DateFormatter {
  static final DateFormat _dateFormat = DateFormat('dd/MM/yyyy');
  static final DateFormat _dateTimeFormat = DateFormat('dd/MM/yyyy HH:mm');
  static final DateFormat _monthYearFormat = DateFormat('MM/yyyy');
  static final DateFormat _isoFormat = DateFormat('yyyy-MM-dd');
  static final DateFormat _isoDateTimeFormat = DateFormat('yyyy-MM-dd HH:mm:ss');

  static DateTime? _resolve(dynamic date) {
    if (date == null) return null;
    if (date is DateTime) return date;
    if (date is String) return parse(date);
    return null;
  }

  /// Formata data (`DateTime?` ou `String?` ISO/pt-BR) para exibição (`dd/MM/yyyy`).
  static String format(dynamic date) {
    final resolved = _resolve(date);
    if (resolved == null) return '';
    return _dateFormat.format(resolved);
  }

  /// Formata data e hora (`dd/MM/yyyy HH:mm`).
  static String formatDateTime(dynamic date) {
    final resolved = _resolve(date);
    if (resolved == null) return '';
    return _dateTimeFormat.format(resolved.toLocal());
  }

  /// Formata mês/ano (`MM/yyyy`), aceitando também strings `'yyyy-MM'`.
  static String formatMonthYear(dynamic date) {
    if (date is String && RegExp(r'^\d{4}-\d{2}$').hasMatch(date.trim())) {
      final parts = date.trim().split('-');
      return '${parts[1]}/${parts[0]}';
    }
    final resolved = _resolve(date);
    if (resolved == null) return '';
    return _monthYearFormat.format(resolved);
  }

  /// Formata para envio à API (`yyyy-MM-dd`).
  static String formatForApi(dynamic date) {
    final resolved = _resolve(date);
    if (resolved == null) return '';
    return _isoFormat.format(resolved);
  }

  /// Formata data/hora para API (`yyyy-MM-dd HH:mm:ss`).
  static String formatDateTimeForApi(dynamic date) {
    final resolved = _resolve(date);
    if (resolved == null) return '';
    return _isoDateTimeFormat.format(resolved);
  }

  /// Parse resiliente (`EC-03`) de string ISO (`2026-07-06`, ISO-8601) ou pt-BR (`06/07/2026`).
  static DateTime? parse(String? value) {
    if (value == null) return null;
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;

    final isoParsed = DateTime.tryParse(trimmed);
    if (isoParsed != null) return isoParsed;

    // Formato dd/MM/yyyy ou dd/MM/yyyy HH:mm
    final ptBrDateTimeMatch = RegExp(
      r'^(\d{1,2})/(\d{1,2})/(\d{4})(?:\s+(\d{1,2}):(\d{1,2})(?::(\d{1,2}))?)?$',
    ).firstMatch(trimmed);
    if (ptBrDateTimeMatch != null) {
      final day = int.tryParse(ptBrDateTimeMatch.group(1)!);
      final month = int.tryParse(ptBrDateTimeMatch.group(2)!);
      final year = int.tryParse(ptBrDateTimeMatch.group(3)!);
      final hour = int.tryParse(ptBrDateTimeMatch.group(4) ?? '0') ?? 0;
      final minute = int.tryParse(ptBrDateTimeMatch.group(5) ?? '0') ?? 0;
      final second = int.tryParse(ptBrDateTimeMatch.group(6) ?? '0') ?? 0;
      if (day != null &&
          month != null &&
          year != null &&
          month >= 1 &&
          month <= 12 &&
          day >= 1 &&
          day <= 31) {
        return DateTime(year, month, day, hour, minute, second);
      }
    }

    return null;
  }
}

class NumberFormatter {
  /// Formata número decimal sem inflar strings ISO (`"2.000"` -> `'2,000'`, `"1.5"` -> `'1,5'`).
  static String formatDecimal(dynamic value, {int? decimalDigits}) {
    if (value == null) return '0';
    final dec = CurrencyFormatter.toDecimal(value);
    final isNegative = dec < Decimal.zero;
    final absDec = dec.abs();

    if (decimalDigits != null) {
      final fixed = absDec.toStringAsFixed(decimalDigits);
      final parts = fixed.split('.');
      final intPart = CurrencyFormatter._groupThousands(parts[0]);
      if (decimalDigits <= 0 || parts.length < 2) {
        return isNegative ? '-$intPart' : intPart;
      }
      return isNegative ? '-$intPart,${parts[1]}' : '$intPart,${parts[1]}';
    }

    // Sem casas fixas: até 3 casas significativas sem zeros à direita desnecessários
    final fixed = absDec.toStringAsFixed(3);
    final parts = fixed.split('.');
    final intPart = CurrencyFormatter._groupThousands(parts[0]);
    final trimmedFrac = parts.length > 1 ? parts[1].replaceFirst(RegExp(r'0+$'), '') : '';
    if (trimmedFrac.isEmpty) {
      return isNegative ? '-$intPart' : intPart;
    }
    return isNegative ? '-$intPart,$trimmedFrac' : '$intPart,$trimmedFrac';
  }

  /// Formata número inteiro com separador de milhar (`1.234`).
  static String formatInteger(dynamic value) {
    if (value == null) return '0';
    final dec = CurrencyFormatter.toDecimal(value);
    final rounded = dec.round();
    final isNegative = rounded < Decimal.zero;
    final intStr = rounded.abs().toBigInt().toString();
    final grouped = CurrencyFormatter._groupThousands(intStr);
    return isNegative ? '-$grouped' : grouped;
  }

  /// Formata percentual (`"83.14"` -> `'83,14%'`, `0` -> `'0%'`).
  static String formatPercent(dynamic value, {int? decimalDigits}) {
    if (value == null) return '0%';
    final dec = CurrencyFormatter.toDecimal(value);
    if (dec == Decimal.zero && decimalDigits == null) {
      return '0%';
    }
    final isNegative = dec < Decimal.zero;
    final absFixed = dec.abs().toStringAsFixed(decimalDigits ?? 2);
    final parts = absFixed.split('.');
    final intPart = CurrencyFormatter._groupThousands(parts[0]);
    var fracPart = parts.length > 1 ? parts[1] : '';
    if (decimalDigits == null) {
      fracPart = fracPart.replaceFirst(RegExp(r'0+$'), '');
    }
    final formatted = fracPart.isEmpty ? intPart : '$intPart,$fracPart';
    return isNegative ? '-$formatted%' : '$formatted%';
  }
}

class StringFormatter {
  /// Trunca texto com reticências de forma segura.
  static String truncate(String text, int maxLength, {String ellipsis = '...'}) {
    if (maxLength <= 0) return '';
    if (text.length <= maxLength) return text;
    if (maxLength <= ellipsis.length) return text.substring(0, maxLength);
    return '${text.substring(0, maxLength - ellipsis.length)}$ellipsis';
  }

  /// Capitaliza primeira letra de cada palavra com proteção para palavras vazias.
  static String capitalizeWords(String text) {
    if (text.isEmpty) return '';
    return text.split(' ').map((word) {
      if (word.isEmpty) return word;
      return word[0].toUpperCase() + word.substring(1).toLowerCase();
    }).join(' ');
  }

  /// Normaliza para busca (remove acentos, pontuação e espaços extras).
  static String normalizeForSearch(String text) {
    return text
        .toUpperCase()
        .replaceAll(RegExp(r'[ÀÁÂÃÄÅ]'), 'A')
        .replaceAll(RegExp(r'[ÈÉÊË]'), 'E')
        .replaceAll(RegExp(r'[ÌÍÎÏ]'), 'I')
        .replaceAll(RegExp(r'[ÒÓÔÕÖ]'), 'O')
        .replaceAll(RegExp(r'[ÙÚÛÜ]'), 'U')
        .replaceAll(RegExp(r'[Ç]'), 'C')
        .replaceAll(RegExp(r'[Ñ]'), 'N')
        .replaceAll(RegExp(r'[^A-Z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Mascara CPF ou CNPJ.
  static String maskDocument(String doc) {
    final clean = doc.replaceAll(RegExp(r'\D'), '');
    if (clean.length == 11) {
      return '${clean.substring(0, 3)}.${clean.substring(3, 6)}.${clean.substring(6, 9)}-${clean.substring(9)}';
    } else if (clean.length == 14) {
      return '${clean.substring(0, 2)}.${clean.substring(2, 5)}.${clean.substring(5, 8)}/${clean.substring(8, 12)}-${clean.substring(12)}';
    }
    return doc;
  }

  /// Mascara telefone brasileiro (10 ou 11 dígitos).
  static String maskPhone(String phone) {
    final clean = phone.replaceAll(RegExp(r'\D'), '');
    if (clean.length == 11) {
      return '(${clean.substring(0, 2)}) ${clean.substring(2, 7)}-${clean.substring(7)}';
    } else if (clean.length == 10) {
      return '(${clean.substring(0, 2)}) ${clean.substring(2, 6)}-${clean.substring(6)}';
    }
    return phone;
  }
}
