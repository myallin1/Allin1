// ================================================================
// antigravity_bridge_service.dart — Antigravity Mobile-to-IDE Live Bridge
// ================================================================
// Powers direct 2-way real-time communication between the Admin Mobile PWA
// and the Antigravity IDE coding engine.
//
// Allows Nizam/Admin to:
// 1. Submit voice/text coding requests, bug reports, and UX tasks from mobile.
// 2. Attach mobile screenshots & camera photos via Cloudinary.
// 3. Include device context (viewport, user-agent, route, timestamps).
// 4. Stream live execution status (Queued -> In Progress -> Tested -> Deployed).
// 5. Read back Antigravity IDE responses, changelogs, and walkthrough notes.
// ================================================================

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'cloudinary_upload_service.dart';

enum AntigravityTaskStatus {
  pending,
  inProgress,
  awaitingApproval,
  approved,
  reviewReady,
  completed,
  failed,
}

class AntigravityBridgeTask {
  final String id;
  final String projectId;
  final String projectPath;
  final String actionType; // 'inspect', 'code_edit', 'test_run', 'deploy_status'
  final String prompt;
  final String? imageUrl;
  final String priority; // 'normal', 'high', 'urgent'
  final AntigravityTaskStatus status;
  final String? agentResponse;
  final String? reviewUrl;
  final List<String> logs;
  final Map<String, dynamic> clientContext;
  final DateTime createdAt;
  final DateTime updatedAt;

  const AntigravityBridgeTask({
    required this.id,
    required this.prompt,
    required this.createdAt,
    required this.updatedAt,
    this.projectId = 'allin1',
    this.projectPath = r'C:\Projects\Allin1',
    this.actionType = 'code_edit',
    this.imageUrl,
    this.priority = 'normal',
    this.status = AntigravityTaskStatus.pending,
    this.agentResponse,
    this.reviewUrl,
    this.logs = const [],
    this.clientContext = const {},
  });

  factory AntigravityBridgeTask.fromFirestore(DocumentSnapshot doc) {
    final data = (doc.data() as Map<String, dynamic>?) ?? {};
    return AntigravityBridgeTask.fromMap(doc.id, data);
  }

  factory AntigravityBridgeTask.fromMap(String id, Map<String, dynamic> data) {
    final statusStr = (data['status'] as String?) ?? 'pending';
    AntigravityTaskStatus status;
    switch (statusStr.toLowerCase()) {
      case 'in_progress':
      case 'inprogress':
        status = AntigravityTaskStatus.inProgress;
        break;
      case 'completed':
      case 'done':
        status = AntigravityTaskStatus.completed;
        break;
      case 'awaiting_approval':
        status = AntigravityTaskStatus.awaitingApproval;
        break;
      case 'approved':
        status = AntigravityTaskStatus.approved;
        break;
      case 'review_ready':
        status = AntigravityTaskStatus.reviewReady;
        break;
      case 'failed':
      case 'error':
        status = AntigravityTaskStatus.failed;
        break;
      case 'pending':
      default:
        status = AntigravityTaskStatus.pending;
        break;
    }

    final rawCreatedAt = data['createdAt'];
    DateTime createdAt = DateTime.now();
    if (rawCreatedAt is Timestamp) {
      createdAt = rawCreatedAt.toDate();
    } else if (rawCreatedAt is String) {
      createdAt = DateTime.tryParse(rawCreatedAt) ?? DateTime.now();
    }

    final rawUpdatedAt = data['updatedAt'];
    DateTime updatedAt = DateTime.now();
    if (rawUpdatedAt is Timestamp) {
      updatedAt = rawUpdatedAt.toDate();
    } else if (rawUpdatedAt is String) {
      updatedAt = DateTime.tryParse(rawUpdatedAt) ?? DateTime.now();
    }

    final rawLogs = data['logs'];
    List<String> logsList = [];
    if (rawLogs is List) {
      logsList = rawLogs.map((e) => e.toString()).toList();
    }

    return AntigravityBridgeTask(
      id: id,
      projectId: (data['projectId'] as String?) ?? 'allin1',
      projectPath: (data['projectPath'] as String?) ?? r'C:\Projects\Allin1',
      actionType: (data['actionType'] as String?) ?? 'code_edit',
      prompt: (data['prompt'] as String?) ?? '',
      createdAt: createdAt,
      updatedAt: updatedAt,
      imageUrl: data['imageUrl'] as String?,
      priority: (data['priority'] as String?) ?? 'normal',
      status: status,
      agentResponse: data['agentResponse'] as String?,
      reviewUrl: data['reviewUrl'] as String?,
      logs: logsList,
      clientContext: (data['clientContext'] as Map<String, dynamic>?) ?? {},
    );
  }

