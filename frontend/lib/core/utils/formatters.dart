import 'package:intl/intl.dart';
import 'package:decimal/decimal.dart';

/// Formatadores para o Sistema OPME
/// Centraliza formatação de moeda, datas, números

class CurrencyFormatter {
  static final NumberFormat _brlFormat = NumberFormat.currency(
    locale: 'pt_BR',
    symbol: 'R\$ ',
    decimalDigits: 2,
  );
  
  static final NumberFormat _brlFormatCompact = NumberFormat.compactCurrency(
    locale: 'pt_BR',
    symbol: 'R\$ ',
    decimalDigits: 2,
  );

  /// Formata valor monetário para exibição (R$ 1.234,56)
  static String format(dynamic value) {
    if (value == null) return 'R\$ 0,00';
    
    double doubleValue;
    if (value is Decimal) {
      doubleValue = value.toDouble();
    } else if (value is num) {
      doubleValue = value.toDouble();
    } else if (value is String) {
      doubleValue = double.tryParse(value.replaceAll('.', '').replaceAll(',', '.')) ?? 0;
    } else {
      return 'R\$ 0,00';
    }
    
    return _brlFormat.format(doubleValue);
  }

  /// Formata valor monetário compacto (R$ 1,23 mi)
  static String formatCompact(dynamic value) {
    if (value == null) return 'R\$ 0';
    
    double doubleValue;
    if (value is Decimal) {
      doubleValue = value.toDouble();
    } else if (value is num) {
      doubleValue = value.toDouble();
    } else if (value is String) {
      doubleValue = double.tryParse(value.replaceAll('.', '').replaceAll(',', '.')) ?? 0;
    } else {
      return 'R\$ 0';
    }
    
    return _brlFormatCompact.format(doubleValue);
  }

  /// Formata para input (sem símbolo, com vírgula decimal)
  static String formatForInput(dynamic value) {
    if (value == null) return '0,00';
    
    double doubleValue;
    if (value is Decimal) {
      doubleValue = value.toDouble();
    } else if (value is num) {
      doubleValue = value.toDouble();
    } else if (value is String) {
      doubleValue = double.tryParse(value.replaceAll('.', '').replaceAll(',', '.')) ?? 0;
    } else {
      return '0,00';
    }
    
    return NumberFormat('#,##0.00', 'pt_BR').format(doubleValue);
  }

  /// Parse de string para Decimal
  static Decimal parse(String value) {
    final clean = value.replaceAll('R\$', '').replaceAll(' ', '').replaceAll('.', '').replaceAll(',', '.');
    return Decimal.tryParse(clean) ?? Decimal.zero;
  }
}

class DateFormatter {
  static final DateFormat _dateFormat = DateFormat('dd/MM/yyyy');
  static final DateFormat _dateTimeFormat = DateFormat('dd/MM/yyyy HH:mm');
  static final DateFormat _monthYearFormat = DateFormat('MM/yyyy', 'pt_BR');
  static final DateFormat _isoFormat = DateFormat('yyyy-MM-dd');
  static final DateFormat _isoDateTimeFormat = DateFormat('yyyy-MM-dd HH:mm:ss');

  /// Formata data para exibição (dd/MM/yyyy)
  static String format(DateTime? date) {
    if (date == null) return '';
    return _dateFormat.format(date);
  }

  /// Formata data e hora (dd/MM/yyyy HH:mm)
  static String formatDateTime(DateTime? date) {
    if (date == null) return '';
    return _dateTimeFormat.format(date);
  }

  /// Formata mês/ano (MM/yyyy)
  static String formatMonthYear(DateTime? date) {
    if (date == null) return '';
    return _monthYearFormat.format(date);
  }

  /// Formata para API (yyyy-MM-dd)
  static String formatForApi(DateTime? date) {
    if (date == null) return '';
    return _isoFormat.format(date);
  }

  /// Formata data/hora para API
  static String formatDateTimeForApi(DateTime? date) {
    if (date == null) return '';
    return _isoDateTimeFormat.format(date);
  }

  /// Parse de string ISO para DateTime
  static DateTime? parse(String? value) {
    if (value == null || value.isEmpty) return null;
    try {
      return DateTime.parse(value);
    } catch (e) {
      try {
        return _dateFormat.parse(value);
      } catch (e) {
        return null;
      }
    }
  }
}

class NumberFormatter {
  static final NumberFormat _decimalFormat = NumberFormat('#,##0.###', 'pt_BR');
  static final NumberFormat _integerFormat = NumberFormat('#,##0', 'pt_BR');
  static final NumberFormat _percentFormat = NumberFormat('#,##0.##%', 'pt_BR');

  /// Formata número decimal
  static String formatDecimal(dynamic value, {int? decimalDigits}) {
    if (value == null) return '0';
    
    double doubleValue;
    if (value is Decimal) {
      doubleValue = value.toDouble();
    } else if (value is num) {
      doubleValue = value.toDouble();
    } else if (value is String) {
      doubleValue = double.tryParse(value.replaceAll('.', '').replaceAll(',', '.')) ?? 0;
    } else {
      return '0';
    }
    
    if (decimalDigits != null) {
      return NumberFormat('#,##0.${'0' * decimalDigits}', 'pt_BR').format(doubleValue);
    }
    
    return _decimalFormat.format(doubleValue);
  }

  /// Formata inteiro
  static String formatInteger(dynamic value) {
    if (value == null) return '0';
    
    int intValue;
    if (value is Decimal) {
      intValue = value.truncate();
    } else if (value is num) {
      intValue = value.toInt();
    } else if (value is String) {
      intValue = int.tryParse(value) ?? 0;
    } else {
      return '0';
    }
    
    return _integerFormat.format(intValue);
  }

  /// Formata percentual
  static String formatPercent(dynamic value) {
    if (value == null) return '0%';
    
    double doubleValue;
    if (value is Decimal) {
      doubleValue = value.toDouble();
    } else if (value is num) {
      doubleValue = value.toDouble();
    } else if (value is String) {
      doubleValue = double.tryParse(value.replaceAll('.', '').replaceAll(',', '.')) ?? 0;
    } else {
      return '0%';
    }
    
    return _percentFormat.format(doubleValue / 100);
  }
}

class StringFormatter {
  /// Trunca texto com reticências
  static String truncate(String text, int maxLength, {String ellipsis = '...'}) {
    if (text.length <= maxLength) return text;
    return '${text.substring(0, maxLength - ellipsis.length)}$ellipsis';
  }

  /// Capitaliza primeira letra de cada palavra
  static String capitalizeWords(String text) {
    return text.split(' ').map((word) {
      if (word.isEmpty) return word;
      return word[0].toUpperCase() + word.substring(1).toLowerCase();
    }).join(' ');
  }

  /// Normaliza para busca (remove acentos, maiúsculas, pontuação)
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

  /// Mascara CPF/CNPJ
  static String maskDocument(String doc) {
    final clean = doc.replaceAll(RegExp(r'\D'), '');
    if (clean.length == 11) {
      // CPF
      return '${clean.substring(0, 3)}.${clean.substring(3, 6)}.${clean.substring(6, 9)}-${clean.substring(9)}';
    } else if (clean.length == 14) {
      // CNPJ
      return '${clean.substring(0, 2)}.${clean.substring(2, 5)}.${clean.substring(5, 8)}/${clean.substring(8, 12)}-${clean.substring(12)}';
    }
    return doc;
  }

  /// Mascara telefone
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