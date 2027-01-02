import '../../domain/model/flight_question.dart';

/// Each question in a few words, as a line in a flight's history names it.
const questionLabels = {
  FlightQuestion.blockTimes: 'departure and arrival times',
  FlightQuestion.prePlannedRoute: 'pre-planned route',
  FlightQuestion.ifr: 'time under IFR',
  FlightQuestion.ratedForAircraft: 'rated for the aircraft',
  FlightQuestion.safetyPilotTime: 'time as safety pilot',
  FlightQuestion.overflownPoints: 'places flown over',
  FlightQuestion.ownPower: 'pushback or tow',
  FlightQuestion.nightCurrencyWindow: 'FAA night take-offs and landings',
  FlightQuestion.instrumentTime: 'instrument time',
  FlightQuestion.instrumentProcedures: 'approaches, holds and tracking',
};

/// Each question as it is put about flights already entered, with why an answer
/// is worth giving. Only some can be answered with a yes alone.
const Map<FlightQuestion, ({String question, String why, bool canSayYes})>
pastQuestions = {
  FlightQuestion.blockTimes: (
    question: 'Do you know when these flights left and arrived?',
    why:
        'An EASA logbook has a column for each time (AMC1 FCL.050). Without '
        'them, those two columns stay empty.',
    canSayYes: false,
  ),
  FlightQuestion.prePlannedRoute: (
    question: 'Did these flights follow a pre-planned route?',
    why: 'EASA counts a flight as cross-country only if it did (FCL.010).',
    canSayYes: true,
  ),
  FlightQuestion.ifr: (
    question: 'Were any of these flown under IFR?',
    why: 'EASA logs the time flown under IFR, whatever the weather was.',
    canSayYes: false,
  ),
  FlightQuestion.ratedForAircraft: (
    question: 'Were you rated for the aircraft?',
    why:
        'The FAA counts your time at the controls as PIC only if you were '
        '(§61.51(e)(1)(i)). Until you answer, the app counts it.',
    canSayYes: true,
  ),
  FlightQuestion.safetyPilotTime: (
    question: 'Were you a safety pilot on any of these?',
    why:
        'The FAA counts the time you kept the lookout for a pilot flying '
        'under a hood.',
    canSayYes: false,
  ),
  FlightQuestion.overflownPoints: (
    question:
        'Did any of these fly more than 50 NM away without landing there?',
    why:
        'The FAA counts that towards an airline transport pilot certificate '
        '(§61.1(b)).',
    canSayYes: false,
  ),
  FlightQuestion.ownPower: (
    question: 'Did any of these start with a pushback or a tow?',
    why: 'FAA flight time starts when the aircraft moves by itself (§1.1).',
    canSayYes: false,
  ),
  FlightQuestion.nightCurrencyWindow: (
    question:
        'Were any of these take-offs and landings between 1 hour after sunset '
        'and 1 hour before sunrise?',
    why:
        'Only those count for FAA night currency (§61.57(b)). Flights from '
        'the last 90 days are shown.',
    canSayYes: false,
  ),
  FlightQuestion.instrumentTime: (
    question: 'Did you fly any of these by instruments?',
    why:
        'Time in cloud or under a hood counts towards later licences and '
        'ratings for good.',
    canSayYes: false,
  ),
  FlightQuestion.instrumentProcedures: (
    question: 'Did you fly approaches, holds or tracking on instruments?',
    why:
        'They count for FAA instrument currency (§61.57(c)). Flights from the '
        'last 6 months are shown.',
    canSayYes: false,
  ),
};
