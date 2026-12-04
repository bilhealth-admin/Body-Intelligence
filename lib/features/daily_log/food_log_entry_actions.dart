part of 'food_log_page.dart';

extension _FoodLogEntryActions on _FoodLogPageState {
  Widget _buildActions(BuildContext context) {
    final actions =
        <({String keyId, IconData icon, String label, VoidCallback onTap})>[
          (
            keyId: 'Barcode scan',
            icon: Icons.qr_code_scanner_rounded,
            label: _t(context, 'Scan a barcode'),
            onTap: _scanBarcode,
          ),
          (
            keyId: 'Voice log',
            icon: Icons.mic_none_rounded,
            label: _t(context, 'Log with your voice'),
            onTap: _captureMealPhrase,
          ),
          (
            keyId: 'Analyze meal photo',
            icon: Icons.photo_camera_outlined,
            label: _t(context, 'Analyze a meal photo'),
            onTap: _analyzeMealImage,
          ),
          (
            keyId: 'Quick add',
            icon: Icons.add_circle_outline_rounded,
            label: _t(context, 'Quick Add'),
            onTap: _showQuickAdd,
          ),
        ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final tileWidth = (constraints.maxWidth - 24) / 4;
        var tileHeight = tileWidth / 1.18;
        final style = DefaultTextStyle.of(context).style.merge(
          const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
        );
        for (final action in actions) {
          final text = TextPainter(
            text: TextSpan(text: action.label, style: style),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          )..layout(maxWidth: tileWidth - 8);
          final requiredHeight = text.height + 22 + 5 + 16;
          if (requiredHeight > tileHeight) tileHeight = requiredHeight;
          text.dispose();
        }
        return GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: actions.length,
          crossAxisSpacing: 8,
          mainAxisExtent: tileHeight.ceilToDouble(),
          children: [
            for (final action in actions)
              _buildActionTile(
                key: Key('food-log-action-${action.keyId}'),
                icon: action.icon,
                label: action.label,
                onTap: action.onTap,
              ),
          ],
        );
      },
    );
  }
}
