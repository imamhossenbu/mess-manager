/// Duty type names are typed by the admin (Bangla "বাজার" by default, or "Bazar").
/// True when [name] is the bazar duty. This matches typed data, it is not UI text.
bool isBazarDutyName(String name) {
  return name.contains('বাজার') || name.toLowerCase().contains('bazar');
}
