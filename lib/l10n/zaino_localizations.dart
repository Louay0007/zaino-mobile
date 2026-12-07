import 'package:material_ui/material_ui.dart';

import 'app_localizations.dart';

/// Localization delegates for Zaino's standalone Material and Cupertino UI.
const List<LocalizationsDelegate<dynamic>> zainoLocalizationsDelegates =
    <LocalizationsDelegate<dynamic>>[
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ];
