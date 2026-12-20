// ================================================================
// admin_app_error_log_screen.dart — Allin1 In-App Error Monitor
// ================================================================
// On-device error viewer. Displays daily logs stored in Hive box
// 'app_error_log', with stack traces, repeat counts, and one-tap
// "Fix with Chitti" developer automation.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../services/app_error_log_service.dart';
import '../../services/chitti/chitti_dev_task_service.dart';
import '../../services/theme_context_extensions.dart';

const Color _red = Color(0xFFE05555);
const Color _green = Color(0xFF4ADE80);
const Color _amber = Color(0xFFFFB020);
const Color _yellow = Color(0xFFFBBF24);

class AdminAppErrorLogScreen extends StatefulWidget {
  const AdminAppErrorLogScreen({super.key});

  @override
  State<AdminAppErrorLogScreen> createState() => _AdminAppErrorLogScreenState();
}

class _AdminAppErrorLogScreenState extends State<AdminAppErrorLogScreen> {
  // Keep this screen on the same Material theme as the rest of Admin.
  // These getters intentionally read Theme.of(context) instead of keeping a
  // second hard-coded dark palette inside the monitor.
  Color get _bg => context.colors.background;
  Color get _card => context.colors.surface;
  Color get _text => context.colors.text;
  Color get _muted => context.colors.mutedText;
  Color get _border => context.colors.border;
  Color get _purple => context.colors.accent;

  DateTime _selectedDate = DateTime.now();
  List<AppErrorLogEntry> _logs = [];
  bool _loading = true;
  bool _useCloud =
      true; // true = Cloud (All 4 Apps), false = Local (This Device)
  String _selectedVariant =
      'all'; // 'all', 'customer', 'hero', 'seller', 'admin'
  String _selectedCategory =
      'all'; // 'all', 'crash', 'network', 'permission', 'ui', 'payment', 'location'
  String _selectedSeverityFilter = 'ALL';
  bool? _filterResolved = false; // false = active, true = resolved, null = all
  String? _remoteError;
  final Set<String> _expandedIds = {};

  String get _dateStr =>
      "${_selectedDate.year}-${_selectedDate.month.toString().padLeft(2, '0')}-${_selectedDate.day.toString().padLeft(2, '0')}";

  @override
  void initState() {
    super.initState();
    _loadLogs();
  }

  Future<void> _loadLogs() async {
    setState(() => _loading = true);
    List<AppErrorLogEntry> entries;
    if (_useCloud) {
      entries = await AppErrorLogService.fetchRemoteErrors(
        appVariant: _selectedVariant,
        category: _selectedCategory,
        resolved: _filterResolved,
      );
    } else {
      entries = await AppErrorLogService.getLogsForDate(_dateStr);
    }
    if (!mounted) return;
    setState(() {
      _logs = entries;
      _remoteError = _useCloud ? AppErrorLogService.lastRemoteError : null;
      _loading = false;
    });
  }

