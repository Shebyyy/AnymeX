abstract final class RemoteProtocol {
  static const int version = 2;
  static const int defaultPort = 47654;
  static const int discoveryPort = 47655;
  static const int maxClients = 4;

  static const String challenge = 'challenge';
  static const String auth = 'auth';
  static const String paired = 'paired';
  static const String ready = 'ready';
  static const String encrypted = 'enc';
  static const String ok = 'ok';
  static const String error = 'error';
  static const String ping = 'ping';
  static const String pong = 'pong';

  static const String move = 'pointer.move';
  static const String down = 'pointer.down';
  static const String up = 'pointer.up';
  static const String tap = 'pointer.tap';
  static const String doubleTap = 'pointer.double';
  static const String rightClick = 'pointer.right';
  static const String longPress = 'pointer.long';
  static const String drag = 'pointer.drag';
  static const String scroll = 'pointer.scroll';
  static const String pinch = 'pointer.pinch';

  static const String touchDown = 'touch.down';
  static const String touchMove = 'touch.move';
  static const String touchUp = 'touch.up';

  static const String type = 'text.type';
  static const String setText = 'text.set';
  static const String backspace = 'text.backspace';
  static const String key = 'key';
  static const String focus = 'focus';

  static const String action = 'action';
  static const String actionList = 'action.list';
  static const String actions = 'actions';
  static const String back = 'nav.back';
  static const String home = 'nav.home';
  static const String nav = 'nav.state';
  static const String navRequest = 'nav.request';
  static const String navTab = 'nav.tab';
  static const String disconnect = 'session.disconnect';
  static const String inputFocus = 'input.focus';

  static const String errorPairing = 'pairing_failed';
  static const String errorDenied = 'pairing_denied';
  static const String errorBusy = 'pairing_busy';
  static const String errorCooldown = 'pairing_cooldown';
  static const String errorUnknownDevice = 'unknown_device';
  static const String errorTooMany = 'too_many_clients';
  static const String errorVersion = 'version_mismatch';
  static const String errorNoField = 'no_text_field';
  static const String errorUnknownKey = 'unknown_key';
  static const String errorUnknownFocus = 'unknown_focus';
  static const String errorNoAction = 'no_action';
  static const String errorNoBack = 'no_back';

  static const String reasonGeneric = 'generic';
  static const String reasonNotPaired = 'not_paired';
  static const String reasonHandshake = 'handshake';
  static const String reasonUnlock = 'unlock';
  static const String reasonLocked = 'locked';
  static const String reasonTimeout = 'timeout';
  static const String reasonRefused = 'refused';
  static const String reasonLookup = 'lookup';
  static const String reasonSocket = 'socket';

  static Map<String, dynamic> message(
    String type, [
    Map<String, dynamic> data = const {},
  ]) =>
      <String, dynamic>{'t': type, ...data};

  static Map<String, dynamic> okFor(Object? id) => <String, dynamic>{
        't': ok,
        if (id != null) 'id': id,
      };

  static Map<String, dynamic> errorFor(
    String message, {
    String? code,
    Object? id,
  }) =>
      <String, dynamic>{
        't': error,
        'message': message,
        if (code != null) 'code': code,
        if (id != null) 'id': id,
      };
}
