import SwiftUI
import WidgetKit

private struct TodayWidgetCopy {
    let galleryName: String
    let galleryDescription: String
    let today: String
    let openDiary: String
    let refresh: String
    let logWater: String
    let water: String
    let caloriesFormat: String
    let carbs: String
    let fat: String
    let protein: String
    let updatedFormat: String

    static func forLocale(_ tag: String) -> Self {
        catalog[tag] ?? catalog["en"]!
    }

    private static let catalog: [String: Self] = [
        "ar": .init(
            galleryName: "اليوم في BIL",
            galleryDescription: "افتح يومياتك أو راجع أحدث ملخص يومي اخترت عرضه.",
            today: "اليوم", openDiary: "افتح اليوميات",
            refresh: "افتح BIL للتحديث", logWater: "سجّل الماء",
            water: "الماء", caloriesFormat: "المتبقي %@ سعرة",
            carbs: "الكربوهيدرات", fat: "الدهون", protein: "البروتين",
            updatedFormat: "آخر تحديث %@"
        ),
        "en": .init(
            galleryName: "BIL Today",
            galleryDescription: "Open your diary or see the latest Today summary you chose to show.",
            today: "Today", openDiary: "Open diary",
            refresh: "Open BIL to refresh", logWater: "Log water",
            water: "Water", caloriesFormat: "%@ kcal left",
            carbs: "Carbs", fat: "Fat", protein: "Protein",
            updatedFormat: "Updated %@"
        ),
        "fr": .init(
            galleryName: "BIL Aujourd’hui",
            galleryDescription: "Ouvrez votre journal ou consultez le dernier résumé du jour que vous avez choisi d’afficher.",
            today: "Aujourd’hui", openDiary: "Ouvrir le journal",
            refresh: "Ouvrir BIL pour actualiser", logWater: "Noter l’eau",
            water: "Eau", caloriesFormat: "%@ kcal restantes",
            carbs: "Glucides", fat: "Lipides", protein: "Protéines",
            updatedFormat: "Mis à jour à %@"
        ),
        "es": .init(
            galleryName: "Hoy en BIL",
            galleryDescription: "Abre el diario o consulta el último resumen de hoy que elegiste mostrar.",
            today: "Hoy", openDiary: "Abrir diario",
            refresh: "Abre BIL para actualizar", logWater: "Registrar agua",
            water: "Agua", caloriesFormat: "%@ kcal restantes",
            carbs: "Carbohidratos", fat: "Grasas", protein: "Proteínas",
            updatedFormat: "Actualizado a las %@"
        ),
        "tr": .init(
            galleryName: "BIL Bugün",
            galleryDescription: "Günlüğünü aç veya göstermeyi seçtiğin en son günlük özete bak.",
            today: "Bugün", openDiary: "Günlüğü aç",
            refresh: "Yenilemek için BIL’i aç", logWater: "Su kaydet",
            water: "Su", caloriesFormat: "%@ kcal kaldı",
            carbs: "Karbonhidrat", fat: "Yağ", protein: "Protein",
            updatedFormat: "Güncelleme: %@"
        ),
        "de": .init(
            galleryName: "BIL Heute",
            galleryDescription: "Öffne dein Tagebuch oder sieh dir die letzte Tagesübersicht an, die du anzeigen möchtest.",
            today: "Heute", openDiary: "Tagebuch öffnen",
            refresh: "BIL zum Aktualisieren öffnen", logWater: "Wasser eintragen",
            water: "Wasser", caloriesFormat: "Noch %@ kcal",
            carbs: "Kohlenhydrate", fat: "Fett", protein: "Eiweiß",
            updatedFormat: "Aktualisiert um %@"
        ),
        "it": .init(
            galleryName: "BIL Oggi",
            galleryDescription: "Apri il diario o visualizza l’ultimo riepilogo di oggi che hai scelto di mostrare.",
            today: "Oggi", openDiary: "Apri il diario",
            refresh: "Apri BIL per aggiornare", logWater: "Registra acqua",
            water: "Acqua", caloriesFormat: "%@ kcal rimanenti",
            carbs: "Carboidrati", fat: "Grassi", protein: "Proteine",
            updatedFormat: "Aggiornato alle %@"
        ),
        "pt-BR": .init(
            galleryName: "BIL Hoje",
            galleryDescription: "Abra o diário ou veja o resumo mais recente de hoje que você escolheu exibir.",
            today: "Hoje", openDiary: "Abrir diário",
            refresh: "Abra o BIL para atualizar", logWater: "Registrar água",
            water: "Água", caloriesFormat: "Faltam %@ kcal",
            carbs: "Carboidratos", fat: "Gorduras", protein: "Proteínas",
            updatedFormat: "Atualizado às %@"
        ),
        "pt-PT": .init(
            galleryName: "Hoje no BIL",
            galleryDescription: "Abra o diário ou veja o resumo mais recente de hoje que escolheu apresentar.",
            today: "Hoje", openDiary: "Abrir diário",
            refresh: "Abra o BIL para atualizar", logWater: "Registar água",
            water: "Água", caloriesFormat: "Restam %@ kcal",
            carbs: "Hidratos de carbono", fat: "Gorduras", protein: "Proteínas",
            updatedFormat: "Atualizado às %@"
        ),
        "ur": .init(
            galleryName: "BIL میں آج",
            galleryDescription: "اپنی ڈائری کھولیں یا آج کا تازہ ترین خلاصہ دیکھیں جسے آپ نے دکھانے کے لیے منتخب کیا۔",
            today: "آج", openDiary: "ڈائری کھولیں",
            refresh: "تازہ کرنے کے لیے BIL کھولیں", logWater: "پانی درج کریں",
            water: "پانی", caloriesFormat: "%@ کلو کیلوریز باقی",
            carbs: "کاربوہائیڈریٹس", fat: "چکنائی", protein: "پروٹین",
            updatedFormat: "آخری تازہ کاری %@"
        ),
        "fa": .init(
            galleryName: "امروز در BIL",
            galleryDescription: "دفترچه‌تان را باز کنید یا آخرین خلاصهٔ امروز را که برای نمایش انتخاب کرده‌اید، ببینید.",
            today: "امروز", openDiary: "باز کردن دفترچه",
            refresh: "برای تازه‌سازی BIL را باز کنید", logWater: "ثبت آب",
            water: "آب", caloriesFormat: "%@ کیلوکالری باقی‌مانده",
            carbs: "کربوهیدرات", fat: "چربی", protein: "پروتئین",
            updatedFormat: "آخرین به‌روزرسانی %@"
        ),
        "hi": .init(
            galleryName: "BIL में आज",
            galleryDescription: "अपनी डायरी खोलें या आज का वह नवीनतम सारांश देखें जिसे आपने दिखाने के लिए चुना है।",
            today: "आज", openDiary: "डायरी खोलें",
            refresh: "रीफ़्रेश करने के लिए BIL खोलें", logWater: "पानी दर्ज करें",
            water: "पानी", caloriesFormat: "%@ किलोकैलरी बाकी",
            carbs: "कार्बोहाइड्रेट", fat: "वसा", protein: "प्रोटीन",
            updatedFormat: "अपडेट का समय %@"
        ),
        "id": .init(
            galleryName: "Hari Ini di BIL",
            galleryDescription: "Buka buku harian atau lihat ringkasan terbaru hari ini yang Anda pilih untuk ditampilkan.",
            today: "Hari ini", openDiary: "Buka buku harian",
            refresh: "Buka BIL untuk memperbarui", logWater: "Catat air minum",
            water: "Air minum", caloriesFormat: "Sisa %@ kkal",
            carbs: "Karbohidrat", fat: "Lemak", protein: "Protein",
            updatedFormat: "Diperbarui %@"
        ),
        "ms": .init(
            galleryName: "Hari Ini dalam BIL",
            galleryDescription: "Buka diari atau lihat ringkasan terkini hari ini yang anda pilih untuk dipaparkan.",
            today: "Hari ini", openDiary: "Buka diari",
            refresh: "Buka BIL untuk memuat semula", logWater: "Catat air minuman",
            water: "Air minuman", caloriesFormat: "Baki %@ kkal",
            carbs: "Karbohidrat", fat: "Lemak", protein: "Protein",
            updatedFormat: "Dikemas kini %@"
        ),
        "ja": .init(
            galleryName: "BIL 今日",
            galleryDescription: "日記を開くか、表示を選んだ今日の最新のまとめを確認できます。",
            today: "今日", openDiary: "日記を開く",
            refresh: "BILを開いて更新", logWater: "水分を記録",
            water: "水分", caloriesFormat: "残り %@ kcal",
            carbs: "炭水化物", fat: "脂質", protein: "たんぱく質",
            updatedFormat: "最終更新 %@"
        ),
        "ko": .init(
            galleryName: "BIL 오늘",
            galleryDescription: "일지를 열거나 표시하기로 선택한 오늘의 최신 요약을 확인하세요.",
            today: "오늘", openDiary: "일지 열기",
            refresh: "BIL을 열어 새로고침", logWater: "물 섭취 기록",
            water: "물", caloriesFormat: "남은 열량 %@ kcal",
            carbs: "탄수화물", fat: "지방", protein: "단백질",
            updatedFormat: "업데이트 %@"
        ),
        "zh-Hans": .init(
            galleryName: "BIL 今日",
            galleryDescription: "打开日记，或查看你选择显示的今日最新摘要。",
            today: "今日", openDiary: "打开日记",
            refresh: "打开 BIL 刷新", logWater: "记录饮水",
            water: "饮水", caloriesFormat: "剩余 %@ 千卡",
            carbs: "碳水化合物", fat: "脂肪", protein: "蛋白质",
            updatedFormat: "更新于 %@"
        ),
        "zh-Hant": .init(
            galleryName: "BIL 今日",
            galleryDescription: "開啟日誌，或查看你選擇顯示的今日最新摘要。",
            today: "今日", openDiary: "開啟日誌",
            refresh: "開啟 BIL 重新整理", logWater: "記錄飲水",
            water: "飲水", caloriesFormat: "剩餘 %@ 大卡",
            carbs: "碳水化合物", fat: "脂肪", protein: "蛋白質",
            updatedFormat: "最後更新 %@"
        ),
        "ru": .init(
            galleryName: "Сегодня в BIL",
            galleryDescription: "Откройте дневник или посмотрите последнюю сводку за сегодня, которую вы выбрали для показа.",
            today: "Сегодня", openDiary: "Открыть дневник",
            refresh: "Откройте BIL для обновления", logWater: "Записать воду",
            water: "Вода", caloriesFormat: "Осталось %@ ккал",
            carbs: "Углеводы", fat: "Жиры", protein: "Белки",
            updatedFormat: "Обновлено в %@"
        ),
        "bn": .init(
            galleryName: "BIL-এ আজ",
            galleryDescription: "আপনার ডায়েরি খুলুন অথবা দেখানোর জন্য বেছে নেওয়া আজকের সর্বশেষ সারাংশ দেখুন।",
            today: "আজ", openDiary: "ডায়েরি খুলুন",
            refresh: "হালনাগাদ করতে BIL খুলুন", logWater: "পানি পান করার পরিমাণ লিখুন",
            water: "পানি", caloriesFormat: "%@ কিলোক্যালরি বাকি",
            carbs: "কার্বোহাইড্রেট", fat: "চর্বি", protein: "প্রোটিন",
            updatedFormat: "হালনাগাদ %@"
        ),
        "vi": .init(
            galleryName: "Hôm nay trên BIL",
            galleryDescription: "Mở nhật ký hoặc xem bản tóm tắt mới nhất hôm nay mà bạn đã chọn hiển thị.",
            today: "Hôm nay", openDiary: "Mở nhật ký",
            refresh: "Mở BIL để làm mới", logWater: "Ghi lượng nước uống",
            water: "Nước uống", caloriesFormat: "Còn %@ kcal",
            carbs: "Carbohydrat", fat: "Chất béo", protein: "Chất đạm",
            updatedFormat: "Cập nhật lúc %@"
        ),
        "th": .init(
            galleryName: "วันนี้ใน BIL",
            galleryDescription: "เปิดไดอารีหรือดูสรุปล่าสุดของวันนี้ที่คุณเลือกแสดง",
            today: "วันนี้", openDiary: "เปิดไดอารี",
            refresh: "เปิด BIL เพื่อรีเฟรช", logWater: "บันทึกการดื่มน้ำ",
            water: "น้ำ", caloriesFormat: "เหลือ %@ กิโลแคลอรี",
            carbs: "คาร์โบไฮเดรต", fat: "ไขมัน", protein: "โปรตีน",
            updatedFormat: "อัปเดต %@"
        ),
        "pl": .init(
            galleryName: "Dzisiaj w BIL",
            galleryDescription: "Otwórz dziennik lub zobacz najnowsze podsumowanie dnia, które chcesz wyświetlać.",
            today: "Dzisiaj", openDiary: "Otwórz dziennik",
            refresh: "Otwórz BIL, aby odświeżyć", logWater: "Zapisz wypitą wodę",
            water: "Woda", caloriesFormat: "Pozostało %@ kcal",
            carbs: "Węglowodany", fat: "Tłuszcz", protein: "Białko",
            updatedFormat: "Aktualizacja %@"
        ),
        "nl": .init(
            galleryName: "Vandaag in BIL",
            galleryDescription: "Open je dagboek of bekijk het laatste dagoverzicht dat je hebt gekozen om te tonen.",
            today: "Vandaag", openDiary: "Open dagboek",
            refresh: "Open BIL om te vernieuwen", logWater: "Water registreren",
            water: "Water", caloriesFormat: "Nog %@ kcal",
            carbs: "Koolhydraten", fat: "Vet", protein: "Eiwit",
            updatedFormat: "Bijgewerkt om %@"
        ),
        "uk": .init(
            galleryName: "Сьогодні в BIL",
            galleryDescription: "Відкрийте щоденник або перегляньте останній підсумок за сьогодні, який ви вибрали для показу.",
            today: "Сьогодні", openDiary: "Відкрити щоденник",
            refresh: "Відкрийте BIL для оновлення", logWater: "Записати воду",
            water: "Вода", caloriesFormat: "Залишилося %@ ккал",
            carbs: "Вуглеводи", fat: "Жири", protein: "Білки",
            updatedFormat: "Оновлено о %@"
        ),
    ]
}

