import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../database/database_scope.dart';

enum AppleHealthOwnedType { weight, water }

String appleHealthOwnedRecordId(
  AppleHealthOwnedType type,
  String? localOwnerId,
  String entryUuid,
) {
  final digest = sha256.convert(
    utf8.encode(
      jsonEncode([LocalDatabaseScope.keyForOwner(localOwnerId), entryUuid]),
    ),
  );
  return 'com.bilhealth.${type.name}.v1.$digest';
}
