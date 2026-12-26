import 'package:erode_superapp/services/chitti/chitti_contact_resolver.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_test/flutter_test.dart';

Contact _contact(String name, String phone) => Contact(
      id: name,
      displayName: name,
      phones: [Phone(phone)],
    );

void main() {
  group('ChittiContactResolver', () {
    test('detects natural call intents across English, Tanglish, and Tamil', () {
      expect(ChittiContactResolver.isCallIntent('call my due drop'), isTrue);
      expect(
        ChittiContactResolver.isCallIntent('dei chitti en due drop call pannuda'),
        isTrue,
      );
      expect(
        ChittiContactResolver.isCallIntent('டேய் சிட்டி என் டியூ ட்ராப் கால் பண்ணுடா'),
        isTrue,
      );
      expect(ChittiContactResolver.isCallIntent('what is today revenue'), isFalse);
    });

    test('strips conversational fillers cleanly', () {
      expect(
        ChittiContactResolver.extractTarget('dei chitti en due drop call pannuda'),
        'due drop',
      );
      expect(
        ChittiContactResolver.extractTarget('Chitti, my Due Drop call pannu'),
        'due drop',
      );
      expect(
        ChittiContactResolver.extractTarget('டேய் சிட்டி என் டியூ ட்ராப் கால் பண்ணுடா'),
        'டியூ ட்ராப்',
      );
    });

    test('matches phonetic and spaced variants like due drop -> Dewdrop', () {
      final contacts = <Contact>[
        _contact('Ravi Kumar', '+919876543210'),
        _contact('Dewdrop', '+919443862331'),
        _contact('Nizam', '+919000000001'),
      ];

      final m1 = ChittiContactResolver.rank(contacts, 'dei chitti en due drop call pannuda');
      expect(m1, isNotEmpty);
      expect(m1.first.displayName, 'Dewdrop');

      final m2 = ChittiContactResolver.rank(contacts, 'call my due drop');
      expect(m2, isNotEmpty);
      expect(m2.first.displayName, 'Dewdrop');

      final m3 = ChittiContactResolver.rank(contacts, 'call dewdrob');
      expect(m3, isNotEmpty);
      expect(m3.first.displayName, 'Dewdrop');

      final tamil = ChittiContactResolver.rank(
        [
          Contact(
            displayName: 'My Dew Drop',
            phones: [Phone('9843269091')],
          ),
        ],
        'டேய் சிட்டி என் டியூட்ராப் கால் பண்ணு',
      );
      expect(tamil, isNotEmpty);
      expect(tamil.first.displayName, 'My Dew Drop');
    });
  });
}
