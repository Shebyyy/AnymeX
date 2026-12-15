import 'package:anymex/l10n/app_localizations.dart';
import 'package:anymex/services/remote/remote_protocol.dart';

String remoteErrorText(
  AppLocalizations l10n,
  String? code,
  String? fallback,
) {
  switch (code) {
    case RemoteProtocol.errorPairing:
      return l10n.remoteErrorWrongCode;
    case RemoteProtocol.errorUnknownDevice:
      return l10n.remoteErrorUnknownDevice;
    case RemoteProtocol.errorDenied:
      return l10n.remoteErrorDenied;
    case RemoteProtocol.errorCooldown:
      return l10n.remoteErrorCooldown;
    case RemoteProtocol.errorBusy:
      return l10n.remoteErrorBusy;
    case RemoteProtocol.errorTooMany:
      return l10n.remoteErrorTooMany;
    case RemoteProtocol.errorVersion:
      return l10n.remoteErrorVersion;
    case RemoteProtocol.reasonNotPaired:
      return l10n.remoteErrorNotPaired;
    case RemoteProtocol.reasonHandshake:
      return l10n.remoteErrorHandshake;
    case RemoteProtocol.reasonUnlock:
      return l10n.remoteErrorUnlock;
    case RemoteProtocol.reasonLocked:
      return l10n.remoteErrorLocked;
    case RemoteProtocol.reasonTimeout:
      return l10n.remoteErrorTimeout;
    case RemoteProtocol.reasonRefused:
      return l10n.remoteErrorRefused;
    case RemoteProtocol.reasonLookup:
      return l10n.remoteErrorLookup;
    case RemoteProtocol.reasonSocket:
      return l10n.remoteErrorSocket;
    case RemoteProtocol.errorNoField:
      return l10n.remoteErrorNoField;
    case RemoteProtocol.errorUnknownKey:
      return l10n.remoteErrorUnknownKey;
    case RemoteProtocol.errorUnknownFocus:
      return l10n.remoteErrorUnknownFocus;
    case RemoteProtocol.errorNoAction:
      return l10n.remoteErrorNoAction;
    case RemoteProtocol.errorNoBack:
      return l10n.remoteErrorNoBack;
    default:
      return fallback ?? l10n.remoteErrorGeneric;
  }
}
