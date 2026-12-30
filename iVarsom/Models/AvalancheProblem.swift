import Foundation

typealias DangerLevelEnumType = DangerLevel

struct AvalancheProblem: Sendable, Codable {
    var AvalancheProblemId: Int
    var AvalancheExtId: Int
    var AvalancheExtName: String
    var AvalCauseId: Int
    var AvalCauseName: String
    var AvalProbabilityId: Int
    var AvalProbabilityName: String
    var AvalTriggerSimpleId: Int
    var AvalTriggerSimpleName: String
    var AvalTriggerSensitivityId: Int
    var AvalTriggerSensitivityName: String
    var DestructiveSizeExtId: Int
    var DestructiveSizeExtName: String
    var AvalPropagationId: Int
    var AvalPropagationName: String
    var AvalancheTypeId: Int
    var AvalancheTypeName: String
    
    var AvalancheProblemTypeId: Int
    var AvalancheProblemTypeImage: String {
        switch AvalancheProblemTypeId {
        case 3, 7: return "AvalancheProblemNewSnow"
        case 5, 45: return "AvalancheProblemWetSnow"
        case 10: return "AvalancheProblemDriftingSnow"
        case 30: return "AvalancheProblemOldSnow"
        case 50: return "AvalancheProblemGlidingSnow"
        default: return ""
        }
    }
    
    var AvalancheProblemTypeName: String
    var ValidExpositions: String
    var ExposedHeight1: Int
    var ExposedHeight2: Int
    var ExposedHeightFill: Int
    var TriggerSenitivityPropagationDestuctiveSizeText: String
    var DangerLevel: Int
    var DangerLevelName: String

    var DangerLevelEnum: DangerLevelEnumType {
        return DangerLevelEnumType(rawValue: String(DangerLevel)) ?? .unknown
    }
    
    var ValidExpositionsBool: [Bool] {
        return Array(ValidExpositions).map { $0 == "1" ? true : false }
    }
}

extension AvalancheProblem: Identifiable {
    var id: Int { AvalancheProblemId }
}

extension AvalancheProblem {
    /// "Wind drifted snow (slab avalanches)" as a title and a kind of avalanche.
    static func splitName(_ name: String) -> (title: String, kind: String?) {
        guard name.hasSuffix(")"), let open = name.lastIndex(of: "("),
            let title = String(name[..<open]).trimmedText,
            let kind = String(name[name.index(after: open)...].dropLast()).trimmedText
        else { return (name, nil) }
        return (title, kind.firstUppercased)
    }
}
