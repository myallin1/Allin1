import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/chitti_work_history_service.dart';
import '../services/route_breadcrumb_observer.dart';
import '../config/app_variant.dart';

class ChittiWorkHistoryScreen extends StatefulWidget {
  const ChittiWorkHistoryScreen({super.key});

  @override
  State<ChittiWorkHistoryScreen> createState() =>
      _ChittiWorkHistoryScreenState();
}

class _ChittiWorkHistoryScreenState extends State<ChittiWorkHistoryScreen> {
  List<ChittiWorkItem> _items = const <ChittiWorkItem>[];
  bool _includeArchived = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await ChittiWorkHistoryService.instance.list(
      includeArchived: _includeArchived,
    );
    if (mounted) setState(() => _items = items);
  }

  Future<void> _rename(ChittiWorkItem item) async {
    final controller = TextEditingController(text: item.title);
    final title = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rename work'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 160,
          decoration: const InputDecoration(labelText: 'Work name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (title == null || title.trim().isEmpty) return;
    await ChittiWorkHistoryService.instance.rename(item.id, title);
    await _load();
  }

  Future<void> _share(ChittiWorkItem item) async {
    final file =
        item.filePath.trim().isEmpty ? null : XFile(item.filePath.trim());
    await SharePlus.instance.share(
      ShareParams(
        subject: item.title,
        text:
            '${item.title}\n\n${item.summary.isEmpty ? 'Saved work' : item.summary}'
            '${file == null ? '' : '\n\nAttached file: ${item.filePath}'}',
        files: file == null ? const <XFile>[] : <XFile>[file],
      ),
    );
  }

  Future<void> _openFile(ChittiWorkItem item) async {
    if (item.filePath.trim().isEmpty) {
      _message('This work has no file path saved yet.');
      return;
    }
    final opened = await launchUrl(Uri.file(item.filePath));
    if (!opened) _message('Could not open this file on the device.');
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodyMedium?.color ??
        Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7);

    return Scaffold(
      appBar: AppBar(
        title: Text('Chitti Work History', style: GoogleFonts.outfit()),
        actions: [
          IconButton(
            tooltip: _includeArchived ? 'Hide archived' : 'Show archived',
            onPressed: () {
              setState(() => _includeArchived = !_includeArchived);
              _load();
            },
            icon: Icon(_includeArchived
                ? Icons.inventory_2_rounded
                : Icons.inventory_2_outlined),
          ),
        ],
      ),
      body: _items.isEmpty
          ? Center(
              child: Text(
                _includeArchived
                    ? 'No saved or archived work yet.'
                    : 'No active saved work yet.',
                style: GoogleFonts.outfit(color: muted),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: _items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, index) => _buildItem(_items[index]),
            ),
    );
  }

  Widget _buildItem(ChittiWorkItem item) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(item.title,
                      style: GoogleFonts.outfit(
                          fontWeight: FontWeight.w700, fontSize: 16)),
                ),
                Chip(label: Text(item.archived ? 'Archived' : item.stage)),
              ],
            ),
            if (item.summary.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(item.summary, maxLines: 3, overflow: TextOverflow.ellipsis),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              children: [
                if (item.filePath.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => _openFile(item),
                    icon: const Icon(Icons.folder_open_rounded, size: 17),
                    label: const Text('Open'),
                  ),
                TextButton.icon(
                  onPressed: () async {
                    await ChittiWorkHistoryService.instance.save(
                      item.copyWith(stage: 'in_progress'),
                    );
                    if (mounted) {
                      final route = item.resumeRoute.trim();
                      if (item.appVariant == currentAppVariant &&
                          route.isNotEmpty &&
                          isRouteSafeToRestore(route)) {
                        try {
                          await Navigator.of(context).pushNamed(
                            route,
                            arguments: item.resumeArgs,
                          );
                          await _load();
                          return;
                        } catch (_) {
                          // A removed/invalid route must never crash history.
                        }
                      }
                      _message(
                        'Continuing “${item.title}”. Chitti is ready; '
                        'the saved screen is no longer available.',
                      );
                      await _load();
                    }
                  },
                  icon: const Icon(Icons.play_arrow_rounded, size: 17),
                  label: const Text('Continue'),
                ),
                TextButton.icon(
                  onPressed: () => _rename(item),
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  label: const Text('Rename'),
                ),
                TextButton.icon(
                  onPressed: () => _share(item),
                  icon: const Icon(Icons.share_outlined, size: 17),
                  label: const Text('Share'),
                ),
                TextButton.icon(
                  onPressed: () async {
                    if (item.archived) {
                      await ChittiWorkHistoryService.instance.restore(item.id);
                    } else {
                      await ChittiWorkHistoryService.instance.archive(item.id);
                    }
                    await _load();
                  },
                  icon: Icon(item.archived
                      ? Icons.unarchive_outlined
                      : Icons.archive_outlined),
                  label: Text(item.archived ? 'Restore' : 'Archive'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
