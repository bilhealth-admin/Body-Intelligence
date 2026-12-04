import 'recipe_link_reader_contract.dart';

RecipeLinkReader createRecipeLinkReader() =>
    const _UnsupportedRecipeLinkReader();

final class _UnsupportedRecipeLinkReader implements RecipeLinkReader {
  const _UnsupportedRecipeLinkReader();

  @override
  Future<RecipeLinkPage> fetch(Uri url) async =>
      throw const RecipeLinkReadException('unsupported_platform');
}
