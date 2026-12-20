// ================================================================
// EarningsHubScreen — Allin1 Super App
// Smart Earnings Hub - Phase 1.5 (Provider Architecture + Modular Widgets)
// ================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../providers/task_provider.dart';
import '../../providers/wallet_provider.dart';
import '../../widgets/tasks/daily_streak_tracker.dart';
import '../../widgets/tasks/nj_coins_balance_card.dart';
import '../../widgets/tasks/task_list_item.dart';

extension _EarningsHubTheme on BuildContext {
  Color get earningsBackground => Theme.of(this).scaffoldBackgroundColor;
  Color get earningsSurface => Theme.of(this).cardColor;
  Color get earningsText => Theme.of(this).colorScheme.onSurface;
  Color get earningsMuted => Theme.of(this).colorScheme.onSurfaceVariant;
}

class EarningsHubScreen extends StatelessWidget {
  const EarningsHubScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => TaskProvider()..fetchActiveTasks(),
        ),
        ChangeNotifierProvider(
          create: (_) => WalletProvider()..initialize('current_user_id'),
        ),
      ],
      child: const _EarningsHubContent(),
    );
  }
}

class _EarningsHubContent extends StatelessWidget {
  const _EarningsHubContent();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.earningsBackground,
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            // App Bar
            SliverAppBar(
              floating: true,
              backgroundColor: context.earningsSurface,
              title: Text(
                '💰 Smart Earnings Hub',
                style: GoogleFonts.outfit(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: context.earningsText,
                ),
              ),
              actions: [
                IconButton(
                  icon: Icon(Icons.info_outline, color: context.earningsMuted),
                  onPressed: () => _showHowItWorks(context),
                ),
              ],
            ),

            // Content
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // NJ Coins Balance Card (from Provider)
                  Consumer<WalletProvider>(
                    builder: (context, walletProvider, child) {
                      return NJCoinsBalanceCard(
                        balance: walletProvider.njCoinsBalance,
                        expiring: walletProvider.wallet.njCoinsExpiring,
                        pending: walletProvider.wallet.njCoinsPending,
                        onSpendTap: () => _onSpendTap(context),
                      );
                    },
                  ),
                  const SizedBox(height: 16),



                  // Daily Streak Tracker (from Provider)
                  Consumer<WalletProvider>(
                    builder: (context, walletProvider, child) {
                      return DailyStreakTracker(
                        currentStreak: walletProvider.currentStreak,
                        longestStreak: walletProvider.longestStreak,
                      );
                    },
                  ),
                  const SizedBox(height: 20),

