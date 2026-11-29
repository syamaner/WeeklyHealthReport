import CryptoKit
import Foundation
import FoodLedgerDomain

public enum FoodLedgerStoreError: Error, Equatable, Sendable {
    case protectedDataUnavailable
    case corruptStore
    case unknownSchema(Int)
    case migrationFailed(String)
    case integrityFailure(String)
    case immutableRecord(String)
    case missingReference(String)
    case divergentDuplicateOperation
    case actorSequenceMismatch
    case actorHashMismatch
    case unsupportedOperation
    case attachmentFailure(String)
}

public struct LedgerMutation: Codable, Equatable, Sendable {
    public var evidence: [CaptureEvidence]
    public var assertions: [UserAssertion]
    public var products: [Product]
    public var productVersions: [ProductVersion]
    public var libraryEntries: [LibraryEntry]
    public var libraryEntryVersions: [LibraryEntryVersion]
    public var resolutions: [NutritionResolution]
    public var resolutionVersions: [NutritionResolutionVersion]
    public var logItems: [LogItem]
    public var logItemVersions: [LogItemVersion]
    public var quantityConversions: [QuantityConversionVersion]
    public var plates: [Plate]
    public var plateWeightVersions: [PlateWeightVersion]
    public var candidateDecisions: [CandidateDecision]
    public var conflicts: [LedgerConflict]
    public var sourceReleases: [SourceRelease]
    public var sourceInstallations: [SourceInstallation]
    /// Recipe log bindings (recipes v1 section 4.2), keyed by their mixture version. Encoded only
    /// when non-empty, so every earlier mutation keeps exactly its bytes and payload hash.
    public var recipeLogBindings: [RecipeLogBinding]

    public init(
        evidence: [CaptureEvidence] = [],
        assertions: [UserAssertion] = [],
        products: [Product] = [],
        productVersions: [ProductVersion] = [],
        libraryEntries: [LibraryEntry] = [],
        libraryEntryVersions: [LibraryEntryVersion] = [],
        resolutions: [NutritionResolution] = [],
        resolutionVersions: [NutritionResolutionVersion] = [],
        logItems: [LogItem] = [],
        logItemVersions: [LogItemVersion] = [],
        quantityConversions: [QuantityConversionVersion] = [],
        plates: [Plate] = [],
        plateWeightVersions: [PlateWeightVersion] = [],
        candidateDecisions: [CandidateDecision] = [],
        conflicts: [LedgerConflict] = [],
        sourceReleases: [SourceRelease] = [],
        sourceInstallations: [SourceInstallation] = [],
        recipeLogBindings: [RecipeLogBinding] = []
    ) {
        self.recipeLogBindings = recipeLogBindings
        self.evidence = evidence
        self.assertions = assertions
        self.products = products
        self.productVersions = productVersions
        self.libraryEntries = libraryEntries
        self.libraryEntryVersions = libraryEntryVersions
        self.resolutions = resolutions
        self.resolutionVersions = resolutionVersions
        self.logItems = logItems
        self.logItemVersions = logItemVersions
        self.quantityConversions = quantityConversions
        self.plates = plates
        self.plateWeightVersions = plateWeightVersions
        self.candidateDecisions = candidateDecisions
        self.conflicts = conflicts
        self.sourceReleases = sourceReleases
        self.sourceInstallations = sourceInstallations
    }

    public var isEmpty: Bool {
        evidence.isEmpty && assertions.isEmpty && products.isEmpty && productVersions.isEmpty &&
        libraryEntries.isEmpty && libraryEntryVersions.isEmpty && resolutions.isEmpty &&
        resolutionVersions.isEmpty && logItems.isEmpty && logItemVersions.isEmpty &&
        quantityConversions.isEmpty && plates.isEmpty && plateWeightVersions.isEmpty &&
        candidateDecisions.isEmpty && conflicts.isEmpty && sourceReleases.isEmpty
            && sourceInstallations.isEmpty && recipeLogBindings.isEmpty
    }

    public var affectedIDs: [String] {
        var ids: [String] = []
        ids += evidence.map(\.evidenceID.rawValue)
        ids += assertions.map(\.assertionID.rawValue)
        ids += products.map(\.productID.rawValue)
        ids += productVersions.map(\.productVersionID.rawValue)
        ids += libraryEntries.map(\.libraryEntryID.rawValue)
        ids += libraryEntryVersions.map(\.libraryEntryVersionID.rawValue)
        ids += resolutions.map(\.resolutionID.rawValue)
        ids += resolutionVersions.map(\.resolutionVersionID.rawValue)
        ids += logItems.map(\.logItemID.rawValue)
        ids += logItemVersions.map(\.logItemVersionID.rawValue)
        ids += quantityConversions.map(\.quantityConversionVersionID.rawValue)
        ids += plates.map(\.plateID.rawValue)
        ids += plateWeightVersions.map(\.plateWeightVersionID.rawValue)
        ids += candidateDecisions.map(\.candidateDecisionID.rawValue)
        ids += conflicts.map(\.conflictID.rawValue)
        ids += sourceReleases.map(\.sourceReleaseID.value)
        ids += sourceInstallations.map(\.sourceReleaseID.value)
        // A binding is keyed by its mixture version, so its ID repeats that version's ID.
        ids += recipeLogBindings.map(\.mixtureLogItemVersionID.rawValue)
        return ids.sorted()
    }

