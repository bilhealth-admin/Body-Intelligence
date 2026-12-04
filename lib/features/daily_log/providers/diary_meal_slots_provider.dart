import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/diary_meal_slots_repository.dart';
import '../../profile/providers/user_profile_provider.dart';
import '../domain/diary_meal_slot.dart';

final diaryMealSlotsRepositoryProvider = Provider<DiaryMealSlotsRepository>(
  (ref) => DiaryMealSlotsRepository(ref.watch(preferencesRepositoryProvider)),
);

final diaryMealSlotsProvider = StreamProvider.autoDispose<List<DiaryMealSlot>>(
  (ref) => ref.watch(diaryMealSlotsRepositoryProvider).watch(),
);

List<String> writableDiaryMealSlotIds(AsyncValue<List<DiaryMealSlot>> slots) =>
    slots.isLoading || slots.asData == null
    ? legacyDiaryMealSlotIds
    : [
        for (final slot in slots.asData!.value)
          if (!slot.archived) slot.id,
      ];
