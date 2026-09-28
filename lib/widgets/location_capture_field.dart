// ================================================================
// LocationCaptureField — reusable "Use my location" / "Select on map"
// address capture widget.
//
// FIX (per Nizam's request): custom_food_order_screen.dart already had
// this exact pattern (Use My Location + Select On Map buttons feeding
// an address text field + lat/lng), but it was hand-written inline
// there and nowhere else — every OTHER order form (electronics service
// enquiry, custom_order, grocery_order, catalog_food_order checkout)
// collected zero location data at all, meaning heroes assigned to
// those tasks had no coordinates to navigate to. Rather than copy-paste
// the same ~60 lines into 4 more screens, it's extracted here once so
// every order form can capture a real, navigable pickup/delivery point
// the same way.
// ================================================================
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../screens/location_picker_screen.dart';
import '../services/location_service.dart';
import '../services/map_service.dart';
import '../services/saved_addresses_service.dart';

class LocationCaptureField extends StatefulWidget {
  final TextEditingController addressController;
  final String pickerTitle;
  final void Function(double lat, double lng) onLocationPicked;
  final Color accentColor;

  const LocationCaptureField({
    required this.addressController, required this.onLocationPicked, super.key,
    this.pickerTitle = 'Select location',
    this.accentColor = const Color(0xFFFF4FA3),
  });

  @override
  State<LocationCaptureField> createState() => _LocationCaptureFieldState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DiagnosticsProperty<TextEditingController>('addressController', addressController));
    properties.add(StringProperty('pickerTitle', pickerTitle));
    properties.add(ObjectFlagProperty<void Function(double lat, double lng)>.has('onLocationPicked', onLocationPicked));
    properties.add(ColorProperty('accentColor', accentColor));
  }
}

class _LocationCaptureFieldState extends State<LocationCaptureField> {
  bool _locating = false;
  double? _lastLat;
  double? _lastLng;

  Future<void> _useMyLocation() async {
    setState(() => _locating = true);
    try {
      // FAST PATH (Aug 16 2026): dashboard_screen.dart already warms up
      // LocationService on app open (_prefetchLocationInBackground). If
      // that already produced a cached position by the time the customer
      // reaches this screen, use it immediately — zero wait, zero GPS
      // call. Only fall back to a fresh getCurrentLocation() if the cache
      // is empty (first-ever launch, permission was denied earlier, etc).
      final locationService = LocationService();
      var position = locationService.currentPosition;
      position ??= await locationService.getCurrentLocation();
      if (position == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Could not get your location. Check location permission.'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }
      final point = LatLng(position.latitude, position.longitude);
      final reverse = await MapService().reverseGeocode(point);
      final address = (reverse?['name'] as String?)?.trim().isNotEmpty ?? false
          ? reverse!['name'] as String
          : (reverse?['address'] as String?) ?? 'Current location';
      if (!mounted) return;
      setState(() {
        widget.addressController.text = address;
        _lastLat = position!.latitude;
        _lastLng = position.longitude;
      });
      widget.onLocationPicked(position.latitude, position.longitude);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not fetch location: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _selectOnMap() async {
    final initialCenter = (_lastLat != null && _lastLng != null)
        ? LatLng(_lastLat!, _lastLng!)
        : null;
    final picked = await Navigator.push<PickedLocation>(
      context,
      MaterialPageRoute(
        builder: (_) => LocationPickerScreen(
          initialCenter: initialCenter,
          title: widget.pickerTitle,
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      widget.addressController.text = picked.name;
      _lastLat = picked.lat;
      _lastLng = picked.lng;
    });
    widget.onLocationPicked(picked.lat, picked.lng);
  }

  @override
  void initState() {
    super.initState();
    unawaited(SavedAddressesService.instance.load());
  }

  void _useSaved(SavedAddress a) {
    setState(() {
      widget.addressController.text = a.address;
      _lastLat = a.lat;
      _lastLng = a.lng;
    });
    if (a.hasCoords) widget.onLocationPicked(a.lat!, a.lng!);
  }

  Future<void> _saveCurrent() async {
    final address = widget.addressController.text.trim();
    if (address.isEmpty) return;
    final label = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Save this address as', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(address, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.black54)),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                children: [
                  for (final l in const ['Home', 'Work', 'Other'])
                    ActionChip(label: Text(l), onPressed: () => Navigator.pop(sheetContext, l)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (label == null || !mounted) return;
    await SavedAddressesService.instance.save(
      SavedAddress(label: label, address: address, lat: _lastLat, lng: _lastLng),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Saved as $label')));
  }

  Future<void> _confirmRemove(SavedAddress a) async {
    final remove = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove saved address?'),
        content: Text(a.address),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Remove')),
        ],
      ),
    );
    if (remove ?? false) await SavedAddressesService.instance.remove(a);
  }

  // Saved addresses (on-device, see SavedAddressesService) sit under the
  // original two buttons. Both extras render nothing until there is
  // something to show, so a form with no saved addresses and an empty
  // address field looks exactly as it did before.
  Widget _savedAddressesSection() {
    return ValueListenableBuilder<List<SavedAddress>>(
      valueListenable: SavedAddressesService.instance.addresses,
      builder: (context, saved, _) {
        return AnimatedBuilder(
          animation: widget.addressController,
          builder: (context, _) {
            final current = widget.addressController.text.trim();
            final alreadySaved = saved.any((a) => a.address.trim().toLowerCase() == current.toLowerCase());
            final showSave = current.isNotEmpty && !alreadySaved;
            if (saved.isEmpty && !showSave) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final a in saved)
                    GestureDetector(
                      onLongPress: () => _confirmRemove(a),
                      child: ActionChip(
                        avatar: Icon(
                          a.label == 'Home'
                              ? Icons.home_rounded
                              : a.label == 'Work'
                                  ? Icons.work_rounded
                                  : Icons.place_rounded,
                          size: 16,
                          color: widget.accentColor,
                        ),
                        label: Text(a.label, style: const TextStyle(fontSize: 12)),
                        tooltip: a.address,
                        onPressed: () => _useSaved(a),
                      ),
                    ),
                  if (showSave)
                    TextButton.icon(
                      onPressed: _saveCurrent,
                      style: TextButton.styleFrom(foregroundColor: widget.accentColor),
                      icon: const Icon(Icons.bookmark_add_outlined, size: 16),
                      label: const Text('Save address', style: TextStyle(fontSize: 12)),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buttonsRow(),
        _savedAddressesSection(),
      ],
    );
  }

  Widget _buttonsRow() {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _locating ? null : _useMyLocation,
            style: OutlinedButton.styleFrom(
              foregroundColor: widget.accentColor,
              side: BorderSide(color: widget.accentColor),
            ),
            icon: _locating
                ? SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2, color: widget.accentColor),
                  )
                : const Icon(Icons.my_location_rounded, size: 16),
            label: const Text('Use my location', style: TextStyle(fontSize: 12)),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _selectOnMap,
            style: OutlinedButton.styleFrom(
              foregroundColor: widget.accentColor,
              side: BorderSide(color: widget.accentColor),
            ),
            icon: const Icon(Icons.map_rounded, size: 16),
            label: const Text('Select on map', style: TextStyle(fontSize: 12)),
          ),
        ),
      ],
    );
  }
}
