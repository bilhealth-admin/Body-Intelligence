part of 'bil_workout_routines_page.dart';

class _OfflineInstalledBanner extends StatelessWidget {
  const _OfflineInstalledBanner({required this.hasInstalledItems});

  final bool hasInstalledItems;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.secondaryContainer,
    borderRadius: BorderRadius.circular(14),
    child: Padding(
      padding: const EdgeInsets.all(13),
      child: Row(
        children: [
          const Icon(Icons.offline_bolt_outlined),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              hasInstalledItems
                  ? _copy(
                      context,
                      'Offline — showing verified workouts installed on this device.',
                      'دون اتصال — تظهر التمارين الموثقة المثبتة على هذا الجهاز.',
                    )
                  : _copy(
                      context,
                      'No workouts are installed for offline use',
                      'لا توجد تمارين مثبتة للاستخدام دون اتصال',
                    ),
            ),
          ),
        ],
      ),
    ),
  );
}
