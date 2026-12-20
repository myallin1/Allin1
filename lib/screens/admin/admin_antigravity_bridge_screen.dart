// ================================================================
// admin_antigravity_bridge_screen.dart — Antigravity IDE Mobile Remote Bridge
// ================================================================
// Allows Nizam/Admin to talk directly to the Antigravity IDE coding assistant
// from the Mobile PWA:
// - Upload Screenshots & Photos of bugs / UI designs
// - Send Voice/Text coding prompts
// - Track real-time AI execution logs, test passes, and deployments
// ================================================================

import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../services/antigravity_bridge_service.dart';
import '../../services/theme_context_extensions.dart';
import '../../widgets/cached_cloud_image.dart';

const Color _green = Color(0xFF00E676);
const Color _gold = Color(0xFFFFD600);
const Color _red = Color(0xFFFF5252);

class AdminAntigravityBridgeScreen extends StatefulWidget {
  const AdminAntigravityBridgeScreen({super.key});

  @override
  State<AdminAntigravityBridgeScreen> createState() =>
      _AdminAntigravityBridgeScreenState();
}

class _AdminAntigravityBridgeScreenState
    extends State<AdminAntigravityBridgeScreen> {
  final TextEditingController _promptController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  Uint8List? _selectedImageBytes;
  String? _selectedImageName;
  bool _isSubmitting = false;
  final String _selectedPriority = 'normal';
  String _selectedProjectId = 'allin1';

  final List<String> _quickPrompts = [
    '📱 Fix Mobile UI Alignment',
    '🐞 Fix Red Screen Error',
    '🎨 Polish Theme & Colors',
    '⚡ Speed up Splash / Loading',
    '🚀 Deploy Fresh Build',
  ];

  @override
  void initState() {
    super.initState();
    _selectedProjectId = AntigravityBridgeService.instance.activeProjectId;
  }

  @override
  void dispose() {
    _promptController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        withData: true,
      );

      if (result != null && result.files.isNotEmpty) {
        final file = result.files.first;
        if (file.bytes != null) {
          setState(() {
            _selectedImageBytes = file.bytes;
            _selectedImageName = file.name;
          });
        }
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not pick image: $e'),
          backgroundColor: _red,
        ),
      );
    }
  }

  void _clearImage() {
    setState(() {
      _selectedImageBytes = null;
      _selectedImageName = null;
    });
  }

  Future<void> _approvePlan(AntigravityBridgeTask task) async {
    try {
      await AntigravityBridgeService.instance.approvePlan(task.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Plan approved. Coding is now queued.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Approval failed: $error')),
      );
    }
  }

  Future<void> _retryFailedTask(AntigravityBridgeTask task) async {
    final retry = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Retry this task?'),
        content: const Text(
          'A new task will be created with the same request. '
          'The failed task stays in history.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
    if (retry != true || !mounted) return;
    try {
      final next = await AntigravityBridgeService.instance.submitTask(
        prompt: task.prompt,
        projectId: task.projectId,
        actionType: task.actionType,
        imageUrl: task.imageUrl,
        priority: task.priority,
        clientContext: {
          ...task.clientContext,
          'retriedFrom': task.id,
          'retriedAt': DateTime.now().toIso8601String(),
        },
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('New task ${next.id} queued.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Retry failed: $error')),
      );
    }
  }

  Future<void> _submitTask() async {
    final prompt = _promptController.text.trim();
    if (prompt.isEmpty && _selectedImageBytes == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a prompt or attach a screenshot.'),
          backgroundColor: _red,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      String? imageUrl;
      if (_selectedImageBytes != null) {
        imageUrl = await AntigravityBridgeService.instance.uploadScreenshot(
          _selectedImageBytes!,
          filename: _selectedImageName,
        );
        if (imageUrl == null || imageUrl.isEmpty) {
          throw StateError('Screenshot upload failed. Please try again.');
        }
      }

      await AntigravityBridgeService.instance.submitTask(
        prompt: prompt.isEmpty ? 'Screenshot submitted for analysis' : prompt,
        projectId: _selectedProjectId,
        imageUrl: imageUrl,
        priority: _selectedPriority,
        clientContext: {
          'submittedFrom': 'Admin Mobile PWA',
          'url': Uri.base.toString(),
          'timestamp': DateTime.now().toIso8601String(),
        },
      );

      _promptController.clear();
      _clearImage();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Task queued. Check the task status here for an IDE response.'),
          backgroundColor: _green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Submission failed: $e'),
          backgroundColor: _red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.surface,
        elevation: 0,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: context.colors.accentTertiary.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.bolt_rounded, color: context.colors.accentTertiary, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Antigravity IDE Remote',
                    style: GoogleFonts.outfit(
                      color: context.colors.appBarForeground,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          color: _green,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Task queue',
                        style: GoogleFonts.inter(
                          color: _green,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          // Prompt & Attachment Input Card
          _buildComposerCard(context),

          // Task History & Live Feed
          Expanded(
            child: StreamBuilder<List<AntigravityBridgeTask>>(
              stream: AntigravityBridgeService.instance.streamTasks(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Could not load tasks: ${snapshot.error}',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(color: _red, fontSize: 13),
                      ),
                    ),
                  );
                }
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return Center(
                    child: CircularProgressIndicator(color: context.colors.accentTertiary),
                  );
                }

                final tasks = snapshot.data ?? [];
                if (tasks.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.terminal_rounded,
                            size: 56,
                            color: context.colors.mutedText.withValues(alpha: 0.5),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'No Active Tasks',
                            style: GoogleFonts.outfit(
                              color: context.colors.text,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Type a prompt or attach a screenshot to queue a task. An IDE worker must be running to pick it up.',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.inter(
                              color: context.colors.mutedText,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
                  itemCount: tasks.length,
                  itemBuilder: (context, index) {
                    final task = tasks[index];
                    return _buildTaskCard(context, task);
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildComposerCard(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.colors.accentTertiary.withValues(alpha: 0.25)),
        boxShadow: [
          BoxShadow(
            color: context.colors.accentTertiary.withValues(alpha: 0.05),
            blurRadius: 16,
            spreadRadius: 2,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _selectedProjectId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Project'),
            items: AntigravityBridgeService.registeredProjects.keys
                .map(
                  (id) => DropdownMenuItem(
                    value: id,
                    child: Text(id.replaceAll('_', ' ')),
                  ),
                )
                .toList(),
            onChanged: (id) {
              if (id == null) return;
              AntigravityBridgeService.instance.setActiveProject(id);
              setState(() => _selectedProjectId = id);
            },
          ),
          const SizedBox(height: 10),
          // Quick prompts horizontal list
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _quickPrompts.map((p) {
                return Padding(
                  padding: const EdgeInsets.only(right: 8, bottom: 10),
                  child: ActionChip(
                    backgroundColor: context.colors.surface,
                    side: BorderSide(color: context.colors.mutedText.withValues(alpha: 0.2)),
                    label: Text(
                      p,
                      style: GoogleFonts.inter(
                        color: context.colors.text,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    onPressed: () {
                      _promptController.text = p;
                    },
                  ),
                );
              }).toList(),
            ),
          ),

          // Main Prompt Field
          TextField(
            controller: _promptController,
            maxLines: 3,
            minLines: 2,
            style: GoogleFonts.inter(color: context.colors.text, fontSize: 13),
            decoration: InputDecoration(
              hintText:
                  'Tell Antigravity what to do (e.g. "Fix button color", "Why is checkout failing", etc.)...',
              hintStyle: GoogleFonts.inter(color: context.colors.mutedText, fontSize: 12),
              filled: true,
              fillColor: context.colors.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.all(12),
            ),
          ),

          const SizedBox(height: 10),

          // Attached Image Preview if any
          if (_selectedImageBytes != null)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: context.colors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.colors.accent.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(
                      _selectedImageBytes!,
                      width: 48,
                      height: 48,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _selectedImageName ?? 'Screenshot attached',
                          style: GoogleFonts.inter(
                            color: context.colors.text,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '${(_selectedImageBytes!.lengthInBytes / 1024).toStringAsFixed(1)} KB',
                          style: GoogleFonts.inter(
                            color: context.colors.mutedText,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded,
                        color: _red, size: 20,),
                    onPressed: _clearImage,
                  ),
                ],
              ),
            ),

          // Action Toolbar (Attach Screenshot + Submit)
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: _isSubmitting ? null : _pickImage,
                icon: Icon(Icons.add_photo_alternate_rounded,
                    color: context.colors.accent, size: 18,),
                label: Text(
                  'Attach Screen',
                  style: GoogleFonts.inter(
                    color: context.colors.accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: context.colors.accent.withValues(alpha: 0.4)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
              ),
              const Spacer(),
              ElevatedButton.icon(
                onPressed: _isSubmitting ? null : _submitTask,
                icon: _isSubmitting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.send_rounded,
                        color: Colors.white, size: 18,),
                label: Text(
                  _isSubmitting ? 'Sending...' : 'Send to IDE',
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: context.colors.accentTertiary,
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTaskCard(BuildContext context, AntigravityBridgeTask task) {
    Color statusColor;
    String statusLabel;
    IconData statusIcon;

    switch (task.status) {
      case AntigravityTaskStatus.inProgress:
        statusColor = _gold;
        statusLabel = 'IDE Executing';
        statusIcon = Icons.sync_rounded;
        break;
      case AntigravityTaskStatus.awaitingApproval:
        statusColor = _gold;
        statusLabel = 'Review plan';
        statusIcon = Icons.rate_review_rounded;
        break;
      case AntigravityTaskStatus.approved:
        statusColor = context.colors.accentTertiary;
        statusLabel = 'Coding queued';
        statusIcon = Icons.schedule_rounded;
        break;
      case AntigravityTaskStatus.reviewReady:
        statusColor = _green;
        statusLabel = 'Draft PR ready';
        statusIcon = Icons.rate_review_rounded;
        break;
      case AntigravityTaskStatus.completed:
        statusColor = _green;
        statusLabel = 'Task completed';
        statusIcon = Icons.check_circle_rounded;
        break;
      case AntigravityTaskStatus.failed:
        statusColor = _red;
        statusLabel = 'Failed';
        statusIcon = Icons.error_rounded;
        break;
      case AntigravityTaskStatus.pending:
        statusColor = context.colors.accentTertiary;
        statusLabel = 'Queued for IDE';
        statusIcon = Icons.schedule_rounded;
        break;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: statusColor.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Status Badge & Time
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: statusColor.withValues(alpha: 0.4)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(statusIcon, color: statusColor, size: 14),
                    const SizedBox(width: 4),
                    Text(
                      statusLabel,
                      style: GoogleFonts.inter(
                        color: statusColor,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Text(
                _formatTime(task.createdAt),
                style: GoogleFonts.inter(
                  color: context.colors.mutedText,
                  fontSize: 11,
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Prompt text
          Text(
            task.prompt,
            style: GoogleFonts.inter(
              color: context.colors.text,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            task.projectId.replaceAll('_', ' '),
            style: GoogleFonts.inter(
              color: context.colors.mutedText,
              fontSize: 11,
            ),
          ),

          // Attached Screenshot Thumbnail
          if (task.imageUrl != null && task.imageUrl!.isNotEmpty) ...[
            const SizedBox(height: 10),
            GestureDetector(
              onTap: () => _showImageDialog(context, task.imageUrl!),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  height: 120,
                  width: double.infinity,
                  color: context.colors.surface,
                  child: CachedCloudImage(
                    task.imageUrl!,
                    errorBuilder: (_, __, ___) => Center(
                      child: Icon(
                        Icons.broken_image_rounded,
                        color: context.colors.mutedText,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],

          // Agent Response / Notes
          if (task.agentResponse != null &&
              task.agentResponse!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: context.colors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _green.withValues(alpha: 0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.smart_toy_rounded,
                          color: _green, size: 14,),
                      const SizedBox(width: 6),
                      Text(
                        'Antigravity Result',
                        style: GoogleFonts.inter(
                          color: _green,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    task.agentResponse!,
                    style: GoogleFonts.inter(
                      color: context.colors.text,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (task.status == AntigravityTaskStatus.awaitingApproval) ...[
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: () => _approvePlan(task),
              icon: const Icon(Icons.check_rounded),
              label: const Text('Approve plan and start coding'),
            ),
          ],
          if (task.status == AntigravityTaskStatus.failed) ...[
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: () => _retryFailedTask(task),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry as new task'),
            ),
          ],
          if (task.reviewUrl != null && task.reviewUrl!.isNotEmpty) ...[
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: () => launchUrl(Uri.parse(task.reviewUrl!)),
              icon: const Icon(Icons.open_in_new_rounded),
              label: const Text('Review draft pull request'),
            ),
          ],

          // Logs
          if (task.logs.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              task.logs.last,
              style: GoogleFonts.inter(
                color: context.colors.mutedText,
                fontSize: 10,
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _showImageDialog(BuildContext context, String imageUrl) {
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          alignment: Alignment.topRight,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: CachedCloudImage(imageUrl, fit: BoxFit.contain),
            ),
            IconButton(
              icon: const Icon(Icons.close_rounded,
                  color: Colors.white, size: 28,),
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
  }

  String _formatTime(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${dt.day}/${dt.month}';
  }
}