                  // Task Categories (from Provider)
                  _buildCategoryFilter(context),
                  const SizedBox(height: 16),
                ],
              ),
            ),

            // Task List (Sliver)
            Consumer<TaskProvider>(
              builder: (context, taskProvider, child) {
                if (taskProvider.isLoading) {
                  return const SliverToBoxAdapter(
                    child: Center(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child:
                            CircularProgressIndicator(color: Color(0xFFFFBB00)),
                      ),
                    ),
                  );
                }

                if (taskProvider.error != null) {
                  return SliverToBoxAdapter(
                    child: _buildErrorState(
                      context,
                      taskProvider.error!,
                      () => taskProvider.refresh(),
                    ),
                  );
                }

                return _buildTaskList(context, taskProvider);
              },
            ),

            // Bottom Spacer
            const SliverToBoxAdapter(
              child: SizedBox(height: 80),
            ),
          ],
        ),
      ),
    );
  }


  // ── Category Filter ─────────────────────────────────────────
  Widget _buildCategoryFilter(BuildContext context) {
    final categories = [
      {'name': 'All', 'icon': '🎯'},
      {'name': 'Quick', 'icon': '⚡'},
      {'name': 'Food', 'icon': '🍔'},
      {'name': 'Finance', 'icon': '💰'},
      {'name': 'Flash', 'icon': '⏰'},
    ];

    return SizedBox(
      height: 50,
      child: Consumer<TaskProvider>(
        builder: (context, taskProvider, child) {
          return ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: categories.length,
            itemBuilder: (context, index) {
              final category = categories[index];
              final isSelected = category['name']!.toLowerCase() ==
                  taskProvider.selectedCategory;

              return Container(
                margin: const EdgeInsets.only(right: 8),
                child: FilterChip(
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(category['icon']!,
                          style: const TextStyle(fontSize: 14),),
                      const SizedBox(width: 4),
                      Text(
                        category['name']!,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                  selected: isSelected,
                  selectedColor: const Color(0xFFFFBB00).withValues(alpha: 0.2),
                  checkmarkColor: const Color(0xFFFFBB00),
                  backgroundColor: context.earningsSurface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(
                      color: isSelected
                          ? const Color(0xFFFFBB00)
                          : context.earningsMuted,
                    ),
                  ),
                  onSelected: (selected) {
                    taskProvider.setCategory(category['name']!.toLowerCase());
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }

  // ── Task List ───────────────────────────────────────────────
  Widget _buildTaskList(BuildContext context, TaskProvider taskProvider) {
    final tasks = taskProvider.filteredTasks;

    if (tasks.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Center(
            child: Column(
              children: [
                const Text('📭', style: TextStyle(fontSize: 48)),
                const SizedBox(height: 16),
                Text(
                  'No tasks available',
                  style: GoogleFonts.outfit(
                    fontSize: 16,
                    color: context.earningsText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Check back later for new opportunities!',
                  style: TextStyle(
                    fontSize: 12,
                    color: context.earningsMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final task = tasks[index];
            return TaskListItem(
              task: task,
            );
          },
          childCount: tasks.length,
        ),
      ),
    );
  }

  // ── Error State ─────────────────────────────────────────────
  Widget _buildErrorState(
      BuildContext context, String error, VoidCallback onRetry,) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Center(
        child: Column(
          children: [
            const Text('❌', style: TextStyle(fontSize: 48)),
            const SizedBox(height: 16),
            Text(
              'Failed to load tasks',
              style: GoogleFonts.outfit(
                fontSize: 16,
                color: context.earningsText,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              error,
              style: TextStyle(
                fontSize: 12,
                color: context.earningsMuted,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: onRetry,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFFBB00),
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  // ── Event Handlers ──────────────────────────────────────────
  void _onSpendTap(BuildContext context) {
    // Phase 2: Navigate to spend screen
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('🚧 Spend NJ Coins feature coming soon in Phase 2!'),
        backgroundColor: Color(0xFFFFBB00),
      ),
    );
  }

  // ── How It Works Dialog ─────────────────────────────────────
  void _showHowItWorks(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: context.earningsSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: Text(
          'How NJ Coins Work',
          style: TextStyle(
            color: context.earningsText,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _HowItWorksStep(
              number: '1',
              title: 'Complete Tasks',
              description: 'Download apps, register, or make purchases',
            ),
            SizedBox(height: 12),
            _HowItWorksStep(
              number: '2',
              title: 'Earn NJ Coins',
              description: 'Get 40% of affiliate commission as NJ Coins',
            ),
            SizedBox(height: 12),
            _HowItWorksStep(
              number: '3',
              title: 'Spend in App',
              description: 'Use NJ Coins for Bike Taxi, Food, Grocery',
            ),
            SizedBox(height: 12),
            _HowItWorksStep(
              number: '4',
              title: 'Save Real Money',
              description: 'Every NJ Coin = ₹1 off your next order',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'Close',
              style: TextStyle(color: context.earningsMuted),
            ),
          ),
        ],
      ),
    );
  }
}

// ── How It Works Step Widget ──────────────────────────────────
class _HowItWorksStep extends StatelessWidget {
  final String number;
  final String title;
  final String description;

  const _HowItWorksStep({
    required this.number,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: const Color(0xFFFFBB00).withValues(alpha: 0.2),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Center(
            child: Text(
              number,
              style: const TextStyle(
                color: Color(0xFFFFBB00),
                fontWeight: FontWeight.w800,
                fontSize: 14,
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: context.earningsText,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
              Text(
                description,
                style: TextStyle(
                  color: context.earningsMuted,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(StringProperty('number', number));
    properties.add(StringProperty('title', title));
    properties.add(StringProperty('description', description));
  }
}
