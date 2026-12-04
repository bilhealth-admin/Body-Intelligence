"""Host-side structural acceptance only; this does not compile Swift or run WCSession."""
from pathlib import Path
import ast
import json
import plistlib
import re
import struct
import unittest
import xml.etree.ElementTree as ET

IOS = Path(__file__).resolve().parents[1]
PREFIX = 'B1241203000000000000'

def uid(n): return f'{PREFIX}{n:04X}'

class OpenStep:
    def __init__(self, text):
        pattern = r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\])*"|[{}()=;,]|[^\s{}()=;,]+'
        self.tokens = [x for x in re.findall(pattern, text, re.S)
                       if not x.startswith('//') and not x.startswith('/*')]
        self.pos = 0

    def take(self, expected=None):
        value = self.tokens[self.pos]
        self.pos += 1
        if expected is not None and value != expected: raise ValueError((expected,value))
        return value

    def value(self):
        value = self.take()
        if value == '{':
            result = {}
            while self.tokens[self.pos] != '}':
                key = self.value()
                if key in result: raise ValueError('Duplicate key: '+key)
                self.take('=')
                result[key] = self.value()
                self.take(';')
            self.take('}')
            return result
        if value == '(':
            result = []
            while self.tokens[self.pos] != ')':
                result.append(self.value())
                if self.tokens[self.pos] == ',': self.take(',')
                elif self.tokens[self.pos] != ')': raise ValueError('Array delimiter')
            self.take(')')
            return result
        return json.loads(value) if value.startswith('"') else value

def project(path=IOS/'Runner.xcodeproj/project.pbxproj'):
    parser = OpenStep(path.read_text(encoding='utf-8'))
    value = parser.value()
    assert parser.pos == len(parser.tokens)
    return value

