// ================================================================
// device_diagnostic_model.dart — Smart Exchange Self-Diagnostic Model
// ================================================================
// Captures full client-side hardware & physical condition test results
// for customer phones in Allin1 Super App.
//
// 1. Connectivity (Wi-Fi, Bluetooth, GPS)
// 2. Hardware Sensors (Touch Screen, Display Pixels, Charging Port,
//    Battery Level, Ear Receiver, Loudspeaker, Mic, Front/Rear Camera)
// 3. 17-Point Physical Questionnaire (Finance lock, SIM, screen cracks,
//    body bends, original display, dents, box, warranty)
// 4. Guaranteed Approximate Valuation & Certificate Token
// ================================================================

import 'package:cloud_firestore/cloud_firestore.dart';

class DeviceDiagnosticModel {
  final String id;
  final String customerId;
  final String customerName;
  final String customerPhone;
  final String phoneModel;
  final String brand;
  final int storageGb;
  final String androidVersion;

  // Step 1: Connectivity
  final bool wifiPassed;
  final bool bluetoothPassed;
  final bool gpsPassed;

  // Step 2 & 3: Hardware & Multimedia
  final bool touchScreenPassed;
  final bool displayPixelsPassed;
  final bool chargingPortPassed;
  final int batteryLevel;
  final bool batteryHealthGood;
  final bool earReceiverPassed;
  final bool loudspeakerPassed;
  final bool microphonePassed;
  final bool frontCameraPassed;
  final bool rearCameraPassed;

  // Step 4: 17 Physical Questions (true = clean/passed condition)
  final Map<String, bool> physicalAnswers;

  // Valuation & Certificate
  final int approximateMinPrice;
  final int approximateMaxPrice;
  final int diwaliBonus;
  final int passPercentage;
  final String conditionGrade;
  final String certificateToken;
  final DateTime createdAt;

  const DeviceDiagnosticModel({
    required this.id,
    required this.customerId,
    required this.customerName,
    required this.customerPhone,
    required this.phoneModel,
    required this.brand,
    required this.storageGb,
    required this.wifiPassed,
    required this.bluetoothPassed,
    required this.gpsPassed,
    required this.touchScreenPassed,
    required this.displayPixelsPassed,
    required this.chargingPortPassed,
    required this.batteryLevel,
    required this.batteryHealthGood,
    required this.earReceiverPassed,
    required this.loudspeakerPassed,
    required this.microphonePassed,
    required this.frontCameraPassed,
    required this.rearCameraPassed,
    required this.physicalAnswers,
    required this.approximateMinPrice,
    required this.approximateMaxPrice,
    required this.passPercentage,
    required this.conditionGrade,
    required this.certificateToken,
    required this.createdAt,
    this.androidVersion = 'Android',
    this.diwaliBonus = 0,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'customerId': customerId,
      'customerName': customerName,
      'customerPhone': customerPhone,
      'phoneModel': phoneModel,
      'brand': brand,
      'storageGb': storageGb,
      'androidVersion': androidVersion,
      'connectivity': {
        'wifi': wifiPassed,
        'bluetooth': bluetoothPassed,
        'gps': gpsPassed,
      },
      'hardware': {
        'touchScreen': touchScreenPassed,
        'displayPixels': displayPixelsPassed,
        'chargingPort': chargingPortPassed,
        'batteryLevel': batteryLevel,
        'batteryHealthGood': batteryHealthGood,
        'earReceiver': earReceiverPassed,
        'loudspeaker': loudspeakerPassed,
        'microphone': microphonePassed,
        'frontCamera': frontCameraPassed,
        'rearCamera': rearCameraPassed,
      },
      'physicalAnswers': physicalAnswers,
      'approximateMinPrice': approximateMinPrice,
      'approximateMaxPrice': approximateMaxPrice,
      'diwaliBonus': diwaliBonus,
      'passPercentage': passPercentage,
      'conditionGrade': conditionGrade,
      'certificateToken': certificateToken,
      'createdAt': Timestamp.fromDate(createdAt),
    };
  }