    enum CodingKeys: String, CodingKey {
        case evidence, assertions, products, productVersions, libraryEntries, libraryEntryVersions, resolutions
        case resolutionVersions, logItems, logItemVersions, quantityConversions, plates, plateWeightVersions
        case candidateDecisions, conflicts, sourceReleases, sourceInstallations, recipeLogBindings
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        evidence = try values.decode([CaptureEvidence].self, forKey: .evidence)
        assertions = try values.decode([UserAssertion].self, forKey: .assertions)
        products = try values.decode([Product].self, forKey: .products)
        productVersions = try values.decode([ProductVersion].self, forKey: .productVersions)
        libraryEntries = try values.decode([LibraryEntry].self, forKey: .libraryEntries)
        libraryEntryVersions = try values.decode([LibraryEntryVersion].self, forKey: .libraryEntryVersions)
        resolutions = try values.decode([NutritionResolution].self, forKey: .resolutions)
        resolutionVersions = try values.decode([NutritionResolutionVersion].self, forKey: .resolutionVersions)
        logItems = try values.decode([LogItem].self, forKey: .logItems)
        logItemVersions = try values.decode([LogItemVersion].self, forKey: .logItemVersions)
        quantityConversions = try values.decode([QuantityConversionVersion].self, forKey: .quantityConversions)
        plates = try values.decode([Plate].self, forKey: .plates)
        plateWeightVersions = try values.decode([PlateWeightVersion].self, forKey: .plateWeightVersions)
        candidateDecisions = try values.decode([CandidateDecision].self, forKey: .candidateDecisions)
        conflicts = try values.decode([LedgerConflict].self, forKey: .conflicts)
        sourceReleases = try values.decode([SourceRelease].self, forKey: .sourceReleases)
        sourceInstallations = try values.decode([SourceInstallation].self, forKey: .sourceInstallations)
        let bindings = try values.decodeIfPresent([RecipeLogBinding].self, forKey: .recipeLogBindings)
        // An explicitly empty member is not a canonical encoding.
        if let bindings, bindings.isEmpty {
            throw DecodingError.dataCorruptedError(forKey: .recipeLogBindings, in: values, debugDescription: "Empty recipe log bindings")
        }
        recipeLogBindings = bindings ?? []
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(evidence, forKey: .evidence)
        try values.encode(assertions, forKey: .assertions)
        try values.encode(products, forKey: .products)
        try values.encode(productVersions, forKey: .productVersions)
        try values.encode(libraryEntries, forKey: .libraryEntries)
        try values.encode(libraryEntryVersions, forKey: .libraryEntryVersions)
        try values.encode(resolutions, forKey: .resolutions)
        try values.encode(resolutionVersions, forKey: .resolutionVersions)
        try values.encode(logItems, forKey: .logItems)
        try values.encode(logItemVersions, forKey: .logItemVersions)
        try values.encode(quantityConversions, forKey: .quantityConversions)
        try values.encode(plates, forKey: .plates)
        try values.encode(plateWeightVersions, forKey: .plateWeightVersions)
        try values.encode(candidateDecisions, forKey: .candidateDecisions)
        try values.encode(conflicts, forKey: .conflicts)
        try values.encode(sourceReleases, forKey: .sourceReleases)
        try values.encode(sourceInstallations, forKey: .sourceInstallations)
        if !recipeLogBindings.isEmpty { try values.encode(recipeLogBindings, forKey: .recipeLogBindings) }
    }
}

public struct LedgerOperationType: RawRepresentable, Codable, Hashable, Sendable {
    public let rawValue: String