  Future<void> _toggleResolved(AppErrorLogEntry entry) async {
    final newStatus = !entry.resolved;
    var saved = true;
    if (_useCloud) {
      saved = await AppErrorLogService.markRemoteResolved(
        entry.id,
        resolved: newStatus,
      );
    } else {
      saved = await AppErrorLogService.markLocalResolved(
        entry.id,
        resolved: newStatus,
      );
    }
    if (!saved) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: _red,
            content: Text(
              'Could not save status: ${AppErrorLogService.lastRemoteError ?? 'local storage error'}',
            ),
          ),
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() => entry.resolved = newStatus);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: newStatus ? _green : _amber,
        content: Text(
          newStatus ? 'Marked as Resolved' : 'Reopened as Active',
          style: const TextStyle(color: Colors.black),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
    _loadLogs();
  }

  void _changeDate(int dayDelta) {
    setState(() {
      _selectedDate = _selectedDate.add(Duration(days: dayDelta));
    });
    _loadLogs();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2025),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx),
        child: child!,
      ),
    );
    if (picked != null && picked != _selectedDate) {
      setState(() => _selectedDate = picked);
      _loadLogs();
    }
  }

  Future<void> _confirmClearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _card,
        title: Text(
          _useCloud ? 'Clear remote errors?' : 'Clear all local logs?',
          style: GoogleFonts.outfit(color: _text, fontWeight: FontWeight.w700),
        ),
        content: Text(
          _useCloud
              ? 'This deletes all remote error reports from Firestore.'
              : 'This removes all local error records from this device. Cannot be undone.',
          style: GoogleFonts.outfit(color: _muted, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Cancel', style: GoogleFonts.outfit(color: _muted)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: _red,
              foregroundColor: Colors.white,
            ),
            child: const Text('Clear all'),
          ),
        ],
      ),
    );
    if (ok ?? false) {
      if (_useCloud) {
        for (final item in _logs) {
          final deleted = await AppErrorLogService.deleteRemoteError(item.id);
          if (!deleted && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                backgroundColor: _red,
                content: Text(
                  'Could not delete ${item.id}: ${AppErrorLogService.lastRemoteError ?? 'Firebase error'}',
                ),
              ),
            );
            break;
          }
        }
      } else {
        await AppErrorLogService.clearAll();
      }
      _loadLogs();
    }
  }

  Color _variantColor(String v) {
    switch (v.toLowerCase()) {
      case 'customer':
        return const Color(0xFF10B981); // Emerald
      case 'hero':
        return const Color(0xFF3B82F6); // Blue
      case 'seller':
        return const Color(0xFFF97316); // Orange
      case 'admin':
      default:
        return _purple;
    }
  }

  IconData _categoryIcon(String c) {
    switch (c.toLowerCase()) {
      case 'network':
        return Icons.wifi_off_rounded;
      case 'permission':
        return Icons.security_rounded;
      case 'ui':
        return Icons.brush_rounded;
      case 'payment':
        return Icons.currency_rupee_rounded;
      case 'location':
        return Icons.location_off_rounded;
      case 'crash':
      default:
        return Icons.bug_report_rounded;
    }
  }

  Future<void> _fixWithChitti(AppErrorLogEntry entry) async {
    ChittiDevEngine chosenEngine = ChittiDevEngine.claude;

    final shouldProceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: _card,
          title: Text(
            'Propose Bug Fix on GitHub',
            style:
                GoogleFonts.outfit(color: _text, fontWeight: FontWeight.w700),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Chitti will create a plan issue on GitHub with this error and stack trace. '
                'The AI engine will audit it and post a fix proposal before any code changes happen.',
                style: GoogleFonts.outfit(
                  color: _muted,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Select AI Engine:',
                style: GoogleFonts.outfit(
                  color: _text,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<ChittiDevEngine>(
                initialValue: chosenEngine,
                dropdownColor: _card,
                decoration: InputDecoration(
                  filled: true,
                  fillColor: _bg,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: _border),
                  ),
                ),
                items: ChittiDevEngine.values
                    .map(
                      (e) => DropdownMenuItem(
                        value: e,
                        child: Text(
                          e.label,
                          style: GoogleFonts.outfit(color: _text),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) {
                    setDialogState(() => chosenEngine = v);
                  }
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text('Cancel', style: GoogleFonts.outfit(color: _muted)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: _purple,
                foregroundColor: Colors.white,
              ),
              child: const Text('Create Plan Issue'),
            ),
          ],
        ),
      ),
    );

    if (shouldProceed != true || !mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: _card,
        content: Text(
          'Opening GitHub issue via ${chosenEngine.label}...',
          style: GoogleFonts.outfit(color: _text),
        ),
      ),
    );

    final title =
        '[${entry.appVariant.toUpperCase()}] Fix: ${entry.errorMessage} on ${entry.screen}';
    final authLines = [
      if (entry.authEmail != null) '- **Auth Email**: `${entry.authEmail}`',
      if (entry.authUid != null) '- **Auth UID**: `${entry.authUid}`',
      if (entry.hasAdminClaim != null)
        '- **Admin Claim**: `${(entry.hasAdminClaim ?? false) ? 'Yes' : 'No'}`',
    ].join('\n');

    final description =
        'Automated bug report from Allin1 In-App Error Monitor:\n\n'
        '- **App Flavor**: `${entry.appVariant.toUpperCase()}`\n'
        '- **Category**: `${entry.category.toUpperCase()}`\n'
        '- **Screen**: `${entry.screen}`\n'
        '- **Severity**: `${entry.severity}`\n'
        '- **Platform**: `${entry.osPlatform ?? 'mobile'}`\n'
        '- **App Version**: `${entry.appVersion}`\n'
        '- **Occurred at**: `${entry.timestamp}` (Repeated: ${entry.repeatCount}x)\n'
        '- **Status**: `${entry.resolved ? 'RESOLVED' : 'ACTIVE'}`\n'
        '${authLines.isNotEmpty ? '$authLines\n' : ''}\n'
        '### Error Message\n```\n${entry.errorMessage}\n```\n\n'
        '### Stack Trace\n```\n${entry.stackTrace}\n```';

    final result = await ChittiDevTaskService.createPlanIssue(
      title: title,
      description: description,
      engine: chosenEngine,
    );

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: result.success ? _green : _red,
        content: Text(
          result.success
              ? 'Plan issue #${result.issueNumber} created! ${chosenEngine.label} will audit it.'
              : (result.error ?? 'Failed to create plan issue'),
          style: const TextStyle(color: Colors.black),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _logs.where((l) {
      if (_selectedSeverityFilter != 'ALL' &&
          l.severity != _selectedSeverityFilter) {
        return false;
      }
      if (!_useCloud) {
        if (_selectedVariant != 'all' &&
            l.appVariant.toLowerCase() != _selectedVariant.toLowerCase()) {
          return false;
        }
        if (_selectedCategory != 'all' &&
            l.category.toLowerCase() != _selectedCategory.toLowerCase()) {
          return false;
        }
        if (_filterResolved != null && l.resolved != _filterResolved) {
          return false;
        }
      }
      return true;
    }).toList();

    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.surface,
        elevation: 0,
        iconTheme: IconThemeData(color: context.colors.appBarForeground),
        title: Text(
          _useCloud ? '4-App Cloud Error Monitor' : 'Local Device Error Log',
          style: GoogleFonts.outfit(
            color: context.colors.appBarForeground,
            fontWeight: FontWeight.w700,
            fontSize: 16,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_sweep_outlined, color: _red),
            tooltip: _useCloud ? 'Clear remote errors' : 'Clear all local logs',
            onPressed: _logs.isEmpty ? null : _confirmClearAll,
          ),
          IconButton(
            icon: Icon(Icons.refresh_rounded, color: _text),
            tooltip: 'Refresh',
            onPressed: _loading ? null : _loadLogs,
          ),
        ],
      ),
      body: Column(
        children: [
          _sourceAndStatusRow(),
          if (_remoteError != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: _red.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _red.withValues(alpha: 0.45)),
              ),
              child: Text(
                'Firebase error log unavailable. No status was changed.\n$_remoteError',
                style: GoogleFonts.outfit(color: _text, fontSize: 11),
              ),
            ),
          _variantFilterRow(),
          _categoryFilterRow(),
          if (!_useCloud) _dateNavigator(),
          _summaryCard(),
          _filterChips(),
          Expanded(
            child: _loading
                ? Center(
                    child: CircularProgressIndicator(color: _purple),
                  )
                : filtered.isEmpty
                    ? _emptyState()
                    : RefreshIndicator(
                        onRefresh: _loadLogs,
                        color: _purple,
                        backgroundColor: _card,
                        child: ListView.builder(
                          padding: const EdgeInsets.all(12),
                          itemCount: filtered.length,
                          itemBuilder: (ctx, i) => _errorCard(filtered[i]),
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _sourceAndStatusRow() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      color: _card,
      child: Row(
        children: [
          InkWell(
            onTap: () {
              setState(() => _useCloud = true);
              _loadLogs();
            },
            borderRadius: BorderRadius.circular(20),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: _useCloud ? _purple : _bg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: _useCloud ? _purple : _border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.cloud_sync_rounded,
                    size: 13,
                    color: _useCloud ? Colors.white : _muted,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Cloud (4 Apps)',
                    style: GoogleFonts.outfit(
                      color: _useCloud ? Colors.white : _muted,
                      fontSize: 11,
                      fontWeight: _useCloud ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          InkWell(
            onTap: () {
              setState(() => _useCloud = false);
              _loadLogs();
            },
            borderRadius: BorderRadius.circular(20),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: !_useCloud ? _purple : _bg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: !_useCloud ? _purple : _border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.phone_android_rounded,
                    size: 13,
                    color: !_useCloud ? Colors.white : _muted,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Local Device',
                    style: GoogleFonts.outfit(
                      color: !_useCloud ? Colors.white : _muted,
                      fontSize: 11,
                      fontWeight:
                          !_useCloud ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Spacer(),
          DropdownButtonHideUnderline(
            child: DropdownButton<bool?>(
              value: _filterResolved,
              dropdownColor: _card,
              style: GoogleFonts.outfit(color: _text, fontSize: 11),
              icon: Icon(Icons.arrow_drop_down, color: _muted, size: 18),
              items: const [
                DropdownMenuItem(value: false, child: Text('Active Only')),
                DropdownMenuItem(value: true, child: Text('Resolved Only')),
                DropdownMenuItem(child: Text('All Statuses')),
              ],
              onChanged: (v) {
                setState(() => _filterResolved = v);
                _loadLogs();
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _variantFilterRow() {
    final variants = ['all', 'customer', 'hero', 'seller', 'admin'];
    return Container(
      color: _card,
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 2),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: variants.map((v) {
            final isSelected = _selectedVariant == v;
            final label = v == 'all' ? 'ALL APPS' : v.toUpperCase();
            final color = v == 'all' ? _purple : _variantColor(v);
            return Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(
                  label,
                  style: GoogleFonts.outfit(
                    fontSize: 10.5,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    color: isSelected ? Colors.white : _muted,
                  ),
                ),
                selected: isSelected,
                selectedColor: color,
                backgroundColor: _bg,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: BorderSide(color: isSelected ? color : _border),
                ),
                onSelected: (_) {
                  setState(() => _selectedVariant = v);
                  _loadLogs();
                },
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _categoryFilterRow() {
    final categories = [
      'all',
      'crash',
      'network',
      'permission',
      'ui',
      'payment',
      'location',
    ];
    return Container(
      color: _card,
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 2),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: categories.map((c) {
            final isSelected = _selectedCategory == c;
            final label = c == 'all' ? 'ALL CATEGORIES' : c.toUpperCase();
            return Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                avatar: c == 'all'
                    ? null
                    : Icon(
                        _categoryIcon(c),
                        size: 12,
                        color: isSelected ? Colors.white : _muted,
                      ),
                label: Text(
                  label,
                  style: GoogleFonts.outfit(
                    fontSize: 10,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    color: isSelected ? Colors.white : _muted,
                  ),
                ),
                selected: isSelected,
                selectedColor: _purple,
                backgroundColor: _bg,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: BorderSide(color: isSelected ? _purple : _border),
                ),
                onSelected: (_) {
                  setState(() => _selectedCategory = c);
                  _loadLogs();
                },
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _dateNavigator() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      color: _card,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: Icon(Icons.chevron_left_rounded, color: _text),
            onPressed: () => _changeDate(-1),
            tooltip: 'Previous day',
          ),
          InkWell(
            onTap: _pickDate,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  Icon(
                    Icons.calendar_today_rounded,
                    size: 15,
                    color: _purple,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _dateStr,
                    style: GoogleFonts.outfit(
                      color: _text,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            icon: Icon(Icons.chevron_right_rounded, color: _text),
            onPressed: _selectedDate.day == DateTime.now().day &&
                    _selectedDate.month == DateTime.now().month &&
                    _selectedDate.year == DateTime.now().year
                ? null
                : () => _changeDate(1),
            tooltip: 'Next day',
          ),
        ],
      ),
    );
  }

  Widget _summaryCard() {
    int critical = 0;
    int error = 0;
    int warning = 0;

    for (final l in _logs) {
      if (l.severity == 'CRITICAL') {
        critical += l.repeatCount;
      } else if (l.severity == 'WARNING') {
        warning += l.repeatCount;
      } else {
        error += l.repeatCount;
      }
    }

    final total = critical + error + warning;

    return Container(
      margin: const EdgeInsets.fromLTRB(14, 4, 14, 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _border),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _statCol('TOTAL', total.toString(), _text),
          _statCol('CRITICAL', critical.toString(), _red),
          _statCol('ERROR', error.toString(), _amber),
          _statCol('WARNING', warning.toString(), _yellow),
        ],
      ),
    );
  }

  Widget _statCol(String label, String value, Color color) {
    return Column(
      children: [
        Text(
          value,
          style: GoogleFonts.outfit(
            color: color,
            fontWeight: FontWeight.w800,
            fontSize: 16,
          ),
        ),
        Text(
          label,
          style: GoogleFonts.outfit(
            color: _muted,
            fontSize: 10,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _filterChips() {
    final filters = ['ALL', 'CRITICAL', 'ERROR', 'WARNING'];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: Row(
        children: filters.map((f) {
          final isSelected = _selectedSeverityFilter == f;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(
                f,
                style: GoogleFonts.outfit(
                  fontSize: 11,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? Colors.white : _muted,
                ),
              ),
              selected: isSelected,
              selectedColor: _purple,
              backgroundColor: _card,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: isSelected ? _purple : _border),
              ),
              onSelected: (_) => setState(() => _selectedSeverityFilter = f),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _emptyState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.check_circle_outline_rounded,
            color: _green,
            size: 48,
          ),
          const SizedBox(height: 12),
          Text(
            'Zero errors recorded for this date!',
            style:
                GoogleFonts.outfit(color: _text, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            'The app has been running cleanly on this device.',
            style: GoogleFonts.outfit(color: _muted, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _errorCard(AppErrorLogEntry entry) {
    final isExpanded = _expandedIds.contains(entry.id);
    final color = entry.severity == 'CRITICAL'
        ? _red
        : (entry.severity == 'WARNING' ? _yellow : _amber);

    final time = DateTime.tryParse(entry.timestamp);
    final timeStr = time != null
        ? "${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}:${time.second.toString().padLeft(2, '0')}"
        : '';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header row
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: color.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Text(
                            entry.severity,
                            style: GoogleFonts.outfit(
                              color: color,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: _variantColor(entry.appVariant)
                                .withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: _variantColor(entry.appVariant)
                                  .withValues(alpha: 0.4),
                            ),
                          ),
                          child: Text(
                            entry.appVariant.toUpperCase(),
                            style: GoogleFonts.outfit(
                              color: _variantColor(entry.appVariant),
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: _bg,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: _border,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _categoryIcon(entry.category),
                                size: 11,
                                color: _muted,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                entry.category.toUpperCase(),
                                style: GoogleFonts.outfit(
                                  color: _muted,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: entry.resolved
                                ? _green.withValues(alpha: 0.15)
                                : _amber.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(
                              6,
                            ),
                          ),
                          child: Text(
                            entry.resolved ? 'RESOLVED' : 'ACTIVE',
                            style: GoogleFonts.outfit(
                              color: entry.resolved ? _green : _amber,
                              fontSize: 8.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (entry.repeatCount > 1) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: _purple.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '${entry.repeatCount}x',
                              style: GoogleFonts.outfit(
                                color: _purple,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  timeStr,
                  style: GoogleFonts.outfit(color: _muted, fontSize: 11),
                ),
              ],
            ),
          ),
          // Screen badge & Version
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Icon(
                  Icons.phonelink_outlined,
                  size: 13,
                  color: _muted,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    entry.screen,
                    style: GoogleFonts.outfit(
                      color: _text,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  'v${entry.appVersion}',
                  style: GoogleFonts.outfit(color: _muted, fontSize: 11),
                ),
              ],
            ),
          ),
          if (entry.authUid != null || entry.authEmail != null) ...[
            const SizedBox(height: 3),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Icon(
                    Icons.account_circle_outlined,
                    size: 13,
                    color: _muted,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      'User: ${entry.authEmail ?? entry.authUid ?? 'Anonymous'}'
                      ' · Admin Claim: ${(entry.hasAdminClaim ?? false) ? 'Yes' : (entry.hasAdminClaim == null ? 'Unknown' : 'No')}'
                      '${entry.authEmail != null && entry.authUid != null ? ' · UID: ${entry.authUid}' : ''}',
                      style: GoogleFonts.outfit(
                        color: _muted,
                        fontSize: 10.5,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 6),
          // Error message
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              entry.errorMessage,
              style: GoogleFonts.outfit(
                color: _text,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
          ),
          // Actions row
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ElevatedButton.icon(
                      onPressed: () => _fixWithChitti(entry),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _purple,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        elevation: 0,
                      ),
                      icon: const Icon(Icons.auto_fix_high_rounded, size: 14),
                      label: Text(
                        'Fix with Chitti',
                        style: GoogleFonts.outfit(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _toggleResolved(entry),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: entry.resolved ? _amber : _green,
                        side: BorderSide(
                          color: (entry.resolved ? _amber : _green)
                              .withValues(alpha: 0.5),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      icon: Icon(
                        entry.resolved
                            ? Icons.replay_rounded
                            : Icons.check_circle_outline_rounded,
                        size: 13,
                      ),
                      label: Text(
                        entry.resolved ? 'Reopen' : 'Resolve',
                        style: GoogleFonts.outfit(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                if (entry.stackTrace.isNotEmpty)
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        if (isExpanded) {
                          _expandedIds.remove(entry.id);
                        } else {
                          _expandedIds.add(entry.id);
                        }
                      });
                    },
                    icon: Icon(
                      isExpanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 16,
                      color: _muted,
                    ),
                    label: Text(
                      isExpanded ? 'Hide Trace' : 'View Trace',
                      style: GoogleFonts.outfit(
                        color: _muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // Expandable Stack Trace
          if (isExpanded && entry.stackTrace.isNotEmpty)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: _bg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: _border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'STACK TRACE',
                        style: GoogleFonts.outfit(
                          color: _muted,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      InkWell(
                        onTap: () {
                          Clipboard.setData(
                            ClipboardData(text: entry.stackTrace),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Stack trace copied to clipboard'),
                              duration: Duration(seconds: 2),
                            ),
                          );
                        },
                        child: Row(
                          children: [
                            Icon(
                              Icons.copy_rounded,
                              size: 12,
                              color: _purple,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Copy',
                              style: GoogleFonts.outfit(
                                color: _purple,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SelectableText(
                    entry.stackTrace,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      color: _muted,
                      fontSize: 10,
                      height: 1.3,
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
