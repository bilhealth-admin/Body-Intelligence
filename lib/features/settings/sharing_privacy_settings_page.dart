import '../community/presentation/community_copy.dart';
import '../nutrition/presentation/meal_vision_estimate_consent.dart';
import '../nutrition/presentation/gemini_vision_copy.dart';
import '../../shared/widgets/bil_pearl_feature_welcome.dart';
import 'dart:async';

import '../../shared/widgets/bil_pearl_material.dart';
import '../../shared/widgets/bil_navigation_feedback.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/analytics/bil_local_launch_preview_runtime.dart';
import '../../app/localization/app_localizations.dart';
import '../../app/localization/runtime_copy.dart';
import '../../app/localization/runtime_copy_cloud_sync.dart';
import '../../app/router/bil_safe_return_button.dart';
import '../../app/theme/bil_semantic_icons.dart';
import '../../shared/widgets/bil_premium_trust_surface.dart';
import '../cloud_platform/presentation/cloud_sync_consent_summary.dart';
import '../cloud_platform/presentation/cloud_restore_scope_controls.dart';
import '../cloud_platform/presentation/cloud_restore_conflict_controls.dart';
import '../cloud_platform/providers/cloud_manual_sync_status_provider.dart';
import '../cloud_platform/providers/cloud_sync_providers.dart';
import '../cloud_platform/services/cloud_manual_sync_service.dart';
import '../cloud_platform/services/cloud_sync_consent_repository.dart';
import '../profile/providers/user_profile_provider.dart';
import '../specialist/specialist_share_settings_tile.dart';
import '../nutrition/presentation/meal_vision_consent_gate.dart';
import 'cloud_sync_status_presentation.dart';
import 'device_permission_status_section.dart';
import 'reference_settings_copy.dart';
import '../visual_2026/bil_calm_visual_scope.dart';

part 'sharing_privacy_cloud_sync_tile.dart';

String _privacyText(BuildContext context, String key) {
  final locale = Localizations.localeOf(context);
  return RuntimeCopy.resolve(key, locale.toLanguageTag()) ??
      _privacyCopy[locale.languageCode]?[key] ??
      context.strings.text(key);
}

const _diarySharingValues = {'private', 'friends', 'public', 'locked'};

String normalizeDiarySharingPreference(String? value) =>
    _diarySharingValues.contains(value) ? value! : 'private';

String diarySharingSummaryCopyKey(String value) => switch (value) {
  'friends' => 'Friends only',
  'public' => 'Public',
  'locked' => 'Locked with a key',
  _ => 'Private',
};

final diarySharingSummaryProvider = StreamProvider.autoDispose<String>((ref) {
  return ref
      .watch(preferencesRepositoryProvider)
      .watch('diary.sharing')
      .map(normalizeDiarySharingPreference);
});