    public init?(rawValue: String) {
        guard let marker = rawValue.range(of: "_v", options: .backwards),
              marker.lowerBound != rawValue.startIndex,
              let version = Int(rawValue[marker.upperBound...]),
              version > 0 else { return nil }
        self.rawValue = rawValue
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let value = try container.decode(String.self)
        guard let type = Self(rawValue: value) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid versioned operation type"
            )
        }
        self = type
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let recordEvidence = Self(rawValue: "record_evidence_v1")!
    public static let createProduct = Self(rawValue: "create_product_v1")!
    public static let reformulateProduct = Self(rawValue: "reformulate_product_v1")!
    public static let correctResolution = Self(rawValue: "correct_resolution_v1")!
    public static let saveLibraryEntry = Self(rawValue: "save_library_entry_v1")!
    public static let recordLogItem = Self(rawValue: "record_log_item_v1")!
    public static let removeLogItem = Self(rawValue: "remove_log_item_v1")!
    public static let restoreLogItem = Self(rawValue: "restore_log_item_v1")!
    public static let correctLogItem = Self(rawValue: "correct_log_item_v1")!
    public static let recordQuantityConversion = Self(rawValue: "record_quantity_conversion_v1")!
    public static let recordPlateWeight = Self(rawValue: "record_plate_weight_v1")!
    public static let recordCandidateDecision = Self(rawValue: "record_candidate_decision_v1")!
    public static let preserveConflict = Self(rawValue: "preserve_conflict_v1")!
    public static let installSourceRelease = Self(rawValue: "install_source_release_v1")!
    public static let confirmFood = Self(rawValue: "confirm_food_v1")!
    public static let confirmFoodV2 = Self(rawValue: "confirm_food_v2")!
    /// Confirmation carrying typed inline decisions (food_confirmation_v5).
    public static let confirmFoodV3 = Self(rawValue: "confirm_food_v3")!
    /// Confirmation of an entry with an estimate layer (label-estimate-merge-v1, food contract 8; an
    /// Open Food Facts entry under off-label-estimate-v1, contract 9): any V1 to V3 case plus the
    /// layer, or an edit that keeps it.
    public static let confirmFoodV4 = Self(rawValue: "confirm_food_v4")!
    public static let recordLogItemV2 = Self(rawValue: "record_log_item_v2")!
    public static let correctLogItemV2 = Self(rawValue: "correct_log_item_v2")!
    public static let correctResolutionV2 = Self(rawValue: "correct_resolution_v2")!
    public static let removeLogItemV2 = Self(rawValue: "remove_log_item_v2")!
    public static let restoreLogItemV2 = Self(rawValue: "restore_log_item_v2")!
    public static let compositeV2 = Self(rawValue: "composite_v2")!
    public static let declaredQuantityTypes: Set<Self> = [
        .confirmFoodV2, .confirmFoodV3, .confirmFoodV4, .recordLogItemV2, .correctLogItemV2, .correctResolutionV2,
        .removeLogItemV2, .restoreLogItemV2, .compositeV2
    ]

    public static let composite = Self(rawValue: "composite_v1")!

    /// Favourite operations (food quick add contract v1, food archive contract 6). Their payload is
    /// a `FavouriteMutation`, never a `LedgerMutation`.
    public static let saveFavourite = Self(rawValue: "save_favourite_v1")!
    public static let reviseFavourite = Self(rawValue: "revise_favourite_v1")!
    public static let arrangeFavourites = Self(rawValue: "arrange_favourites_v1")!
    public static let favouriteTypes: Set<Self> = [.saveFavourite, .reviseFavourite, .arrangeFavourites]

    /// Logged recipes (recipes v1 section 4.3, food contract 14): components, then the mixture
    /// version, then its `RecipeLogBinding`, in one ledger mutation.
    public static let confirmRecipe = Self(rawValue: "confirm_recipe_v1")!
    public static let correctRecipe = Self(rawValue: "correct_recipe_v1")!
    public static let recipeLogTypes: Set<Self> = [.confirmRecipe, .correctRecipe]
    /// Recipe definitions. Their payload is a `RecipeMutation`, never a `LedgerMutation`.
    public static let saveRecipe = Self(rawValue: "save_recipe_v1")!
    public static let reviseRecipe = Self(rawValue: "revise_recipe_v1")!
    public static let removeRecipe = Self(rawValue: "remove_recipe_v1")!
    public static let recipeDefinitionTypes: Set<Self> = [.saveRecipe, .reviseRecipe, .removeRecipe]
    /// The source records of ingredients an ingredient-mode Confirm captured (contract revision 4,
    /// section 4.3), committed at Save recipe before the recipe definition. A ledger mutation with no
    /// log item, binding, library entry, plate, conflict or source installation.
    public static let recordRecipeIngredients = Self(rawValue: "record_recipe_ingredients_v1")!
    /// The single-food operations whose rules a recipe component must meet (contract 4.3).
    static let singleFoodConfirmTypes: [Self] = [.confirmFood, .confirmFoodV2, .confirmFoodV3, .confirmFoodV4]

    public static let builtInV1: Set<Self> = [
        .recordEvidence, .createProduct, .reformulateProduct, .correctResolution,
        .saveLibraryEntry, .recordLogItem, .correctLogItem, .recordQuantityConversion,
        .recordPlateWeight, .recordCandidateDecision, .preserveConflict,
        .installSourceRelease, .confirmFood, .composite
    ]
}

public struct LedgerOperationRegistry: Sendable {
    private let supported: Set<LedgerOperationType>

    public init(supported: Set<LedgerOperationType>) {
        self.supported = supported
    }

    public func requireSupported(_ type: LedgerOperationType) throws {
        guard supported.contains(type) else { throw FoodLedgerStoreError.unsupportedOperation }
    }

    /// The payload case is chosen by the operation type: favourite types carry favourites, every
    /// other type carries a ledger mutation.
    public func requireSupported(_ type: LedgerOperationType, payload: LedgerPayload) throws {
        switch payload {
        case let .ledger(mutation):
            try requireSupported(type, mutation: mutation)
        case .favourites:
            try requireSupported(type)
            guard LedgerOperationType.favouriteTypes.contains(type) else { throw FoodLedgerStoreError.unsupportedOperation }
        case let .recipes(mutation):
            try requireSupported(type)
            try Self.requireRecipeDefinition(type, mutation: mutation)
        }
    }

