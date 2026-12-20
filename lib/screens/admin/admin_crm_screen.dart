// lib/screens/admin/admin_crm_screen.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Customer CRM & Follow-ups for NJ Tech / Allin1 Admin.
///
/// Tracks Mobile Service, New Mobile, Second-Hand Mobile, and Accessories
/// inquiries/orders from Active Follow-up through Completed history, with
/// customer profiles (grouped by normalized phone), duplicate detection,
/// next follow-up reminders, assigned staff, and timestamped audit notes.
class AdminCrmScreen extends StatefulWidget {
  const AdminCrmScreen({super.key});

  @override
  State<AdminCrmScreen> createState() => _AdminCrmScreenState();
}

class _AdminCrmScreenState extends State<AdminCrmScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  String _selectedCategory = 'All';
  int _pageLimit = 100;

  static const List<String> _categories = [
    'All',
    'Mobile Service',
    'New Mobile',
    'Second-Hand Mobile',
    'Accessories',
  ];

  CollectionReference<Map<String, dynamic>> get _crmRef =>
      FirebaseFirestore.instance.collection('admin_crm_tasks');

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  String _normalizePhone(String raw) {
    final digits = raw.replaceAll(RegExp('[^0-9]'), '');
    if (digits.length > 10) {
      return digits.substring(digits.length - 10);
    }
    return digits;
  }

  String _currentStaffLabel() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return 'Admin';
    if (user.displayName != null && user.displayName!.trim().isNotEmpty) {
      return user.displayName!.trim();
    }
    if (user.email != null && user.email!.trim().isNotEmpty) {
      return user.email!.split('@').first;
    }
    return 'Admin';
  }

  Future<void> _launchCall(String phone) async {
    final clean = phone.replaceAll(RegExp('[^0-9+]'), '');
    if (clean.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: clean);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open dialer for $clean')),
      );
    }
  }

  Future<void> _launchWhatsApp(String phone, String customerName) async {
    var clean = phone.replaceAll(RegExp('[^0-9]'), '');
    if (clean.isEmpty) return;
    if (clean.length == 10) clean = '91$clean';
    final msg = Uri.encodeComponent(
      'Hello $customerName, this is NJ Tech / Allin1 regarding your request.',
    );
    final uri = Uri.parse('https://wa.me/$clean?text=$msg');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open WhatsApp for $clean')),
      );
    }
  }

  String _formatDate(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$d/$m/${dt.year} $h:$min';
  }

  String _formatShortDate(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    return '$d/$m/${dt.year}';
  }

  Future<void> _showAddTaskSheet({
    String? prefillName,
    String? prefillPhone,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> allDocs = const [],
  }) async {
    final nameCtrl = TextEditingController(text: prefillName ?? '');
    final phoneCtrl = TextEditingController(text: prefillPhone ?? '');
    final detailsCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    final staffCtrl = TextEditingController(text: _currentStaffLabel());
    String category = 'Mobile Service';
    DateTime? nextFollowUpAt;
    bool saving = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final normPhone = _normalizePhone(phoneCtrl.text);
            final existingMatches = normPhone.length >= 6
                ? allDocs.where((d) {
                    final p = _normalizePhone(
                      (d.data()['phone'] ?? '').toString(),
                    );
                    return p == normPhone;
                  }).toList()
                : <QueryDocumentSnapshot<Map<String, dynamic>>>[];

            return Padding(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: 16,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'New Customer Task / Follow-up',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: phoneCtrl,
                      keyboardType: TextInputType.phone,
                      onChanged: (_) => setSheetState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Phone Number *',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    if (existingMatches.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.amber.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.person_search,
                              size: 16,
                              color: Colors.amber,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Existing customer: ${existingMatches.first.data()['customerName'] ?? ''} (${existingMatches.length} previous task${existingMatches.length == 1 ? '' : 's'})',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Customer Name *',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: category,
                      decoration: const InputDecoration(
                        labelText: 'Category',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: _categories
                          .where((c) => c != 'All')
                          .map(
                            (c) => DropdownMenuItem(value: c, child: Text(c)),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setSheetState(() => category = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: detailsCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Device / Requirement Details *',
                        hintText: 'e.g. iPhone 13 display change, 128GB...',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: staffCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Assigned Staff',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final picked = await showDatePicker(
                                context: ctx,
                                initialDate:
                                    nextFollowUpAt ??
                                    DateTime.now().add(const Duration(days: 1)),
                                firstDate: DateTime.now().subtract(
                                  const Duration(days: 1),
                                ),
                                lastDate: DateTime.now().add(
                                  const Duration(days: 365),
                                ),
                              );
                              if (picked != null) {
                                setSheetState(() => nextFollowUpAt = picked);
                              }
                            },
                            icon: const Icon(Icons.event, size: 16),
                            label: Text(
                              nextFollowUpAt == null
                                  ? 'Set Next Follow-up Date'
                                  : 'Follow-up: ${_formatShortDate(nextFollowUpAt!)}',
                            ),
                          ),
                        ),
                        if (nextFollowUpAt != null)
                          IconButton(
                            onPressed: () =>
                                setSheetState(() => nextFollowUpAt = null),
                            icon: const Icon(Icons.close, size: 18),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Initial Follow-up Note (optional)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: saving
                            ? null
                            : () async {
                                final name = nameCtrl.text.trim();
                                final phone = phoneCtrl.text.trim();
                                final details = detailsCtrl.text.trim();
                                if (name.isEmpty ||
                                    phone.isEmpty ||
                                    details.isEmpty) {
                                  return;
                                }
                                setSheetState(() => saving = true);
                                final initialNote = noteCtrl.text.trim();
                                final staff = staffCtrl.text.trim().isEmpty
                                    ? _currentStaffLabel()
                                    : staffCtrl.text.trim();
                                await _crmRef.add({
                                  'customerName': name,
                                  'phone': phone,
                                  'normalizedPhone': _normalizePhone(phone),
                                  'category': category,
                                  'details': details,
                                  'assignedTo': staff,
                                  'status': 'active',
                                  'nextFollowUpAt': nextFollowUpAt != null
                                      ? Timestamp.fromDate(nextFollowUpAt!)
                                      : null,
                                  'notes': initialNote.isNotEmpty
                                      ? <Map<String, dynamic>>[
                                          {
                                            'text': initialNote,
                                            'by': staff,
                                            'at': Timestamp.now(),
                                          },
                                        ]
                                      : <Map<String, dynamic>>[],
                                  'createdAt': FieldValue.serverTimestamp(),
                                  'updatedAt': FieldValue.serverTimestamp(),
                                });
                                if (ctx.mounted) Navigator.pop(ctx);
                              },
                        icon: const Icon(Icons.save),
                        label: Text(
                          saving
                              ? 'Saving...'
                              : existingMatches.isNotEmpty
                                  ? 'Create New Task Anyway'
                                  : 'Save CRM Task',
                        ),
                      ),
                    ),
                    if (existingMatches.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: saving
                              ? null
                              : () async {
                                  final noteText = noteCtrl.text.trim().isNotEmpty
                                      ? noteCtrl.text.trim()
                                      : detailsCtrl.text.trim();
                                  if (noteText.isEmpty) return;
                                  setSheetState(() => saving = true);
                                  final staff = staffCtrl.text.trim().isEmpty
                                      ? _currentStaffLabel()
                                      : staffCtrl.text.trim();
                                  await _crmRef
                                      .doc(existingMatches.first.id)
                                      .update({
                                        'notes': FieldValue.arrayUnion([
                                          {
                                            'text': noteText,
                                            'by': staff,
                                            'at': Timestamp.now(),
                                          },
                                        ]),
                                        if (nextFollowUpAt != null)
                                          'nextFollowUpAt': Timestamp.fromDate(
                                            nextFollowUpAt!,
                                          ),
                                        'updatedAt':
                                            FieldValue.serverTimestamp(),
                                      });
                                  if (ctx.mounted) Navigator.pop(ctx);
                                },
                          icon: const Icon(Icons.playlist_add),
                          label: const Text('Add Follow-up to Existing'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _addFollowUpNote(String docId) async {
    final noteCtrl = TextEditingController();
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Follow-up Note'),
        content: TextField(
          controller: noteCtrl,
          maxLines: 3,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Customer response, quote given, next step...',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, noteCtrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (res != null && res.isNotEmpty) {
      await _crmRef.doc(docId).update({
        'notes': FieldValue.arrayUnion([
          {
            'text': res,
            'by': _currentStaffLabel(),
            'at': Timestamp.now(),
          },
        ]),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
  }

  Future<void> _toggleStatus(String docId, String currentStatus) async {
    final next = currentStatus == 'completed' ? 'active' : 'completed';
    await _crmRef.doc(docId).update({
      'status': next,
      'updatedAt': FieldValue.serverTimestamp(),
      if (next == 'completed') 'completedAt': FieldValue.serverTimestamp(),
    });
  }

  void _showCustomerProfileSheet(
    String customerName,
    String phone,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> customerDocs,
  ) {
    final activeCount = customerDocs
        .where((d) => (d.data()['status'] ?? 'active') != 'completed')
        .length;
    final completedCount = customerDocs.length - activeCount;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.72,
          minChildSize: 0.45,
          maxChildSize: 0.92,
          expand: false,
          builder: (ctx, scrollCtrl) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const CircleAvatar(child: Icon(Icons.person)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              customerName,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '$phone • $activeCount active, $completedCount completed',
                              style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(ctx)
                                    .textTheme
                                    .bodySmall
                                    ?.color
                                    ?.withValues(alpha: 0.75),
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => _launchCall(phone),
                        icon: const Icon(Icons.call, color: Colors.green),
                      ),
                      IconButton(
                        onPressed: () => _launchWhatsApp(phone, customerName),
                        icon: const Icon(Icons.chat, color: Colors.teal),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _showAddTaskSheet(
                          prefillName: customerName,
                          prefillPhone: phone,
                          allDocs: customerDocs,
                        );
                      },
                      icon: const Icon(Icons.add),
                      label: const Text('New Task for This Customer'),
                    ),
                  ),
                  const Divider(height: 20),
                  const Text(
                    'Interaction & Service History',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView.builder(
                      controller: scrollCtrl,
                      itemCount: customerDocs.length,
                      itemBuilder: (_, i) => _buildTaskCard(customerDocs[i]),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildTaskCard(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data();
    final name = (d['customerName'] ?? 'Customer').toString();
    final phone = (d['phone'] ?? '').toString();
    final cat = (d['category'] ?? 'General').toString();
    final details = (d['details'] ?? '').toString();
    final status = (d['status'] ?? 'active').toString();
    final assignedTo = (d['assignedTo'] ?? '').toString();
    final rawNotes = (d['notes'] as List?) ?? const [];
    final isCompleted = status == 'completed';

    final nextFollowUpTs = d['nextFollowUpAt'] as Timestamp?;
    final nextFollowUp = nextFollowUpTs?.toDate();
    final now = DateTime.now();
    final isOverdue = !isCompleted &&
        nextFollowUp != null &&
        nextFollowUp.isBefore(DateTime(now.year, now.month, now.day));

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      Text(
                        phone,
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.color
                              ?.withValues(alpha: 0.75),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary.withValues(
                          alpha: 0.14,
                        ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    cat,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(details, style: const TextStyle(fontSize: 13)),
            if (assignedTo.isNotEmpty || nextFollowUp != null) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (assignedTo.isNotEmpty)
                    Text(
                      'Staff: $assignedTo',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  if (nextFollowUp != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: (isOverdue ? Colors.red : Colors.blue)
                            .withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${isOverdue ? 'OVERDUE ' : 'Follow-up: '}${_formatShortDate(nextFollowUp)}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: isOverdue ? Colors.red : Colors.blue,
                        ),
                      ),
                    ),
                ],
              ),
            ],
            if (rawNotes.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Theme.of(context).dividerColor.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: rawNotes.map((n) {
                    if (n is Map) {
                      final txt = (n['text'] ?? '').toString();
                      final by = (n['by'] ?? '').toString();
                      final atTs = n['at'] as Timestamp?;
                      final atStr =
                          atTs != null ? _formatDate(atTs.toDate()) : '';
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Text(
                          '• $txt${by.isNotEmpty || atStr.isNotEmpty ? ' ($by${by.isNotEmpty && atStr.isNotEmpty ? ', ' : ''}$atStr)' : ''}',
                          style: const TextStyle(fontSize: 12),
                        ),
                      );
                    }
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text('• $n', style: const TextStyle(fontSize: 12)),
                    );
                  }).toList(),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _launchCall(phone),
                  icon: const Icon(Icons.call, size: 15),
                  label: const Text('Call'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _launchWhatsApp(phone, name),
                  icon: const Icon(Icons.chat, size: 15),
                  label: const Text('WhatsApp'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _addFollowUpNote(doc.id),
                  icon: const Icon(Icons.note_add, size: 15),
                  label: const Text('Note'),
                ),
                ElevatedButton.icon(
                  onPressed: () => _toggleStatus(doc.id, status),
                  icon: Icon(
                    isCompleted ? Icons.refresh : Icons.check_circle,
                    size: 15,
                  ),
                  label: Text(isCompleted ? 'Reopen' : 'Complete'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCustomersList(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    final grouped = <String, List<QueryDocumentSnapshot<Map<String, dynamic>>>>{};
    for (final doc in docs) {
      final d = doc.data();
      final norm = _normalizePhone((d['phone'] ?? '').toString());
      final key = norm.isNotEmpty ? norm : doc.id;
      grouped.putIfAbsent(key, () => []).add(doc);
    }

    final entries = grouped.entries.where((e) {
      if (_searchQuery.isEmpty) return true;
      final q = _searchQuery.toLowerCase();
      return e.value.any((doc) {
        final d = doc.data();
        final name = (d['customerName'] ?? '').toString().toLowerCase();
        final phone = (d['phone'] ?? '').toString().toLowerCase();
        return name.contains(q) || phone.contains(q);
      });
    }).toList();

    if (entries.isEmpty) {
      return const Center(child: Text('No customer profiles found'));
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 80),
      itemCount: entries.length,
      itemBuilder: (_, i) {
        final list = entries[i].value;
        final latest = list.first.data();
        final name = (latest['customerName'] ?? 'Customer').toString();
        final phone = (latest['phone'] ?? '').toString();
        final activeCount = list
            .where((d) => (d.data()['status'] ?? 'active') != 'completed')
            .length;
        final completedCount = list.length - activeCount;

        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          child: ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person)),
            title: Text(
              name,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              '$phone • ${list.length} total ($activeCount active, $completedCount done)',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _showCustomerProfileSheet(name, phone, list),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _crmRef
          .orderBy('updatedAt', descending: true)
          .limit(_pageLimit)
          .snapshots(),
      builder: (context, snap) {
        final allDocs = snap.data?.docs ?? const [];

        return Scaffold(
          appBar: AppBar(
            title: const Text('Customer CRM & Follow-ups'),
            bottom: TabBar(
              controller: _tabController,
              tabs: const [
                Tab(text: 'Active Follow-ups'),
                Tab(text: 'Completed'),
                Tab(text: 'Customers'),
              ],
            ),
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _showAddTaskSheet(allDocs: allDocs),
            icon: const Icon(Icons.person_add),
            label: const Text('New Task'),
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _searchQuery = v.trim()),
                  decoration: InputDecoration(
                    hintText: 'Search customer name, phone, or device...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    isDense: true,
                  ),
                ),
              ),
              SizedBox(
                height: 40,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: _categories.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final cat = _categories[i];
                    final selected = _selectedCategory == cat;
                    return ChoiceChip(
                      label: Text(cat),
                      selected: selected,
                      onSelected: (_) =>
                          setState(() => _selectedCategory = cat),
                    );
                  },
                ),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: snap.connectionState == ConnectionState.waiting
                    ? const Center(child: CircularProgressIndicator())
                    : TabBarView(
                        controller: _tabController,
                        children: [
                          _buildTaskList(allDocs, completed: false),
                          _buildTaskList(allDocs, completed: true),
                          _buildCustomersList(allDocs),
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTaskList(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> allDocs, {
    required bool completed,
  }) {
    final filtered = allDocs.where((doc) {
      final d = doc.data();
      final isComp = (d['status'] ?? 'active') == 'completed';
      if (isComp != completed) return false;
      if (_selectedCategory != 'All' && d['category'] != _selectedCategory) {
        return false;
      }
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final name = (d['customerName'] ?? '').toString().toLowerCase();
        final phone = (d['phone'] ?? '').toString().toLowerCase();
        final details = (d['details'] ?? '').toString().toLowerCase();
        if (!name.contains(q) && !phone.contains(q) && !details.contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();

    if (filtered.isEmpty) {
      return Center(
        child: Text(
          completed
              ? 'No completed customer tasks yet'
              : 'No active follow-ups. Tap "New Task" to add one.',
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 80),
      itemCount: filtered.length + (allDocs.length >= _pageLimit ? 1 : 0),
      itemBuilder: (_, i) {
        if (i == filtered.length) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: OutlinedButton.icon(
              onPressed: () => setState(() => _pageLimit += 100),
              icon: const Icon(Icons.expand_more),
              label: Text('Load More (+100) — showing $_pageLimit'),
            ),
          );
        }
        return _buildTaskCard(filtered[i]);
      },
    );
  }
}
