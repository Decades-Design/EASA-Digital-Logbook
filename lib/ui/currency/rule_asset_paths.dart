/// Every shipped rule file, listed because Flutter has no way to enumerate
/// an asset directory at runtime. Which of them concern a given pilot is each
/// rule's own `applies_to`.
const ruleAssetPaths = [
  'assets/rules/easa/fcl040_ratings_valid.yaml',
  'assets/rules/easa/fcl055_language_proficiency.yaml',
  'assets/rules/easa/fcl060_b1_passenger_recency.yaml',
  'assets/rules/easa/fcl060_b2_night_passenger_recency.yaml',
  'assets/rules/easa/fcl740a_sep_land_revalidation.yaml',
  'assets/rules/easa/med_a045_class1_validity.yaml',
  'assets/rules/easa/med_a045_class2_validity.yaml',
  'assets/rules/faa/61_23_first_class_medical_airline_transport.yaml',
  'assets/rules/faa/61_23_first_class_medical_commercial.yaml',
  'assets/rules/faa/61_23_first_class_medical_validity.yaml',
  'assets/rules/faa/61_23_second_class_medical_commercial.yaml',
  'assets/rules/faa/61_23_second_class_medical_validity.yaml',
  'assets/rules/faa/61_23_third_class_medical_validity.yaml',
  'assets/rules/faa/61_3_c_medical_foreign_based.yaml',
  'assets/rules/faa/61_55_second_in_command.yaml',
  'assets/rules/faa/61_56_flight_review.yaml',
  'assets/rules/faa/61_57_a2_tailwheel_takeoff_landing_currency.yaml',
  'assets/rules/faa/61_57_a_takeoff_landing_currency.yaml',
  'assets/rules/faa/61_57_b_night_takeoff_landing_currency.yaml',
  'assets/rules/faa/61_57_c_instrument_currency.yaml',
  'assets/rules/faa/61_57_c_instrument_currency_grace_period.yaml',
  'assets/rules/faa/61_58_pic_check_12_months.yaml',
  'assets/rules/faa/61_58_pic_check_in_type.yaml',
  'assets/rules/faa/61_75_easa_rating.yaml',
];