    public func requireSupported(_ type: LedgerOperationType, mutation: LedgerMutation) throws {
        try requireSupported(type)
        guard !LedgerOperationType.favouriteTypes.contains(type), !LedgerOperationType.recipeDefinitionTypes.contains(type) else {
            throw FoodLedgerStoreError.unsupportedOperation
        }
        if LedgerOperationType.recipeLogTypes.contains(type) {
            try Self.requireRecipeLog(type, mutation)
            return
        }
        if type == .recordRecipeIngredients {
            try Self.requireRecipeIngredients(mutation)
            return
        }
        // A recipe log binding travels only with a recipe operation.
        guard mutation.recipeLogBindings.isEmpty else { throw FoodLedgerStoreError.unsupportedOperation }
        // A mixture is written only by the recipe operations; any other type may carry one only as
        // the restore of a removed mixture (the stores check that it restores exactly the original).
        let restores: Set<LedgerOperationType> = [.restoreLogItem, .restoreLogItemV2]
        guard !mutation.logItemVersions.contains(where: { version in
            guard case .mixture = version.composition else { return false }
            return !restores.contains(type) || version.supersedesLogItemVersionID == nil
        }) else { throw FoodLedgerStoreError.unsupportedOperation }
        try Self.requireSingleFoodRules(type, mutation: mutation)
    }

    /// The per-type rules of the ledger operations other than recipes, without the registry check.
    static func requireSingleFoodRules(_ type: LedgerOperationType, mutation: LedgerMutation) throws {
        if mutation.logItemVersions.contains(where: { $0.weightDeclaration != nil }),
           !LedgerOperationType.declaredQuantityTypes.contains(type) {
            throw FoodLedgerStoreError.unsupportedOperation
        }
        if mutation.assertions.contains(where: { $0.confirmation != nil }), ![.confirmFoodV3, .confirmFoodV4].contains(type) {
            throw FoodLedgerStoreError.unsupportedOperation
        }
        // The estimate layer is carried only by confirm_food_v4: exactly one cocoa assertion and
        // resolution versions of exactly two decisions, the second `selected_for_estimate` and the
        // only one. A V4 edit that keeps the layer writes a log item only. Other types carry no
        // cocoa assertion, no multi-decision resolution and no estimate decision.
        let cocoaAssertions = mutation.assertions.filter { $0.labelEstimate != nil }.count
        let multiDecision = mutation.resolutionVersions.contains { $0.decisionIDs.count > 1 }
        let estimateDecisions = mutation.candidateDecisions.filter { $0.outcome == .selectedForEstimate }
        if type == .confirmFoodV4 {
            if !mutation.resolutionVersions.isEmpty || cocoaAssertions > 0 || !estimateDecisions.isEmpty {
                guard cocoaAssertions == 1, !mutation.resolutionVersions.isEmpty,
                      mutation.resolutionVersions.allSatisfy({ version in
                          version.decisionIDs.count == 2
                              && estimateDecisions.map(\.candidateDecisionID) == [version.decisionIDs[1]]
                      }) else { throw FoodLedgerStoreError.unsupportedOperation }
            }
        } else if cocoaAssertions > 0 || multiDecision || !estimateDecisions.isEmpty {
            throw FoodLedgerStoreError.unsupportedOperation
        }
        // confirm_food_v3 exists only to carry typed decisions: it must carry exactly that.
        if type == .confirmFoodV3, !mutation.assertions.contains(where: { $0.confirmation != nil }) {
            throw FoodLedgerStoreError.unsupportedOperation
        }
    }

    /// `confirm_recipe_v1` and `correct_recipe_v1` (contract 4.3): exactly one mixture version, new
    /// under confirm and superseding the entry's mixture under correct, with
    /// exactly one binding keyed on it, no removal, and the single-food registry rules applied per
    /// component. Every weight declaration, typed assertion, cocoa assertion and estimate decision
    /// belongs to one component, which must pass the rules of a single-food confirmation on its own.
    static func requireRecipeLog(_ type: LedgerOperationType, _ mutation: LedgerMutation) throws {
        let mixtures = mutation.logItemVersions.filter { if case .mixture = $0.composition { return true }; return false }
        guard mixtures.count == 1, let mixture = mixtures.first, mutation.recipeLogBindings.count == 1,
              mutation.recipeLogBindings[0].mixtureLogItemVersionID == mixture.logItemVersionID,
              !mutation.logItemVersions.contains(where: { if case .removed = $0.composition { return true }; return false }) else {
            throw FoodLedgerStoreError.unsupportedOperation
        }
        // confirm_recipe_v1 starts a recipe entry; correct_recipe_v1 continues one (the stores check
        // that the predecessor exists, belongs to the same item and is itself a mixture).
        guard (type == .confirmRecipe) == (mixture.supersedesLogItemVersionID == nil) else {
            throw FoodLedgerStoreError.unsupportedOperation
        }
        let components = mutation.logItemVersions.filter { $0.logItemVersionID != mixture.logItemVersionID }
        var claimedResolutions: Set<ResolutionVersionID> = [], claimedAssertions: Set<AssertionID> = []
        var claimedDecisions: Set<CandidateDecisionID> = []
        for component in components {
            let resolutionIDs = Set([component.originalResolutionVersionID, component.effectiveResolutionVersionID].compactMap { $0 })
            let resolutions = mutation.resolutionVersions.filter { resolutionIDs.contains($0.resolutionVersionID) }
            var productAssertions: [AssertionID] = []
            if case let .product(productID) = component.composition {
                productAssertions = mutation.productVersions.filter { $0.productVersionID == productID }.flatMap(\.assertionIDs)
            }
            let assertionIDs = Set(productAssertions + resolutions.flatMap(\.assertionIDs))
            let decisionIDs = Set(resolutions.flatMap(\.decisionIDs))
            let part = LedgerMutation(assertions: mutation.assertions.filter { assertionIDs.contains($0.assertionID) },
                                      resolutionVersions: resolutions, logItemVersions: [component],
                                      candidateDecisions: mutation.candidateDecisions.filter { decisionIDs.contains($0.candidateDecisionID) })
            guard LedgerOperationType.singleFoodConfirmTypes.contains(where: { (try? requireSingleFoodRules($0, mutation: part)) != nil }) else {
                throw FoodLedgerStoreError.unsupportedOperation
            }
            claimedResolutions.formUnion(resolutionIDs); claimedAssertions.formUnion(assertionIDs); claimedDecisions.formUnion(decisionIDs)
        }
        // Nothing that the rules restrict may sit outside every component.
        let looseAssertion = mutation.assertions.contains {
            ($0.confirmation != nil || $0.labelEstimate != nil) && !claimedAssertions.contains($0.assertionID)
        }
        let looseResolution = mutation.resolutionVersions.contains { $0.decisionIDs.count > 1 && !claimedResolutions.contains($0.resolutionVersionID) }
        let looseDecision = mutation.candidateDecisions.contains { $0.outcome == .selectedForEstimate && !claimedDecisions.contains($0.candidateDecisionID) }
        guard !looseAssertion, !looseResolution, !looseDecision else { throw FoodLedgerStoreError.unsupportedOperation }
    }

