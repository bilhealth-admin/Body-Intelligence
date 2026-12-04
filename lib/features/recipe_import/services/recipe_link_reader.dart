import 'recipe_link_reader_contract.dart';
import 'recipe_link_reader_stub.dart'
    if (dart.library.io) 'recipe_link_reader_io.dart'
    as platform;

export 'recipe_link_reader_contract.dart';

RecipeLinkReader createRecipeLinkReader() => platform.createRecipeLinkReader();
