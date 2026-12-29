import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../providers/database_providers.dart';

/// Resumen mensual premium — 3 mini stat cards horizontales con indicadores de tendencia
class MonthSummaryCard extends ConsumerWidget {
  final AsyncValue<double> incomeAsync;
  final AsyncValue<double> expensesAsync;
  final AsyncValue<double> balanceAsync;

  const MonthSummaryCard({
    super.key,
    required this.incomeAsync,
    required this.expensesAsync,
    required this.balanceAsync,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final currencyFormat = NumberFormat.currency(
      symbol: 'S/ ',
      decimalDigits: 0,
    );
    final now = DateTime.now();
    final monthName = DateFormat('MMMM yyyy', 'es').format(now);

    final prevIncomeAsync = ref.watch(previousMonthIncomeProvider);
    final prevExpensesAsync = ref.watch(previousMonthExpensesProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 12),
          child: Text(
            'Resumen de ${monthName[0].toUpperCase()}${monthName.substring(1)}',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: cs.onSurface,
            ),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: _StatMiniCard(
                label: 'Ingresos',
                valueAsync: incomeAsync,
                trendAsync: prevIncomeAsync,
                format: currencyFormat,
                color: AppColors.incomeOf(context),
                icon: Icons.arrow_downward_rounded,
                trendIsGood: true,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _StatMiniCard(
                label: 'Gastos',
                valueAsync: expensesAsync,
                trendAsync: prevExpensesAsync,
                format: currencyFormat,
                color: AppColors.expenseOf(context),
                icon: Icons.arrow_upward_rounded,
                trendIsGood: false,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _StatMiniCard(
                label: 'Balance',
                valueAsync: balanceAsync,
                format: currencyFormat,
                color: cs.primary,
                icon: Icons.account_balance_rounded,
                isBold: true,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _StatMiniCard extends StatelessWidget {
  final String label;
  final AsyncValue<double> valueAsync;
  final AsyncValue<double>? trendAsync;
  final NumberFormat format;
  final Color color;
  final IconData icon;
  final bool isBold;
  final bool trendIsGood;

  const _StatMiniCard({
    required this.label,
    required this.valueAsync,
    this.trendAsync,
    required this.format,
    required this.color,
    required this.icon,
    this.isBold = false,
    this.trendIsGood = true,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isLight = Theme.of(context).brightness == Brightness.light;
    final incomeColor = AppColors.incomeOf(context);
    final expenseColor = AppColors.expenseOf(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: AppColors.tonalCardOf(context).copyWith(
        border: Border.all(
          color: color.withValues(alpha: isLight ? 0.25 : 0.14),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: color, size: 16),
              ),
              if (trendAsync != null) ...[
                const Spacer(),
                trendAsync!.when(
                  data: (prevValue) => valueAsync.when(
                    data: (currValue) {
                      if (prevValue == 0) return const SizedBox.shrink();
                      final change =
                          ((currValue - prevValue) / prevValue * 100);
                      final isPositive = change >= 0;
                      final isGood = trendIsGood ? isPositive : !isPositive;
                      final trendColor = isGood ? incomeColor : expenseColor;
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: trendColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isPositive
                                  ? Icons.arrow_upward_rounded
                                  : Icons.arrow_downward_rounded,
                              color: trendColor,
                              size: 12,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              '${change.abs().toStringAsFixed(0)}%',
                              style: GoogleFonts.manrope(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: trendColor,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                    loading: () => const SizedBox.shrink(),
                    error: (_, __) => const SizedBox.shrink(),
                  ),
                  loading: () => const SizedBox.shrink(),
                  error: (_, __) => const SizedBox.shrink(),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Text(
            label,
            style: GoogleFonts.manrope(
              fontSize: 11,
              color: cs.onSurfaceVariant,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          valueAsync.when(
            data: (value) => FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                format.format(value),
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16,
                  fontWeight: isBold ? FontWeight.w800 : FontWeight.w700,
                  color: isBold ? color : cs.onSurface,
                ),
              ),
            ),
            loading: () => const SizedBox(
              height: 20,
              width: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            error: (_, __) => Text(
              '--',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