    /// `record_recipe_ingredients_v1` (contract revision 4, section 4.3, G14): source records only. They
    /// are grouped by resolution version, then that resolution's product version, then the product
    /// version's assertions; each group must pass the rules of one single-food confirmation type, and
    /// nothing the rules restrict may sit outside a group.
    ///
    /// Assumption (review EE): a group's product version is found only through a resolution in the
    /// same mutation. That holds because every ingredient capture mints a new product version and a
    /// new resolution (`prepareIngredient` refuses a reopened log, the only path that reuses them).
    /// A change that reuses a stored resolution must extend this lookup; a test pins the assumption.
    static func requireRecipeIngredients(_ mutation: LedgerMutation) throws {
        guard !mutation.isEmpty, mutation.logItems.isEmpty, mutation.logItemVersions.isEmpty, mutation.recipeLogBindings.isEmpty,
              mutation.libraryEntries.isEmpty, mutation.libraryEntryVersions.isEmpty, mutation.plates.isEmpty,
              mutation.plateWeightVersions.isEmpty, mutation.conflicts.isEmpty, mutation.sourceInstallations.isEmpty else {
            throw FoodLedgerStoreError.unsupportedOperation
        }
        // Ingredient records come in complete groups: at least one resolution version; every
        // product version belongs to a resolution, every resolution names a product version and has
        // a version, and every resolution version names a resolution, all in the same mutation.
        let resolvedProducts = Set(mutation.resolutions.map(\.productVersionID))
        let productVersions = Set(mutation.productVersions.map(\.productVersionID))
        let resolutionIDs = Set(mutation.resolutions.map(\.resolutionID))
        let versionedResolutions = Set(mutation.resolutionVersions.map(\.resolutionID))
        guard !mutation.resolutionVersions.isEmpty,
              mutation.productVersions.allSatisfy({ resolvedProducts.contains($0.productVersionID) }),
              resolvedProducts.isSubset(of: productVersions), versionedResolutions == resolutionIDs else {
            throw FoodLedgerStoreError.unsupportedOperation
        }
        var claimedResolutions: Set<ResolutionVersionID> = [], claimedAssertions: Set<AssertionID> = []
        var claimedDecisions: Set<CandidateDecisionID> = []
        for version in mutation.resolutionVersions {
            let productID = mutation.resolutions.first { $0.resolutionID == version.resolutionID }?.productVersionID
            let productAssertions = mutation.productVersions.filter { $0.productVersionID == productID }.flatMap(\.assertionIDs)
            let assertionIDs = Set(productAssertions + version.assertionIDs)
            let decisionIDs = Set(version.decisionIDs)
            let group = LedgerMutation(assertions: mutation.assertions.filter { assertionIDs.contains($0.assertionID) },
                                       resolutionVersions: [version],
                                       candidateDecisions: mutation.candidateDecisions.filter { decisionIDs.contains($0.candidateDecisionID) })
            guard LedgerOperationType.singleFoodConfirmTypes.contains(where: { (try? requireSingleFoodRules($0, mutation: group)) != nil }) else {
                throw FoodLedgerStoreError.unsupportedOperation
            }
            claimedResolutions.insert(version.resolutionVersionID); claimedAssertions.formUnion(assertionIDs)
            claimedDecisions.formUnion(decisionIDs)
        }
        let looseAssertion = mutation.assertions.contains {
            ($0.confirmation != nil || $0.labelEstimate != nil) && !claimedAssertions.contains($0.assertionID)
        }
        let looseDecision = mutation.candidateDecisions.contains { $0.outcome == .selectedForEstimate && !claimedDecisions.contains($0.candidateDecisionID) }
        guard !looseAssertion, !looseDecision else { throw FoodLedgerStoreError.unsupportedOperation }
    }

