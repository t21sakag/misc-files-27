import Foundation

@main struct OcclusionFieldsSmoke {
    static func main() throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        let cases = try JSONSerialization.jsonObject(with: data) as! [[String: Any]]
        precondition(cases.count == 3)
        for item in cases {
            let found = OcclusionFields(noteType: item["noteType"] as! [String: Any], engineFields: item["engineFields"] as? [String: Any])
            let expected = item["expected"] as? [Int]
            let actual = found.map { [$0.occlusions, $0.image] }
            guard actual == expected else {
                print("FAIL: \(item["name"]!) hides \(actual ?? []), expected \(expected ?? [])"); exit(1)
            }
        }
        print("PASS: only image occlusion note types hide their mask and picture fields")
    }
}
