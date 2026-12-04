"""Windows-safe structural checks. Apple compiler and paired Watch QA remain required."""
from pathlib import Path
import json
import plistlib
import re
import sys
import unittest
sys.dont_write_bytecode=True
from verify_wearable_diary_structure import project

IOS=Path(__file__).resolve().parents[1]
def uid(n):return f'B1251203000000000000{n:04X}'

class WatchComplicationStructure(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.objects=project()['objects']

    def sources(self,phase):return {self.objects[b]['fileRef'] for b in self.objects[phase]['files']}

    def test_separate_watch_widget_target_uses_matching_bundle_prefix_and_minimum(self):
        target=self.objects[uid(0x400)]
        self.assertEqual(target['name'],'BILWatchDiaryWidget')
        self.assertEqual(target['productType'],'com.apple.product-type.app-extension')
        self.assertEqual(self.sources(uid(0x402)),{uid(1),uid(2)})
        for n in [0x410,0x411,0x412]:
            config=self.objects[uid(n)]
            settings=config['buildSettings']
            self.assertEqual(settings['SDKROOT'],'watchos')
            self.assertEqual(settings['WATCHOS_DEPLOYMENT_TARGET'],'9.0')
            self.assertEqual(settings['APPLICATION_EXTENSION_API_ONLY'],'YES')
            self.assertEqual(settings['PRODUCT_BUNDLE_IDENTIFIER'],'com.bilhealth.bodyintelligencelog.watchkitapp.DiaryWidget')
            self.assertEqual(config['baseConfigurationReference'],uid(5))

    def test_extension_embeds_inside_watch_app_and_not_phone(self):
        watch=self.objects['B12412030000000000000400']
        phone=self.objects['97C146ED1CF9000F007C117D']
        self.assertIn(uid(0x405),watch['buildPhases'])
        self.assertNotIn(uid(0x405),phone['buildPhases'])
        self.assertIn(uid(0x407),watch['dependencies'])
        self.assertNotIn(uid(0x407),phone['dependencies'])
        self.assertEqual(self.objects[uid(0x407)]['target'],uid(0x400))
        copy=self.objects[uid(0x405)]
        self.assertEqual(copy['dstSubfolderSpec'],'13')
        self.assertEqual(copy['dstPath'],'')
        self.assertEqual(copy['files'],[uid(0x108)])
        self.assertEqual(self.objects[uid(0x108)]['fileRef'],uid(7))

    def test_url_helper_and_native_fixtures_compile_into_only_appropriate_targets(self):
        self.assertIn(uid(2),self.sources('B12412030000000000000402'))
        self.assertTrue({uid(2),uid(8)}.issubset(self.sources('331C807D294A63A400263BE5')))
        self.assertNotIn(uid(2),self.sources('97C146EA1CF9000F007C117D'))
        fixtures=(IOS/'RunnerTests/BILWatchDiaryLaunchTests.swift').read_text()
        self.assertEqual(len(re.findall(r'func test\w+\(',fixtures)),4)
        self.assertIn('amountMl=250',fixtures)
        self.assertIn('ownerId=other',fixtures)

    def test_watch_only_scheme_and_exact_navigation_allowlist(self):
        watch=plistlib.loads((IOS/'BILWatch/Info.plist').read_bytes())
        self.assertEqual(watch['CFBundleURLTypes'][0]['CFBundleURLSchemes'],['bilwatch'])
        phone=plistlib.loads((IOS/'Runner/Info.plist').read_bytes())
        schemes=[scheme for row in phone.get('CFBundleURLTypes',[]) for scheme in row.get('CFBundleURLSchemes',[])]
        self.assertNotIn('bilwatch',schemes)
        helper=(IOS/'BILWatchDiaryWidget/BILWatchDiaryLaunch.swift').read_text()
        self.assertIn('switch url.absoluteString',helper)
        self.assertIn('case "bilwatch://diary": self = .diary',helper)
        self.assertIn('case "bilwatch://water": self = .water',helper)
        self.assertIn('default: return nil',helper)
        app=(IOS/'BILWatch/BILWatchApp.swift').read_text()
        handler=app[app.index('.onOpenURL { url in'):app.index('\n        }',app.index('.onOpenURL { url in'))]
        self.assertNotIn('session.',handler)
        self.assertIn('BILWatchDiaryLaunch(url: url)',handler)
        self.assertIn('proxy.scrollTo(launchDestination.anchor',app)
        self.assertIn('.id(BILWatchDiaryLaunch.water.anchor)',app)

    def test_widget_is_static_value_free_and_navigation_only(self):
        widget=(IOS/'BILWatchDiaryWidget/BILWatchDiaryWidget.swift').read_text()
        self.assertEqual(widget.count('.widgetURL('),1)
        self.assertIn('.widgetURL(BILWatchDiaryLaunch.water.url)',widget)
        self.assertIn('policy: .never',widget)
        entry=re.search(r'private struct BILWatchDiaryEntry: TimelineEntry \{(.*?)\n\}',widget,re.S)
        self.assertIsNotNone(entry)
        self.assertEqual(entry.group(1).strip(),'let date: Date')
        for forbidden in ['WatchConnectivity','HealthKit','UserDefaults','FileManager','URLSession','AppIntent',
                          'amountMl','waterMl','remainingKcal','nutrition','transferUserInfo','Button(']:
            self.assertNotIn(forbidden,widget)
        self.assertIn('.accessibilityLabel(Text("watch.complication.name"))',widget)

    def test_supported_accessory_families_have_watch9_safe_background(self):
        widget=(IOS/'BILWatchDiaryWidget/BILWatchDiaryWidget.swift').read_text()
        self.assertIn('.supportedFamilies([.accessoryCircular, .accessoryInline, .accessoryRectangular])',widget)
        self.assertIn('if #available(watchOS 10.0, *)',widget)
        self.assertIn('AccessoryWidgetBackground()',widget)
        self.assertIn('Text("BIL")',widget)

    def test_25_locales_reuse_authored_diary_and_water_copy(self):
        variants=self.objects[uid(6)]['children']
        self.assertEqual(len(variants),25)
        widget=(IOS/'BILTodayWidget/BILTodayWidget.swift').read_text(encoding='utf-8')
        blocks=re.findall(r'"([a-z]{2}(?:-[A-Za-z]+)?)": \.init\((.*?)\n\s*\),',widget,re.S)
        self.assertEqual(len(blocks),25)
        for locale,body in blocks:
            def value(field):return json.loads(re.search(r'\b'+field+r': ("(?:\\.|[^"\\])*")',body).group(1))
            path=IOS/f'BILWatchDiaryWidget/{locale}.lproj/Localizable.strings'
            pairs=re.findall(r'^("(?:\\.|[^"\\])*") = ("(?:\\.|[^"\\])*");$',path.read_text(encoding='utf-8'),re.M)
            values={json.loads(k):json.loads(v) for k,v in pairs}
            self.assertEqual(len(values),3)
            self.assertEqual(values['watch.complication.name'],'BIL · '+value('openDiary'))
            self.assertEqual(values['watch.complication.open_diary'],value('openDiary'))
            self.assertEqual(values['watch.complication.water'],value('water'))
        for ref in variants:self.assertTrue((IOS/'BILWatchDiaryWidget'/self.objects[ref]['path']).is_file())

    def test_privacy_and_separate_profile_are_explicit_without_shared_storage(self):
        info=plistlib.loads((IOS/'BILWatchDiaryWidget/Info.plist').read_bytes())
        self.assertEqual(info['NSExtension']['NSExtensionPointIdentifier'],'com.apple.widgetkit-extension')
        self.assertEqual(info['CFBundleVersion'],'$(FLUTTER_BUILD_NUMBER)')
        privacy=plistlib.loads((IOS/'BILWatchDiaryWidget/PrivacyInfo.xcprivacy').read_bytes())
        self.assertFalse(privacy['NSPrivacyTracking'])
        self.assertEqual(privacy['NSPrivacyCollectedDataTypes'],[])
        self.assertEqual(privacy['NSPrivacyAccessedAPITypes'],[])
        config=(IOS/'Flutter/WatchDiaryWidget.xcconfig').read_text()
        self.assertIn('DEVELOPMENT_TEAM = 43F9Y5Y96K',config)
        self.assertIn('$(BIL_WATCH_DIARY_WIDGET_PROFILE)',config)
        for n in [0x410,0x411,0x412]:self.assertEqual(self.objects[uid(n)]['buildSettings']['CODE_SIGN_ENTITLEMENTS'],'')

    def test_new_swift_delimiters_are_balanced_not_a_compiler_claim(self):
        for path in ['BILWatchDiaryWidget/BILWatchDiaryWidget.swift','BILWatchDiaryWidget/BILWatchDiaryLaunch.swift','RunnerTests/BILWatchDiaryLaunchTests.swift']:
            source=(IOS/path).read_text(encoding='utf-8')
            source=re.sub(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\])*"','',source,flags=re.S)
            stack=[]
            for char in source:
                if char in '{([':stack.append(char)
                elif char in '})]':
                    self.assertTrue(stack,path)
                    self.assertEqual(stack.pop(),{'}':'{',')':'(',']':'['}[char],path)
            self.assertFalse(stack,path)

if __name__=='__main__':unittest.main(verbosity=2)