const _privacyCopy = <String, Map<String, String>>{
  'en': {
    'Sharing': 'Sharing',
    'Cloud sync and restore': 'Cloud sync and restore',
    'Restore options': 'Restore options',
    'Photo and AI privacy': 'Photo and AI privacy',
    'Data access': 'Data access',
    'Policies & support': 'Policies & support',
    'Diary sharing': 'Diary sharing',
    'Profile visibility': 'Profile visibility',
    'Allow people to find me': 'Allow people to find me',
    'Show my activity to friends': 'Show my activity to friends',
    'Private': 'Private',
    'Public': 'Public',
    'Friends only': 'Friends only',
    'Terms of service': 'Terms of service',
    'Privacy policy': 'Privacy policy',
    'Manage personalization preferences': 'Manage personalization preferences',
    'Sharing and email settings': 'Sharing and email settings',
    'Contact support': 'Contact support',
    'Trust & support': 'Trust & support',
    'Email settings': 'Email settings',
    'Facebook settings': 'Facebook settings',
    'Google settings': 'Google settings',
    'Export my data': 'Export my data',
    'Saved plan data': 'Saved plan data',
    'Export could not be opened': 'Export could not be opened',
    'Change password': 'Change password',
    'Encrypted cloud sync': 'Encrypted cloud sync',
    'Sync profile, weight and water across your devices. Nutrition stays local until supported.':
        'Sync profile, weight and water across your devices. Nutrition stays local until supported.',
    'Sign in to manage cloud sync.': 'Sign in to manage cloud sync.',
    'Premium is required to turn on cloud sync.':
        'Premium is required to turn on cloud sync.',
    'Cloud sync is temporarily unavailable.':
        'Cloud sync is temporarily unavailable.',
    'Checking cloud sync…': 'Checking cloud sync…',
    'Turn on encrypted cloud sync?': 'Turn on encrypted cloud sync?',
    'BIL encrypts profile, weight and water before cloud storage. You can turn sync off at any time.':
        'BIL encrypts profile, weight and water before cloud storage. You can turn sync off at any time.',
    'Cancel': 'Cancel',
    'Turn on': 'Turn on',
    'Cloud sync preference updated.': 'Cloud sync preference updated.',
    'Could not update cloud sync. Try again.':
        'Could not update cloud sync. Try again.',
    'Sync now': 'Sync now',
    'Run a one-time encrypted sync now.': 'Run a one-time encrypted sync now.',
    'Encrypted cloud sync completed.': 'Encrypted cloud sync completed.',
    'Cloud sync could not run. Check consent and internet.':
        'Cloud sync could not run. Check consent and internet.',
  },
  'ar': {
    'Sharing': 'المشاركة',
    'Cloud sync and restore': 'المزامنة السحابية والاستعادة',
    'Restore options': 'خيارات الاستعادة',
    'Photo and AI privacy': 'خصوصية الصور والذكاء الاصطناعي',
    'Data access': 'الوصول إلى البيانات',
    'Policies & support': 'السياسات والدعم',
    'Diary sharing': 'مشاركة اليوميات',
    'Profile visibility': 'ظهور الملف الشخصي',
    'Allow people to find me': 'السماح للآخرين بالعثور عليّ',
    'Show my activity to friends': 'إظهار نشاطي للأصدقاء',
    'Private': 'خاص',
    'Public': 'عام',
    'Friends only': 'الأصدقاء فقط',
    'Terms of service': 'شروط الاستخدام',
    'Privacy policy': 'سياسة الخصوصية',
    'Manage personalization preferences': 'إدارة تفضيلات التخصيص',
    'Sharing and email settings': 'إعدادات المشاركة والبريد',
    'Contact support': 'التواصل مع الدعم',
    'Trust & support': 'الثقة والمساعدة',
    'Email settings': 'إعدادات البريد الإلكتروني',
    'Facebook settings': 'إعدادات Facebook',
    'Google settings': 'إعدادات Google',
    'Export my data': 'تصدير بياناتي',
    'Saved plan data': 'بيانات الخطة المحفوظة',
    'Export could not be opened': 'تعذر فتح التصدير',
    'Change password': 'تغيير كلمة المرور',
    'Encrypted cloud sync': 'المزامنة السحابية المشفّرة',
    'Sync profile, weight and water across your devices. Nutrition stays local until supported.':
        'زامن الملف الشخصي والوزن والماء بين أجهزتك. تبقى بيانات التغذية محلية حتى يتم دعمها.',
    'Sign in to manage cloud sync.': 'سجّل الدخول لإدارة المزامنة السحابية.',
    'Premium is required to turn on cloud sync.':
        'يلزم Premium لتشغيل المزامنة السحابية.',
    'Cloud sync is temporarily unavailable.':
        'المزامنة السحابية غير متاحة مؤقتًا.',
    'Checking cloud sync…': 'جارٍ التحقق من المزامنة السحابية…',
    'Turn on encrypted cloud sync?': 'تشغيل المزامنة السحابية المشفّرة؟',
    'BIL encrypts profile, weight and water before cloud storage. You can turn sync off at any time.':
        'يشفّر BIL الملف الشخصي والوزن والماء قبل التخزين السحابي. يمكنك إيقاف المزامنة في أي وقت.',
    'Cancel': 'إلغاء',
    'Turn on': 'تشغيل',
    'Cloud sync preference updated.': 'تم تحديث تفضيل المزامنة السحابية.',
    'Could not update cloud sync. Try again.':
        'تعذر تحديث المزامنة السحابية. حاول مرة أخرى.',
    'Sync now': 'مزامنة الآن',
    'Run a one-time encrypted sync now.': 'شغّل مزامنة مشفّرة لمرة واحدة الآن.',
    'Encrypted cloud sync completed.': 'اكتملت المزامنة السحابية المشفّرة.',
    'Cloud sync could not run. Check consent and internet.':
        'تعذر تشغيل المزامنة. تحقق من الموافقة والاتصال بالإنترنت.',
  },
  'fr': {
    'Sharing': 'Partage',
    'Cloud sync and restore': 'Synchronisation cloud et restauration',
    'Restore options': 'Options de restauration',
    'Photo and AI privacy': 'Confidentialité des photos et de l’IA',
    'Data access': 'Accès aux données',
    'Policies & support': 'Politiques et assistance',
    'Diary sharing': 'Partage du journal',
    'Profile visibility': 'Visibilité du profil',
    'Allow people to find me': 'Autoriser les autres à me trouver',
    'Show my activity to friends': 'Afficher mon activité à mes amis',
    'Private': 'Privé',
    'Public': 'Public',
    'Friends only': 'Amis uniquement',
    'Terms of service': 'Conditions d’utilisation',
    'Privacy policy': 'Politique de confidentialité',
    'Manage personalization preferences':
        'Gérer les préférences de personnalisation',
    'Sharing and email settings': 'Paramètres de partage et d’e-mail',
    'Contact support': 'Contacter le support',
    'Trust & support': 'Confiance et assistance',
    'Email settings': 'Paramètres des e-mails',
    'Facebook settings': 'Paramètres Facebook',
    'Google settings': 'Paramètres Google',
    'Export my data': 'Exporter mes données',
    'Saved plan data': 'Données du plan enregistré',
    'Export could not be opened': 'Impossible d’ouvrir l’exportation',
    'Change password': 'Modifier le mot de passe',
    'Encrypted cloud sync': 'Synchronisation cloud chiffrée',
    'Sync profile, weight and water across your devices. Nutrition stays local until supported.':
        'Synchronisez profil, poids et eau entre vos appareils. La nutrition reste locale jusqu’à sa prise en charge.',
    'Sign in to manage cloud sync.':
        'Connectez-vous pour gérer la synchronisation cloud.',
    'Premium is required to turn on cloud sync.':
        'Premium est requis pour activer la synchronisation cloud.',
    'Cloud sync is temporarily unavailable.':
        'La synchronisation cloud est temporairement indisponible.',
    'Checking cloud sync…': 'Vérification de la synchronisation cloud…',
    'Turn on encrypted cloud sync?':
        'Activer la synchronisation cloud chiffrée ?',
    'BIL encrypts profile, weight and water before cloud storage. You can turn sync off at any time.':
        'BIL chiffre le profil, le poids et l’eau avant le stockage cloud. Vous pouvez désactiver la synchronisation à tout moment.',
    'Cancel': 'Annuler',
    'Turn on': 'Activer',
    'Cloud sync preference updated.':
        'Préférence de synchronisation cloud mise à jour.',
    'Could not update cloud sync. Try again.':
        'Impossible de mettre à jour la synchronisation cloud. Réessayez.',
    'Sync now': 'Synchroniser maintenant',
    'Run a one-time encrypted sync now.':
        'Exécuter maintenant une synchronisation chiffrée unique.',
    'Encrypted cloud sync completed.':
        'Synchronisation cloud chiffrée terminée.',
    'Cloud sync could not run. Check consent and internet.':
        'La synchronisation a échoué. Vérifiez le consentement et la connexion Internet.',
  },
  'es': {
    'Sharing': 'Uso compartido',
    'Cloud sync and restore': 'Sincronización y restauración en la nube',
    'Restore options': 'Opciones de restauración',
    'Photo and AI privacy': 'Privacidad de fotos e IA',
    'Data access': 'Acceso a los datos',
    'Policies & support': 'Políticas y soporte',
    'Diary sharing': 'Compartir diario',
    'Profile visibility': 'Visibilidad del perfil',
    'Allow people to find me': 'Permitir que otras personas me encuentren',
    'Show my activity to friends': 'Mostrar mi actividad a mis amigos',
    'Private': 'Privado',
    'Public': 'Público',
    'Friends only': 'Solo amigos',
    'Terms of service': 'Términos del servicio',
    'Privacy policy': 'Política de privacidad',
    'Manage personalization preferences':
        'Gestionar preferencias de personalización',
    'Sharing and email settings': 'Ajustes de uso compartido y correo',
    'Contact support': 'Contactar con soporte',
    'Trust & support': 'Confianza y asistencia',
    'Email settings': 'Ajustes de correo',
    'Facebook settings': 'Ajustes de Facebook',
    'Google settings': 'Ajustes de Google',
    'Export my data': 'Exportar mis datos',
    'Saved plan data': 'Datos del plan guardado',
    'Export could not be opened': 'No se pudo abrir la exportación',
    'Change password': 'Cambiar contraseña',
    'Encrypted cloud sync': 'Sincronización cifrada en la nube',
    'Sync profile, weight and water across your devices. Nutrition stays local until supported.':
        'Sincroniza perfil, peso y agua entre tus dispositivos. La nutrición permanece local hasta que sea compatible.',
    'Sign in to manage cloud sync.':
        'Inicia sesión para gestionar la sincronización en la nube.',
    'Premium is required to turn on cloud sync.':
        'Se requiere Premium para activar la sincronización en la nube.',
    'Cloud sync is temporarily unavailable.':
        'La sincronización en la nube no está disponible temporalmente.',
    'Checking cloud sync…': 'Comprobando la sincronización en la nube…',
    'Turn on encrypted cloud sync?':
        '¿Activar la sincronización cifrada en la nube?',
    'BIL encrypts profile, weight and water before cloud storage. You can turn sync off at any time.':
        'BIL cifra el perfil, el peso y el agua antes del almacenamiento en la nube. Puedes desactivar la sincronización en cualquier momento.',
    'Cancel': 'Cancelar',
    'Turn on': 'Activar',
    'Cloud sync preference updated.':
        'Preferencia de sincronización en la nube actualizada.',
    'Could not update cloud sync. Try again.':
        'No se pudo actualizar la sincronización en la nube. Inténtalo de nuevo.',
    'Sync now': 'Sincronizar ahora',
    'Run a one-time encrypted sync now.':
        'Ejecuta ahora una sincronización cifrada única.',
    'Encrypted cloud sync completed.': 'Sincronización cifrada completada.',
    'Cloud sync could not run. Check consent and internet.':
        'No se pudo sincronizar. Comprueba el consentimiento y la conexión a Internet.',
  },
  'tr': {
    'Sharing': 'Paylaşım',
    'Cloud sync and restore': 'Bulut eşitleme ve geri yükleme',
    'Restore options': 'Geri yükleme seçenekleri',
    'Photo and AI privacy': 'Fotoğraf ve yapay zekâ gizliliği',
    'Data access': 'Veri erişimi',
    'Policies & support': 'Politikalar ve destek',
    'Diary sharing': 'Günlük paylaşımı',
    'Profile visibility': 'Profil görünürlüğü',
    'Allow people to find me': 'İnsanların beni bulmasına izin ver',
    'Show my activity to friends': 'Etkinliğimi arkadaşlarıma göster',
    'Private': 'Özel',
    'Public': 'Herkese açık',
    'Friends only': 'Yalnızca arkadaşlar',
    'Terms of service': 'Hizmet koşulları',
    'Privacy policy': 'Gizlilik politikası',
    'Manage personalization preferences': 'Kişiselleştirme tercihlerini yönet',
    'Sharing and email settings': 'Paylaşım ve e-posta ayarları',
    'Contact support': 'Destekle iletişime geç',
    'Trust & support': 'Güven ve destek',
    'Email settings': 'E-posta ayarları',
    'Facebook settings': 'Facebook ayarları',
    'Google settings': 'Google ayarları',
    'Export my data': 'Verilerimi dışa aktar',
    'Saved plan data': 'Kaydedilen plan verileri',
    'Export could not be opened': 'Dışa aktarma açılamadı',
    'Change password': 'Parolayı değiştir',
    'Encrypted cloud sync': 'Şifreli bulut eşitleme',
    'Sync profile, weight and water across your devices. Nutrition stays local until supported.':
        'Profil, kilo ve su verilerini cihazlarınız arasında eşitleyin. Beslenme verileri desteklenene kadar yerel kalır.',
    'Sign in to manage cloud sync.':
        'Bulut eşitlemeyi yönetmek için oturum açın.',
    'Premium is required to turn on cloud sync.':
        'Bulut eşitlemeyi açmak için Premium gerekir.',
    'Cloud sync is temporarily unavailable.':
        'Bulut eşitleme geçici olarak kullanılamıyor.',
    'Checking cloud sync…': 'Bulut eşitleme kontrol ediliyor…',
    'Turn on encrypted cloud sync?': 'Şifreli bulut eşitleme açılsın mı?',
    'BIL encrypts profile, weight and water before cloud storage. You can turn sync off at any time.':
        'BIL, bulut depolamadan önce profil, kilo ve su verilerini şifreler. Eşitlemeyi istediğiniz zaman kapatabilirsiniz.',
    'Cancel': 'İptal',
    'Turn on': 'Aç',
    'Cloud sync preference updated.': 'Bulut eşitleme tercihi güncellendi.',
    'Could not update cloud sync. Try again.':
        'Bulut eşitleme güncellenemedi. Tekrar deneyin.',
    'Sync now': 'Şimdi eşitle',
    'Run a one-time encrypted sync now.':
        'Şimdi tek seferlik şifreli eşitleme çalıştırın.',
    'Encrypted cloud sync completed.': 'Şifreli bulut eşitleme tamamlandı.',
    'Cloud sync could not run. Check consent and internet.':
        'Bulut eşitleme çalıştırılamadı. Onayı ve internet bağlantısını kontrol edin.',
  },
};

