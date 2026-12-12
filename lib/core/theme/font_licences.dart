import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Adds the bundled fonts' SIL Open Font Licence texts to the app's
/// licence page, as the licence asks when the fonts ship inside the app.
void registerFontLicences() {
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'Inter',
    ], await rootBundle.loadString('assets/fonts/Inter-LICENSE.txt'));
    yield LicenseEntryWithLineBreaks(const [
      'Fraunces',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
}