    /// Save writes a recipe entry and its first active version; revise writes one active version of
    /// an existing recipe; remove writes one removed version.
    static func requireRecipeDefinition(_ type: LedgerOperationType, mutation: RecipeMutation) throws {
        switch type {
        case .saveRecipe:
            guard !mutation.recipes.isEmpty, mutation.recipeVersions.allSatisfy({ $0.ordinal.value == 1 && $0.state == .active }) else {
                throw FoodLedgerStoreError.unsupportedOperation
            }
        case .reviseRecipe:
            guard mutation.recipes.isEmpty, mutation.recipeVersions.count == 1, mutation.recipeVersions[0].ordinal.value > 1,
                  mutation.recipeVersions[0].state == .active else { throw FoodLedgerStoreError.unsupportedOperation }
        case .removeRecipe:
            guard mutation.recipes.isEmpty, mutation.recipeVersions.count == 1, mutation.recipeVersions[0].ordinal.value > 1,
                  mutation.recipeVersions[0].state == .removed else { throw FoodLedgerStoreError.unsupportedOperation }
        default:
            throw FoodLedgerStoreError.unsupportedOperation
        }
    }

    /// Adds the recipe operations (recipes v1, food contract 14, schema food-ledger-v14).
    public static let builtInV14 = LedgerOperationRegistry(supported:
        LedgerOperationType.builtInV1.union([.removeLogItem, .restoreLogItem])
            .union(LedgerOperationType.declaredQuantityTypes)
            .union(LedgerOperationType.favouriteTypes)
            .union(LedgerOperationType.recipeLogTypes)
            .union(LedgerOperationType.recipeDefinitionTypes)
            .union([.recordRecipeIngredients]))

    /// Adds `confirm_food_v4` (label estimate layer, food contract 8, schema food-ledger-v8).
    public static let builtInV8 = LedgerOperationRegistry(supported:
        LedgerOperationType.builtInV1.union([.removeLogItem, .restoreLogItem])
            .union(LedgerOperationType.declaredQuantityTypes)
            .union(LedgerOperationType.favouriteTypes))

    /// Adds the favourite operations (food contract 6, schema food-ledger-v6).
    public static let builtInV6 = LedgerOperationRegistry(supported:
        LedgerOperationType.builtInV1.union([.removeLogItem, .restoreLogItem])
            .union(LedgerOperationType.declaredQuantityTypes.subtracting([.confirmFoodV4]))
            .union(LedgerOperationType.favouriteTypes))

    /// Adds `confirm_food_v3` (typed inline decisions, food contract 4, schema food-ledger-v4).
    public static let builtInV4 = LedgerOperationRegistry(supported:
        LedgerOperationType.builtInV1.union([.removeLogItem, .restoreLogItem])
            .union(LedgerOperationType.declaredQuantityTypes.subtracting([.confirmFoodV4])))

    public static let builtInV3 = LedgerOperationRegistry(supported:
        LedgerOperationType.builtInV1.union([.removeLogItem, .restoreLogItem])
            .union(LedgerOperationType.declaredQuantityTypes.subtracting([.confirmFoodV3, .confirmFoodV4])))

    public static let builtInV1 = LedgerOperationRegistry(supported: LedgerOperationType.builtInV1)
    public static let builtInV2 = LedgerOperationRegistry(supported: LedgerOperationType.builtInV1.union([.removeLogItem, .restoreLogItem]))
}

public struct ActorHead: Codable, Equatable, Sendable {
    public let sequence: Int
    public let operationHash: FoodLedgerDomain.SHA256Digest?

    public init(sequence: Int, operationHash: FoodLedgerDomain.SHA256Digest?) {
        self.sequence = sequence
        self.operationHash = operationHash
    }
}

public struct LedgerOperation: Codable, Equatable, Sendable {
    public static let schemaVersion = 1

    public let operationID: OperationID
    public let actorID: ActorID
    public let actorSequence: Int
    public let operationType: LedgerOperationType
    public let createdAt: Date
    public let affectedIDs: [String]
    public let payload: Data
    public let payloadHash: FoodLedgerDomain.SHA256Digest
    public let previousOperationHash: FoodLedgerDomain.SHA256Digest?
    public let operationHash: FoodLedgerDomain.SHA256Digest
    public let idempotencyKey: LedgerText?

    public init(
        operationID: OperationID,
        actorID: ActorID,
        actorSequence: Int,
        operationType: LedgerOperationType,
        createdAt: Date,
        affectedIDs: [String],
        payload: Data,
        payloadHash: FoodLedgerDomain.SHA256Digest,
        previousOperationHash: FoodLedgerDomain.SHA256Digest?,
        operationHash: FoodLedgerDomain.SHA256Digest,
        idempotencyKey: LedgerText?
    ) {
        self.operationID = operationID
        self.actorID = actorID
        self.actorSequence = actorSequence
        self.operationType = operationType
        self.createdAt = createdAt
        self.affectedIDs = affectedIDs
        self.payload = payload
        self.payloadHash = payloadHash
        self.previousOperationHash = previousOperationHash
        self.operationHash = operationHash
        self.idempotencyKey = idempotencyKey
    }
}

