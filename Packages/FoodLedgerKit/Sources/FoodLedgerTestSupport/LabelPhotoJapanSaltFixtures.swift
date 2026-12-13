import FoodLedgerApplication

/// Salt-to-sodium records shared by the presentation stubs and the reading tests, so a stub's record is the
/// one the real Japan salt converter emits (the reading tests check that).
public enum LabelPhotoJapanSaltFixtures {
    /// 0.4 g salt entered for an exact value: 160.0 mg sodium, exact, so no comparator and no rounding.
    public static let enteredPointFour = PastedLabelManifest.Conversion(nutrient: "sodium", rule: "salt_to_sodium_v1",
        ruleVersion: "pasted-label-conversions-v1", sourceHeaderID: "h1", sourceRowID: "salt", operandText: "0.4", operandUnit: "g_salt",
        factorText: "2.5", intermediateText: "160.000000", storedText: "160.0", comparator: nil, rounding: nil)
}
