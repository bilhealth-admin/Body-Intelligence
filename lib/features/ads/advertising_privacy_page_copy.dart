part of 'advertising_privacy_page.dart';

const _copy = <String, _AdPrivacyCopy>{
  'en': _AdPrivacyCopy(
    title: 'Advertising privacy',
    intro: 'You control whether the Free plan may show contextual ads.',
    unavailableTitle: 'Advertising is not active',
    unavailableBody:
        'No ad request is made until a reviewed production provider is configured.',
    declineTitle: 'Do not show ads',
    declineBody: 'This choice can be changed later.',
    contextualTitle: 'Allow contextual ads on Free',
    contextualBody: 'Non-personalized ads only on general discovery surfaces.',
    error: 'Your choice could not be saved. No ad request was made.',
    entryAllowed: 'Contextual, non-personalized ads on Free.',
    entryBlocked: 'Ad requests are not permitted.',
    loadError: 'Your saved advertising choice could not be loaded.',
    loadErrorBody:
        'Controls stay unavailable to avoid replacing an unread choice.',
    retry: 'Retry',
  ),
  'ar': _AdPrivacyCopy(
    title: 'خصوصية الإعلانات',
    intro: 'أنت تتحكم في السماح للخطة المجانية بعرض إعلانات سياقية.',
    unavailableTitle: 'الإعلانات غير مفعلة',
    unavailableBody: 'لن يُرسل أي طلب إعلان حتى تهيئة مزود إنتاج تمت مراجعته.',
    declineTitle: 'عدم عرض الإعلانات',
    declineBody: 'يمكن تغيير هذا الخيار لاحقًا.',
    contextualTitle: 'السماح بإعلانات سياقية في الخطة المجانية',
    contextualBody: 'إعلانات غير مخصصة على أسطح الاستكشاف العامة فقط.',
    error: 'تعذر حفظ اختيارك. لم يُرسل أي طلب إعلان.',
    entryAllowed: 'إعلانات سياقية غير مخصصة في الخطة المجانية.',
    entryBlocked: 'لا يُسمح بطلب الإعلانات.',
    loadError: 'تعذر تحميل اختيارك الإعلاني المحفوظ.',
    loadErrorBody:
        'تظل عناصر التحكم غير متاحة حتى لا يُستبدل اختيار تعذرت قراءته.',
    retry: 'إعادة المحاولة',
  ),
  'fr': _AdPrivacyCopy(
    title: 'Confidentialité publicitaire',
    intro: 'Vous contrôlez les publicités contextuelles du forfait Gratuit.',
    unavailableTitle: 'Publicité inactive',
    unavailableBody:
        'Aucune requête n’est envoyée avant la configuration d’un fournisseur de production approuvé.',
    declineTitle: 'Ne pas afficher de publicité',
    declineBody: 'Ce choix peut être modifié plus tard.',
    contextualTitle: 'Autoriser les publicités contextuelles',
    contextualBody: 'Uniquement non personnalisées sur les écrans généraux.',
    error:
        'Impossible d’enregistrer votre choix. Aucune requête publicitaire n’a été envoyée.',
    entryAllowed: 'Publicités contextuelles non personnalisées sur Gratuit.',
    entryBlocked: 'Les requêtes publicitaires ne sont pas autorisées.',
    loadError: 'Impossible de charger votre choix publicitaire enregistré.',
    loadErrorBody:
        'Les contrôles restent indisponibles pour ne pas remplacer un choix illisible.',
    retry: 'Réessayer',
  ),
  'es': _AdPrivacyCopy(
    title: 'Privacidad publicitaria',
    intro: 'Tú controlas los anuncios contextuales del plan Gratis.',
    unavailableTitle: 'La publicidad no está activa',
    unavailableBody:
        'No se solicita ningún anuncio hasta configurar un proveedor de producción revisado.',
    declineTitle: 'No mostrar anuncios',
    declineBody: 'Puedes cambiar esta opción más adelante.',
    contextualTitle: 'Permitir anuncios contextuales',
    contextualBody: 'Solo anuncios no personalizados en áreas generales.',
    error: 'No se pudo guardar tu elección. No se solicitó ningún anuncio.',
    entryAllowed: 'Anuncios contextuales no personalizados en Gratis.',
    entryBlocked: 'No se permiten solicitudes de anuncios.',
    loadError: 'No se pudo cargar tu elección publicitaria guardada.',
    loadErrorBody:
        'Los controles no están disponibles para evitar reemplazar una elección que no pudo leerse.',
    retry: 'Reintentar',
  ),
  'tr': _AdPrivacyCopy(
    title: 'Reklam gizliliği',
    intro: 'Ücretsiz plandaki bağlamsal reklamları siz kontrol edersiniz.',
    unavailableTitle: 'Reklamlar etkin değil',
    unavailableBody:
        'İncelenmiş üretim sağlayıcısı yapılandırılmadan reklam isteği gönderilmez.',
    declineTitle: 'Reklam gösterme',
    declineBody: 'Bu seçimi daha sonra değiştirebilirsiniz.',
    contextualTitle: 'Bağlamsal reklamlara izin ver',
    contextualBody: 'Yalnızca genel alanlarda kişiselleştirilmemiş reklamlar.',
    error: 'Seçiminiz kaydedilemedi. Reklam isteği gönderilmedi.',
    entryAllowed: 'Ücretsiz planda kişiselleştirilmemiş bağlamsal reklamlar.',
    entryBlocked: 'Reklam isteklerine izin verilmiyor.',
    loadError: 'Kayıtlı reklam tercihiniz yüklenemedi.',
    loadErrorBody:
        'Okunamayan bir tercihin üzerine yazılmaması için denetimler kullanılamaz.',
    retry: 'Yeniden dene',
  ),
};
