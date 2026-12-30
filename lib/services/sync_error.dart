import 'dart:async';
import 'dart:io';

import 'package:anymex/l10n/l10n_extension.dart';
import 'package:flutter/material.dart';
import 'package:pocketbase/pocketbase.dart';

enum SyncErrorKind {
  nameRequired,
  emailRequired,
  emailInvalid,
  emailInUse,
  passwordRequired,
  passwordTooShort,
  passwordsMismatch,
  wrongCredentials,
  sessionExpired,
  serverUnreachable,
  invalidServerUrl,
  qrCodeNotFound,
  requestFailed,
}

class SyncError {
  final SyncErrorKind kind;
  final int? minLength;

  const SyncError(this.kind, {this.minLength});

  String message(BuildContext context) {
    final l = context.l10n;
    return switch (kind) {
      SyncErrorKind.nameRequired => l.syncNameRequired,
      SyncErrorKind.emailRequired => l.syncEmailRequired,
      SyncErrorKind.emailInvalid => l.syncEmailInvalid,
      SyncErrorKind.emailInUse => l.syncEmailInUse,
      SyncErrorKind.passwordRequired => l.syncPasswordRequired,
      SyncErrorKind.passwordTooShort => minLength != null
          ? l.syncPasswordMinLength(minLength.toString())
          : l.syncPasswordTooShort,
      SyncErrorKind.passwordsMismatch => l.syncPasswordsMismatch,
      SyncErrorKind.wrongCredentials => l.syncWrongCredentials,
      SyncErrorKind.sessionExpired => l.syncSessionExpired,
      SyncErrorKind.serverUnreachable => l.syncServerUnreachable,
      SyncErrorKind.invalidServerUrl => l.syncInvalidServerUrl,
      SyncErrorKind.qrCodeNotFound => l.syncQrCodeNotFound,
      SyncErrorKind.requestFailed => l.syncRequestFailed,
    };
  }

  static SyncError? fromException(Object e) {
    if (e is ClientException) return fromClientException(e);
    if (e is SocketException ||
        e is TimeoutException ||
        e is HandshakeException ||
        e is HttpException) {
      return const SyncError(SyncErrorKind.serverUnreachable);
    }
    return const SyncError(SyncErrorKind.requestFailed);
  }

  static SyncError fromClientException(ClientException e) {
    final data = e.response['data'];
    if (data is Map) {
      for (final entry in data.entries) {
        if (entry.value is! Map) continue;
        final field = entry.key.toString();
        final info = entry.value as Map;
        final code = info['code']?.toString();
        switch (code) {
          case 'validation_required':
            if (field == 'email' ||
                field == 'identity' ||
                field == 'newEmail') {
              return const SyncError(SyncErrorKind.emailRequired);
            }
            if (field == 'password') {
              return const SyncError(SyncErrorKind.passwordRequired);
            }
            if (field == 'name' || field == 'username') {
              return const SyncError(SyncErrorKind.nameRequired);
            }
            break;
          case 'validation_is_email':
            return const SyncError(SyncErrorKind.emailInvalid);
          case 'validation_not_unique':
            if (field == 'email' || field == 'newEmail') {
              return const SyncError(SyncErrorKind.emailInUse);
            }
            break;
          case 'validation_values_mismatch':
            return const SyncError(SyncErrorKind.passwordsMismatch);
          case 'validation_min_text_constraint':
            final infoMessage = info['message']?.toString() ?? '';
            final match = RegExp(r'(\d+)').firstMatch(infoMessage);
            final min = match != null ? int.tryParse(match.group(1)!) : null;
            return SyncError(
              SyncErrorKind.passwordTooShort,
              minLength: min ?? 8,
            );
        }
      }
    }

    final msg = e.response['message']?.toString() ?? '';
    final lower = msg.toLowerCase();
    if (e.statusCode == 401 ||
        lower.contains('requires valid record authorization token') ||
        lower.contains('invalid or expired')) {
      return const SyncError(SyncErrorKind.sessionExpired);
    }
    if (lower.contains('failed to authenticate') ||
        lower.contains('invalid credentials')) {
      return const SyncError(SyncErrorKind.wrongCredentials);
    }
    if (e.statusCode == 404 || lower.contains('login request not found')) {
      return const SyncError(SyncErrorKind.qrCodeNotFound);
    }
    if (e.statusCode == 400 && lower.contains('invalid url')) {
      return const SyncError(SyncErrorKind.invalidServerUrl);
    }
    if (e.statusCode >= 500) {
      return const SyncError(SyncErrorKind.serverUnreachable);
    }
    return const SyncError(SyncErrorKind.requestFailed);
  }
}
