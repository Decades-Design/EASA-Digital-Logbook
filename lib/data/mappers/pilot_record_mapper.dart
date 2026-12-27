import 'package:drift/drift.dart' show Value;

import '../../domain/model/calendar_date.dart';
import '../../domain/pilot_record/holder_address.dart' as domain;
import '../../domain/pilot_record/licence.dart' as domain;
import '../../domain/pilot_record/medical_certificate.dart' as domain;
import '../../domain/pilot_record/pilot_profile.dart' as domain;
import '../database.dart';

PilotProfileTableCompanion pilotProfileToRow(
  domain.PilotProfile profile, {
  required String id,
}) {
  return PilotProfileTableCompanion(
    id: Value(id),
    dateOfBirth: Value(profile.dateOfBirth.toString()),
    homeBaseIcao: Value(profile.homeBaseIcao),
    holderName: Value(profile.holderName),
  );
}

domain.PilotProfile pilotProfileFromRow(PilotProfileRow row) {
  return domain.PilotProfile(
    dateOfBirth: CalendarDate.parse(row.dateOfBirth),
    homeBaseIcao: row.homeBaseIcao,
    holderName: row.holderName,
  );
}

LicenceRow licenceToRow(domain.Licence licence, {required int position}) {
  return LicenceRow(
    jurisdictionId: licence.jurisdictionId,
    number: licence.number,
    basedOnJurisdictionId: licence.basedOnJurisdictionId,
    position: position,
  );
}

domain.Licence licenceFromRow(LicenceRow row) {
  return domain.Licence(
    jurisdictionId: row.jurisdictionId,
    number: row.number,
    basedOnJurisdictionId: row.basedOnJurisdictionId,
  );
}

MedicalCertificateRow medicalCertificateToRow(
  domain.MedicalCertificate certificate, {
  required String id,
}) {
  return MedicalCertificateRow(
    id: id,
    certificateClass: certificate.certificateClass.name,
    jurisdictionId: certificate.jurisdictionId,
    issueDate: certificate.issueDate.toString(),
    previousExpiryDate: certificate.previousExpiryDate?.toString(),
    singlePilotCommercialPassengers:
        certificate.singlePilotCommercialPassengers,
  );
}

domain.MedicalCertificate medicalCertificateFromRow(MedicalCertificateRow row) {
  return domain.MedicalCertificate(
    certificateClass: domain.MedicalCertificateClass.values.byName(
      row.certificateClass,
    ),
    jurisdictionId: row.jurisdictionId,
    issueDate: CalendarDate.parse(row.issueDate),
    previousExpiryDate: row.previousExpiryDate == null
        ? null
        : CalendarDate.parse(row.previousExpiryDate!),
    singlePilotCommercialPassengers: row.singlePilotCommercialPassengers,
  );
}

HolderAddressRow holderAddressToRow(
  domain.HolderAddress address, {
  required String id,
}) {
  return HolderAddressRow(
    id: id,
    address: address.address,
    fromDate: address.from?.toString(),
    toDate: address.to?.toString(),
  );
}

domain.HolderAddress holderAddressFromRow(HolderAddressRow row) {
  CalendarDate? date(String? text) =>
      text == null ? null : CalendarDate.parse(text);
  return domain.HolderAddress(
    address: row.address,
    from: date(row.fromDate),
    to: date(row.toDate),
  );
}