class SharingPrivacySettingsPage extends ConsumerWidget {
  const SharingPrivacySettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final copy = ReferenceSettingsCopy.of(context);
    final diarySharing = ref.watch(diarySharingSummaryProvider);
    return BilCalmVisualScope(
      builder: (context) => Scaffold(
        appBar: AppBar(
          centerTitle: true,
          leading: const BilSafeReturnButton(fallbackLocation: '/settings'),
          title: Text(copy('Sharing & Privacy')),
        ),
        body: ListView(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 24),
          children: [
            _PrivacySection(
              title: _privacyText(context, 'Sharing'),
              children: [
                ListTile(
                  key: const Key('sharing-privacy-diary-sharing'),
                  leading: const BilSemanticIconBadge(
                    kind: BilSemanticIconKind.notes,
                  ),
                  title: Text(_privacyText(context, 'Diary sharing')),
                  subtitle: diarySharing.when(
                    data: (value) => Text(
                      _privacyText(context, diarySharingSummaryCopyKey(value)),
                    ),
                    loading: () => null,
                    error: (_, _) => Text(context.strings.text('Unavailable')),
                  ),
                  trailing: const _PrivacyChevron(),
                  onTap: () => context.push('/settings/diary/sharing'),
                ),
                const SpecialistShareSettingsTile(),
                if (bilLocalLaunchPreviewSupported)
                  const BilLocalLaunchPreviewTile(),
                ListTile(
                  leading: const BilSemanticIconBadge(
                    kind: BilSemanticIconKind.profile,
                  ),
                  title: Text(
                    communityText(context, 'Community profile', 'ملف المجتمع'),
                  ),
                  subtitle: Text(_privacyText(context, 'Profile visibility')),
                  trailing: const _PrivacyChevron(),
                  onTap: () => context.push('/community/profile'),
                ),
                ListTile(
                  leading: const BilSemanticIconBadge(
                    kind: BilSemanticIconKind.friends,
                  ),
                  title: Text(
                    communityText(
                      context,
                      'Friends and requests',
                      'الأصدقاء والطلبات',
                    ),
                  ),
                  subtitle: Text(
                    _privacyText(context, 'Allow people to find me'),
                  ),
                  trailing: const _PrivacyChevron(),
                  onTap: () => context.push('/community/connections'),
                ),
              ],
            ),
            _PrivacySection(
              title: _privacyText(context, 'Cloud sync and restore'),
              children: [
                const _CloudSyncConsentTile(),
                ExpansionTile(
                  key: const PageStorageKey('sharing-privacy-restore-options'),
                  maintainState: true,
                  title: Text(_privacyText(context, 'Restore options')),
                  leading: const BilSemanticIconBadge(
                    kind: BilSemanticIconKind.synchronization,
                  ),
                  shape: const Border(),
                  collapsedShape: const Border(),
                  children: const [CloudRestoreScopeControls()],
                ),
                const CloudRestoreConflictControls(),
              ],
            ),
            if (DevicePermissionStatusSection.isSupported)
              DevicePermissionStatusSection(
                onManageHealth: () => context.push('/connected-health'),
              ),
            _PrivacySection(
              title: _privacyText(context, 'Photo and AI privacy'),
              children: [
                const _MealVisionConsentTile(),
                if (const bool.fromEnvironment('BIL_GEMINI_PHOTO_ESTIMATES_V2'))
                  const _MealVisionConsentTile(estimates: true),
              ],
            ),
            _PrivacySection(
              title: _privacyText(context, 'Data access'),
              children: [
                ListTile(
                  leading: const BilSemanticIconBadge(
                    kind: BilSemanticIconKind.export,
                  ),
                  title: Text(_privacyText(context, 'Export my data')),
                  trailing: const _PrivacyChevron(),
                  onTap: () => context.push('/settings/local-export'),
                ),
                ListTile(
                  leading: const BilSemanticIconBadge(
                    kind: BilSemanticIconKind.export,
                  ),
                  title: Text(
                    Localizations.localeOf(context).languageCode == 'ar'
                        ? 'استيراد وتصدير سجل التقدّم'
                        : context.strings.text(
                            'Import and export progress history',
                          ),
                  ),
                  trailing: const _PrivacyChevron(),
                  onTap: () =>
                      context.push('/settings/progress-history-transfer'),
                ),
                ListTile(
                  key: const Key('privacy-saved-plan-data'),
                  leading: const BilSemanticIconBadge(
                    kind: BilSemanticIconKind.export,
                  ),
                  title: Text(_privacyText(context, 'Saved plan data')),
                  trailing: const _PrivacyChevron(),
                  onTap: () => context.push('/smart-plan?privacy=1'),
                ),
              ],
            ),
            _PrivacySection(
              title: _privacyText(context, 'Policies & support'),
              children: [
                ListTile(
                  leading: const BilSemanticIconBadge(
                    kind: BilSemanticIconKind.legal,
                  ),
                  title: Text(_privacyText(context, 'Terms of service')),
                  trailing: const _PrivacyChevron(),
                  onTap: () => context.push('/legal/terms'),
                ),
                ListTile(
                  leading: const BilSemanticIconBadge(
                    kind: BilSemanticIconKind.privacy,
                  ),
                  title: Text(_privacyText(context, 'Privacy policy')),
                  trailing: const _PrivacyChevron(),
                  onTap: () => context.push('/legal/privacy'),
                ),
                ListTile(
                  leading: const BilSemanticIconBadge(
                    kind: BilSemanticIconKind.support,
                  ),
                  title: Text(_privacyText(context, 'Trust & support')),
                  trailing: const _PrivacyChevron(),
                  onTap: () => context.push('/trust-support'),
                ),
                ListTile(
                  leading: const BilSemanticIconBadge(
                    kind: BilSemanticIconKind.preferences,
                  ),
                  title: Text(
                    _privacyText(context, 'Manage personalization preferences'),
                  ),
                  trailing: const _PrivacyChevron(),
                  onTap: () => context.push('/advertising-privacy'),
                ),
                ListTile(
                  leading: const BilSemanticIconBadge(
                    kind: BilSemanticIconKind.notifications,
                    iconOverride: Icons.mail_outline_rounded,
                    appleIconOverride: Icons.mail_outline_rounded,
                  ),
                  title: Text(_privacyText(context, 'Email settings')),
                  trailing: const _PrivacyChevron(),
                  onTap: () => context.push('/settings/email'),
                ),
                ListTile(
                  leading: const BilSemanticIconBadge(
                    kind: BilSemanticIconKind.support,
                  ),
                  title: Text(_privacyText(context, 'Contact support')),
                  trailing: const _PrivacyChevron(),
                  onTap: () => launchUrl(
                    Uri(scheme: 'mailto', path: 'privacy@bilhealth.com'),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PrivacySection extends StatelessWidget {
  const _PrivacySection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4, bottom: 5),
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          BilPearlMaterialCard(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            semanticContainer: false,
            child: Column(children: children),
          ),
        ],
      ),
    );
  }
}

class _PrivacyChevron extends StatelessWidget {
  const _PrivacyChevron();

  @override
  Widget build(BuildContext context) =>
      const BilNavigationFeedback(child: Icon(Icons.chevron_right_rounded));
}

class _MealVisionConsentTile extends StatefulWidget {
  const _MealVisionConsentTile({this.estimates = false});
  final bool estimates;

  @override
  State<_MealVisionConsentTile> createState() => _MealVisionConsentTileState();
}

class _MealVisionConsentTileState extends State<_MealVisionConsentTile> {
  late final SupabaseClient? _client = mealVisionConsentClient();
  bool _saving = false;
  Future<bool> _load() => widget.estimates
      ? loadMealVisionEstimateConsent()
      : loadMealVisionConsent();
  late Future<bool> _current = _load();
  StreamSubscription<AuthState>? _auth;
  int _ownerEpoch = 0;

  @override
  void initState() {
    super.initState();
    var deliveredOwner = _client?.auth.currentUser?.id;
    _auth = _client?.auth.onAuthStateChange.listen((state) {
      final nextOwner = state.session?.user.id;
      if (nextOwner != deliveredOwner && mounted) {
        setState(() {
          _ownerEpoch++;
          _saving = false;
          _current = _load();
        });
      }
      deliveredOwner = nextOwner;
    });
  }

  @override
  void dispose() {
    unawaited(_auth?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    key: ValueKey(_ownerEpoch),
    future: _current,
    builder: (context, snapshot) {
      return BilPremiumConsentToggle(
        controlKey: Key(
          widget.estimates
              ? 'gemini-nutrition-estimates-consent'
              : 'meal-vision-ai-consent',
        ),
        icon: Icons.image_search_rounded,
        compact: true,
        value: snapshot.data ?? false,
        onChanged:
            snapshot.hasData && !_saving && _client?.auth.currentUser != null
            ? _setConsent
            : null,
        // Keep the initial async lookup static/disabled; reserve the
        // progress spinner for an actual user-initiated save.
        loading: _saving,
        title: widget.estimates
            ? geminiEstimateCopy(context, 2)
            : _privacyText(context, 'Google Gemini meal-photo consent'),
        subtitle: widget.estimates
            ? geminiEstimateCopy(context, 3)
            : _privacyText(
                context,
                'Only when enabled, a selected photo, app language, and technical request metadata may be sent to Google’s third-party AI service to suggest food. Turn it off to stop new uploads.',
              ),
      );
    },
  );

  Future<void> _setConsent(bool next) async {
    final epoch = _ownerEpoch;
    final owner = _client?.auth.currentUser?.id;
    setState(() => _saving = true);
    final saved = widget.estimates
        ? next
              ? await ensureMealVisionEstimateConsent(
                  context,
                  isCurrent: () =>
                      mounted &&
                      epoch == _ownerEpoch &&
                      owner == _client?.auth.currentUser?.id,
                )
              : await revokeMealVisionEstimateConsent()
        : next
        ? await ensureMealVisionConsent(context)
        : await revokeMealVisionConsent();
    if (!mounted ||
        epoch != _ownerEpoch ||
        owner != _client?.auth.currentUser?.id) {
      return;
    }
    setState(() {
      _saving = false;
      _current = _load();
    });
    if (!next && !saved) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_privacyText(context, 'Could not save changes.')),
        ),
      );
    }
  }
}
