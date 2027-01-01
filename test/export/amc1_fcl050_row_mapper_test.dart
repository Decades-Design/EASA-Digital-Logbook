import 'dart:io';

import 'package:easa_digital_log/domain/model/countersignature.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/jurisdiction/jurisdiction_profile.dart';
import 'package:easa_digital_log/domain/jurisdiction/jurisdiction_registry.dart';
import 'package:easa_digital_log/domain/model/aerodrome_directory.dart';
import 'package:easa_digital_log/domain/primitives/default_primitives.dart';
import 'package:easa_digital_log/domain/projection/jurisdiction_projection.dart';
import 'package:easa_digital_log/domain/model/simulator_session.dart';
import 'package:easa_digital_log/export/amc1_fcl050_layout.dart';
import 'package:easa_digital_log/export/amc1_fcl050_row.dart';
import 'package:easa_digital_log/export/amc1_fcl050_row_mapper.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/decoders/aircraft_fixture.dart';
import '../fixtures/decoders/flight_fixture.dart';
import '../fixtures/decoders/pilot_capacity_fixture.dart';
import '../support/sample_sessions.dart';

/// Exercises `buildAmc1Fcl050Row` against the real shipped EASA profile
/// (`assets/jurisdictions/eu.easa.part-fcl.yaml`) and real domain fixtures
/// — the same combination `easa_projection_integration_test.dart` uses —
/// rather than a hand-rolled fake projection, since #76's whole point is
/// printing what the real rule engine actually derives.
void main() {
  late JurisdictionProjection easaProjection;

  setUpAll(() {
    final yaml = File(
      'assets/jurisdictions/eu.easa.part-fcl.yaml',
    ).readAsStringSync();
    easaProjection = JurisdictionProjection(
      registry: JurisdictionRegistry([parseJurisdictionProfileYaml(yaml)]),
      primitives: defaultPrimitives,
      aerodromes: AerodromeDirectory(const []),
      jurisdictionId: 'eu.easa.part-fcl',
    );
  });

  test('command authority prints "SELF" in group 7 and full time as PIC in '
      'group 10', () {
    final row = buildAmc1Fcl050Row(
      flight: flightFromFixture('vmc_ifr_flight'),
      aircraft: aircraftFromFixture('g_abcd'),
      easaProjection: easaProjection,
    );

    expect(row.namesPic, 'SELF');
    expect(row.pilotFunctionPic.inMinutes, 90);
    expect(row.pilotFunctionDual.inMinutes, 0);
    expect(row.operationalIfr.inMinutes, 90, reason: 'IFR plan filed');
    expect(row.departurePlace, 'EGKA');
    expect(row.arrivalPlace, 'EGKA');
    expect(row.aircraftRegistration, 'G-ABCD');
    expect(row.aircraftMakeModelVariant, 'Cessna 152');
  });

  test('dual received prints group 10 dual time, zero PIC, and group 7 blank '
      "when the fixture never names the instructor", () {
    final flight = flightFromFixture('faa_easa_divergence');
    Amc1Fcl050Row rowSigned(CountersignatureStatus status) =>
        buildAmc1Fcl050Row(
          flight: flight.copyWith(
            capacity: flight.capacity.copyWith(
              countersignature: Countersignature(status: status),
            ),
          ),
          aircraft: aircraftFromFixture('g_abcd'),
          easaProjection: easaProjection,
        );
    final row = rowSigned(CountersignatureStatus.signed);

    expect(row.namesPic, isEmpty);
    expect(row.pilotFunctionPic.inMinutes, 0);
    expect(row.pilotFunctionDual.inMinutes, greaterThan(0));
    expect(
      rowSigned(CountersignatureStatus.pending).pilotFunctionDual,
      row.pilotFunctionDual,
      reason: 'EASA dual counts unsigned',
    );
    expect(rowSigned(CountersignatureStatus.pending).countersignature, isNull);
  });

  test('landings are combined day/night, not split full-stop vs T&G', () {
    final row = buildAmc1Fcl050Row(
      flight: flightFromFixture('night_landing_day_flight'),
      aircraft: aircraftFromFixture('g_abcd'),
      easaProjection: easaProjection,
    );

    expect(row.landingsDay, 0);
    expect(row.landingsNight, 1);
  });

  test('remarks pass through verbatim', () {
    final row = buildAmc1Fcl050Row(
      flight: flightFromFixture('vmc_ifr_flight'),
      aircraft: aircraftFromFixture('g_abcd'),
      easaProjection: easaProjection,
    );

    expect(
      row.remarks,
      'IFR flight plan filed and flown throughout; VMC the entire route.',
    );
  });

  test('no countersignature required or expected prints nothing (#78)', () {
    final row = buildAmc1Fcl050Row(
      flight: flightFromFixture('vmc_ifr_flight'),
      aircraft: aircraftFromFixture('g_abcd'),
      easaProjection: easaProjection,
    );

    expect(row.countersignature, isNull);
  });

  test(
    'a signed countersignature names the signatory and credential (#78)',
    () {
      final flight = flightFromFixture(
        'vmc_ifr_flight',
      ).copyWith(capacity: pilotCapacityFromFixture('picus_countersigned'));

      final row = buildAmc1Fcl050Row(
        flight: flight,
        aircraft: aircraftFromFixture('g_abcd'),
        easaProjection: easaProjection,
      );

      expect(
        row.countersignature,
        'Signature held by pilot: K. Almqvist (SWE.ATPL.90233)',
      );
    },
  );

  test('a pending countersignature is flagged without a signatory (#78)', () {
    final flight = flightFromFixture(
      'vmc_ifr_flight',
    ).copyWith(capacity: pilotCapacityFromFixture('picus_pending'));

    final row = buildAmc1Fcl050Row(
      flight: flight,
      aircraft: aircraftFromFixture('g_abcd'),
      easaProjection: easaProjection,
    );

    expect(row.countersignature, 'Countersignature pending');
  });

  test('a refused countersignature is flagged as refused (#78)', () {
    final flight = flightFromFixture(
      'vmc_ifr_flight',
    ).copyWith(capacity: pilotCapacityFromFixture('picus_refused'));

    final row = buildAmc1Fcl050Row(
      flight: flight,
      aircraft: aircraftFromFixture('g_abcd'),
      easaProjection: easaProjection,
    );

    expect(row.countersignature, 'Countersignature refused');
  });

  test('time that is not creditable yet is left out of its column', () {
    final row = buildAmc1Fcl050Row(
      flight: flightFromFixture(
        'vmc_ifr_flight',
      ).copyWith(capacity: pilotCapacityFromFixture('picus_pending')),
      aircraft: aircraftFromFixture('g_abcd'),
      easaProjection: easaProjection,
    );

    expect(row.pilotFunctionPic.inMinutes, 0);
  });

  test('countersigned PICUS prints once, as PIC', () {
    final row = buildAmc1Fcl050Row(
      flight: flightFromFixture(
        'vmc_ifr_flight',
      ).copyWith(capacity: pilotCapacityFromFixture('picus_countersigned')),
      aircraft: aircraftFromFixture('g_abcd'),
      easaProjection: easaProjection,
    );

    expect(row.pilotFunctionPic.inMinutes, 90);
  });

  test('a test is named with its rating and result ahead of the remarks, and '
      'group 7 names the examiner (AMC1 FCL.050(i)(10))', () {
    final capacity = pilotCapacityFromFixture('skill_test_with_examiner');
    final row = buildAmc1Fcl050Row(
      flight: flightFromFixture('vmc_ifr_flight').copyWith(
        capacity: capacity.copyWith(
          instructor: capacity.instructor!.copyWith(name: 'E. Xaminer'),
        ),
        alternativeComplianceEvents: const {
          AlternativeComplianceEvent.easaSkillTest,
        },
        assessmentResult: AssessmentResult.passed,
        assessedRating: 'SEP(land)',
        remarks: 'Calm day',
      ),
      aircraft: aircraftFromFixture('g_abcd'),
      easaProjection: easaProjection,
    );

    expect(row.remarks, 'Skill test, SEP(land), passed. Calm day');
    expect(row.namesPic, 'E. Xaminer');
  });

  group('a simulator session', () {
    test('fills in only group 11 and the remarks', () {
      final row = buildAmc1Fcl050SessionRow(fullSession);
      expect(amc1Fcl050PageOneCellValues(row), everyElement(isEmpty));
      final [...flown, date, type, hours, minutes, remarks] =
          amc1Fcl050PageTwoCellValues(row);
      expect(flown, everyElement(isEmpty));
      expect(
        [date, type, hours, minutes],
        ['02/05/26', 'Airbus A320 IT-1A', '04', '00'],
      );
      expect(
        remarks,
        'Proficiency check, A320/IR, passed. '
        'Instrument rating proficiency check, A320/IR, passed. '
        'Engine failures after take-off\n'
        'Signature held by pilot: E. Xaminer (IT.FCL.9)',
      );
    });

    test('names an FNPT by its kind, and any other device by itself', () {
      expect(
        buildAmc1Fcl050SessionRow(plainSession).fstdType,
        'FNPT II IT-123',
      );
      expect(
        buildAmc1Fcl050SessionRow(
          plainSession.copyWith(
            role: SessionRole.instructor,
            device: genericTrainer.copyWith(qualifications: const {}),
          ),
        ),
        isA<Amc1Fcl050Row>()
            .having((r) => r.fstdType, 'type', 'ALSIM AL250')
            .having((r) => r.remarks, 'remarks', 'As instructor'),
      );
    });
  });
}
