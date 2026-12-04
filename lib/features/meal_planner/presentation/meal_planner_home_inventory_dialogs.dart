part of 'meal_planner_page.dart';

class _UseStockDialog extends StatefulWidget {
  const _UseStockDialog({
    required this.item,
    required this.stock,
    required this.copy,
  });

  final PlannerGroceryItem item;
  final PlannerStockBalance stock;
  final _PlannerCopy copy;

  @override
  State<_UseStockDialog> createState() => _UseStockDialogState();
}

class _UseStockDialogState extends State<_UseStockDialog> {
  final _form = GlobalKey<FormState>();
  final _quantity = TextEditingController();

  @override
  void dispose() {
    _quantity.dispose();
    super.dispose();
  }

  void _submit() {
    if (ModalRoute.of(context)?.isCurrent != true ||
        !_form.currentState!.validate()) {
      return;
    }
    Navigator.of(context).pop(parseNutritionNumber(_quantity.text)!);
  }

  @override
  Widget build(BuildContext context) {
    final copy = widget.copy;
    final balance = widget.stock;
    final labels = _stockUseLabels[copy.language]!;
    final material = MaterialLocalizations.of(context);
    final unit = FoodPresentationLocalizer.servingUnit(
      balance.unit.name,
      copy.language,
    );
    final maximum =
        '${copy.text('atHome')} · ${_stockAmount(balance.amount, balance.unit, copy)}';
    return BilPearlMaterialAlertDialog(
      title: Text('${labels.$1} · ${widget.item.title}'),
      scrollable: true,
      content: Form(
        key: _form,
        child: TextFormField(
          key: const Key('stock-use-amount'),
          controller: _quantity,
          decoration: InputDecoration(
            labelText: '${labels.$1} ($unit)',
            helperText: maximum,
          ),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: (raw) {
            final amount = parseNutritionNumber(raw ?? '');
            if (amount == null ||
                !amount.isFinite ||
                amount <= 0 ||
                balance.amount - amount == balance.amount) {
              return _homeInventoryLabels[copy.language]!.$4;
            }
            return amount > balance.amount ? maximum : null;
          },
          onFieldSubmitted: (_) => _submit(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(material.cancelButtonLabel),
        ),
        FilledButton(
          key: const Key('confirm-stock-use'),
          onPressed: _submit,
          child: Text(labels.$1),
        ),
      ],
    );
  }
}

class _HomeInventoryDialog extends StatefulWidget {
  const _HomeInventoryDialog({
    required this.title,
    required this.copy,
    required this.amount,
    required this.expiresOn,
    required this.isStock,
    this.unit,
    this.source,
    this.stockAvailable = false,
    this.lastStockUse,
  });

  final String title;
  final _PlannerCopy copy;
  final double? amount;
  final DateTime? expiresOn;
  final bool isStock;
  final PlannerPantryUnit? unit;
  final PlannerStockSource? source;
  final bool stockAvailable;
  final PlannerStockUse? lastStockUse;