  Map<String, dynamic> toMap() {
    String statusStr;
    switch (status) {
      case AntigravityTaskStatus.inProgress:
        statusStr = 'in_progress';
        break;
      case AntigravityTaskStatus.awaitingApproval:
        statusStr = 'awaiting_approval';
        break;
      case AntigravityTaskStatus.approved:
        statusStr = 'approved';
        break;
      case AntigravityTaskStatus.reviewReady:
        statusStr = 'review_ready';
        break;
      case AntigravityTaskStatus.completed:
        statusStr = 'completed';
        break;
      case AntigravityTaskStatus.failed:
        statusStr = 'failed';
        break;
      case AntigravityTaskStatus.pending:
        statusStr = 'pending';
        break;
    }

    return {
      'projectId': projectId,
      'projectPath': projectPath,
      'actionType': actionType,
      'prompt': prompt,
      if (imageUrl != null && imageUrl!.isNotEmpty) 'imageUrl': imageUrl,
      'priority': priority,
      'status': statusStr,
      if (agentResponse != null) 'agentResponse': agentResponse,
      if (reviewUrl != null) 'reviewUrl': reviewUrl,
      'logs': logs,
      'clientContext': clientContext,
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
    };
  }

  AntigravityBridgeTask copyWith({
    String? projectId,
    String? projectPath,
    String? actionType,
    String? prompt,
    String? imageUrl,
    String? priority,
    AntigravityTaskStatus? status,
    String? agentResponse,
    String? reviewUrl,
    List<String>? logs,
    Map<String, dynamic>? clientContext,
    DateTime? updatedAt,
  }) {
    return AntigravityBridgeTask(
      id: id,
      projectId: projectId ?? this.projectId,
      projectPath: projectPath ?? this.projectPath,
      actionType: actionType ?? this.actionType,
      prompt: prompt ?? this.prompt,
      imageUrl: imageUrl ?? this.imageUrl,
      priority: priority ?? this.priority,
      status: status ?? this.status,
      agentResponse: agentResponse ?? this.agentResponse,
      reviewUrl: reviewUrl ?? this.reviewUrl,
      logs: logs ?? this.logs,
      clientContext: clientContext ?? this.clientContext,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

class AntigravityBridgeService {
  AntigravityBridgeService._();
  static final AntigravityBridgeService instance = AntigravityBridgeService._();

  static const String collectionName = 'antigravity_bridge_tasks';

  CollectionReference<Map<String, dynamic>> get _collection =>
      FirebaseFirestore.instance.collection(collectionName);

  /// Known cross-project registry
  static const Map<String, String> registeredProjects = {
    'allin1': r'C:\Projects\Allin1',
    'mbook': r'C:\Projects\Hussain Project',
    'mbook_api': r'C:\Projects\Hussain Project\mbook_api',
    'vendor_assistant': r'C:\Projects\Vendor-Assistant',
    'mobile_cctv': r'C:\Projects\Mobile Cctv',
    'dadcare_cctv': r'C:\Projects\dadcare-cctv-server',
    'subagent_system': r'C:\Projects\subagent-system',
    'kathai_studio': r'C:\Projects\kathai_studio',
  };

  /// Projects with a published GitHub base that can run without this laptop.
  /// The remaining local projects stay available through the laptop bridge.
  static const Map<String, String> publishedProjectBranches = {
    'allin1': 'main',
    'vendor_assistant': 'main',
    'mobile_cctv': 'master',
    'dadcare_cctv': 'master',
  };

  static bool isCloudReady(String projectId) =>
      publishedProjectBranches.containsKey(projectId);

  String _activeProjectId = 'allin1';
  String get activeProjectId => _activeProjectId;
  String get activeProjectPath =>
      registeredProjects[_activeProjectId] ?? r'C:\Projects\Allin1';

  void setActiveProject(String projectId) {
    if (registeredProjects.containsKey(projectId)) {
      _activeProjectId = projectId;
    }
  }

  /// Submits a new prompt / task directly to the IDE queue
  Future<AntigravityBridgeTask> submitTask({
    required String prompt,
    String? projectId,
    String? projectPath,
    String? actionType,
    String? imageUrl,
    String priority = 'normal',
    Map<String, dynamic>? clientContext,
  }) async {
    final now = DateTime.now();
    final targetProj = projectId ?? _activeProjectId;
    final registeredPath = registeredProjects[targetProj];
    if (registeredPath == null ||
        (projectPath != null && projectPath != registeredPath)) {
      throw ArgumentError.value(targetProj, 'projectId', 'Unknown project or path');
    }
    if (prompt.trim().isEmpty) {
      throw ArgumentError.value(prompt, 'prompt', 'Task prompt is required');
    }
    final targetPath = registeredPath;
    final targetAction = actionType ?? 'code_edit';

    final data = {
      'projectId': targetProj,
      'projectPath': targetPath,
      'actionType': targetAction,
      'prompt': prompt.trim(),
      if (imageUrl != null && imageUrl.isNotEmpty) 'imageUrl': imageUrl,
      'priority': priority,
      'status': 'pending',
      'agentResponse': null,
      'logs': [
        'Task received for [$targetProj] from Admin Mobile PWA at ${now.toIso8601String()}',
      ],
      'clientContext': clientContext ?? {
        'platform': kIsWeb ? 'Web PWA' : 'Native',
        'submittedAt': now.toIso8601String(),
        'targetProject': targetProj,
      },
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };

    final docRef = await _collection.add(data);
    return AntigravityBridgeTask(
      id: docRef.id,
      projectId: targetProj,
      projectPath: targetPath,
      actionType: targetAction,
      prompt: prompt.trim(),
      createdAt: now,
      updatedAt: now,
      imageUrl: imageUrl,
      priority: priority,
      logs: ['Task received for [$targetProj] from Admin Mobile PWA'],
      clientContext: clientContext ?? {},
    );
  }

  /// Uploads screenshot/image bytes to Cloudinary under antigravity_bridge folder
  Future<String?> uploadScreenshot(Uint8List bytes, {String? filename}) async {
    try {
      final name = filename ?? 'bridge_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final result = await CloudinaryUploadService().uploadImageBytes(
        bytes,
        folder: 'antigravity_bridge',
        fileName: name,
      );
      return result;
    } catch (e) {
      debugPrint('[AntigravityBridge] uploadScreenshot error: $e');
      return null;
    }
  }

  /// Keep every plan awaiting approval visible even when it is older than
  /// the recent-task window. Other history stays capped to limit reads.
  Stream<List<AntigravityBridgeTask>> streamTasks({
    int limit = 30,
    String? projectId,
  }) {
    Query<Map<String, dynamic>> query =
        _collection.orderBy('createdAt', descending: true);
    Query<Map<String, dynamic>> approvals =
        _collection.where('status', isEqualTo: 'awaiting_approval');
    if (projectId != null && projectId.isNotEmpty) {
      query = query.where('projectId', isEqualTo: projectId);
      approvals = approvals.where('projectId', isEqualTo: projectId);
    }
    late StreamSubscription<QuerySnapshot<Map<String, dynamic>>> recentSub;
    late StreamSubscription<QuerySnapshot<Map<String, dynamic>>> approvalSub;
    List<AntigravityBridgeTask>? recentTasks;
    List<AntigravityBridgeTask>? approvalTasks;
    final controller = StreamController<List<AntigravityBridgeTask>>();
    void emit() {
      if (recentTasks == null || approvalTasks == null) return;
      final byId = <String, AntigravityBridgeTask>{
        for (final task in recentTasks!) task.id: task,
        for (final task in approvalTasks!) task.id: task,
      };
      final merged = byId.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      controller.add(merged);
    }
    controller.onListen = () {
      recentSub = query.limit(limit).snapshots().listen((snap) {
        recentTasks = snap.docs.map(AntigravityBridgeTask.fromFirestore).toList();
        emit();
      }, onError: controller.addError,);
      approvalSub = approvals.snapshots().listen((snap) {
        approvalTasks = snap.docs.map(AntigravityBridgeTask.fromFirestore).toList();
        emit();
      }, onError: controller.addError,);
    };
    controller.onCancel = () async {
      await recentSub.cancel();
      await approvalSub.cancel();
      await controller.close();
    };
    return controller.stream;
  }

  /// Stream of a single task
  Stream<AntigravityBridgeTask?> streamTask(String taskId) {
    return _collection.doc(taskId).snapshots().map((doc) {
      if (!doc.exists) return null;
      return AntigravityBridgeTask.fromFirestore(doc);
    });
  }

  /// Admin approval is required before the laptop worker may edit code.
  Future<void> approvePlan(String taskId) async {
    await FirebaseFirestore.instance.runTransaction((transaction) async {
      final ref = _collection.doc(taskId);
      final snapshot = await transaction.get(ref);
      if (!snapshot.exists ||
          snapshot.data()?['status'] != 'awaiting_approval') {
        throw StateError('This task has no plan awaiting approval.');
      }
      transaction.update(ref, {
        'status': 'approved',
        'approvedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  /// Updates task status from IDE or admin
  Future<void> updateTaskStatus({
    required String taskId,
    required AntigravityTaskStatus status,
    String? agentResponse,
    String? appendLog,
  }) async {
    String statusStr;
    switch (status) {
      case AntigravityTaskStatus.inProgress:
        statusStr = 'in_progress';
        break;
      case AntigravityTaskStatus.awaitingApproval:
        statusStr = 'awaiting_approval';
        break;
      case AntigravityTaskStatus.approved:
        statusStr = 'approved';
        break;
      case AntigravityTaskStatus.reviewReady:
        statusStr = 'review_ready';
        break;
      case AntigravityTaskStatus.completed:
        statusStr = 'completed';
        break;
      case AntigravityTaskStatus.failed:
        statusStr = 'failed';
        break;
      case AntigravityTaskStatus.pending:
        statusStr = 'pending';
        break;
    }

    final updates = <String, dynamic>{
      'status': statusStr,
      'updatedAt': FieldValue.serverTimestamp(),
    };

    if (agentResponse != null) {
      updates['agentResponse'] = agentResponse;
    }

    if (appendLog != null && appendLog.isNotEmpty) {
      updates['logs'] = FieldValue.arrayUnion([appendLog]);
    }

    await _collection.doc(taskId).update(updates);
  }
}
