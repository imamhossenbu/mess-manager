import 'package:easy_localization/easy_localization.dart' show StringTranslateExtension;

/// Duty type names are typed by the admin (Bangla "বাজার" by default, or "Bazar").
/// True when [name] is the bazar duty. This matches typed data, it is not UI text.
bool isBazarDutyName(String name) {
  return name.contains(bazarDutyName) || name.toLowerCase().contains('bazar');
}

/// The name the app gives the bazar duty it creates. Saved as is; shown through [dutyNameText].
const bazarDutyName = 'বাজার';

/// A duty type name for display: the app-created bazar name follows the language,
/// anything else is text an admin typed and is returned as it is.
String dutyNameText(String name) => name == bazarDutyName ? 'duty.bazarName'.tr() : name;
