import 'package:anymex/screens/profile/profile_sync_page.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class SyncAccountSheet {
  static Future<void> show(BuildContext context) async {
    await Get.to(() => const ProfileSyncPage());
  }
}
