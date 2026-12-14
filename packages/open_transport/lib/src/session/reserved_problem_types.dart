import 'problem_codes.dart';

/// The two `type` values that only a client builds (OT-SES-412): a server never sends them, so a peer that does is refused.
const List<String> _reserved = [
  '${ProblemCodes.typePrefix}token-provider-failed',
  '${ProblemCodes.typePrefix}connection-lost',
];

/// Whether [type] is reserved by OT-SES-412: byte for byte, whatever the status, title and other members of the problem,
/// never as a parsed URI (another case, a fragment or a trailing path is another type).
bool isReservedProblemType(String type) => _reserved.contains(type);
