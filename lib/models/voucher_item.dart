/// Firestore voucher catalogue entry; merchant labels are prototype-only.
class VoucherItem {
  final String id;
  final String name;
  final String merchant;
  final String category;
  final String description;
  final String terms;
  final int pointsCost;
  final bool isActive;

  const VoucherItem({
    required this.id,
    required this.name,
    required this.merchant,
    required this.category,
    required this.description,
    required this.terms,
    required this.pointsCost,
    required this.isActive,
  });
}
