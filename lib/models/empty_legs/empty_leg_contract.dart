class EmptyLegContractRecord {
  const EmptyLegContractRecord({
    required this.id,
    required this.uuid,
    required this.status,
    required this.templateVersion,
    required this.documentVersion,
  });

  final int? id;
  final String? uuid;
  final String status;
  final String? templateVersion;
  final int? documentVersion;

  factory EmptyLegContractRecord.fromJson(Object? value) {
    final json = _map(value);
    return EmptyLegContractRecord(
      id: _intOrNull(json['id']),
      uuid: _textOrNull(json['uuid']),
      status: _text(json['status'], fallback: 'unknown'),
      templateVersion: _textOrNull(json['template_version']),
      documentVersion: _intOrNull(json['document_version']),
    );
  }
}

class EmptyLegContractTemplateState {
  const EmptyLegContractTemplateState({required this.status, this.version});

  final String status;
  final String? version;

  factory EmptyLegContractTemplateState.fromJson(Object? value) {
    final json = _map(value);
    return EmptyLegContractTemplateState(
      status: _text(json['status'], fallback: 'not_configured'),
      version: _textOrNull(json['version']),
    );
  }
}

class EmptyLegContractActions {
  const EmptyLegContractActions({
    this.generate = false,
    this.viewDocument = false,
    this.downloadSignedDocument = false,
    this.sign = false,
  });

  final bool generate;
  final bool viewDocument;
  final bool downloadSignedDocument;
  final bool sign;

  factory EmptyLegContractActions.fromJson(Object? value) {
    final json = _map(value);
    return EmptyLegContractActions(
      generate: json['generate'] == true,
      viewDocument: json['view_document'] == true,
      downloadSignedDocument: json['download_signed_document'] == true,
      sign: json['sign'] == true,
    );
  }
}

class EmptyLegContractSignerState {
  const EmptyLegContractSignerState({required this.role, required this.status});

  final String role;
  final String status;

  bool get completed => status.toLowerCase() == 'completed';

  factory EmptyLegContractSignerState.fromJson(Object? value) {
    final json = _map(value);
    return EmptyLegContractSignerState(
      role: _text(json['role']).toLowerCase(),
      status: _text(json['status'], fallback: 'unknown').toLowerCase(),
    );
  }
}

class EmptyLegContractState {
  const EmptyLegContractState({
    required this.bookingId,
    required this.contract,
    required this.status,
    required this.template,
    required this.eligible,
    this.automaticGeneration = false,
    required this.generationStatus,
    required this.signatureStatus,
    required this.actions,
    required this.reasons,
    this.signingReasons = const [],
    required this.contractId,
    required this.documentAvailable,
    required this.signedDocumentAvailable,
    required this.snapshotIntegrity,
    required this.generatedAt,
    required this.signedAt,
    this.signers = const [],
    this.documentSnapshot,
    this.synthetic = false,
    this.commerciallyValid = true,
  });

  final int bookingId;
  final EmptyLegContractRecord? contract;
  final String status;
  final EmptyLegContractTemplateState template;
  final bool eligible;
  final bool automaticGeneration;
  final String generationStatus;
  final String signatureStatus;
  final EmptyLegContractActions actions;
  final List<String> reasons;
  final List<String> signingReasons;
  final int? contractId;
  final bool documentAvailable;
  final bool signedDocumentAvailable;
  final bool? snapshotIntegrity;
  final DateTime? generatedAt;
  final DateTime? signedAt;
  final List<EmptyLegContractSignerState> signers;
  final Map<String, dynamic>? documentSnapshot;
  final bool synthetic, commerciallyValid;

  bool get templatePending => reasons.contains('approved_template_unavailable');
  bool get signed =>
      status == 'signed' ||
      const {'signed', 'completed'}.contains(signatureStatus) ||
      signedDocumentAvailable;

  EmptyLegContractSignerState? signer(String role) {
    for (final signer in signers) {
      if (signer.role == role) return signer;
    }
    return null;
  }

  bool get representativePending => switch (signer('representative')) {
    final representative? =>
      !representative.completed &&
          !const {
            'declined',
            'voided',
            'expired',
          }.contains(representative.status),
    _ => false,
  };

  bool get clientPending => switch (signer('client')) {
    final client? =>
      !client.completed &&
          !const {'declined', 'voided', 'expired'}.contains(client.status),
    _ => false,
  };

  factory EmptyLegContractState.fromResponse(Map<String, dynamic> response) {
    final payload = _map(response['contract_state']);
    if (payload.isEmpty) {
      throw const FormatException('Estado contractual ausente');
    }
    final reasons = payload['reasons'];
    return EmptyLegContractState(
      bookingId: _int(payload['booking_id']),
      contract:
          payload['contract'] is Map
              ? EmptyLegContractRecord.fromJson(payload['contract'])
              : null,
      status: _text(payload['status'], fallback: 'unknown'),
      template: EmptyLegContractTemplateState.fromJson(payload['template']),
      eligible: payload['eligible'] == true,
      automaticGeneration: payload['automatic_generation'] == true,
      generationStatus: _text(
        payload['generation_status'],
        fallback: 'not_started',
      ),
      signatureStatus: _text(
        payload['signature_status'],
        fallback: 'not_started',
      ),
      actions: EmptyLegContractActions.fromJson(payload['actions']),
      reasons: List.unmodifiable(
        reasons is List
            ? reasons.whereType<String>().toList()
            : const <String>[],
      ),
      signingReasons: List.unmodifiable(
        payload['signing_reasons'] is List
            ? (payload['signing_reasons'] as List).whereType<String>().toList()
            : const <String>[],
      ),
      contractId: _intOrNull(payload['contract_id']),
      documentAvailable: payload['document_available'] == true,
      signedDocumentAvailable: payload['signed_document_available'] == true,
      snapshotIntegrity:
          payload['snapshot_integrity'] is bool
              ? payload['snapshot_integrity'] as bool
              : null,
      generatedAt: DateTime.tryParse(_text(payload['generated_at'])),
      signedAt: DateTime.tryParse(_text(payload['signed_at'])),
      signers: List.unmodifiable(
        payload['signature_signers'] is List
            ? (payload['signature_signers'] as List)
                .whereType<Map>()
                .map(EmptyLegContractSignerState.fromJson)
                .toList()
            : const <EmptyLegContractSignerState>[],
      ),
      documentSnapshot:
          payload['document_snapshot'] is Map
              ? Map<String, dynamic>.from(payload['document_snapshot'] as Map)
              : null,
      synthetic: payload['synthetic'] == true,
      commerciallyValid: payload['commercially_valid'] != false,
    );
  }
}

Map<String, dynamic> _map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : const <String, dynamic>{};

String _text(Object? value, {String fallback = ''}) =>
    value == null ? fallback : value.toString();

String? _textOrNull(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

int _int(Object? value) =>
    _intOrNull(value) ?? (throw const FormatException('booking_id inválido'));

int? _intOrNull(Object? value) => switch (value) {
  int number => number,
  String text => int.tryParse(text),
  _ => null,
};