class WatchStructure(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.project = project()
        cls.objects = cls.project['objects']

    def source_refs(self, phase):
        return {self.objects[b]['fileRef'] for b in self.objects[phase]['files']}

    def test_project_is_parseable_and_all_object_references_exist(self):
        text = (IOS/'Runner.xcodeproj/project.pbxproj').read_text(encoding='utf-8')
        refs = set(re.findall(r'\b[A-Fa-f0-9]{24}\b', text))
        self.assertFalse(refs-set(self.objects))
        self.assertEqual(len(uid(0x400)),24)

    def test_watch_companion_target_versions_resources_and_embedding(self):
        target = self.objects[uid(0x400)]
        self.assertEqual(target['name'],'BILWatch')
        self.assertEqual(target['productType'],'com.apple.product-type.application')
        self.assertEqual(self.source_refs(uid(0x402)),{uid(n) for n in [1,2,3,6,7]} | {'B12512030000000000000002'})
        runner = self.objects['97C146ED1CF9000F007C117D']
        self.assertIn(uid(0x405),runner['buildPhases'])
        self.assertIn(uid(0x407),runner['dependencies'])
        self.assertEqual(self.objects[uid(0x407)]['target'],uid(0x400))
        self.assertEqual(self.objects[uid(0x405)]['dstPath'],'$(CONTENTS_FOLDER_PATH)/Watch')
        for n in [0x410,0x411,0x412]:
            settings = self.objects[uid(n)]['buildSettings']
            self.assertEqual(settings['SDKROOT'],'watchos')
            self.assertEqual(settings['WATCHOS_DEPLOYMENT_TARGET'],'9.0')
            self.assertEqual(settings['PRODUCT_BUNDLE_IDENTIFIER'],'com.bilhealth.bodyintelligencelog.watchkitapp')
            self.assertEqual(self.objects[uid(n)]['baseConfigurationReference'],uid(9))
        info = plistlib.loads((IOS/'BILWatch/Info.plist').read_bytes())
        self.assertTrue(info['WKApplication'])
        self.assertFalse(info['WKRunsIndependentlyOfCompanionApp'])
        self.assertEqual(info['WKCompanionAppBundleIdentifier'],'com.bilhealth.bodyintelligencelog')
        self.assertEqual(info['CFBundleVersion'],'$(FLUTTER_BUILD_NUMBER)')
        scheme = ET.parse(IOS/'Runner.xcodeproj/xcshareddata/xcschemes/BILWatch.xcscheme')
        self.assertTrue(all(e.attrib['BlueprintIdentifier']==uid(0x400) for e in scheme.iter('BuildableReference')))

    def test_phone_channel_registration_and_non_destructive_scoped_drain(self):
        self.assertTrue({uid(n) for n in [1,2,3,4,5]}.issubset(self.source_refs('97C146EA1CF9000F007C117D')))
        bridge = (IOS/'Runner/BILWearableDiaryBridge.swift').read_text()
        for method in ['available','drain','reply','acknowledge','requestsChanged','bil/wearable_diary']:
            self.assertIn('"'+method+'"',bridge)
        self.assertIn('case "available": result(WCSession.isSupported())',bridge)
        native = (IOS/'Runner/BILWearableDiaryPhoneSession.swift').read_text()
        self.assertIn('mailbox.inbox.map { ["peer": mailbox.peer, "body": $0.body] }',native)
        self.assertIn('watchDirectory == directory',native)
        self.assertIn('next.peer == peer',native)
        self.assertIn('next.acknowledge(id)',native)
        delegate = (IOS/'Runner/AppDelegate.swift').read_text()
        self.assertIn('BILWearableDiaryPhoneSession.shared.start()',delegate)
        self.assertIn('BILWearableDiaryBridge.register(with:',delegate)

    def test_resources_cover_exact_25_locales_with_matching_nonempty_keys(self):
        resources = list((IOS/'BILWatch').glob('*.lproj/Localizable.strings'))
        self.assertEqual(len(resources),25)
        def entries(path):
            pairs = re.findall(r'^("(?:\\.|[^"\\])*") = ("(?:\\.|[^"\\])*");$',path.read_text(encoding='utf-8'),re.M)
            result = {json.loads(k):json.loads(v) for k,v in pairs}
            self.assertEqual(len(pairs),len(result))
            self.assertTrue(all(result.values()))
            return result
        expected = set(entries(IOS/'BILWatch/en.lproj/Localizable.strings'))
        self.assertEqual(len(expected),44)
        for path in resources: self.assertEqual(set(entries(path)),expected,path.parent.name)
        variants = self.objects[uid(11)]['children']
        self.assertEqual(len(variants),25)
        for ref in variants: self.assertTrue((IOS/'BILWatch'/self.objects[ref]['path']).is_file())

    def test_shared_protocol_ticket_queue_and_background_work_seams(self):
        wire = (IOS/'WearableDiaryShared/BILWearableDiaryProtocol.swift').read_text()
        queues = (IOS/'WearableDiaryShared/BILWearableDiaryQueues.swift').read_text()
        session = (IOS/'BILWatch/BILWatchSession.swift').read_text()
        app = (IOS/'BILWatch/BILWatchApp.swift').read_text()
        self.assertIn('static let maximumBodyBytes = 8192',wire)
        self.assertIn('dayTicket: ticket.dayTicket, occurredAtMs: instant',queues)
        self.assertIn('instant >= dayStartsAtMs && instant < dayEndsAtMs',wire)
        self.assertIn('if response.status == "retry" { lastStatus = "retry"; return true }',queues)
        update=session[session.index('private func update('):session.index('\n  func flush()')]
        success=update[update.index('do {'):update.index('} catch')]
        self.assertLess(success.index('try store.save(next)'),success.index('state = next'))
        self.assertLess(success.index('state = next'),success.index('flush()'))
        self.assertIn('session.transferUserInfo(message)',session)
        self.assertIn('.backgroundTask(.watchConnectivity)',app)
        self.assertIn('!session.hasContentPending',session)
        for amount in ['250','350','500']: self.assertIn(amount,app)

    def test_protection_and_privacy_declaration(self):
        source = (IOS/'WearableDiaryShared/BILWearableDiaryStore.swift').read_text()
        self.assertIn('values.isExcludedFromBackup = true',source)
        self.assertIn('.completeFileProtectionUntilFirstUserAuthentication',source)
        privacy = plistlib.loads((IOS/'BILWatch/PrivacyInfo.xcprivacy').read_bytes())
        self.assertFalse(privacy['NSPrivacyTracking'])
        self.assertEqual(privacy['NSPrivacyAccessedAPITypes'][0]['NSPrivacyAccessedAPITypeReasons'],['C617.1'])

    def test_native_behavior_fixtures_are_in_runner_tests_not_claimed_executed(self):
        self.assertIn(uid(13),self.source_refs('331C807D294A63A400263BE5'))
        fixtures = (IOS/'RunnerTests/BILWearableDiaryTests.swift').read_text(encoding='utf-8')
        self.assertEqual(len(re.findall(r'func test\w+\(',fixtures)),25)
        for evidence in ['end - 1','at: end)','requiresDayRefresh','mailbox.acknowledge','must-never-be-stored']:
            self.assertIn(evidence,fixtures)

    def test_snapshot_delivery_is_live_unlocked_and_durable_receipts_value_free(self):
        phone = (IOS/'Runner/BILWearableDiaryPhoneSession.swift').read_text()
        watch = (IOS/'BILWatch/BILWatchSession.swift').read_text()
        wire = (IOS/'WearableDiaryShared/BILWearableDiaryProtocol.swift').read_text()
        queues = (IOS/'WearableDiaryShared/BILWearableDiaryQueues.swift').read_text()
        for guard in ['UIApplication.shared.applicationState == .active','UIApplication.shared.isProtectedDataAvailable',
                      'session.isReachable','DispatchQueue.main.asyncAfter(deadline: .now() + 3)',
                      'func sessionReachabilityDidChange','reply["accepted"] as? Bool == true']:
            self.assertIn(guard,phone)
        self.assertIn('guard response.isDurableReceipt else',queues)
        self.assertIn('dayTicket == nil && dayStartsAtMs == nil && dayEndsAtMs == nil && waterMl == nil',wire)
        self.assertIn('receive(message, allowSnapshot: true)',watch)
        self.assertIn('replyHandler(["accepted":',watch)
        self.assertIn('response.isDurableReceipt || allowSnapshot',watch)
        self.assertIn('acceptedResponseIds.contains(response.id)',queues)

    def test_existing_brand_icon_bytes_and_size(self):
        watch = IOS/'BILWatch/Assets.xcassets/AppIcon.appiconset/BILWatchIcon.png'
        original = IOS/'Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png'
        data = watch.read_bytes()
        self.assertEqual(data,original.read_bytes())
        self.assertEqual(struct.unpack('>II',data[16:24]),(1024,1024))

    def test_optional_nutrition_capability_wire_and_durable_exclusion(self):
        wire = (IOS/'WearableDiaryShared/BILWearableDiaryProtocol.swift').read_text()
        queues = (IOS/'WearableDiaryShared/BILWearableDiaryQueues.swift').read_text()
        self.assertIn('var nutritionV: Int?',wire)
        self.assertEqual(queues.count('nutritionV: 1'),2)
        self.assertIn('nutritionV != 1 || !["pair", "refresh"].contains(type)',wire)
        self.assertIn('var nutrition: BILWearableDiaryNutrition?',wire)
        self.assertIn('waterMl == nil && nutrition == nil',wire)
        self.assertIn('case expiresAtMs, remainingKcal, carbsGrams, proteinGrams, fatGrams',wire)
        self.assertIn(r'Set(all.allKeys.map(\.stringValue)).isSubset',wire)
        self.assertIn('expiresAtMs > 0, expiresAtMs <= dayEndsAtMs',wire)
        self.assertIn('$0.isFinite && $0 >= 0',wire)
        self.assertIn('request.nutritionV != 1',queues)

    def test_nutrition_is_foreground_memory_only_and_adds_no_native_target(self):
        wire = (IOS/'WearableDiaryShared/BILWearableDiaryProtocol.swift').read_text()
        queues = (IOS/'WearableDiaryShared/BILWearableDiaryQueues.swift').read_text()
        session = (IOS/'BILWatch/BILWatchSession.swift').read_text()
        app = (IOS/'BILWatch/BILWatchApp.swift').read_text()
        self.assertIn('struct BILWearableDiaryLiveNutrition {',wire)
        self.assertNotRegex(queues,r'var nutrition\s*:')
        self.assertIn('guard wasPending else { return }',wire)
        self.assertIn('foreground && storageReady',session)
        self.assertIn('if active { resume() } else { clearNutrition() }',session)
        self.assertIn('RunLoop.main.add(timer, forMode: .common)',session)
        self.assertIn('if !reachable { clearNutrition() }',session)
        self.assertIn('if phase == .active, let value = session.visibleNutrition',app)
        for field in ['remainingKcal','carbsGrams','proteinGrams','fatGrams']:
            self.assertIn('value.'+field,app)
        self.assertIn('session.foregroundChanged(value == .active)',app)
        self.assertIn('UnitMass.grams',app)
        targets={o['name'] for o in self.objects.values() if o.get('isa')=='PBXNativeTarget'}
        self.assertEqual(targets,{'Runner','RunnerTests','BILTodayWidget','BILWatch','BILWatchDiaryWidget'})

    def test_nutrition_localizations_exactly_reuse_widget_terminology(self):
        widget=(IOS/'BILTodayWidget/BILTodayWidget.swift').read_text(encoding='utf-8')
        blocks=re.findall(r'"([a-z]{2}(?:-[A-Za-z]+)?)": \.init\((.*?)\n\s*\),',widget,re.S)
        self.assertEqual(len(blocks),25)
        mapping={'caloriesFormat':'remaining_format','carbs':'carbs','protein':'protein','fat':'fat'}
        for locale,body in blocks:
            resource=(IOS/f'BILWatch/{locale}.lproj/Localizable.strings').read_text(encoding='utf-8')
            for field,key in mapping.items():
                match=re.search(r'\b'+field+r': ("(?:\\.|[^"\\])*")',body)
                self.assertIsNotNone(match)
                literal=json.dumps('watch.nutrition.'+key,ensure_ascii=False)+' = '+match.group(1)+';'
                self.assertIn(literal,resource,locale)

    def test_quick_calorie_wire_ticket_and_queue_contract(self):
        wire=(IOS/'WearableDiaryShared/BILWearableDiaryProtocol.swift').read_text()
        queues=(IOS/'WearableDiaryShared/BILWearableDiaryQueues.swift').read_text()
        self.assertEqual(queues.count('quickCalorieV: 1'),2)
        self.assertIn('quickCalorieV != 1 || !["pair", "refresh"].contains(type)',wire)
        self.assertIn('(1...10000).contains(amountKcal)',wire)
        self.assertIn('["breakfast", "lunch", "dinner", "snack"].contains(mealType)',wire)
        self.assertIn('nutrition == nil && quickCalorieV == nil',wire)
        self.assertIn('let quickCalorieV: Int?',wire)
        self.assertIn('ticket == review.ticket, ticket.quickCalorieV == 1',queues)
        self.assertIn('amountKcal: review.amountKcal, mealType: review.mealType',queues)
        self.assertIn('case ("calories", "stored")',queues)
        command=queues[queues.index('mutating func calories('):queues.index('private mutating func append(')]
        self.assertNotIn('nutritionV:',command)
        self.assertNotIn('quickCalorieV:',command)

    def test_quick_calorie_ui_uses_native_controls_and_confirms_before_queue(self):
        app=(IOS/'BILWatch/BILWatchApp.swift').read_text()
        session=(IOS/'BILWatch/BILWatchSession.swift').read_text()
        self.assertIn('Stepper(value: $amountKcal, in: 1...10000, step: 1)',app)
        self.assertIn('Picker("watch.quick.meal", selection: $mealType)',app)
        self.assertIn('.alert("watch.quick.review", isPresented: $confirming, presenting: review)',app)
        self.assertLess(app.index('.alert("watch.quick.review"'),app.index('session.calories(confirmed)'))
        self.assertIn('guard !submitting else { return }',app)
        self.assertIn('watch-quick-calories-amount',app)
        self.assertIn('watch-quick-calories-meal',app)
        self.assertIn('state.ticket == review.ticket',session)
        self.assertIn('clearNutrition() // No stale remaining/macros',session)
        success=session[session.index('private func update('):session.index('\n  func flush()')]
        self.assertLess(success.index('try store.save(next)'),success.index('state = next'))
        self.assertLess(success.index('state = next'),success.index('flush()'))

    def test_quick_calorie_labels_reuse_bil_authored_copy_in_all_locales(self):
        localization=IOS.parent/'lib/app/localization'
        rows=(localization/'runtime_copy_nutrition_goal_schedule_rows.dart').read_text(encoding='utf-8')
        expected={}
        for locale,body in re.findall(r"'([^']+)': <String>\[(.*?)\n  \]",rows,re.S):
            values=ast.literal_eval('['+body+']')
            expected[locale]={key:values[slot] for slot,key in [(7,'calories'),(14,'review'),(15,'breakfast'),(16,'lunch'),(17,'dinner'),(18,'snack')]}
        expected['en']={'calories':'Calories','review':'Save','breakfast':'Breakfast','lunch':'Lunch','dinner':'Dinner','snack':'Snack'}
        self.assertEqual(len(expected),25)
        def read_map(text,key):
            found=re.search(r'''(?m)^    (["'])'''+re.escape(key)+r'''\1:\s*\{(.*?)^    \},''',text,re.S)
            return {} if not found else ast.literal_eval('{'+found.group(2)+'}')
        for source,key in [('Quick Add','title'),('Meal type','meal'),('Confirm','confirm'),('Cancel','cancel')]:
            values={}
            for name in ['runtime_copy_primary.dart','runtime_copy_smart_plan.dart','runtime_copy_extended.dart']:
                values.update(read_map((localization/name).read_text(encoding='utf-8'),source))
            for locale in expected:expected[locale][key]=values[locale]
        for locale,values in expected.items():
            resource=(IOS/f'BILWatch/{locale}.lproj/Localizable.strings').read_text(encoding='utf-8')
            for key,value in values.items():
                self.assertIn(json.dumps('watch.quick.'+key,ensure_ascii=False)+' = '+json.dumps(value,ensure_ascii=False)+';',resource,locale)

    def test_owned_swift_delimiters_are_balanced_without_claiming_compilation(self):
        # Catches accidental structural editing errors on Windows; XCTest and
        # the Apple compiler remain required to validate Swift types/APIs.
        paths=['WearableDiaryShared/BILWearableDiaryProtocol.swift','WearableDiaryShared/BILWearableDiaryQueues.swift',
               'BILWatch/BILWatchSession.swift','BILWatch/BILWatchApp.swift','RunnerTests/BILWearableDiaryTests.swift']
        for path in paths:
            source=(IOS/path).read_text(encoding='utf-8')
            stripped=re.sub(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\])*"','',source,flags=re.S)
            stack=[]
            pairs={'}':'{',')':'(',']':'['}
            for character in stripped:
                if character in '{([':stack.append(character)
                elif character in '})]':
                    self.assertTrue(stack,path)
                    self.assertEqual(stack.pop(),pairs[character],path)
            self.assertFalse(stack,path)

    def test_familiar_food_wire_bounds_and_opt_in_are_explicit(self):
        wire=(IOS/'WearableDiaryShared/BILWearableDiaryProtocol.swift').read_text()
        queues=(IOS/'WearableDiaryShared/BILWearableDiaryQueues.swift').read_text()
        self.assertIn('var familiarFoodV: Int?',wire)
        self.assertEqual(queues.count('familiarFoodV: 1'),2)
        self.assertIn('familiarFoodV != 1 || !["pair", "refresh"].contains(type)',wire)
        self.assertIn('quickCalorieV == nil && familiarFoods == nil',wire)
        self.assertIn('name.unicodeScalars.count <= 100',wire)
        self.assertIn('unit.unicodeScalars.count <= 24',wire)
        self.assertIn('offerTicket.unicodeScalars.count <= 512',wire)
        self.assertIn('quantity.isFinite, quantity > 0, quantity <= 100000',wire)
        self.assertIn('items.count <= 5',wire)
        self.assertIn('try familiarFoods?.validate(dayEndsAtMs: day.dayEndsAtMs)',wire)
        self.assertIn('request.familiarFoodV != 1',queues)

    def test_food_queue_is_token_only_and_terminal_change_requires_refresh(self):
        queues=(IOS/'WearableDiaryShared/BILWearableDiaryQueues.swift').read_text()
        header=queues[queues.index('struct BILWearableDiaryWatchQueue: Codable'):queues.index('mutating func pair(')]
        self.assertNotIn('BILWearableDiaryFamiliarFoods',header)
        self.assertNotIn('BILWearableDiaryFoodOffer',header)
        command=queues[queues.index('mutating func food('):queues.index('private mutating func append(')]
        self.assertIn('mealType: review.mealType, offerTicket: review.offer.offerTicket',command)
        for forbidden in ['review.offer.name','review.offer.quantity','review.offer.unit','review.offer.caloriesKcal',
                          'amountKcal:','amountMl:','nutritionV:','quickCalorieV:','familiarFoodV:']:
            self.assertNotIn(forbidden,command)
        self.assertIn('case ("food", "stored"): lastStatus = "food_stored"',queues)
        self.assertIn('case "food_changed": lastStatus = "food_changed"',queues)

    def test_food_offer_presentation_and_selected_sheet_clear_on_invalidation(self):
        wire=(IOS/'WearableDiaryShared/BILWearableDiaryProtocol.swift').read_text()
        session=(IOS/'BILWatch/BILWatchSession.swift').read_text()
        app=(IOS/'BILWatch/BILWatchApp.swift').read_text()
        self.assertIn('struct BILWearableDiaryLiveFamiliarFoods {',wire)
        self.assertIn('if !active { clearFamiliarFoods() }',session)
        self.assertIn('if !reachable { clearFamiliarFoods() }',session)
        self.assertIn('self?.clearFamiliarFoods()',session)
        self.assertIn('generation == familiarFoodGeneration',session)
        self.assertIn('foods.items.contains(review.offer)',session)
        self.assertIn('foods.expiresAtMs == review.expiresAtMs',session)
        self.assertIn('.onChange(of: session.familiarFoodGeneration) { _ in foodSelection = nil }',app)
        self.assertIn('if value != .active { foodSelection = nil }',app)
        food=app[app.index('private struct BILWatchFamiliarFoodView: View'):]
        self.assertLess(food.index('if current {'),food.index('Text(selection.offer.name)'))
        self.assertLess(food.index('.alert('),food.index('session.food(confirmed'))
        self.assertIn('watch-food-confirmed-portion',food)
        self.assertIn('foods.items.contains(selection.offer)',food)

    def test_food_labels_reuse_reviewed_bil_serving_empty_and_saved_terms(self):
        source=(IOS.parent/'lib/app/localization/runtime_copy_food_log.dart').read_text(encoding='utf-8')
        rows={tag:ast.literal_eval('['+body+']') for tag,body in re.findall(r"    '([^']+)': <String>\[(.*?)\n    \],",source,re.S)}
        expected={tag:{'watch.food.title':row[8],'watch.food.empty':row[1],'watch.status.food_stored':row[3]} for tag,row in rows.items()}
        expected['en']={'watch.food.title':'Choose serving','watch.food.empty':'No foods found','watch.status.food_stored':'Added to diary'}
        self.assertEqual(len(expected),25)
        for tag,values in expected.items():
            text=(IOS/f'BILWatch/{tag}.lproj/Localizable.strings').read_text(encoding='utf-8')
            for key,value in values.items():self.assertIn(json.dumps(key,ensure_ascii=False)+' = '+json.dumps(value,ensure_ascii=False)+';',text,tag)
            self.assertIn('"watch.status.food_changed" = ',text)

if __name__ == '__main__': unittest.main(verbosity=2)