private struct TodayEntry: TimelineEntry {
    let date: Date
    let snapshot: BILTodayWidgetSnapshot?
    let stale: Bool
    let localeTag: String
}

private struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry {
        TodayEntry(date: Date(), snapshot: nil, stale: false, localeTag: BILTodayWidgetStore.preferredLocale())
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let current = entry()
        if let snapshot = current.snapshot {
            let expired = TodayEntry(
                date: snapshot.expiresAt,
                snapshot: nil,
                stale: true,
                localeTag: current.localeTag
            )
            completion(Timeline(entries: [current, expired], policy: .atEnd))
        } else {
            completion(Timeline(entries: [current], policy: .never))
        }
    }

    private func entry() -> TodayEntry {
        let snapshot = BILTodayWidgetStore.read()
        return TodayEntry(
            date: Date(),
            snapshot: snapshot,
            stale: false,
            localeTag: BILTodayWidgetStore.preferredLocale(snapshot: snapshot)
        )
    }
}

private struct BILTodayWidgetView: View {
    @Environment(\.widgetFamily) private var family

    private static let today = URL(string: "bil://daily-log")!
    private static let water = URL(string: "bil://daily-log/water")!
    let entry: TodayEntry

    var body: some View {
        if #available(iOSApplicationExtension 17.0, *) {
            content.containerBackground(.fill.tertiary, for: .widget)
        } else {
            content.padding()
        }
    }

    private var copy: TodayWidgetCopy { .forLocale(entry.localeTag) }
    private var locale: Locale { Locale(identifier: entry.localeTag) }

    private var content: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(copy.today, systemImage: "calendar")
                .font(.headline)
                .lineLimit(1)
            if let snapshot = entry.snapshot {
                values(snapshot).privacySensitive()
            } else {
                Text(entry.stale ? copy.refresh : copy.openDiary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if family == .systemMedium {
                Link(destination: Self.water) {
                    Label(copy.logWater, systemImage: "drop")
                        .font(.caption.weight(.semibold))
                }
                .tint(.blue)
                .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .environment(\.locale, locale)
        .environment(\.layoutDirection, BILTodayWidgetLocale.isRightToLeft(entry.localeTag) ? .rightToLeft : .leftToRight)
        .widgetURL(Self.today)
    }

    private func values(_ snapshot: BILTodayWidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let remaining = snapshot.remainingKcal {
                Text(String(format: copy.caloriesFormat, number(Double(remaining))))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            if snapshot.carbsGrams != nil || snapshot.proteinGrams != nil || snapshot.fatGrams != nil {
                HStack(alignment: .top, spacing: 7) {
                    macro(copy.carbs, snapshot.carbsGrams)
                    macro(copy.fat, snapshot.fatGrams)
                    macro(copy.protein, snapshot.proteinGrams)
                }
            }
            if let amount = snapshot.waterAmount {
                let unit: UnitVolume = snapshot.waterUnit == "fl_oz" ? .fluidOunces : .milliliters
                let quantity = formattedMeasurement(amount, unit: unit)
                Label(quantity, systemImage: "drop")
                    .font(.caption)
                    .lineLimit(1)
                    .accessibilityLabel(Text("\(copy.water) \(quantity)"))
            }
            let time = snapshot.generatedAt.formatted(.dateTime.hour().minute().locale(locale))
            Text(String(format: copy.updatedFormat, time))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private func macro(_ name: String, _ grams: Double?) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.caption2).foregroundStyle(.secondary)
            Text(grams.map { formattedMeasurement($0, unit: UnitMass.grams) } ?? "—")
                .font(.caption2.weight(.semibold))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.68)
    }

    private func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
    }

    private func formattedMeasurement<UnitType: Dimension>(_ value: Double, unit: UnitType) -> String {
        let formatter = MeasurementFormatter()
        formatter.locale = locale
        formatter.unitStyle = .short
        formatter.unitOptions = .providedUnit
        formatter.numberFormatter.locale = locale
        formatter.numberFormatter.maximumFractionDigits = 1
        return formatter.string(from: Measurement(value: value, unit: unit))
    }
}

@main
struct BILTodayWidget: Widget {
    private let galleryCopy = TodayWidgetCopy.forLocale(BILTodayWidgetStore.preferredLocale())

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: BILTodayWidgetStore.kind, provider: TodayProvider()) { entry in
            BILTodayWidgetView(entry: entry)
        }
        .configurationDisplayName(Text(verbatim: galleryCopy.galleryName))
        .description(Text(verbatim: galleryCopy.galleryDescription))
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
