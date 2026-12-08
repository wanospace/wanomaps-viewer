/// App name and version in one place (keep [kAppVersion] equal to the pubspec version; a test checks).
library;

const kAppName = 'WanoMaps';
const kAppVersion = '0.20.1';

/// User-Agent for every request the app makes itself (data providers, Nominatim, Valhalla). The
/// providers' usage policies ask apps to identify themselves.
const kUserAgent = '$kAppName/$kAppVersion (mobile GIS app; Flutter)';
