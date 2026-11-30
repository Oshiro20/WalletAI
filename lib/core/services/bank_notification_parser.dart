/// Movimiento bancario/billetera detectado desde una notificación de Android
/// o texto compartido (Yape, Plin, Interbank, BCP, BBVA, Scotiabank, etc.).
class DetectedBankTransaction {
  final String id;
  final String packageName;
  final String bankLabel;
  final String title;
  final String rawText;
  final double amount;
  final String currency; // 'PEN' | 'USD'
  final String type; // 'expense' | 'income'
  final String description;
  final String? counterparty;
  final DateTime timestamp;

  const DetectedBankTransaction({
    required this.id,
    required this.packageName,
    required this.bankLabel,
    required this.title,
    required this.rawText,
    required this.amount,
    required this.currency,
    required this.type,
    required this.description,
    this.counterparty,
    required this.timestamp,
  });

  bool get isExpense => type == 'expense';
}

/// Parser 100% local (0 ms, sin red) especializado en notificaciones de bancos
/// y billeteras peruanas: Yape, Plin, Interbank, BCP, BBVA, Scotiabank, Agora, etc.
class BankNotificationParser {
  BankNotificationParser._();

  static const _blockedKeywords = <String>[
    'código',
    'codigo',
    'clave',
    'token',
    'otp',
    'verificación',
    'verificacion',
    'pin ',
    'contraseña',
    'iniciaste sesión',
    'inicio de sesión',
    'promoción',
    'promocion',
    'descuento',
    'cuotas sin intereses',
    'préstamo preaprobado',
    'prestamo preaprobado',
    'sorteo',
    'beneficio exclusivo',
    'te regalamos',
    'cashback disponible',
  ];

  static final _amountRegex = RegExp(
    r'(S/|US\$|\$|PEN|USD)\s*(\d{1,3}(?:,\d{3})*(?:\.\d{1,2})?|\d+(?:[.,]\d{1,2})?)',
    caseSensitive: false,
  );

  static final _incomeHints = RegExp(
    r'(?:te yape[oó]|recibiste|te envi[oó]|te pline[oó]|te transfir|abono|abon[oó]|dep[oó]sito recibido|devoluci[oó]n|reembolso|ingreso)',
    caseSensitive: false,
    unicode: true,
  );

  static final _expenseHints = RegExp(
    r'(?:yapeaste|pagaste|realizaste un pago|realizaste una compra|compra aprobada|consumo|plineaste|transferiste|enviaste|retiro|retiraste|cargo|d[eé]bito|pag[oó] de servicio)',
    caseSensitive: false,
    unicode: true,
  );

  static final _counterpartyPatterns = <RegExp>[
    // "... en PLAZA VEA con tu tarjeta..." / "... en TAMBO+."
    RegExp(
      r'\ben\s+([A-Za-zÁÉÍÓÚÑáéíóúñ0-9&\.\-\+ ]{2,42}?)(?=\s+(?:con|por|el|a las|desde|usando|el día|tu tarjeta|tarjeta|\d{2}/\d{2})|[.,!?\n]|$)',
      caseSensitive: false,
    ),
    // "Yapeaste S/ 15.00 a Juan Perez" / "Plineaste S/ 20 a Carlos Ruiz"
    RegExp(
      r'\ba\s+([A-Za-zÁÉÍÓÚÑáéíóúñ0-9&\.\-\+ ]{2,42}?)(?=\s+(?:por|con|desde|el|a las|usando|\d{2}/\d{2})|[.,!?\n]|$)',
      caseSensitive: false,
    ),
    // "Recibiste un Plin de S/ 30.00 de Ana Torres" / "Yapeo de Carlos"
    RegExp(
      r'\bde\s+([A-Za-zÁÉÍÓÚÑáéíóúñ ]{3,40}?)(?=\s+(?:por|con|el|a las|en|desde)|[.,!?\n]|$)',
      caseSensitive: false,
    ),
    // "MARIA LOPEZ te envió un pago por S/ 50.00"
    RegExp(
      r'^([A-Za-zÁÉÍÓÚÑáéíóúñ ]{3,38}?)\s+te\s+(?:envi[oó]|yape[oó]|pline[oó]|transfiri[oó])',
      caseSensitive: false,
    ),
  ];