public struct UnsignedLedgerOperation: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let operationID: OperationID
    public let actorID: ActorID
    public let actorSequence: Int
    public let operationType: LedgerOperationType
    public let createdAt: Date
    public let affectedIDs: [String]
    public let payloadHash: FoodLedgerDomain.SHA256Digest
    public let previousOperationHash: FoodLedgerDomain.SHA256Digest?
    public let idempotencyKey: LedgerText?

    public init(
        schemaVersion: Int,
        operationID: OperationID,
        actorID: ActorID,
        actorSequence: Int,
        operationType: LedgerOperationType,
        createdAt: Date,
        affectedIDs: [String],
        payloadHash: FoodLedgerDomain.SHA256Digest,
        previousOperationHash: FoodLedgerDomain.SHA256Digest?,
        idempotencyKey: LedgerText?
    ) {
        self.schemaVersion = schemaVersion
        self.operationID = operationID
        self.actorID = actorID
        self.actorSequence = actorSequence
        self.operationType = operationType
        self.createdAt = createdAt
        self.affectedIDs = affectedIDs
        self.payloadHash = payloadHash
        self.previousOperationHash = previousOperationHash
        self.idempotencyKey = idempotencyKey
    }
}

/// An operation's typed payload. The operation type decides the case (`LedgerPayload.decode`);
/// the bytes are the case's own canonical encoding with no wrapper, so a `.ledger` payload is
/// byte-identical to every earlier operation payload.
public enum LedgerPayload: Equatable, Sendable {
    case ledger(LedgerMutation)
    case favourites(FavouriteMutation)
    case recipes(RecipeMutation)

    public var affectedIDs: [String] {
        switch self {
        case let .ledger(mutation): mutation.affectedIDs
        case let .favourites(mutation): mutation.affectedIDs
        case let .recipes(mutation): mutation.affectedIDs
        }
    }

    public var isEmpty: Bool {
        switch self {
        case let .ledger(mutation): mutation.isEmpty
        case let .favourites(mutation): mutation.isEmpty
        case let .recipes(mutation): mutation.isEmpty
        }
    }

    public func encoded(with encoder: any CanonicalEncoding) throws -> Data {
        switch self {
        case let .ledger(mutation): try encoder.encode(mutation)
        case let .favourites(mutation): try encoder.encode(mutation)
        case let .recipes(mutation): try encoder.encode(mutation)
        }
    }

    /// Decodes stored payload bytes as the case the operation type selects.
    public static func decode(_ data: Data, type: LedgerOperationType) throws -> LedgerPayload {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        if LedgerOperationType.favouriteTypes.contains(type) {
            return .favourites(try decoder.decode(FavouriteMutation.self, from: data))
        }
        if LedgerOperationType.recipeDefinitionTypes.contains(type) {
            return .recipes(try decoder.decode(RecipeMutation.self, from: data))
        }
        return .ledger(try decoder.decode(LedgerMutation.self, from: data))
    }
}

public struct LedgerTransaction: Equatable, Sendable {
    public let payload: LedgerPayload
    public let operation: LedgerOperation

    public init(mutation: LedgerMutation, operation: LedgerOperation) {
        payload = .ledger(mutation)
        self.operation = operation
    }

    public init(favourites: FavouriteMutation, operation: LedgerOperation) {
        payload = .favourites(favourites)
        self.operation = operation
    }

    public init(payload: LedgerPayload, operation: LedgerOperation) {
        self.payload = payload
        self.operation = operation
    }

    /// The ledger records this transaction writes; empty for a favourite operation.
    public var mutation: LedgerMutation {
        if case let .ledger(mutation) = payload { return mutation }
        return LedgerMutation()
    }

    /// The favourite records this transaction writes; empty for a ledger operation.
    public var favourites: FavouriteMutation {
        if case let .favourites(mutation) = payload { return mutation }
        return FavouriteMutation()
    }

    /// The recipe definition records this transaction writes; empty for any other operation.
    public var recipes: RecipeMutation {
        if case let .recipes(mutation) = payload { return mutation }
        return RecipeMutation()
    }
}

public enum CommitOutcome: Equatable, Sendable {
    case committed(LedgerOperation)
    case idempotent(LedgerOperation)
}

/// Favourite records, read as a whole (the favourites projection works over all of them).
public protocol FavouriteReading: Sendable {
    func favouriteRecords() throws -> FavouriteMutation
}

public protocol LedgerCommandCommitting: Sendable {
    func actorHead(for actorID: ActorID) throws -> ActorHead
    func operation(id: OperationID) throws -> LedgerOperation?
    func commit(_ transaction: LedgerTransaction) throws -> CommitOutcome
}

public struct LedgerCounts: Equatable, Sendable {
    public let evidence: Int
    public let productVersions: Int
    public let resolutionVersions: Int
    public let logItemVersions: Int
    public let conflicts: Int
    public let operations: Int

    public init(
        evidence: Int,
        productVersions: Int,
        resolutionVersions: Int,
        logItemVersions: Int,
        conflicts: Int,
        operations: Int
    ) {
        self.evidence = evidence
        self.productVersions = productVersions
        self.resolutionVersions = resolutionVersions
        self.logItemVersions = logItemVersions
        self.conflicts = conflicts
        self.operations = operations
    }
}

