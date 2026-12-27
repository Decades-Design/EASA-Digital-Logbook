import '../../domain/model/calendar_date.dart';
import '../../domain/pilot_record/medical_certificate.dart' as domain;
import '../../domain/pilot_record/pilot_profile.dart' as domain;
import '../database.dart';

PilotProfileRow pilotProfileToRow(
  domain.PilotProfile profile, {
  required String id,
}) {
  return PilotProfileRow(
    id: id,
    dateOfBirth: profile.dateOfBirth.toString(),
    primaryJurisdictionId: profile.primaryJurisdictionId,
    homeBaseIcao: profile.homeBaseIcao,
    holderName: profile.holderName,
    primaryLicenceNumber: profile.primaryLicenceNumber,
  );
}

domain.PilotProfile pilotProfileFromRow(PilotProfileRow row) {
  return domain.PilotProfile(
    dateOfBirth: CalendarDate.parse(row.dateOfBirth),
    primaryJurisdictionId: row.primaryJurisdictionId,
    homeBaseIcao: row.homeBaseIcao,
    holderName: row.holderName,
    primaryLicenceNumber: row.primaryLicenceNumber,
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
