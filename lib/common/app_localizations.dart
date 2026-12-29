import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/embedding.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:prism_ui/l10n.dart';

extension ProxyMessages on AppLocalizations {
  String get activeSendFromPhonePermissionDenied => isEmbedded
      ? hostSendFromPhonePermissionDenied(hostAppName)
      : sendFromPhonePermissionDenied;
  String get activeSendFromPhonePageTitle => isEmbedded
      ? hostSendFromPhonePageTitle(hostAppName)
      : sendFromPhonePageTitle;
  String get activeShareQrcodeTip =>
      isEmbedded ? hostShareQrcodeTip(hostAppName) : shareQrcodeTip;
  String get activeHelperCorruptTip =>
      isEmbedded ? hostHelperCorruptTip(hostAppName) : helperCorruptTip;
  String get activeHelperInsecureDirTip => isEmbedded
      ? hostHelperInsecureDirTip(activeHelperName)
      : helperInsecureDirTip;
  String get activeInitFailedTip =>
      isEmbedded ? hostInitFailedTip(hostAppName) : initFailedTip;
  String get activeMitmEnableTip =>
      isEmbedded ? hostMitmEnableTip(hostAppName) : mitmEnableTip;
  String get activeRegenerateCertificateTip => isEmbedded
      ? hostRegenerateCertificateTip(hostAppName)
      : regenerateCertificateTip;
  String get activeMitmInstallSystemCaTip => isEmbedded
      ? hostMitmInstallSystemCaTip('华润赢代理证书')
      : mitmInstallSystemCaTip;
  String activeMitmOldSystemCertificateLeftTip(Object name) => isEmbedded
      ? hostMitmOldSystemCertificateLeftTip(name, hostAppName, '华润赢代理证书')
      : mitmOldSystemCertificateLeftTip(name);
  String get activeMitmRemoveSystemCertificateTip => isEmbedded
      ? hostMitmRemoveSystemCertificateTip('华润赢代理证书', hostAppName)
      : mitmRemoveSystemCertificateTip;
  String activeMitmDecryptHostTip(Object host) => isEmbedded
      ? hostMitmDecryptHostTip(host, hostAppName)
      : mitmDecryptHostTip(host);
  String activeMitmClientSourceRisk(Object addresses) => isEmbedded
      ? hostMitmClientSourceRisk(addresses, hostAppName)
      : mitmClientSourceRisk(addresses);
  String get activeMitmSkipDeviceRule =>
      isEmbedded ? hostMitmSkipDeviceRule(hostAppName) : mitmSkipDeviceRule;
  String get activeMitmSkipManagedCa =>
      isEmbedded ? hostMitmSkipManagedCa(hostAppName) : mitmSkipManagedCa;
  String get activeMitmSkipAppOnly =>
      isEmbedded ? hostMitmSkipAppOnly(hostAppName) : mitmSkipAppOnly;
  String get activeMitmSkipReflect =>
      isEmbedded ? hostMitmSkipReflect(hostAppName) : mitmSkipReflect;
  String get activeTailnetStartHint =>
      isEmbedded ? hostTailnetStartHint(hostAppName) : tailnetStartHint;
  String get activeTailnetSuspendedDesc =>
      isEmbedded ? hostTailnetSuspendedDesc(hostAppName) : tailnetSuspendedDesc;
  String get activeMitmNoCertificateTip =>
      isEmbedded ? hostMitmNoCertificateTip(hostAppName) : mitmNoCertificateTip;
}

var _currentLocale = const Locale('en');

AppLocalizations get currentAppLocalizations =>
    lookupAppLocalizations(_currentLocale);

String get displayAppName => isEmbedded ? hostAppName : appName;

String appTitle({required bool developerBuild}) => developerBuild
    ? currentAppLocalizations.developerAppTitle(displayAppName)
    : displayAppName;

AppLocalizations loadAppLocalizations(Locale locale) {
  _currentLocale = AppLocalizations.delegate.isSupported(locale)
      ? locale
      : const Locale('en');
  Intl.defaultLocale = Intl.canonicalizedLocale(_currentLocale.toString());
  return lookupAppLocalizations(_currentLocale);
}

// AppLocalizations.delegate would not move currentAppLocalizations along.
const LocalizationsDelegate<AppLocalizations> appLocalizationsDelegate =
    _AppLocalizationsDelegate();

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      AppLocalizations.delegate.isSupported(locale);

  @override
  Future<AppLocalizations> load(Locale locale) =>
      SynchronousFuture(loadAppLocalizations(locale));

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

class AppUiLocalizations implements UiLocalizations {
  const AppUiLocalizations(this._localizations);

  static const LocalizationsDelegate<UiLocalizations> delegate =
      _AppUiLocalizationsDelegate();

  final AppLocalizations _localizations;

  @override
  String get back => _localizations.back;

  @override
  String get cancel => _localizations.cancel;

  @override
  String get clearSearch => _localizations.clearSearch;

  @override
  String get close => _localizations.close;

  @override
  String get copy => _localizations.copy;

  @override
  String get cut => _localizations.cut;

  @override
  String get hidePassword => _localizations.hidePassword;

  @override
  String get dialog => _localizations.dialog;

  @override
  String get more => _localizations.more;

  @override
  String get noSearchResults => _localizations.noSearchResults;

  @override
  String get paste => _localizations.paste;

  @override
  String get reset => _localizations.reset;

  @override
  String get search => _localizations.search;

  @override
  String get select => _localizations.select;

  @override
  String get selectAll => _localizations.selectAll;

  @override
  String get showLess => _localizations.showLess;

  @override
  String get showMore => _localizations.showMore;

  @override
  String get showPassword => _localizations.showPassword;

  @override
  String get sort => _localizations.sort;

  @override
  String get submit => _localizations.submit;
}

class _AppUiLocalizationsDelegate
    extends LocalizationsDelegate<UiLocalizations> {
  const _AppUiLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      AppLocalizations.delegate.isSupported(locale);

  @override
  Future<UiLocalizations> load(Locale locale) =>
      SynchronousFuture(AppUiLocalizations(lookupAppLocalizations(locale)));

  @override
  bool shouldReload(_AppUiLocalizationsDelegate old) => false;
}

String delayFailureText(int delay, AppLocalizations appLocalizations) {
  return delay == delayTimedOutValue
      ? appLocalizations.timeout
      : appLocalizations.delayFailed;
}

Locale? getLocaleForString(String? localString) {
  if (localString == null) return null;
  final localSplit = localString.split('_');
  if (localSplit.length == 1) {
    return Locale(localSplit[0]);
  }
  if (localSplit.length == 2) {
    return Locale(localSplit[0], localSplit[1]);
  }
  if (localSplit.length == 3) {
    return Locale.fromSubtags(
      languageCode: localSplit[0],
      scriptCode: localSplit[1],
      countryCode: localSplit[2],
    );
  }
  return null;
}
