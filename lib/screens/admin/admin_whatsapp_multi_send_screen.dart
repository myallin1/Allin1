// lib/screens/admin/admin_whatsapp_multi_send_screen.dart
import 'dart:async';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/chitti/chitti_accessibility_bridge.dart';

/// Select contacts by name (e.g. 5 members) and send a WhatsApp message
/// one-by-one with live progress tracking.
class AdminWhatsappMultiSendScreen extends StatefulWidget {
  final String? initialMessage;

  const AdminWhatsappMultiSendScreen({super.key, this.initialMessage});

  @override
  State<AdminWhatsappMultiSendScreen> createState() =>
      _AdminWhatsappMultiSendScreenState();
}

class _AdminWhatsappMultiSendScreenState
    extends State<AdminWhatsappMultiSendScreen> {
  static const String _historyBoxName = 'whatsapp_multi_send_history';
  final TextEditingController _msgCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();

  List<Contact> _allContacts = const [];
  final List<Contact> _selected = [];
  final Map<String, String> _statuses =
      {}; // pending, opened, confirmed, skipped, failed
  String _activeCampaignId = 'camp_${DateTime.now().microsecondsSinceEpoch}';
  Box<dynamic>? _historyBox;
  bool _loading = true;
  bool _autoSending = false;
  bool _stopAutoSend = false;
  int _minDelaySec = 10;
  int _maxDelaySec = 30;
  String? _attachedMediaPath;
  String? _attachedMediaName;
  String _search = '';
  int _currentIndex = 0;
  Map<String, List<Map<String, dynamic>>> _savedLabels = {};

  @override
  void initState() {
    super.initState();
    if (widget.initialMessage != null) {
      _msgCtrl.text = widget.initialMessage!;
    }
    _msgCtrl.addListener(_onMessageChanged);
    _initHistoryBox();
    _loadContacts();
  }

  Future<void> _initHistoryBox() async {
    try {
      _historyBox = await Hive.openBox<dynamic>(_historyBoxName);
      final savedMin = _historyBox?.get('minDelaySec');
      final savedMax = _historyBox?.get('maxDelaySec');
      if (savedMin is int && savedMax is int && mounted) {
        setState(() {
          _minDelaySec = savedMin;
          _maxDelaySec = savedMax;
        });
      }
      final rawLabels = _historyBox?.get('contactLabels');
      if (rawLabels is Map && mounted) {
        setState(() {
          _savedLabels = rawLabels.map(
            (key, value) => MapEntry(
              key.toString(),
                  (value is List<dynamic> ? value : const <dynamic>[])
                  .whereType<Map<dynamic, dynamic>>()
                  .map((item) => <String, dynamic>{
                        'id': item['id']?.toString() ?? '',
                        'displayName': item['displayName']?.toString() ?? '',
                        'phone': item['phone']?.toString() ?? '',
                      },)
                  .toList(),
            ),
          );
        });
      }
    } catch (_) {}
  }

  Future<void> _saveCurrentCampaignToHistory() async {
    if (_selected.isEmpty || _statuses.isEmpty) return;
    try {
      _historyBox ??= await Hive.openBox<dynamic>(_historyBoxName);
      final existing =
          (_historyBox?.get('campaigns') as List?)?.toList() ?? <dynamic>[];
      final entry = <String, dynamic>{
        'campaignId': _activeCampaignId,
        'message': _msgCtrl.text.trim(),
        'createdAt': DateTime.now().toIso8601String(),
        'recipients': _selected
            .map(
              (c) => <String, dynamic>{
                'name': c.displayName,
                'phone': _cleanPhone(c),
                'status': _statuses[c.id] ?? 'pending',
              },
            )
            .toList(),
      };
      final idx = existing.indexWhere(
        (e) => e is Map && e['campaignId'] == _activeCampaignId,
      );
      if (idx >= 0) {
        existing[idx] = entry;
      } else {
        existing.insert(0, entry);
      }
      if (existing.length > 50) {
        existing.removeRange(50, existing.length);
      }
      await _historyBox?.put('campaigns', existing);
    } catch (_) {}
  }

  void _showHistorySheet() {
    final raw = (_historyBox?.get('campaigns') as List?) ?? const [];
    final campaigns = raw.whereType<Map<dynamic, dynamic>>().toList();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.65,
        minChildSize: 0.4,
        maxChildSize: 0.9,
        expand: false,
        builder: (ctx, scrollCtrl) => Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'WhatsApp Campaign History',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: campaigns.isEmpty
                    ? const Center(child: Text('No saved campaigns yet'))
                    : ListView.builder(
                        controller: scrollCtrl,
                        itemCount: campaigns.length,
                        itemBuilder: (_, i) {
                          final c = campaigns[i];
                          final msg = (c['message'] ?? '').toString();
                          final dt = DateTime.tryParse(
                            (c['createdAt'] ?? '').toString(),
                          );
                          final recs = (c['recipients'] as List?) ?? const [];
                          final opened = recs
                              .where(
                                (r) =>
                                    r is Map &&
                                    (r['status'] == 'opened' ||
                                        r['status'] == 'confirmed'),
                              )
                              .length;
                          return Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              title: Text(
                                msg.isEmpty ? '(No message)' : msg,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                '${recs.length} recipients • $opened opened/confirmed'
                                '${dt != null ? ' • ${dt.day}/${dt.month} ${dt.hour}:${dt.minute.toString().padLeft(2, '0')}' : ''}',
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _onMessageChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _msgCtrl.removeListener(_onMessageChanged);
    _msgCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadContacts() async {
    // Render the last known list immediately. The device contact provider is
    // slow on some phones, so it is refreshed in the background below.
    await _initHistoryBox();
    final cached = _readCachedContacts();
    if (cached.isNotEmpty && mounted) {
      setState(() {
        _allContacts = cached;
        _loading = false;
      });
    }
    try {
      final granted = await FlutterContacts.requestPermission(readonly: true);
      if (!granted) {
        if (mounted && cached.isEmpty) setState(() => _loading = false);
        return;
      }
      final list = await FlutterContacts.getContacts(withProperties: true);
      final withPhones = list.where((c) => c.phones.isNotEmpty).toList();
      await _writeCachedContacts(withPhones);
      if (mounted) {
        setState(() {
          _allContacts = withPhones;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted && cached.isEmpty) setState(() => _loading = false);
    }
  }

  List<Contact> _readCachedContacts() {
    final raw = _historyBox?.get('contacts');
    if (raw is! List) return const [];
    try {
      return raw
          .whereType<Map<String, dynamic>>()
          .map(
            (item) => Contact(
              id: item['id']?.toString() ?? '',
              displayName: item['displayName']?.toString() ?? '',
              phones: (item['phones'] as List? ?? const [])
                  .map((phone) => Phone(phone.toString()))
                  .toList(),
            ),
          )
          .where((contact) => contact.phones.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  Future<void> _writeCachedContacts(List<Contact> contacts) async {
    try {
      _historyBox ??= await Hive.openBox<dynamic>(_historyBoxName);
      await _historyBox?.put(
        'contacts',
        contacts
            .map(
              (contact) => <String, dynamic>{
                'id': contact.id,
                'displayName': contact.displayName,
                'phones': contact.phones.map((phone) => phone.number).toList(),
              },
            )
            .toList(),
      );
    } catch (_) {}
  }

  String _cleanPhone(Contact c) {
    if (c.phones.isEmpty) return '';
    var digits = c.phones.first.number.replaceAll(RegExp('[^0-9]'), '');
    if (digits.length == 10) digits = '91$digits';
    return digits;
  }

  bool get _hasSendPayload =>
      _msgCtrl.text.trim().isNotEmpty || _attachedMediaPath != null;

  void _showSendValidation() {
    if (_selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select at least one contact first.')),
      );
    } else if (!_hasSendPayload) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Type a message or attach an image/video.'),
        ),
      );
    }
  }

  Future<bool> _shareMediaToContact(
    Contact contact,
    String caption,
    ChittiAccessibilityBridge bridge,
  ) async {
    final phone = _cleanPhone(contact);
    final path = _attachedMediaPath;
    if (phone.isEmpty || path == null) return false;
    final nativeShared = await bridge.shareWhatsAppImage(
      phone: phone,
      caption: caption,
      imagePath: path,
    );
    if (nativeShared) return true;
    try {
      final result = await SharePlus.instance.share(
        ShareParams(files: [XFile(path)], text: caption),
      );
      return result.status == ShareResultStatus.success;
    } catch (_) {
      return false;
    }
  }

  Future<void> _autoSendAll() async {
    final msg = _msgCtrl.text.trim();
    if (!_hasSendPayload || _selected.isEmpty || _autoSending) {
      _showSendValidation();
      return;
    }

    // Bulk outbound messaging is consequential even when the user has
    // already chosen the contacts. Show the exact recipient count and a
    // preview before the loop can open WhatsApp or tap Send. This is the one
    // approval gate for the whole campaign; the existing per-contact delay,
    // stop button, status tracking, and history remain unchanged.
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm WhatsApp auto-send'),
        content: Text(
          'Send this message to ${_selected.length} selected '
          '${_selected.length == 1 ? 'contact' : 'contacts'}?\n\n'
          '${msg.length > 240 ? '${msg.substring(0, 240)}…' : msg}\n\n'
          'The app will send one-by-one using your configured delay. '
          'You can stop the campaign at any time.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirm & Start'),
          ),
        ],
      ),
    );
    if (!mounted || approved != true) return;

    final bridge = ChittiAccessibilityBridge.instance;
    final requiresAccessibility = _attachedMediaPath == null;
    final enabled =
        !requiresAccessibility || await bridge.isPermissionGranted();
    if (!enabled) {
      if (!mounted) return;
      final open = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Enable Accessibility'),
          content: const Text(
            'Enable Allin1 Accessibility Service to auto-tap Send in WhatsApp one-by-one.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Open Settings'),
            ),
          ],
        ),
      );
      if (open ?? false) {
        await bridge.openSettings();
      }
      return;
    }

    setState(() {
      _autoSending = true;
      _stopAutoSend = false;
    });
    final rng = Random();

    for (var i = 0; i < _selected.length; i++) {
      if (_stopAutoSend || !mounted) break;
      final c = _selected[i];
      final st = _statuses[c.id] ?? 'pending';
      if (st == 'confirmed' || st == 'opened') continue;

      setState(() => _currentIndex = i);
      final phone = _cleanPhone(c);
      if (phone.isEmpty) {
        setState(() => _statuses[c.id] = 'failed');
        await _saveCurrentCampaignToHistory();
        continue;
      }

      if (_attachedMediaPath != null) {
        try {
          final shared = await _shareMediaToContact(c, msg, bridge);
          if (mounted) {
            setState(() {
              _statuses[c.id] = shared ? 'opened' : 'failed';
            });
            await _saveCurrentCampaignToHistory();
          }
          if (shared) {
            await Future<void>.delayed(const Duration(milliseconds: 1800));
            if (await bridge.isWhatsAppActive()) {
              final tapped = await bridge.clickElement('Send') ||
                  await bridge.clickElement('SEND') ||
                  await bridge.clickElement('Send message');
              if (mounted && tapped) {
                setState(() => _statuses[c.id] = 'confirmed');
                await _saveCurrentCampaignToHistory();
              }
            }
          }
        } catch (_) {
          if (mounted) setState(() => _statuses[c.id] = 'failed');
          await _saveCurrentCampaignToHistory();
        }
      } else {
        final uri = Uri.parse(
          'https://wa.me/$phone?text=${Uri.encodeComponent(msg)}',
        );
        if (!await canLaunchUrl(uri)) {
          if (mounted) setState(() => _statuses[c.id] = 'failed');
          await _saveCurrentCampaignToHistory();
          continue;
        }
        try {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        } catch (_) {
          if (mounted) setState(() => _statuses[c.id] = 'failed');
          await _saveCurrentCampaignToHistory();
          continue;
        }
        // WhatsApp can take longer on the first launch, and the accessibility
        // tree may expose the button only after the chat is fully rendered.
        await Future<void>.delayed(const Duration(milliseconds: 1800));
        var tapped = false;
        for (var attempt = 0; attempt < 4 && !tapped; attempt++) {
          if (await bridge.isWhatsAppActive()) {
            // The label is localized on some devices. Keep the English path
            // first, then try common accessibility labels used by WhatsApp.
            for (final label in const ['Send', 'SEND', 'Send message']) {
              tapped = await bridge.clickElement(label);
              if (tapped) break;
            }
          }
          if (!tapped && attempt < 3) {
            await Future<void>.delayed(const Duration(milliseconds: 900));
          }
        }
        if (mounted) {
          setState(() {
            _statuses[c.id] = tapped ? 'confirmed' : 'opened';
          });
          await _saveCurrentCampaignToHistory();
        }
      }

      if (i < _selected.length - 1 && !_stopAutoSend) {
        final span = (_maxDelaySec - _minDelaySec).clamp(0, 120);
        final delaySec = _minDelaySec + (span > 0 ? rng.nextInt(span + 1) : 0);
        await Future<void>.delayed(Duration(seconds: delaySec));
      }
    }

    if (mounted) {
      setState(() {
        _autoSending = false;
        _stopAutoSend = false;
      });
    }
  }

  Future<void> _sendToContact(Contact c) async {
    final phone = _cleanPhone(c);
    final msg = _msgCtrl.text.trim();
    if (phone.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No phone number found for ${c.displayName}.')),
      );
      return;
    }
    if (!_hasSendPayload) {
      _showSendValidation();
      return;
    }

    if (_attachedMediaPath != null) {
      try {
        final shared = await _shareMediaToContact(
          c,
          msg,
          ChittiAccessibilityBridge.instance,
        );
        if (mounted) {
          setState(() {
            _statuses[c.id] = shared ? 'opened' : 'failed';
          });
          await _saveCurrentCampaignToHistory();
        }
      } catch (_) {
        if (mounted) setState(() => _statuses[c.id] = 'failed');
        await _saveCurrentCampaignToHistory();
      }
      return;
    }

    final uri = Uri.parse(
      'https://wa.me/$phone?text=${Uri.encodeComponent(msg)}',
    );
    if (await canLaunchUrl(uri)) {
      try {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {
        if (mounted) setState(() => _statuses[c.id] = 'failed');
        await _saveCurrentCampaignToHistory();
        return;
      }
      if (mounted) {
        setState(() {
          _statuses[c.id] = 'opened';
          if (_currentIndex < _selected.length - 1) {
            _currentIndex++;
          }
        });
        await _saveCurrentCampaignToHistory();
      }
    } else if (mounted) {
      setState(() => _statuses[c.id] = 'failed');
      await _saveCurrentCampaignToHistory();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open WhatsApp for ${c.displayName}')),
      );
    }
  }

  void _confirmOpened(Contact contact) {
    setState(() {
      _statuses[contact.id] = 'confirmed';
      final next = _selected.indexWhere(
        (c) => (_statuses[c.id] ?? 'pending') == 'pending',
      );
      if (next >= 0) _currentIndex = next;
    });
    _saveCurrentCampaignToHistory();
  }

  bool get _allOpened =>
      _selected.isNotEmpty &&
      _selected.every((c) {
        final status = _statuses[c.id] ?? 'pending';
        return status == 'opened' || status == 'confirmed';
      });

  void _showSelectedList() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.72,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Selected List (${_selected.length})',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        setState(() {
                          _selected.clear();
                          _statuses.clear();
                          _currentIndex = 0;
                        });
                        Navigator.pop(ctx);
                      },
                      child: const Text('Clear all'),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.separated(
                  itemCount: _selected.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final contact = _selected[i];
                    final status = _statuses[contact.id] ?? 'pending';
                    return ListTile(
                      leading: CircleAvatar(
                        child: Text(
                          contact.displayName.isEmpty
                              ? '?'
                              : contact.displayName[0].toUpperCase(),
                        ),
                      ),
                      title: Text(contact.displayName),
                      subtitle: Text('${_cleanPhone(contact)} • $status'),
                      onTap: status == 'opened'
                          ? () => _confirmOpened(contact)
                          : null,
                      trailing: IconButton(
                        tooltip: 'Remove from selected list',
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: () {
                          setState(() {
                            _selected.removeAt(i);
                            _statuses.remove(contact.id);
                            if (_currentIndex >= _selected.length &&
                                _selected.isNotEmpty) {
                              _currentIndex = _selected.length - 1;
                            }
                          });
                          if (_selected.isEmpty) Navigator.pop(ctx);
                        },
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _saveSelectedLabel() async {
    if (_selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select contacts before saving a label.')),
      );
      return;
    }
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final controller = TextEditingController();
        return AlertDialog(
          title: const Text('Save contact label'),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(hintText: 'e.g. VIP customers'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text.trim()),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
    if (!mounted || name == null || name.isEmpty) return;
    final entries = _selected
        .map((c) => <String, dynamic>{
              'id': c.id,
              'displayName': c.displayName,
              'phone': _cleanPhone(c),
            },)
        .toList();
    _savedLabels[name] = entries;
    _historyBox ??= await Hive.openBox<dynamic>(_historyBoxName);
    await _historyBox?.put('contactLabels', _savedLabels);
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Saved "$name" (${entries.length} contacts).')),
      );
    }
  }

  Contact? _contactFromLabel(Map<String, dynamic> item) {
    final id = item['id']?.toString() ?? '';
    for (final contact in _allContacts) {
      if (contact.id == id) return contact;
    }
    final phone = item['phone']?.toString() ?? '';
    for (final contact in _allContacts) {
      if (_cleanPhone(contact) == phone) return contact;
    }
    return null;
  }

  void _showSavedLabels() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: _savedLabels.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Text('No saved labels yet.'),
              )
            : ListView(
                shrinkWrap: true,
                children: _savedLabels.entries.map((entry) {
                  return ListTile(
                    leading: const Icon(Icons.label_outline),
                    title: Text(entry.key),
                    subtitle: Text('${entry.value.length} contacts'),
                    trailing: const Icon(Icons.download),
                    onTap: () {
                      final loaded = entry.value
                          .map(_contactFromLabel)
                          .whereType<Contact>()
                          .toList();
                      setState(() {
                        _selected
                          ..clear()
                          ..addAll(loaded);
                        _statuses.clear();
                        _currentIndex = 0;
                      });
                      Navigator.pop(ctx);
                    },
                  );
                }).toList(),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _allContacts.where((c) {
      if (_search.isEmpty) return true;
      final q = _search.toLowerCase();
      final name = c.displayName.toLowerCase();
      final phone = c.phones.isNotEmpty ? c.phones.first.number : '';
      return name.contains(q) || phone.contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('WhatsApp Multi-Send (One-by-One)'),
        actions: [
          IconButton(
            tooltip: 'Campaign History',
            icon: const Icon(Icons.history),
            onPressed: _showHistorySheet,
          ),
          if (_statuses.isNotEmpty)
            IconButton(
              tooltip: 'Save & Reset Campaign',
              icon: const Icon(Icons.refresh),
              onPressed: () async {
                await _saveCurrentCampaignToHistory();
                if (!mounted) return;
                setState(() {
                  _statuses.clear();
                  _currentIndex = 0;
                  _activeCampaignId =
                      'camp_${DateTime.now().microsecondsSinceEpoch}';
                });
              },
            ),
          IconButton(
            tooltip: 'Auto-Send to selected contacts',
            icon: const Icon(Icons.bolt_rounded),
            onPressed: _autoSending
                ? () => setState(() => _stopAutoSend = true)
                : _autoSendAll,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _msgCtrl,
              minLines: 1,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: 'Message to send',
                hintText: 'Type your WhatsApp message...',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.timer, size: 16),
                  label: Text('Delay: ${_minDelaySec}s–${_maxDelaySec}s'),
                  onPressed: () {
                    setState(() {
                      if (_minDelaySec == 10) {
                        _minDelaySec = 15;
                        _maxDelaySec = 45;
                      } else if (_minDelaySec == 15) {
                        _minDelaySec = 5;
                        _maxDelaySec = 15;
                      } else {
                        _minDelaySec = 10;
                        _maxDelaySec = 30;
                      }
                    });
                    _historyBox?.put('minDelaySec', _minDelaySec);
                    _historyBox?.put('maxDelaySec', _maxDelaySec);
                  },
                ),
                ActionChip(
                  avatar: const Icon(Icons.label_outline, size: 16),
                  label: const Text('Saved Labels'),
                  onPressed: _showSavedLabels,
                ),
                ActionChip(
                  avatar: const Icon(Icons.bookmark_add_outlined, size: 16),
                  label: const Text('Save Selected as Label'),
                  onPressed: _saveSelectedLabel,
                ),
                ActionChip(
                  avatar: Icon(
                    _attachedMediaPath != null
                        ? Icons.check_circle
                        : Icons.attach_file,
                    size: 16,
                  ),
                  label: Text(
                    _attachedMediaName ?? 'Attach Image/Video',
                    overflow: TextOverflow.ellipsis,
                  ),
                  onPressed: () async {
                    if (_attachedMediaPath != null) {
                      setState(() {
                        _attachedMediaPath = null;
                        _attachedMediaName = null;
                      });
                      return;
                    }
                    FocusScope.of(context).unfocus();
                    final res = await FilePicker.platform.pickFiles(
                      type: FileType.media,
                    );
                    if (res != null && res.files.single.path != null) {
                      setState(() {
                        _attachedMediaPath = res.files.single.path;
                        _attachedMediaName = res.files.single.name;
                      });
                    }
                  },
                ),
              ],
            ),
          ),
          if (_selected.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _showSelectedList,
                      icon: const Icon(Icons.groups_rounded),
                      label: Text('Selected List (${_selected.length})'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: _autoSending ? null : _autoSendAll,
                    icon: const Icon(Icons.bolt_rounded, size: 18),
                    label: const Text('Auto-Send'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _autoSending ||
                              !_hasSendPayload ||
                              _allOpened ||
                              (_statuses[_selected[_currentIndex].id] ==
                                      'opened' ||
                                  _statuses[_selected[_currentIndex].id] ==
                                      'confirmed')
                          ? null
                          : () => _sendToContact(_selected[_currentIndex]),
                      icon: const Icon(Icons.send),
                      label: Text(
                        _allOpened
                            ? 'All ${_selected.length} Done'
                            : 'Open ${_currentIndex + 1}/${_selected.length}: ${_selected[_currentIndex].displayName}',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: _autoSending
                        ? () => setState(() => _stopAutoSend = true)
                        : _autoSendAll,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _autoSending ? Colors.red : Colors.green,
                      foregroundColor: Colors.white,
                    ),
                    icon: Icon(_autoSending ? Icons.stop : Icons.bolt),
                    label: Text(_autoSending ? 'Stop' : 'Auto-Send'),
                  ),
                ],
              ),
            ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _search = v.trim()),
              decoration: InputDecoration(
                hintText: 'Search contact name or number...',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : filtered.isEmpty
                    ? const Center(child: Text('No contacts found'))
                    : ListView.builder(
                        itemCount: filtered.length,
                        itemBuilder: (_, i) {
                          final c = filtered[i];
                          final isSelected = _selected.any((s) => s.id == c.id);
                          final phone =
                              c.phones.isNotEmpty ? c.phones.first.number : '';
                          return CheckboxListTile(
                            value: isSelected,
                            title: Text(c.displayName),
                            subtitle: Text(phone),
                            onChanged: (val) {
                              setState(() {
                                if (val ?? false) {
                                  if (!_selected.any((s) => s.id == c.id)) {
                                    _selected.add(c);
                                  }
                                } else {
                                  _selected.removeWhere((s) => s.id == c.id);
                                }
                              });
                            },
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
