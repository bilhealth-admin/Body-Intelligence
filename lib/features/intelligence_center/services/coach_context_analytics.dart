part of 'coach_context_provider.dart';

Map<String, Object?> _coachCanonicalIntelligence(
  ProductIntelligenceOutput? canonicalOutput,
) {
  if (canonicalOutput == null) {
    return const <String, Object?>{
      'status': 'unavailable',
      'canPresent': false,
    };
  }
  return <String, Object?>{
    'status': canonicalOutput.brainResult.status.name,
    'canPresent': canonicalOutput.canPresent,
    'primaryMessage': canonicalOutput.primaryMessage,
    'explanation': canonicalOutput.explanation.take(6).toList(),
    'confidence': canonicalOutput.brainResult.confidence,
    'evidenceIds': canonicalOutput.brainResult.evidenceIds.take(12).toList(),
    'missingData': canonicalOutput.brainResult.reconciliationIssues
        .take(8)
        .toList(),
    'bodyTwin': <String, Object?>{
      'status': canonicalOutput.bodyTwinResult.status.name,
      'canProceed': canonicalOutput.bodyTwinResult.canProceed,
      'integrityIssues': canonicalOutput.bodyTwinResult.integrityIssues
          .take(8)
          .toList(),
    },
    'adaptiveTdeeKcal': canonicalOutput.adaptiveTdeeKcal,
    'plateauRisk': canonicalOutput.plateauRisk,
    'physiologicalNoise': <String, Object?>{
      'observedScaleChangeKg':
          canonicalOutput.noiseEstimate.observedScaleChangeKg,
      'estimatedTissueChangeKg':
          canonicalOutput.noiseEstimate.estimatedTissueChangeKg,
      'waterAndGlycogenNoiseKg':
          canonicalOutput.noiseEstimate.waterAndGlycogenNoiseKg,
      'confidence': canonicalOutput.noiseEstimate.confidence,
    },
    'forecast': canonicalOutput.forecast
        .take(4)
        .map(
          (point) => <String, Object?>{
            'days': point.days,
            'projectedWeightKg': point.projectedWeightKg,
            'projectedTissueChangeKg': point.projectedTissueChangeKg,
            'confidence': point.confidence,
          },
        )
        .toList(growable: false),
    if (canonicalOutput.brainResult.selectedAction case final action?)
      'oneBestAction': <String, Object?>{
        'id': action.id,
        'title': action.title,
        'rationale': action.rationale,
        'confidence': action.confidence,
        'expectedBenefit': action.expectedBenefit,
        'burden': action.burden,
        'evidenceIds': action.evidenceIds.take(8).toList(),
      },
  };
}

List<Map<String, Object?>> _coachPersonalExperiments(
  Iterable<PersonalExperiment> personalExperiments,
) => personalExperiments
    .take(6)
    .map(
      (experiment) => <String, Object?>{
        'id': experiment.uuid,
        'hypothesis': experiment.hypothesis,
        'changedVariable': experiment.changedVariable,
        'requiredData': experiment.requiredData,
        'startedAt': experiment.startedAt.toUtc().toIso8601String(),
        'endsAt': experiment.endsAt.toUtc().toIso8601String(),
        'status': experiment.status,
        if (experiment.adherence != null) 'adherence': experiment.adherence,
        if (experiment.result != null) 'result': experiment.result,
        'confidence': experiment.confidence,
        'limitations': experiment.limitations,
      },
    )
    .toList(growable: false);