  factory DeviceDiagnosticModel.fromMap(String docId, Map<String, dynamic> map) {
    final conn = (map['connectivity'] as Map<String, dynamic>?) ?? {};
    final hw = (map['hardware'] as Map<String, dynamic>?) ?? {};
    final phys = (map['physicalAnswers'] as Map<String, dynamic>?) ?? {};

    DateTime created = DateTime.now();
    if (map['createdAt'] is Timestamp) {
      created = (map['createdAt'] as Timestamp).toDate();
    }

    return DeviceDiagnosticModel(
      id: docId,
      customerId: (map['customerId'] as String?) ?? '',
      customerName: (map['customerName'] as String?) ?? 'Customer',
      customerPhone: (map['customerPhone'] as String?) ?? '',
      phoneModel: (map['phoneModel'] as String?) ?? 'Phone',
      brand: (map['brand'] as String?) ?? '',
      storageGb: (map['storageGb'] as num?)?.toInt() ?? 128,
      androidVersion: (map['androidVersion'] as String?) ?? 'Android',
      wifiPassed: conn['wifi'] == true,
      bluetoothPassed: conn['bluetooth'] == true,
      gpsPassed: conn['gps'] == true,
      touchScreenPassed: hw['touchScreen'] == true,
      displayPixelsPassed: hw['displayPixels'] == true,
      chargingPortPassed: hw['chargingPort'] == true,
      batteryLevel: (hw['batteryLevel'] as num?)?.toInt() ?? 50,
      batteryHealthGood: hw['batteryHealthGood'] == true,
      earReceiverPassed: hw['earReceiver'] == true,
      loudspeakerPassed: hw['loudspeaker'] == true,
      microphonePassed: hw['microphone'] == true,
      frontCameraPassed: hw['frontCamera'] == true,
      rearCameraPassed: hw['rearCamera'] == true,
      physicalAnswers: phys.map((k, v) => MapEntry(k, v == true)),
      approximateMinPrice: (map['approximateMinPrice'] as num?)?.toInt() ?? 0,
      approximateMaxPrice: (map['approximateMaxPrice'] as num?)?.toInt() ?? 0,
      diwaliBonus: (map['diwaliBonus'] as num?)?.toInt() ?? 0,
      passPercentage: (map['passPercentage'] as num?)?.toInt() ?? 100,
      conditionGrade: (map['conditionGrade'] as String?) ?? 'Good',
      certificateToken: (map['certificateToken'] as String?) ?? '',
      createdAt: created,
    );
  }
}

/// The 17 Physical Inspection Questions exactly as referenced from the device
const List<Map<String, String>> kPhysicalCheckQuestions = [
  {
    'key': 'noFinanceLock',
    'title': 'No Finance / Knox Lock',
    'desc': 'Select "Yes" if phone is fully owned without any EMI/finance lock',
  },
  {
    'key': 'bothSimWorking',
    'title': 'Both SIM Slots Working',
    'desc': 'Both physical SIM slots detect network signal and make calls',
  },
  {
    'key': 'screenDamageFree',
    'title': 'Screen Free of Damages/Cracks/Chipping',
    'desc': 'Front glass has no glass cracks, deep chips, or chipped corners',
  },
  {
    'key': 'screenNoLinesOrDots',
    'title': 'Screen Without Lines / Ghost Dots / Flickering',
    'desc': 'Display is free of green/pink lines, black ink spots, or flickering',
  },
  {
    'key': 'deviceNotBent',
    'title': 'Device Not Bent',
    'desc': 'Frame and body are straight and flat without chassis bending',
  },
  {
    'key': 'noLooseScreen',
    'title': 'No Loose Screen',
    'desc': 'Display panel is firmly glued to frame without popping out',
  },
  {
    'key': 'displayOriginal',
    'title': 'Display is 100% Original',
    'desc': 'Original factory-fitted display (not a low-quality duplicate copy)',
  },
  {
    'key': 'bodyCrackFree',
    'title': 'Damage/Crack Free Back Body',
    'desc': 'Rear back glass or panel is intact without cracks or shatter',
  },
  {
    'key': 'cameraClear',
    'title': 'Camera Clear (No Spots/Blur/Black Screen)',
    'desc': 'Photos are sharp and focus without camera sensor dust spots',
  },
  {
    'key': 'noMajorScratchesScreen',
    'title': 'No Major Scratches on Screen',
    'desc': 'Screen glass has no deep fingernail-catching gouges',
  },
  {
    'key': 'bodyNoMajorDents',
    'title': 'Body Free of Major Dents',
    'desc': 'Metal/plastic edges are smooth without heavy drop impacts',
  },
  {
    'key': 'cameraGlassIntact',
    'title': 'Damage Free Camera Lens Glass',
    'desc': 'Rear camera protective lens glass has no cracks or scratches',
  },
  {
    'key': 'noMissingParts',
    'title': 'No Missing Body Parts',
    'desc': 'Power/Volume buttons and SIM tray are all present',
  },
  {
    'key': 'batteryHealthGood',
    'title': 'Battery Health More than 85%',
    'desc': 'Battery holds stable backup throughout the day without swelling',
  },
  {
    'key': 'underWarranty',
    'title': 'Phone Still Under Warranty (< 9 Months)',
    'desc': 'Original brand warranty is active with valid invoice',
  },
  {
    'key': 'freeOfMinorScratches',
    'title': 'Device Free of Minor Scratches on Screen & Body',
    'desc': 'Pristine exterior finish looking almost like new',
  },
  {
    'key': 'originalBoxAvailable',
    'title': 'Original Brand Box Available',
    'desc': 'Matching IMEI box and original accessories are present',
  },
];
