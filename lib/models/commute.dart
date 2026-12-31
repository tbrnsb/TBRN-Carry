import 'package:uuid/uuid.dart';

/// How the route information on an individual journey was obtained.
enum CommuteRecordingMode { full, usual, switched, estimated }

enum CommuteMethod {
  walk('Walk'),
  bicycle('Bicycle'),
  motorcycle('Motorcycle'),
  car('Car'),
  bus('Bus'),
  train('Train'),
  other('Other');

  const CommuteMethod(this.label);
  final String label;
}

class CommuteRoute {
  CommuteRoute({
    String? id,
    required this.originId,
    required this.destinationId,
    required this.originName,
    required this.destinationName,
    required this.method,
    this.variant = '',
    this.arrivalAt,
    this.departureAt,
  }) : id = id ?? const Uuid().v4();

  final String id;
  final String originId;
  final String destinationId;
  final String originName;
  final String destinationName;
  final CommuteMethod method;
  final String variant;
  final DateTime? arrivalAt;
  final DateTime? departureAt;

  String get name => '$originName → $destinationName';
  String get methodAndVariant =>
      variant.isEmpty ? method.label : '${method.label} · $variant';

  CommuteRoute withReminder(DateTime? arrival, DateTime? departure) =>
      CommuteRoute(
        id: id,
        originId: originId,
        destinationId: destinationId,
        originName: originName,
        destinationName: destinationName,
        method: method,
        variant: variant,
        arrivalAt: arrival,
        departureAt: departure,
      );

  Map<String, Object?> toJson() => {
    'id': id,
    'originId': originId,
    'destinationId': destinationId,
    'originName': originName,
    'destinationName': destinationName,
    'method': method.name,
    'variant': variant,
    if (arrivalAt != null) 'arrivalAt': arrivalAt!.toIso8601String(),
    if (departureAt != null) 'departureAt': departureAt!.toIso8601String(),
  };

  static CommuteRoute? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final origin = raw['originId'];
    final destination = raw['destinationId'];
    final method = CommuteMethod.values
        .where((item) => item.name == raw['method'])
        .firstOrNull;
    if (id is! String ||
        origin is! String ||
        destination is! String ||
        origin == destination ||
        method == null) {
      return null;
    }
    return CommuteRoute(
      id: id,
      originId: origin,
      destinationId: destination,
      originName: raw['originName']?.toString() ?? '',
      destinationName: raw['destinationName']?.toString() ?? '',
      method: method,
      variant: raw['variant']?.toString() ?? '',
      arrivalAt: DateTime.tryParse(raw['arrivalAt']?.toString() ?? ''),
      departureAt: DateTime.tryParse(raw['departureAt']?.toString() ?? ''),
    );
  }
}

/// Stores only the source ID for a reused path. The source recording remains
/// independently deletable and its coordinates are never copied into today.
class CommuteJourney {
  const CommuteJourney({
    required this.routeId,
    required this.mode,
    this.referenceJourneyId,
  });

  final String routeId;
  final CommuteRecordingMode mode;
  final String? referenceJourneyId;

  bool get hasMeasuredTime =>
      mode == CommuteRecordingMode.full || mode == CommuteRecordingMode.usual;

  Map<String, String> toJson() => {
    'routeId': routeId,
    'mode': mode.name,
    'referenceJourneyId': ?referenceJourneyId,
  };

  static CommuteJourney? fromJson(Object? raw) {
    if (raw is! Map || raw['routeId'] is! String) return null;
    final mode = CommuteRecordingMode.values
        .where((item) => item.name == raw['mode'])
        .firstOrNull;
    if (mode == null) return null;
    return CommuteJourney(
      routeId: raw['routeId'] as String,
      mode: mode,
      referenceJourneyId: raw['referenceJourneyId'] as String?,
    );
  }
}

class CommuteVisit {
  const CommuteVisit(this.placeId, this.at, {required this.entered});

  final String placeId;
  final DateTime at;
  final bool entered;

  static CommuteVisit? fromJson(Object? raw) {
    if (raw is! Map ||
        raw['placeId'] is! String ||
        raw['at'] is! int ||
        raw['entered'] is! bool) {
      return null;
    }
    return CommuteVisit(
      raw['placeId'] as String,
      DateTime.fromMillisecondsSinceEpoch(raw['at'] as int),
      entered: raw['entered'] as bool,
    );
  }
}

class ForgottenCommute {
  const ForgottenCommute({
    required this.origin,
    required this.destination,
    required this.routes,
  });

  final CommuteVisit origin;
  final CommuteVisit destination;
  final List<CommuteRoute> routes;

  DateTime get leftAt => origin.at;
  DateTime get arrivedAt => destination.at;
  String get key =>
      '${origin.placeId}-${leftAt.millisecondsSinceEpoch}'
      '-${destination.placeId}-${arrivedAt.millisecondsSinceEpoch}';
  String get journeyId => 'estimated-commute-$key';
}
