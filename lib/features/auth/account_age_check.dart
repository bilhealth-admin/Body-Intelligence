import 'package:flutter/material.dart';

import '../../shared/widgets/calendar/bil_crystal_date_picker.dart';
import '../onboarding/domain/adult_eligibility.dart';
import '../onboarding/onboarding_runtime_copy.dart';

enum BilEmailChallengeKind { otp, signup }

/// Verification resumes the email request that actually succeeded in this flow.
final class BilEmailChallenge {
  const BilEmailChallenge(this.email, this.kind);

  final String email;
  final BilEmailChallengeKind kind;
}

/// Checks this attempt on-device without saving or returning the date of birth.
Future<bool> confirmAccountAdultEligibility(BuildContext context) async {
  final locale = Localizations.localeOf(context);
  final now = DateUtils.dateOnly(DateTime.now());
  final date = await showBilCrystalDatePicker(
    context: context,
    firstDate: DateTime(now.year - BilAdultEligibility.maximumSupportedAge - 1),
    lastDate: now,
    currentDate: now,
    initialEntryMode: DatePickerEntryMode.input,
    helpText: OnboardingRuntimeCopy.resolve('Date of birth', locale),
  );
  if (!context.mounted || date == null) return false;
  if (BilAdultEligibility.isEligibleBirthDate(date, on: now)) return true;

  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        OnboardingRuntimeCopy.resolve(
          'BIL is available only to adults aged 18 or older.',
          locale,
        ),
      ),
    ),
  );
  return false;
}
