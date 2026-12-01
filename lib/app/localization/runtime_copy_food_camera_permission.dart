part of 'runtime_copy_food_actions.dart';

/// Food camera feedback shown after the user chooses a camera action.
abstract final class FoodCameraPermissionRuntimeCopy {
  static const sources = <String>[
    'Device restrictions prevent BIL from using the camera.',
    'Camera access is off. You can check the camera permission in system settings.',
    'Camera permission was not granted, so the camera stayed closed.',
    'You can search for food or log it manually.',
    'You can choose a photo from your gallery or log food manually.',
    'Camera access is restricted',
  ];

  static const _rows = <String, List<String>>{
    'en': sources,
    'ar': [
      'تمنع قيود الجهاز تطبيق BIL من استخدام الكاميرا.',
      'إذن الكاميرا متوقف. يمكنك مراجعة إذن الكاميرا في إعدادات النظام.',
      'لم يُمنح إذن الكاميرا، لذلك لم تُفتح الكاميرا.',
      'يمكنك البحث عن الطعام أو تسجيله يدويًا.',
      'يمكنك اختيار صورة من المعرض أو تسجيل الطعام يدويًا.',
      'استخدام الكاميرا مقيّد',
    ],
    'fr': [
      'Les restrictions de l’appareil empêchent BIL d’utiliser l’appareil photo.',
      'L’accès à l’appareil photo est désactivé. Vous pouvez vérifier l’autorisation dans les réglages système.',
      'L’autorisation d’utiliser l’appareil photo n’a pas été accordée. L’appareil photo est resté fermé.',
      'Vous pouvez rechercher un aliment ou l’enregistrer manuellement.',
      'Vous pouvez choisir une photo dans votre galerie ou enregistrer l’aliment manuellement.',
      'L’accès à l’appareil photo est limité',
    ],
    'es': [
      'Las restricciones del dispositivo impiden que BIL use la cámara.',
      'El acceso a la cámara está desactivado. Puedes revisar el permiso en los ajustes del sistema.',
      'No se concedió el permiso de cámara, por lo que la cámara no se abrió.',
      'Puedes buscar un alimento o registrarlo manualmente.',
      'Puedes elegir una foto de tu galería o registrar el alimento manualmente.',
      'El acceso a la cámara está restringido',
    ],
    'tr': [
      'Cihaz kısıtlamaları BIL’in kamerayı kullanmasını engelliyor.',
      'Kamera erişimi kapalı. Kamera iznini sistem ayarlarından kontrol edebilirsiniz.',
      'Kamera izni verilmediği için kamera açılmadı.',
      'Yiyecek arayabilir veya elle kaydedebilirsiniz.',
      'Galerinizden bir fotoğraf seçebilir veya yiyeceği elle kaydedebilirsiniz.',
      'Kamera erişimi kısıtlı',
    ],
    'de': [
      'Geräteeinschränkungen verhindern, dass BIL die Kamera verwendet.',
      'Der Kamerazugriff ist deaktiviert. Du kannst die Berechtigung in den Systemeinstellungen prüfen.',
      'Die Kameraberechtigung wurde nicht erteilt. Die Kamera wurde deshalb nicht geöffnet.',
      'Du kannst nach Lebensmitteln suchen oder sie manuell erfassen.',
      'Du kannst ein Foto aus deiner Galerie auswählen oder das Lebensmittel manuell erfassen.',
      'Der Kamerazugriff ist eingeschränkt',
    ],
    'it': [
      'Le restrizioni del dispositivo impediscono a BIL di usare la fotocamera.',
      'L’accesso alla fotocamera è disattivato. Puoi controllare l’autorizzazione nelle impostazioni di sistema.',
      'L’autorizzazione non è stata concessa, quindi la fotocamera non è stata aperta.',
      'Puoi cercare un alimento o registrarlo manualmente.',
      'Puoi scegliere una foto dalla galleria o registrare l’alimento manualmente.',
      'L’accesso alla fotocamera è limitato',
    ],
    'pt-BR': [
      'As restrições do dispositivo impedem que o BIL use a câmera.',
      'O acesso à câmera está desativado. Você pode verificar a permissão nas configurações do sistema.',
      'A permissão da câmera não foi concedida, então a câmera não foi aberta.',
      'Você pode pesquisar um alimento ou registrá-lo manualmente.',
      'Você pode escolher uma foto da galeria ou registrar o alimento manualmente.',
      'O acesso à câmera está restrito',
    ],
    'pt-PT': [
      'As restrições do dispositivo impedem o BIL de utilizar a câmara.',
      'O acesso à câmara está desativado. Pode verificar a permissão nas definições do sistema.',
      'A permissão da câmara não foi concedida, pelo que a câmara não foi aberta.',
      'Pode pesquisar um alimento ou registá-lo manualmente.',
      'Pode escolher uma fotografia da galeria ou registar o alimento manualmente.',
      'O acesso à câmara está limitado',
    ],
    'ur': [
      'ڈیوائس کی پابندیاں BIL کو کیمرا استعمال کرنے سے روکتی ہیں۔',
      'کیمرے تک رسائی بند ہے۔ آپ سسٹم کی ترتیبات میں کیمرے کی اجازت دیکھ سکتے ہیں۔',
      'کیمرے کی اجازت نہیں ملی، اس لیے کیمرا نہیں کھلا۔',
      'آپ کھانا تلاش کر سکتے ہیں یا اسے دستی طور پر درج کر سکتے ہیں۔',
      'آپ اپنی گیلری سے تصویر منتخب کر سکتے ہیں یا کھانا دستی طور پر درج کر سکتے ہیں۔',
      'کیمرے تک رسائی محدود ہے',
    ],
    'fa': [
      'محدودیت‌های دستگاه مانع استفادهٔ BIL از دوربین می‌شوند.',
      'دسترسی به دوربین خاموش است. می‌توانید مجوز دوربین را در تنظیمات سیستم بررسی کنید.',
      'مجوز دوربین داده نشد، بنابراین دوربین باز نشد.',
      'می‌توانید غذا را جستجو کنید یا آن را دستی ثبت کنید.',
      'می‌توانید عکسی از گالری انتخاب کنید یا غذا را دستی ثبت کنید.',
      'دسترسی به دوربین محدود است',
    ],
    'hi': [
      'डिवाइस की पाबंदियाँ BIL को कैमरा इस्तेमाल करने से रोकती हैं।',
      'कैमरे की पहुँच बंद है। आप सिस्टम की सेटिंग में कैमरे की अनुमति देख सकते हैं।',
      'कैमरे की अनुमति नहीं मिली, इसलिए कैमरा नहीं खुला।',
      'आप खाने को खोज सकते हैं या उसे मैन्युअल रूप से दर्ज कर सकते हैं।',
      'आप गैलरी से फ़ोटो चुन सकते हैं या खाना मैन्युअल रूप से दर्ज कर सकते हैं।',
      'कैमरे की पहुँच सीमित है',
    ],
    'id': [
      'Pembatasan perangkat mencegah BIL menggunakan kamera.',
      'Akses kamera dinonaktifkan. Anda dapat memeriksa izin kamera di pengaturan sistem.',
      'Izin kamera tidak diberikan sehingga kamera tidak dibuka.',
      'Anda dapat mencari makanan atau mencatatnya secara manual.',
      'Anda dapat memilih foto dari galeri atau mencatat makanan secara manual.',
      'Akses kamera dibatasi',
    ],
    'ms': [
      'Sekatan peranti menghalang BIL daripada menggunakan kamera.',
      'Akses kamera dimatikan. Anda boleh menyemak kebenaran kamera dalam tetapan sistem.',
      'Kebenaran kamera tidak diberikan, jadi kamera tidak dibuka.',
      'Anda boleh mencari makanan atau merekodkannya secara manual.',
      'Anda boleh memilih foto daripada galeri atau merekod makanan secara manual.',
      'Akses kamera dihadkan',
    ],
    'ja': [
      '端末の制限により、BILはカメラを使用できません。',
      'カメラへのアクセスがオフです。システム設定でカメラの権限を確認できます。',
      'カメラの使用が許可されなかったため、カメラは開きませんでした。',
      '食品を検索するか、手動で記録できます。',
      'ギャラリーから写真を選ぶか、食品を手動で記録できます。',
      'カメラへのアクセスが制限されています',
    ],
    'ko': [
      '기기 제한으로 BIL에서 카메라를 사용할 수 없습니다.',
      '카메라 접근이 꺼져 있습니다. 시스템 설정에서 카메라 권한을 확인할 수 있습니다.',
      '카메라 권한이 부여되지 않아 카메라가 열리지 않았습니다.',
      '음식을 검색하거나 직접 기록할 수 있습니다.',
      '갤러리에서 사진을 선택하거나 음식을 직접 기록할 수 있습니다.',
      '카메라 접근이 제한되어 있습니다',
    ],
    'zh-Hans': [
      '设备限制使 BIL 无法使用相机。',
      '相机访问已关闭。你可以在系统设置中查看相机权限。',
      '未授予相机权限，因此没有打开相机。',
      '你可以搜索食物或手动记录。',
      '你可以从相册选择照片，也可以手动记录食物。',
      '相机访问受限',
    ],
    'zh-Hant': [
      '裝置限制使 BIL 無法使用相機。',
      '相機存取已關閉。你可以在系統設定中查看相機權限。',
      '未授予相機權限，因此沒有開啟相機。',
      '你可以搜尋食物或手動記錄。',
      '你可以從相簿選擇照片，也可以手動記錄食物。',
      '相機存取受限',
    ],
    'ru': [
      'Ограничения устройства не позволяют BIL использовать камеру.',
      'Доступ к камере выключен. Разрешение можно проверить в системных настройках.',
      'Разрешение на использование камеры не предоставлено, поэтому камера не открылась.',
      'Вы можете найти еду или записать её вручную.',
      'Вы можете выбрать фото из галереи или записать еду вручную.',
      'Доступ к камере ограничен',
    ],
    'bn': [
      'ডিভাইসের বিধিনিষেধের কারণে BIL ক্যামেরা ব্যবহার করতে পারছে না।',
      'ক্যামেরা অ্যাক্সেস বন্ধ। সিস্টেম সেটিংসে ক্যামেরার অনুমতি দেখতে পারেন।',
      'ক্যামেরার অনুমতি দেওয়া হয়নি, তাই ক্যামেরা খোলা হয়নি।',
      'আপনি খাবার খুঁজতে পারেন বা নিজে লিখে রেকর্ড করতে পারেন।',
      'আপনি গ্যালারি থেকে ছবি বেছে নিতে পারেন বা নিজে লিখে খাবার রেকর্ড করতে পারেন।',
      'ক্যামেরা অ্যাক্সেস সীমাবদ্ধ',
    ],
    'vi': [
      'Các hạn chế trên thiết bị ngăn BIL sử dụng camera.',
      'Quyền truy cập camera đã tắt. Bạn có thể kiểm tra quyền camera trong phần cài đặt hệ thống.',
      'Quyền camera chưa được cấp nên camera không mở.',
      'Bạn có thể tìm kiếm thực phẩm hoặc ghi lại thủ công.',
      'Bạn có thể chọn ảnh từ thư viện hoặc ghi lại thực phẩm thủ công.',
      'Quyền truy cập camera bị hạn chế',
    ],
    'th': [
      'ข้อจำกัดของอุปกรณ์ทำให้ BIL ใช้กล้องไม่ได้',
      'การเข้าถึงกล้องปิดอยู่ คุณตรวจสอบสิทธิ์ใช้กล้องได้ในการตั้งค่าระบบ',
      'ไม่ได้รับสิทธิ์ใช้กล้อง จึงไม่ได้เปิดกล้อง',
      'คุณค้นหาอาหารหรือบันทึกด้วยตนเองได้',
      'คุณเลือกรูปจากแกลเลอรีหรือบันทึกอาหารด้วยตนเองได้',
      'การเข้าถึงกล้องถูกจำกัด',
    ],
    'pl': [
      'Ograniczenia urządzenia uniemożliwiają aplikacji BIL korzystanie z aparatu.',
      'Dostęp do aparatu jest wyłączony. Uprawnienia można sprawdzić w ustawieniach systemowych.',
      'Nie udzielono uprawnień do aparatu, dlatego go nie otwarto.',
      'Możesz wyszukać produkt spożywczy lub zapisać go ręcznie.',
      'Możesz wybrać zdjęcie z galerii lub ręcznie zapisać jedzenie.',
      'Dostęp do aparatu jest ograniczony',
    ],
    'nl': [
      'Door apparaatbeperkingen kan BIL de camera niet gebruiken.',
      'Cameratoegang staat uit. Je kunt de cameramachtiging controleren in de systeeminstellingen.',
      'Er is geen cameramachtiging verleend, dus de camera ging niet open.',
      'Je kunt naar eten zoeken of het handmatig bijhouden.',
      'Je kunt een foto uit je galerij kiezen of eten handmatig bijhouden.',
      'Cameratoegang is beperkt',
    ],
    'uk': [
      'Обмеження пристрою не дозволяють BIL використовувати камеру.',
      'Доступ до камери вимкнено. Дозвіл можна перевірити в системних налаштуваннях.',
      'Дозвіл на використання камери не надано, тому камера не відкрилася.',
      'Ви можете знайти їжу або записати її вручну.',
      'Ви можете вибрати фото з галереї або записати їжу вручну.',
      'Доступ до камери обмежено',
    ],
  };

  static String? resolve(String source, String localeTag) {
    final index = sources.indexOf(source);
    if (index < 0) return null;
    final tag = BilLocalePolicy.canonicalSupportedTag(localeTag);
    return _rows[tag]?[index];
  }

  static bool get balanced =>
      _rows.length == FoodActionRuntimeCopy.supported.length &&
      _rows.keys.every(FoodActionRuntimeCopy.supported.contains) &&
      _rows.values.every(
        (row) =>
            row.length == sources.length &&
            row.every((value) => value.trim().isNotEmpty),
      );
}
