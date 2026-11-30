import 'dart:async';
import 'dart:convert';
import 'package:drift/drift.dart' as drift;
import 'package:flutter/foundation.dart' hide Category;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../../core/services/bank_notification_parser.dart';
import '../../core/services/ecosystem_sync_service.dart';
import '../../data/database/drift_database.dart';
import '../../data/datasources/groq_service.dart';
import '../../data/datasources/receipt_scanner_service.dart';
import '../../data/repositories/transaction_repository_impl.dart';
import 'balance_provider.dart';
import 'database_providers.dart';

const String _bankListenerEnabledKey = 'bank_notif_listener_enabled';
const String _pendingBankEventsKey = 'walletai_pending_bank_events_v1';

class BankDetectionState {
  final bool isAccessEnabled;
  final bool isListenerEnabled;
  final List<DetectedBankTransaction> pending;
  final bool isProcessingShare;

  const BankDetectionState({
    this.isAccessEnabled = false,
    this.isListenerEnabled = true,
    this.pending = const [],
    this.isProcessingShare = false,
  });

  BankDetectionState copyWith({
    bool? isAccessEnabled,
    bool? isListenerEnabled,
    List<DetectedBankTransaction>? pending,
    bool? isProcessingShare,
  }) => BankDetectionState(
    isAccessEnabled: isAccessEnabled ?? this.isAccessEnabled,
    isListenerEnabled: isListenerEnabled ?? this.isListenerEnabled,
    pending: pending ?? this.pending,
    isProcessingShare: isProcessingShare ?? this.isProcessingShare,
  );
}

class BankDetectionNotifier extends StateNotifier<BankDetectionState> {
  static const _channel = MethodChannel('walletai/bank_listener');
  final Ref _ref;
  bool _bridgeInitialized = false;

  BankDetectionNotifier(this._ref) : super(const BankDetectionState()) {
    unawaited(refresh());
  }

