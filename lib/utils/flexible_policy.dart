import 'package:arobo_app/freezed_models/treks/trek_detail_model.dart';

/// Is this trek's cancellation policy Flexible (pay an advance now)? The one rule (3 Dec 2026):
/// the server's word. The old check, database id 5, hid the advance option on any server where
/// the id differs; it stays only for a saved trek from before the server sent the word.
bool isFlexiblePolicy(CancellationPolicy? policy) {
  final type = policy?.policyType?.trim().toLowerCase() ?? '';
  return type.isEmpty ? policy?.id == 5 : type == 'flexible';
}
