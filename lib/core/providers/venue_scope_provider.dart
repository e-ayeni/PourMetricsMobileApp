import 'package:flutter_riverpod/flutter_riverpod.dart';

class VenueScope {
  String? venueId;
}

final venueScopeProvider = Provider((ref) => VenueScope());