  @override
  State<_HomeInventoryDialog> createState() => _HomeInventoryDialogState();
}

class _HomeInventoryDialogState extends State<_HomeInventoryDialog> {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(
    text: widget.amount?.toString() ?? '',
  );
  late var _expiresOn = widget.expiresOn;
  late var _unit = widget.unit;
  late var _source = widget.source ?? PlannerStockSource.manual;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_form.currentState!.validate()) return;
    Navigator.of(context).pop<_HomeInventoryEdit>((
      action: _HomeInventoryAction.save,
      amount: parseNutritionNumber(_amount.text),
      expiresOn: _expiresOn,
      unit: _unit,
      source: _source,
    ));
  }

  void _closeWith(_HomeInventoryAction action) {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    Navigator.of(context).pop<_HomeInventoryEdit>((
      action: action,
      amount: null,
      unit: null,
      expiresOn: null,
      source: PlannerStockSource.manual,
    ));
  }

  Future<void> _pickExpiry(String label) async {
    final picked = await showBilCrystalDatePicker(
      context: context,
      initialDate: _expiresOn ?? DateTime.now(),
      firstDate: DateTime(1),
      lastDate: DateTime(9999, 12, 31),
      helpText: label,
    );
    if (picked != null && mounted) setState(() => _expiresOn = picked);
  }

  @override
  Widget build(BuildContext context) {
    final copy = widget.copy;
    final labels = _homeInventoryLabels[copy.language]!;
    final material = MaterialLocalizations.of(context);
    return BilPearlMaterialAlertDialog(
      title: Text(widget.title),
      scrollable: true,
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              key: const Key('home-inventory-amount'),
              controller: _amount,
              decoration: InputDecoration(
                labelText: copy.pantryText(
                  widget.isStock ? 'pantryAmount' : 'servings',
                ),
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: (raw) {
                final amount = parseNutritionNumber(raw ?? '');
                return amount == null || !amount.isFinite || amount <= 0
                    ? labels.$4
                    : null;
              },
            ),
            if (widget.isStock) ...[
              DropdownButtonFormField<PlannerPantryUnit>(
                key: const Key('home-inventory-unit'),
                initialValue: _unit,
                decoration: InputDecoration(
                  labelText: copy.pantryText('pantryUnit'),
                ),
                items: [
                  for (final unit in PlannerPantryUnit.values)
                    DropdownMenuItem(
                      value: unit,
                      child: Text(
                        FoodPresentationLocalizer.servingUnit(
                          unit.name,
                          copy.language,
                        ),
                      ),
                    ),
                ],
                onChanged: (value) => setState(() => _unit = value),
                validator: (value) =>
                    value == null ? copy.pantryText('pantryUnit') : null,
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(copy.text('purchased')),
                value: _source == PlannerStockSource.purchase,
                onChanged: (value) => setState(() {
                  _source = value == true
                      ? PlannerStockSource.purchase
                      : PlannerStockSource.manual;
                }),
              ),
            ],
            Row(
              children: [
                Expanded(
                  child: TextButton.icon(
                    key: const Key('home-inventory-expiry'),
                    onPressed: () => _pickExpiry(labels.$2),
                    icon: const Icon(Icons.calendar_today_outlined),
                    label: Text(
                      _expiresOn == null
                          ? labels.$2
                          : '${labels.$2} · ${material.formatMediumDate(_expiresOn!)}',
                    ),
                  ),
                ),
                if (_expiresOn != null)
                  IconButton(
                    tooltip: material.deleteButtonTooltip,
                    onPressed: () => setState(() => _expiresOn = null),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
            if (widget.stockAvailable)
              TextButton.icon(
                key: const Key('start-stock-use'),
                onPressed: () => _closeWith(_HomeInventoryAction.useStock),
                icon: const Icon(Icons.remove_circle_outline),
                label: Text(_stockUseLabels[copy.language]!.$1),
              ),
            if (widget.lastStockUse case final used?)
              TextButton.icon(
                key: const Key('undo-stock-use'),
                onPressed: () => _closeWith(_HomeInventoryAction.undoStockUse),
                icon: const Icon(Icons.undo),
                label: Text(
                  '${_stockUseLabels[copy.language]!.$2} · '
                  '${_stockAmount(used.amount, used.unit, copy)}',
                ),
              ),
          ],
        ),
      ),
      actions: [
        if (widget.amount != null)
          TextButton(
            onPressed: () => _closeWith(_HomeInventoryAction.remove),
            child: Text(labels.$3),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(material.cancelButtonLabel),
        ),
        FilledButton(
          key: const Key('save-home-inventory'),
          onPressed: _submit,
          child: Text(material.saveButtonLabel),
        ),
      ],
    );
  }
}

const _stockUseLabels = <String, (String, String)>{
  'en': ('Use stock', 'Undo stock use'),
  'ar': ('استخدم من المخزون', 'تراجع عن استخدام المخزون'),
  'fr': ('Utiliser le stock', 'Annuler l’utilisation'),
  'es': ('Usar existencias', 'Deshacer el uso'),
  'tr': ('Stoktan kullan', 'Kullanımı geri al'),
  'de': ('Vorrat verwenden', 'Verwendung rückgängig machen'),
  'it': ('Usa la scorta', 'Annulla l’utilizzo'),
  'pt-BR': ('Usar do estoque', 'Desfazer o uso'),
  'pt-PT': ('Usar da despensa', 'Anular a utilização'),
  'ur': ('ذخیرے سے استعمال کریں', 'استعمال واپس لیں'),
  'fa': ('از موجودی استفاده کنید', 'لغو استفاده از موجودی'),
  'hi': ('भंडार से इस्तेमाल करें', 'इस्तेमाल वापस लें'),
  'id': ('Gunakan stok', 'Urungkan penggunaan'),
  'ms': ('Gunakan stok', 'Buat asal penggunaan'),
  'ja': ('在庫を使う', '在庫の使用を取り消す'),
  'ko': ('재고 사용', '재고 사용 취소'),
  'zh-Hans': ('使用库存', '撤销库存使用'),
  'zh-Hant': ('使用庫存', '復原庫存使用'),
  'ru': ('Использовать запасы', 'Отменить использование'),
  'bn': ('মজুত থেকে ব্যবহার করুন', 'ব্যবহার বাতিল করুন'),
  'vi': ('Sử dụng đồ dự trữ', 'Hoàn tác sử dụng'),
  'th': ('ใช้ของในสต็อก', 'เลิกทำการใช้สต็อก'),
  'pl': ('Użyj zapasów', 'Cofnij użycie'),
  'nl': ('Voorraad gebruiken', 'Gebruik ongedaan maken'),
  'uk': ('Використати запас', 'Скасувати використання'),
};