public protocol LedgerReading: Sendable {
    func counts() throws -> LedgerCounts
    func productVersions(productID: ProductID) throws -> [ProductVersion]
    func resolutionVersion(id: ResolutionVersionID) throws -> NutritionResolutionVersion?
    func exactLibraryEntries(alias: LedgerText) throws -> [LibraryEntryVersion]
    func barcodeLibraryRecords(alias: LedgerText) throws -> [BarcodeLibraryRecord]
    func conflicts() throws -> [LedgerConflict]
    func sourceRelease(id: ExternalIdentifier) throws -> SourceRelease?
}

public protocol CanonicalEncoding: Sendable {
    func encode<T: Encodable & Sendable>(_ value: T) throws -> Data
}

public protocol Digesting: Sendable {
    func sha256(_ data: Data) throws -> FoodLedgerDomain.SHA256Digest
}

public protocol LedgerClock: Sendable {
    func now() -> Date
}

public protocol LedgerIDGenerating: Sendable {
    func makeID<Tag>(_ tag: Tag.Type) throws -> LedgerID<Tag>
}

public protocol EvidenceAttachmentStoring: Sendable {
    func persist(_ bytes: Data, mediaKind: LedgerText) throws -> AttachmentDescriptor
    func removeIfUnreferenced(_ descriptor: AttachmentDescriptor) throws
}

public protocol SourceReleaseInstalling: Sendable {
    func installSourceRelease(
        _ release: SourceRelease,
        installation: SourceInstallation,
        operationID: OperationID,
        idempotencyKey: LedgerText?
    ) throws -> CommitOutcome
}

public struct FoundationCanonicalJSONEncoder: CanonicalEncoding {
    public init() {}

    public func encode<T: Encodable & Sendable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .millisecondsSince1970
        return try encoder.encode(value)
    }
}

public struct SHA256Digester: Digesting {
    public init() {}

    public func sha256(_ data: Data) throws -> FoodLedgerDomain.SHA256Digest {
        try FoodLedgerDomain.SHA256Digest(
            CryptoKit.SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        )
    }
}

public struct SystemLedgerClock: LedgerClock {
    public init() {}
    public func now() -> Date { Date() }
}

public struct RandomLedgerIDGenerator: LedgerIDGenerating {
    public init() {}
    public func makeID<Tag>(_ tag: Tag.Type) throws -> LedgerID<Tag> {
        try LedgerID(UUID().uuidString.lowercased())
    }
}

public struct OperationVerifier: Sendable {
    private let encoder: any CanonicalEncoding
    private let digester: any Digesting
    private let operationRegistry: LedgerOperationRegistry

    public init(
        encoder: any CanonicalEncoding,
        digester: any Digesting,
        operationRegistry: LedgerOperationRegistry = .builtInV14
    ) {
        self.encoder = encoder
        self.digester = digester
        self.operationRegistry = operationRegistry
    }

    public func verify(_ transaction: LedgerTransaction) throws {
        try operationRegistry.requireSupported(transaction.operation.operationType, payload: transaction.payload)
        let payload = try transaction.payload.encoded(with: encoder)
        guard payload == transaction.operation.payload,
              transaction.payload.affectedIDs == transaction.operation.affectedIDs else {
            throw FoodLedgerStoreError.integrityFailure("operation payload")
        }
        try verifyStored(transaction.operation)
    }

    public func verifyStored(_ operation: LedgerOperation) throws {
        try operationRegistry.requireSupported(operation.operationType)
        // Built-in payload contracts carry mutations. Explicitly registered external
        // operation types retain their opaque payload/hash contract on store reopen.
        let mutationTypes = LedgerOperationType.builtInV1.union([.removeLogItem, .restoreLogItem])
            .union(LedgerOperationType.declaredQuantityTypes).union(LedgerOperationType.recipeLogTypes)
            .union([.recordRecipeIngredients])
        if mutationTypes.contains(operation.operationType) || LedgerOperationType.favouriteTypes.contains(operation.operationType)
            || LedgerOperationType.recipeDefinitionTypes.contains(operation.operationType) {
            let payload = try LedgerPayload.decode(operation.payload, type: operation.operationType)
            try operationRegistry.requireSupported(operation.operationType, payload: payload)
        }
        guard operation.actorSequence > 0 else {
            throw FoodLedgerStoreError.actorSequenceMismatch
        }
        guard try digester.sha256(operation.payload) == operation.payloadHash else {
            throw FoodLedgerStoreError.integrityFailure("operation payload hash")
        }
        let unsigned = UnsignedLedgerOperation(
            schemaVersion: LedgerOperation.schemaVersion,
            operationID: operation.operationID,
            actorID: operation.actorID,
            actorSequence: operation.actorSequence,
            operationType: operation.operationType,
            createdAt: operation.createdAt,
            affectedIDs: operation.affectedIDs,
            payloadHash: operation.payloadHash,
            previousOperationHash: operation.previousOperationHash,
            idempotencyKey: operation.idempotencyKey
        )
        guard try digester.sha256(encoder.encode(unsigned)) == operation.operationHash else {
            throw FoodLedgerStoreError.integrityFailure("operation hash")
        }
    }
}
