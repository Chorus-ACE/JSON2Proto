import Foundation
import XCTest
@testable import JSON2Proto

final class SkillConversionTests: XCTestCase {
    func testEffectIDsAndNestedEnhancementSurviveConversion() throws {
        let json = #"[{"id":15,"description":"{{44;m}}","skillEffects":[{"id":44,"skillEffectType":"score_up","skillEnhance":{"skillEnhanceType":"sub_unit_score_up","activateEffectValueType":"rate","activateEffectValue":10,"skillEnhanceCondition":{"unit":"light_sound"}}}]}]"#
        let skills = try convertRows(Data(json.utf8), table: "skills", as: _Skill.self)
        let effect = try XCTUnwrap(skills.first?.skillEffects.first)
        XCTAssertTrue(effect.hasID)
        XCTAssertEqual(effect.id, 44)
        XCTAssertEqual(effect.skillEnhance.activateEffectValue, 10)
        XCTAssertEqual(effect.skillEnhance.activateEffectValueType, "rate")
        XCTAssertEqual(effect.skillEnhance.skillEnhanceCondition.unit, "light_sound")
        let legacy = try convertRows(Data(#"[{"id":1,"skillEffects":[{"skillEffectType":"score_up"}]}]"#.utf8), table: "skills", as: _Skill.self)
        XCTAssertFalse(try XCTUnwrap(legacy.first?.skillEffects.first).hasID)
    }
}