  /// Intenta convertir un evento crudo de notificación bancaria en un
  /// [DetectedBankTransaction]. Retorna `null` si es OTP, publicidad o sin monto.
  static DetectedBankTransaction? parse({
    required String id,
    required String packageName,
    required String bankLabel,
    required String title,
    required String text,
    required DateTime timestamp,
  }) {
    final combined = [
      if (title.trim().isNotEmpty) title.trim(),
      if (text.trim().isNotEmpty) text.trim(),
    ].join(' · ');
    if (combined.isEmpty) return null;

    final lower = combined.toLowerCase();
    for (final blocked in _blockedKeywords) {
      if (lower.contains(blocked)) return null;
    }

    final amountMatch = _amountRegex.firstMatch(combined);
    if (amountMatch == null) return null;

    final rawCurrency = (amountMatch.group(1) ?? 'S/').toUpperCase();
    final rawNumber = (amountMatch.group(2) ?? '').trim();
    final amount = _parseAmount(rawNumber);
    if (amount == null || amount <= 0) return null;

    final currency =
        (rawCurrency.contains('US') || rawCurrency == r'$') ? 'USD' : 'PEN';

    // Detectar tipo (ingreso vs gasto). Por defecto, si no hay señal clara, gasto.
    final isIncome = _incomeHints.hasMatch(combined) &&
        !_expenseHints.hasMatch(combined);
    final type = isIncome ? 'income' : 'expense';

    // Mejorar etiqueta si es Plin dentro de Interbank/BCP/BBVA/Scotiabank
    var effectiveBank = bankLabel.trim().isEmpty ? 'Banco' : bankLabel.trim();
    if (lower.contains('plin') && !effectiveBank.toLowerCase().contains('plin')) {
      effectiveBank = '$effectiveBank (Plin)';
    } else if (lower.contains('yape') &&
        !effectiveBank.toLowerCase().contains('yape')) {
      effectiveBank = 'Yape';
    }

    final counterparty = _extractCounterparty(text.isNotEmpty ? text : title);
    final description = _buildDescription(
      bank: effectiveBank,
      isIncome: isIncome,
      counterparty: counterparty,
    );

    return DetectedBankTransaction(
      id: id,
      packageName: packageName,
      bankLabel: effectiveBank,
      title: title,
      rawText: text.isNotEmpty ? text : title,
      amount: amount,
      currency: currency,
      type: type,
      description: description,
      counterparty: counterparty,
      timestamp: timestamp,
    );
  }

  static double? _parseAmount(String raw) {
    if (raw.isEmpty) return null;
    var cleaned = raw.trim();
    // Si hay coma y punto: 1,250.50 -> 1250.50
    if (cleaned.contains(',') && cleaned.contains('.')) {
      cleaned = cleaned.replaceAll(',', '');
    } else if (cleaned.contains(',')) {
      // Si tiene 2 decimales después de la coma (15,50), tratar como decimal;
      // si tiene 3 dígitos (1,200), tratar como separador de miles.
      final parts = cleaned.split(',');
      if (parts.length == 2 && parts[1].length <= 2) {
        cleaned = '${parts[0]}.${parts[1]}';
      } else {
        cleaned = cleaned.replaceAll(',', '');
      }
    }
    return double.tryParse(cleaned);
  }

  static String? _extractCounterparty(String source) {
    final cleaned = source.replaceAll(RegExp(r'\s+'), ' ').trim();
    for (final regex in _counterpartyPatterns) {
      final m = regex.firstMatch(cleaned);
      final candidate = m?.group(1)?.trim();
      if (candidate == null || candidate.length < 2) continue;
      final norm = candidate.toLowerCase();
      // Evitar falsos positivos genéricos como "tu cuenta", "un pago", "S/"
      if (norm.startsWith('tu ') ||
          norm.startsWith('su ') ||
          norm.startsWith('un ') ||
          norm.startsWith('una ') ||
          norm.startsWith('s/') ||
          norm.contains('yapeo') ||
          norm.contains('plin') ||
          norm.contains('tarjeta') ||
          norm.contains('cuenta') ||
          norm.contains('soles') ||
          norm.contains('dólares') ||
          norm.contains('dolares')) {
        continue;
      }
      return _toTitleCase(candidate);
    }
    return null;
  }

  static String _buildDescription({
    required String bank,
    required bool isIncome,
    String? counterparty,
  }) {
    if (counterparty != null && counterparty.isNotEmpty) {
      return isIncome ? '$bank de $counterparty' : counterparty;
    }
    return isIncome ? 'Ingreso $bank' : 'Pago $bank';
  }

  static String _toTitleCase(String input) {
    return input
        .trim()
        .split(RegExp(r'\s+'))
        .map((w) {
          if (w.isEmpty) return w;
          if (w.length <= 2) return w.toUpperCase();
          return w[0].toUpperCase() + w.substring(1).toLowerCase();
        })
        .join(' ');
  }
}
