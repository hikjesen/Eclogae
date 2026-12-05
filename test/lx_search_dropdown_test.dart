import 'package:flutter_test/flutter_test.dart';

import 'package:eclogae/lx_music/lx_search_controller.dart';

void main() {
  LxSearchDropdownKind resolve({
    bool hasFocus = true,
    String inputText = '',
    String submittedKeyword = 'previous',
    List<String> tips = const ['suggestion'],
    List<String> history = const ['previous'],
  }) => LxSearchController.resolveDropdownKind(
    hasFocus: hasFocus,
    inputText: inputText,
    submittedKeyword: submittedKeyword,
    tips: tips,
    history: history,
  );

  test('losing focus hides tips and history', () {
    expect(resolve(hasFocus: false, inputText: 'song'), LxSearchDropdownKind.none);
    expect(resolve(hasFocus: false), LxSearchDropdownKind.none);
  });

  test('typing shows available tips, including before the first search', () {
    expect(resolve(inputText: ' song ', submittedKeyword: ''), LxSearchDropdownKind.tips);
    expect(resolve(inputText: 'song', tips: []), LxSearchDropdownKind.none);
  });

  test('an empty field on the initial page leaves history in the chip wall', () {
    expect(resolve(submittedKeyword: ''), LxSearchDropdownKind.none);
  });

  test('clearing the field after a search shows history while entries remain', () {
    expect(resolve(), LxSearchDropdownKind.history);
    expect(resolve(history: []), LxSearchDropdownKind.none);
  });

  test('whitespace alone follows the empty-field rules', () {
    expect(resolve(inputText: ' \t '), LxSearchDropdownKind.history);
    expect(resolve(inputText: ' \t ', submittedKeyword: ''), LxSearchDropdownKind.none);
  });
}
