import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../core/services/bank_notification_parser.dart';
import '../../../core/theme/app_colors.dart';
import '../../providers/bank_detection_provider.dart';

/// Tarjeta compacta en Inicio que aparece solo cuando existen pagos/ingresos
/// detectados automáticamente desde Yape, Plin, Interbank, BCP, BBVA o Scotiabank.
class DetectedBankTransactionsCard extends ConsumerWidget {
  const DetectedBankTransactionsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(bankDetectionProvider);
    if (state.isProcessingShare) {
      return Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.primary.withValues(alpha: 0.35)),
        ),
        child: const Row(
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'Analizando comprobante compartido...',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
    }

    if (state.pending.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final notifier = ref.read(bankDetectionProvider.notifier);

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppColors.primary.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.notifications_active_rounded,
                color: AppColors.primary,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Movimientos detectados (${state.pending.length})',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => notifier.clearAll(),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                child: const Text('Limpiar', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final item in state.pending.take(4))
            _DetectedBankRow(
              item: item,
              onQuickSave: () async {
                final ok = await notifier.quickSave(item);
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      ok
                          ? '✅ Registrado: ${item.description} (${item.currency == 'USD' ? 'US\$' : 'S/'} ${item.amount.toStringAsFixed(2)})'
                          : '⚠️ No se pudo guardar automáticamente; toca editar.',
                    ),
                    duration: const Duration(seconds: 2),
                  ),
                );
              },
              onEdit: () async {
                final extra = await notifier.buildCreateExtra(item);
                await notifier.dismiss(item.id);
                if (!context.mounted) return;
                context.push('/transactions/create', extra: extra);
              },
              onDismiss: () => notifier.dismiss(item.id),
            ),
        ],
      ),
    );
  }
}

class _DetectedBankRow extends StatelessWidget {
  final DetectedBankTransaction item;
  final VoidCallback onQuickSave;
  final VoidCallback onEdit;
  final VoidCallback onDismiss;

  const _DetectedBankRow({
    required this.item,
    required this.onQuickSave,
    required this.onEdit,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final symbol = item.currency == 'USD' ? 'US\$' : 'S/';
    final sign = item.isExpense ? '-' : '+';
    final amountColor =
        item.isExpense ? AppColors.expense : AppColors.income;
    final timeStr = DateFormat('HH:mm').format(item.timestamp);

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  item.bankLabel,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                timeStr,
                style: TextStyle(
                  fontSize: 11,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
                ),
              ),
              const Spacer(),
              Text(
                '$sign$symbol ${item.amount.toStringAsFixed(2)}',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: amountColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            item.description,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              FilledButton.icon(
                onPressed: onQuickSave,
                icon: const Icon(Icons.check, size: 14),
                label: const Text('Guardar', style: TextStyle(fontSize: 11.5)),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.black,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              OutlinedButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 14),
                label: const Text('Editar', style: TextStyle(fontSize: 11.5)),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                ),
              ),
              const Spacer(),
              IconButton(
                onPressed: onDismiss,
                icon: Icon(
                  Icons.close,
                  size: 16,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                ),
                tooltip: 'Ignorar',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
