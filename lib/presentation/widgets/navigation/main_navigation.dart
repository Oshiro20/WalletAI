import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_colors.dart';
import '../../providers/database_providers.dart';

/// Navegación principal con FAB central elevado
class MainNavigation extends StatefulWidget {
  final Widget child;

  const MainNavigation({super.key, required this.child});

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  int _currentIndex = 0;

  // Mapeo de índices a rutas (sin incluir el central "+")
  static const _routes = ['/', '/transactions', '/analytics', '/settings'];

  void _onItemTapped(int index) {
    // index 2 = FAB central (crear transacción), no cambia tab
    if (index == 2) {
      context.push('/transactions/create');
      return;
    }

    // Ajustar: 0, 1 quedan igual; 3 → analytics, 4 → settings
    final routeIndex = index > 2 ? index - 1 : index;

    setState(() {
      _currentIndex = index;
    });

    if (routeIndex < _routes.length) {
      context.go(_routes[routeIndex]);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Sincronizar el índice actual con la ruta
    final location = GoRouterState.of(context).uri.path;
    if (location == '/') {
      _currentIndex = 0;
    } else if (location == '/transactions') {
      _currentIndex = 1;
    } else if (location == '/analytics' || location == '/assistant') {
      _currentIndex = 3;
    } else if (location == '/settings') {
      _currentIndex = 4;
    }

    return Scaffold(
      body: Consumer(
        builder: (context, ref, child) {
          final activeTravelAsync = ref.watch(activeTravelProvider);
          return Column(
            children: [
              activeTravelAsync.when(
                data: (travel) {
                  if (travel == null) return const SizedBox.shrink();
                  final cs = Theme.of(context).colorScheme;
                  return Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 16,
                    ),
                    decoration: BoxDecoration(
                      color: cs.primary.withValues(alpha: 0.1),
                      border: Border(
                        bottom: BorderSide(
                          color: cs.primary.withValues(alpha: 0.25),
                          width: 0.5,
                        ),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.flight_takeoff,
                              color: cs.primary,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Viaje: ${travel.name}',
                              style: GoogleFonts.manrope(
                                fontWeight: FontWeight.w600,
                                color: cs.onSurface,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(50, 30),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () => context.push('/travels'),
                          child: Text(
                            'Administrar',
                            style: GoogleFonts.manrope(
                              color: cs.primary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
                loading: () => const SizedBox.shrink(),
                error: (_, __) => const SizedBox.shrink(),
              ),
              Expanded(child: widget.child),
            ],
          );
        },
      ),
      extendBody: true,
      floatingActionButton: location == '/assistant'
          ? null
          : Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Builder(
                builder: (ctx) {
                  final cs = Theme.of(ctx).colorScheme;
                  return Material(
                    elevation: 8,
                    shadowColor: cs.primary.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(24),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(24),
                      onTap: () => context.go('/assistant'),
                      child: Ink(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          gradient: AppColors.primaryGradientOf(ctx),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: cs.onPrimary.withValues(alpha: 0.22),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.auto_awesome_rounded,
                              color: cs.onPrimary,
                              size: 18,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Consultor IA',
                              style: GoogleFonts.manrope(
                                color: cs.onPrimary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
      bottomNavigationBar: _IndigoVaultNavBar(
        currentIndex: _currentIndex,
        onTap: _onItemTapped,
      ),
    );
  }
}

/// Custom bottom navigation bar con FAB central
class _IndigoVaultNavBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;

  const _IndigoVaultNavBar({required this.currentIndex, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainer.withValues(alpha: 0.96),
        border: Border(
          top: BorderSide(
            color: cs.outlineVariant.withValues(alpha: 0.35),
            width: 0.5,
          ),
        ),
      ),
      child: SafeArea(
        child: SizedBox(
          height: 64,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _NavItem(
                icon: Icons.home_outlined,
                activeIcon: Icons.home_rounded,
                label: 'Inicio',
                isActive: currentIndex == 0,
                onTap: () => onTap(0),
              ),
              _NavItem(
                icon: Icons.receipt_long_outlined,
                activeIcon: Icons.receipt_long_rounded,
                label: 'Movimientos',
                isActive: currentIndex == 1,
                onTap: () => onTap(1),
              ),
              // ── FAB central ─────────────────────────────────────────
              Tooltip(
                message: 'Agregar movimiento',
                child: Semantics(
                  button: true,
                  label: 'Agregar movimiento',
                  child: GestureDetector(
                    onTap: () => onTap(2),
                    child: Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        gradient: AppColors.primaryGradientOf(context),
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: cs.primary.withValues(alpha: 0.4),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Icon(
                        Icons.add_rounded,
                        color: cs.onPrimary,
                        size: 28,
                      ),
                    ),
                  ),
                ),
              ),
              _NavItem(
                icon: Icons.bar_chart_outlined,
                activeIcon: Icons.bar_chart_rounded,
                label: 'Análisis',
                isActive: currentIndex == 3,
                onTap: () => onTap(3),
              ),
              _NavItem(
                icon: Icons.settings_outlined,
                activeIcon: Icons.settings_rounded,
                label: 'Ajustes',
                isActive: currentIndex == 4,
                onTap: () => onTap(4),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool isActive;
  final VoidCallback onTap;

  const _NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: isActive,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 68,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                decoration: BoxDecoration(
                  color: isActive
                      ? cs.primary.withValues(alpha: 0.14)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  isActive ? activeIcon : icon,
                  color: isActive ? cs.primary : cs.onSurfaceVariant,
                  size: 22,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: GoogleFonts.manrope(
                  fontSize: 11,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                  color: isActive ? cs.primary : cs.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
