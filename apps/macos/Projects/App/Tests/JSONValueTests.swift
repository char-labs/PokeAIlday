import Foundation
import Testing

struct JSONValueTests {
    @Test func encodesContainersWithoutLosingUnknownFieldsOrJSONTypes() throws {
        let original = Data(#"{"name":"이상해씨/포켓몬","future":{"flags":[true,false,null],"n":1.25},"pokemon":[]}"#.utf8)
        let value = try JSONDecoder().decode(JSONValue.self, from: original)
        let encoded = try value.encodedContainer()
        let expected = try #require(JSONSerialization.jsonObject(with: original) as? NSDictionary)
        #expect(expected == (try JSONSerialization.jsonObject(with: encoded) as? NSDictionary))
        let array = try JSONDecoder().decode(JSONValue.self, from: Data("[1,true,null]".utf8))
        #expect(try JSONSerialization.jsonObject(with: array.encodedContainer()) is [Any])
        #expect(throws: EncodingError.self) { try JSONValue.string("not a container").encodedContainer() }
    }
}
