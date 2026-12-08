import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mess_manager/core/env.dart';
import 'package:mess_manager/core/language.dart';

import 'support/lang.dart';

void main() {
  test('update link is an https download link', () {
    expect(Env.downloadUrl, startsWith('https://'));
    expect(Env.downloadUrl, contains('mess-manager-website.vercel.app'));
  });

  test('update button says download, in both languages', () async {
    await useLanguage(AppLanguage.bn);
    expect('gate.update.button'.tr(), 'নতুন version নামান');
    await useLanguage(AppLanguage.en);
    expect('gate.update.button'.tr(), 'Download the new version');
  });

  test('no translation mentions the Play Store', () {
    for (final f in ['bn', 'en']) {
      expect(File('assets/translations/$f.json').readAsStringSync(), isNot(contains('Play Store')), reason: f);
    }
  });
}