const _homeInventoryLabels = <String, (String, String, String, String)>{
  'en': (
    'Leftovers',
    'Expiry date',
    'Remove',
    'Enter an amount greater than zero.',
  ),
  'ar': ('بقايا الوصفة', 'تاريخ الصلاحية', 'إزالة', 'أدخل كمية أكبر من صفر.'),
  'fr': (
    'Restes',
    'Date limite',
    'Retirer',
    'Saisissez une quantité supérieure à zéro.',
  ),
  'es': (
    'Sobras',
    'Fecha de caducidad',
    'Quitar',
    'Introduce una cantidad mayor que cero.',
  ),
  'tr': (
    'Artan porsiyonlar',
    'Son kullanma tarihi',
    'Kaldır',
    'Sıfırdan büyük bir miktar girin.',
  ),
  'de': (
    'Reste',
    'Ablaufdatum',
    'Entfernen',
    'Gib eine Menge größer als null ein.',
  ),
  'it': (
    'Avanzi',
    'Data di scadenza',
    'Rimuovi',
    'Inserisci una quantità maggiore di zero.',
  ),
  'pt-BR': (
    'Sobras',
    'Data de validade',
    'Remover',
    'Informe uma quantidade maior que zero.',
  ),
  'pt-PT': (
    'Sobras',
    'Data de validade',
    'Remover',
    'Introduza uma quantidade superior a zero.',
  ),
  'ur': (
    'بچا ہوا کھانا',
    'میعاد ختم ہونے کی تاریخ',
    'ہٹائیں',
    'صفر سے زیادہ مقدار درج کریں۔',
  ),
  'fa': (
    'غذای باقی‌مانده',
    'تاریخ انقضا',
    'حذف',
    'مقداری بیشتر از صفر وارد کنید.',
  ),
  'hi': (
    'बचा हुआ खाना',
    'समाप्ति की तारीख',
    'हटाएँ',
    'शून्य से अधिक मात्रा दर्ज करें।',
  ),
  'id': (
    'Sisa makanan',
    'Tanggal kedaluwarsa',
    'Hapus',
    'Masukkan jumlah lebih dari nol.',
  ),
  'ms': (
    'Lebihan makanan',
    'Tarikh luput',
    'Buang',
    'Masukkan jumlah lebih daripada sifar.',
  ),
  'ja': ('残りの料理', '期限', '削除', '0 より大きい量を入力してください。'),
  'ko': ('남은 음식', '유통기한', '삭제', '0보다 큰 양을 입력하세요.'),
  'zh-Hans': ('剩余餐食', '到期日期', '移除', '请输入大于零的数量。'),
  'zh-Hant': ('剩餘餐食', '到期日期', '移除', '請輸入大於零的數量。'),
  'ru': (
    'Оставшиеся порции',
    'Срок годности',
    'Удалить',
    'Введите количество больше нуля.',
  ),
  'bn': (
    'অবশিষ্ট খাবার',
    'মেয়াদ শেষের তারিখ',
    'সরান',
    'শূন্যের চেয়ে বেশি পরিমাণ লিখুন।',
  ),
  'vi': ('Phần ăn còn lại', 'Ngày hết hạn', 'Xóa', 'Nhập số lượng lớn hơn 0.'),
  'th': ('อาหารที่เหลือ', 'วันหมดอายุ', 'นำออก', 'ป้อนปริมาณมากกว่าศูนย์'),
  'pl': (
    'Pozostałe porcje',
    'Data ważności',
    'Usuń',
    'Wpisz ilość większą od zera.',
  ),
  'nl': (
    'Restjes',
    'Houdbaarheidsdatum',
    'Verwijder',
    'Voer een hoeveelheid groter dan nul in.',
  ),
  'uk': (
    'Залишки страви',
    'Термін придатності',
    'Видалити',
    'Введіть кількість, більшу за нуль.',
  ),
};
