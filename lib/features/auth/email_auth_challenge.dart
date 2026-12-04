enum BilEmailChallengeKind { otp, signup }

/// Verification resumes the email request that actually succeeded in this flow.
final class BilEmailChallenge {
  const BilEmailChallenge(this.email, this.kind);

  final String email;
  final BilEmailChallengeKind kind;
}