  /// Registra el puente nativo para eventos bancarios en tiempo real y
  /// comprobantes compartidos vía `ACTION_SEND` (imagen o texto).
  void initNativeBridge(GoRouter router) {
    if (_bridgeInitialized) return;
    _bridgeInitialized = true;

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onBankEventsUpdated') {
        await refresh();
      } else if (call.method == 'onSharedPayload') {
        final raw = call.arguments;
        if (raw is Map) {
          await _handleSharedPayload(Map<String, dynamic>.from(raw), router);
        }
      }
    });

    // Verificar si la app se abrió en frío mediante "Compartir"
    unawaited(
      Future.microtask(() async {
        try {
          final pending = await _channel.invokeMethod<dynamic>(
            'getPendingSharedPayload',
          );
          if (pending is Map) {
            await _handleSharedPayload(
              Map<String, dynamic>.from(pending),
              router,
            );
          }
        } catch (e) {
          debugPrint('[BankDetection] getPendingSharedPayload error: $e');
        }
      }),
    );
  }

  Future<void> refresh() async {
    var accessEnabled = false;
    try {
      accessEnabled =
          await _channel.invokeMethod<bool>('isNotificationAccessEnabled') ??
          false;
    } catch (_) {}

    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final enabled = prefs.getBool(_bankListenerEnabledKey) ?? true;
    final raw = prefs.getString(_pendingBankEventsKey) ?? '[]';

    final parsed = <DetectedBankTransaction>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        for (final item in decoded.whereType<Map>()) {
          final map = Map<String, dynamic>.from(item);
          final tx = BankNotificationParser.parse(
            id: map['id']?.toString() ?? const Uuid().v4(),
            packageName: map['packageName']?.toString() ?? '',
            bankLabel: map['bankLabel']?.toString() ?? 'Banco',
            title: map['title']?.toString() ?? '',
            text: map['text']?.toString() ?? '',
            timestamp: DateTime.fromMillisecondsSinceEpoch(
              (map['timestampMs'] as num?)?.toInt() ??
                  DateTime.now().millisecondsSinceEpoch,
            ),
          );
          if (tx != null) parsed.add(tx);
        }
      }
    } catch (e) {
      debugPrint('[BankDetection] parse queue error: $e');
    }

    if (!mounted) return;
    state = state.copyWith(
      isAccessEnabled: accessEnabled,
      isListenerEnabled: enabled,
      pending: parsed,
    );
  }

  Future<void> setListenerEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_bankListenerEnabledKey, enabled);
    if (!mounted) return;
    state = state.copyWith(isListenerEnabled: enabled);
  }

  Future<void> openNotificationAccessSettings() async {
    try {
      await _channel.invokeMethod('openNotificationAccessSettings');
    } catch (_) {}
  }

  Future<void> dismiss(String eventId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.getString(_pendingBankEventsKey) ?? '[]';
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final kept = decoded
            .whereType<Map>()
            .where((m) => m['id']?.toString() != eventId)
            .toList();
        await prefs.setString(_pendingBankEventsKey, jsonEncode(kept));
      }
    } catch (_) {}
    if (!mounted) return;
    state = state.copyWith(
      pending: state.pending.where((e) => e.id != eventId).toList(),
    );
  }

  Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_pendingBankEventsKey, '[]');
    if (!mounted) return;
    state = state.copyWith(pending: const []);
  }

  /// Encuentra la cuenta del usuario que mejor coincide con el banco/billetera.
  Future<Account?> findMatchingAccount(
    AppDatabase db,
    String bankLabel,
  ) async {
    final accounts = await db.accountsDao.getAllAccounts();
    if (accounts.isEmpty) return null;

    final lowerBank = bankLabel.toLowerCase();
    final keywords = <String>[
      if (lowerBank.contains('yape')) 'yape',
      if (lowerBank.contains('plin')) 'plin',
      if (lowerBank.contains('interbank')) 'interbank',
      if (lowerBank.contains('bcp')) 'bcp',
      if (lowerBank.contains('bbva')) 'bbva',
      if (lowerBank.contains('scotia')) 'scotia',
      if (lowerBank.contains('agora')) 'agora',
      if (lowerBank.contains('falabella')) 'falabella',
      if (lowerBank.contains('ripley')) 'ripley',
      if (lowerBank.contains('izipay')) 'izipay',
      if (lowerBank.contains('banbif')) 'banbif',
    ];

    for (final kw in keywords) {
      final hit = accounts
          .where((a) => a.name.toLowerCase().contains(kw))
          .firstOrNull;
      if (hit != null) return hit;
    }

    return accounts.firstWhere(
      (a) => a.type == 'wallet' || a.type == 'bank' || a.type == 'cash',
      orElse: () => accounts.first,
    );
  }

  /// Construye el payload `extra` para abrir `CreateTransactionScreen` pre-llenado.
  Future<Map<String, dynamic>> buildCreateExtra(
    DetectedBankTransaction item,
  ) async {
    final db = _ref.read(databaseProvider);
    final account = await findMatchingAccount(db, item.bankLabel);
    return {
      'type': item.type,
      'amount': item.amount,
      'currency': item.currency,
      'description': item.description,
      'date': item.timestamp.millisecondsSinceEpoch,
      if (account != null) 'accountId': account.id,
    };
  }

  /// Registra el movimiento detectado en 1 toque en Drift y actualiza balances.
  Future<bool> quickSave(DetectedBankTransaction item) async {
    try {
      final db = _ref.read(databaseProvider);
      final account = await findMatchingAccount(db, item.bankLabel);
      if (account == null) return false;

      final cats = await db.categoriesDao.getCategoriesByType(item.type);
      final fallbackCat = cats.isNotEmpty ? cats.first : null;

      final repo = TransactionRepositoryImpl(db);
      final now = DateTime.now();
      await repo.addTransaction(
        transaction: TransactionsCompanion.insert(
          id: const Uuid().v4(),
          accountId: account.id,
          type: item.type,
          currency: drift.Value(item.currency),
          amount: item.amount,
          categoryId: drift.Value(fallbackCat?.id),
          description: drift.Value(item.description),
          notes: drift.Value(
            'Detectado automáticamente (${item.bankLabel}): ${item.rawText}',
          ),
          date: item.timestamp,
          createdAt: now,
          updatedAt: now,
        ),
        accountId: account.id,
        amount: item.amount,
        type: item.type,
      );

      await dismiss(item.id);
      _ref.invalidate(totalBalanceProvider);
      _ref.invalidate(liquidBalanceProvider);
      _ref.invalidate(currentMonthBalanceProvider);
      _ref.invalidate(currentMonthIncomeProvider);
      _ref.invalidate(currentMonthExpensesProvider);
      _ref.invalidate(currentMonthExpensesByCategoryProvider);
      _ref.invalidate(currentMonthDailyTotalsProvider);
      unawaited(EcosystemSyncService.publishSummary(db));
      return true;
    } catch (e) {
      debugPrint('[BankDetection] quickSave error: $e');
      return false;
    }
  }

  /// Procesa un comprobante compartido (`ACTION_SEND` imagen o texto) desde
  /// Yape, Plin, Interbank, BCP, galería o WhatsApp y abre el formulario pre-llenado.
  Future<void> _handleSharedPayload(
    Map<String, dynamic> payload,
    GoRouter router,
  ) async {
    final kind = payload['type']?.toString() ?? '';
    final value = payload['value']?.toString() ?? '';
    if (value.isEmpty) return;

    if (mounted) state = state.copyWith(isProcessingShare: true);
    try {
      final db = _ref.read(databaseProvider);

      if (kind == 'image') {
        final scanner = ReceiptScannerService();
        try {
          final scanned = await scanner.scanFromFilePath(
            value,
            dao: db.learningRulesDao,
          );
          if (scanned.success && (scanned.amount ?? 0) > 0) {
            final bankHint = scanned.rawText;
            final account = await findMatchingAccount(db, bankHint);
            Category? matchedCat;
            if (scanned.category != null && scanned.category!.isNotEmpty) {
              matchedCat = await db.categoriesDao.findCategoryByName(
                scanned.category!,
              );
            }
            router.push(
              '/transactions/create',
              extra: {
                'type': 'expense',
                'amount': scanned.amount,
                'currency': scanned.currency ?? 'PEN',
                'description':
                    scanned.merchant ??
                    scanned.productName ??
                    'Comprobante compartido',
                if (scanned.productName != null)
                  'productName': scanned.productName,
                if (scanned.date != null)
                  'date': scanned.date!.millisecondsSinceEpoch,
                if (account != null) 'accountId': account.id,
                if (matchedCat != null) 'categoryId': matchedCat.id,
              },
            );
            return;
          }
          // Si OCR no pudo extraer monto estructurado pero sí leyó texto, intentar parser bancario
          if (scanned.rawText.isNotEmpty) {
            final parsed = BankNotificationParser.parse(
              id: const Uuid().v4(),
              packageName: 'shared_image',
              bankLabel: 'Comprobante',
              title: '',
              text: scanned.rawText,
              timestamp: DateTime.now(),
            );
            if (parsed != null) {
              final extra = await buildCreateExtra(parsed);
              router.push('/transactions/create', extra: extra);
              return;
            }
          }
          router.push('/scan-receipt');
        } finally {
          scanner.dispose();
        }
        return;
      }

      if (kind == 'text') {
        final parsed = BankNotificationParser.parse(
          id: const Uuid().v4(),
          packageName: 'shared_text',
          bankLabel: 'Comprobante',
          title: '',
          text: value,
          timestamp: DateTime.now(),
        );
        if (parsed != null) {
          final extra = await buildCreateExtra(parsed);
          router.push('/transactions/create', extra: extra);
          return;
        }
        // Fallback a extractor IA de notificaciones peruanas
        final accounts = await db.accountsDao.getAllAccounts();
        final categories = await db.categoriesDao.getAllCategories();
        final subcategories = await db.subcategoriesDao.getAllSubcategories();
        final aiResult = await GroqService().parseBankOrWalletText(
          value,
          categories,
          subcategories,
          accounts,
        );
        if (aiResult != null) {
          final monto = (aiResult['monto'] as num?)?.toDouble();
          final accountHint = aiResult['cuenta_sugerida']?.toString() ?? '';
          final account = accountHint.isNotEmpty
              ? await findMatchingAccount(db, accountHint)
              : null;
          router.push(
            '/transactions/create',
            extra: {
              'type': aiResult['tipo'] == 'income' ? 'income' : 'expense',
              if (monto != null && monto > 0) 'amount': monto,
              if (aiResult['descripcion'] != null)
                'description': aiResult['descripcion'].toString(),
              if (account != null) 'accountId': account.id,
            },
          );
        }
      }
    } catch (e) {
      debugPrint('[BankDetection] _handleSharedPayload error: $e');
    } finally {
      if (mounted) state = state.copyWith(isProcessingShare: false);
    }
  }
}

final bankDetectionProvider =
    StateNotifierProvider<BankDetectionNotifier, BankDetectionState>((ref) {
      return BankDetectionNotifier(ref);
    });
