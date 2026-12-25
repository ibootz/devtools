import XCTest
@testable import DevTools

final class QuickTypeTests: XCTestCase {

    // MARK: TypeScript

    func testTypeScriptBasic() throws {
        let json = #"{"id": 1, "name": "Alice", "active": true, "score": 9.5}"#
        let expected = """
        export interface Root {
            id: number;
            name: string;
            active: boolean;
            score: number;
        }
        """
        XCTAssertEqual(try QuickTypeLogic.convert(json), expected)
    }

    func testTypeScriptNestedArrayAndNull() throws {
        let json = """
        {
          "user": {"id": 1, "email": null, "tags": ["a", "b"]},
          "items": [{"sku": "x", "price": 1.5}, {"sku": "y", "price": 2}],
          "meta": {"note": "hi"}
        }
        """
        let expected = """
        export interface Root {
            user: User;
            items: Item[];
            meta: Meta;
        }

        export interface User {
            id: number;
            email: null;
            tags: string[];
        }

        export interface Item {
            sku: string;
            price: number;
        }

        export interface Meta {
            note: string;
        }
        """
        XCTAssertEqual(try QuickTypeLogic.convert(json, language: .typescript), expected)
    }

    func testTypeScriptOptionalNullableAndRootArray() throws {
        let json = #"[{"a": 1, "b": null}, {"a": null, "b": "x"}]"#
        let expected = """
        export interface RootElement {
            a: number | null;
            b: string | null;
        }

        export type Root = RootElement[];
        """
        XCTAssertEqual(try QuickTypeLogic.convert(json), expected)

        let optional = #"[{"id": 1, "note": "hi"}, {"id": 2}]"#
        let optionalExpected = """
        export interface RootElement {
            id: number;
            note?: string;
        }

        export type Root = RootElement[];
        """
        XCTAssertEqual(try QuickTypeLogic.convert(optional), optionalExpected)
    }

    func testTypeScriptQuotedPropertyNames() throws {
        let json = #"{"user-name": 1, "a b": 2, "valid_key": 3}"#
        let expected = """
        export interface Root {
            "user-name": number;
            "a b": number;
            valid_key: number;
        }
        """
        XCTAssertEqual(try QuickTypeLogic.convert(json), expected)
    }

    func testTypeScriptShapeDedupeAndCollision() throws {
        let json = #"{"billing": {"address": {"city": "a"}}, "shipping": {"address": {"zip": "1"}}}"#
        let expected = """
        export interface Root {
            billing: Billing;
            shipping: Shipping;
        }

        export interface Billing {
            address: Address;
        }

        export interface Address {
            city: string;
        }

        export interface Shipping {
            address: ShippingAddress;
        }

        export interface ShippingAddress {
            zip: string;
        }
        """
        XCTAssertEqual(try QuickTypeLogic.convert(json), expected)

        let shared = #"{"home": {"geo": {"lat": 1.0}}, "work": {"geo": {"lat": 2.0}}}"#
        let sharedOutput = try QuickTypeLogic.convert(shared)
        XCTAssertTrue(sharedOutput.contains("    home: Home;"))
        XCTAssertTrue(sharedOutput.contains("    work: Home;"))
        XCTAssertFalse(sharedOutput.contains("Work"))
    }

    // MARK: Swift

    func testSwiftBasic() throws {
        let json = #"{"id": 1, "name": "Alice", "active": true, "score": 9.5}"#
        let expected = """
        import Foundation

        struct Root: Codable {
            let id: Int
            let name: String
            let active: Bool
            let score: Double
        }
        """
        XCTAssertEqual(try QuickTypeLogic.convert(json, language: .swift), expected)
    }

    func testSwiftCodingKeysAndOptional() throws {
        let json = #"[{"user_id": 1, "userName": "a"}, {"user_id": 2, "userName": "b", "email": "c@d.com"}]"#
        let expected = """
        import Foundation

        struct RootElement: Codable {
            let userId: Int
            let userName: String
            let email: String?

            enum CodingKeys: String, CodingKey {
                case userId = "user_id"
                case userName
                case email
            }
        }

        typealias Root = [RootElement]
        """
        XCTAssertEqual(try QuickTypeLogic.convert(json, language: .swift), expected)
    }

    func testSwiftKeywordsAndNestedTypes() throws {
        let json = #"{"default": "x", "class": {"for": 1}, "items": [{"name": "a"}]}"#
        let expected = """
        import Foundation

        struct Root: Codable {
            let default_: String
            let class_: Class
            let items: [Item]

            enum CodingKeys: String, CodingKey {
                case default_ = "default"
                case class_ = "class"
                case items
            }
        }

        struct Class: Codable {
            let for_: Int

            enum CodingKeys: String, CodingKey {
                case for_ = "for"
            }
        }

        struct Item: Codable {
            let name: String
        }
        """
        XCTAssertEqual(try QuickTypeLogic.convert(json, language: .swift), expected)
    }

    func testSwiftAnyCodableAndNull() throws {
        let json = #"{"items": [{"name": "a"}], "mixed": [1, "two"], "empty": []}"#
        let output = try QuickTypeLogic.convert(json, language: .swift)
        XCTAssertTrue(output.hasPrefix("import Foundation\n\nstruct Root: Codable {"))
        XCTAssertTrue(output.contains("    let items: [Item]"))
        XCTAssertTrue(output.contains("    let mixed: [AnyCodable]"))
        XCTAssertTrue(output.contains("    let empty: [AnyCodable]"))
        XCTAssertTrue(output.contains("struct Item: Codable {"))
        XCTAssertTrue(output.contains("struct AnyCodable: Codable {"))

        let nullOnly = try QuickTypeLogic.convert(#"{"a": null}"#, language: .swift)
        XCTAssertTrue(nullOnly.contains("let a: AnyCodable?"))
        XCTAssertTrue(nullOnly.contains("struct AnyCodable: Codable {"))
    }

    // MARK: Go

    func testGoStruct() throws {
        let json = #"{"id": 1, "name": "Alice", "score": 9.5, "active": true, "email": null}"#
        let expected = [
            "package main",
            "",
            "type Root struct {",
            "\tId     int64       `json:\"id\"`",
            "\tName   string      `json:\"name\"`",
            "\tScore  float64     `json:\"score\"`",
            "\tActive bool        `json:\"active\"`",
            "\tEmail  interface{} `json:\"email,omitempty\"`",
            "}",
        ].joined(separator: "\n")
        XCTAssertEqual(try QuickTypeLogic.convert(json, language: .go), expected)
    }

    func testGoOptionalPointersAndRootArray() throws {
        let json = #"[{"name": "x", "age": 3, "tags": ["a"], "nick": "n"}, {"name": "y"}]"#
        let expected = [
            "package main",
            "",
            "type RootElement struct {",
            "\tName string   `json:\"name\"`",
            "\tAge  *int64   `json:\"age,omitempty\"`",
            "\tTags []string `json:\"tags,omitempty\"`",
            "\tNick *string  `json:\"nick,omitempty\"`",
            "}",
            "",
            "type Root []RootElement",
        ].joined(separator: "\n")
        XCTAssertEqual(try QuickTypeLogic.convert(json, language: .go), expected)
    }

    func testGoNestedStruct() throws {
        let json = #"{"user": {"id": 1}, "items": [{"sku": "x"}]}"#
        let expected = [
            "package main",
            "",
            "type Root struct {",
            "\tUser  User   `json:\"user\"`",
            "\tItems []Item `json:\"items\"`",
            "}",
            "",
            "type User struct {",
            "\tId int64 `json:\"id\"`",
            "}",
            "",
            "type Item struct {",
            "\tSku string `json:\"sku\"`",
            "}",
        ].joined(separator: "\n")
        XCTAssertEqual(try QuickTypeLogic.convert(json, language: .go), expected)
    }

    // MARK: Python

    func testPythonDataclasses() throws {
        let json = #"{"id": 1, "name": "Alice", "score": 9.5, "active": true, "email": null, "tags": ["a"], "items": [{"sku": "x"}]}"#
        let expected = """
        from __future__ import annotations

        from dataclasses import dataclass
        from typing import Any, List


        @dataclass
        class Root:
            id: int
            name: str
            score: float
            active: bool
            email: Any
            tags: List[str]
            items: List[Item]


        @dataclass
        class Item:
            sku: str
        """
        XCTAssertEqual(try QuickTypeLogic.convert(json, language: .python), expected)
    }

    func testPythonOptionalUnionAndRootArray() throws {
        let json = #"[{"a": 1, "b": "x", "c": [1, 2.5]}, {"a": null}]"#
        let expected = """
        from __future__ import annotations

        from dataclasses import dataclass
        from typing import List, Optional


        @dataclass
        class RootElement:
            a: Optional[int]
            b: Optional[str]
            c: Optional[List[float]]


        Root = List[RootElement]
        """
        XCTAssertEqual(try QuickTypeLogic.convert(json, language: .python), expected)
    }

    func testPythonKeywordsAndUnion() throws {
        let json = #"{"class": "x", "def": 1, "mixed": [1, "two"], "from": null}"#
        let expected = """
        from __future__ import annotations

        from dataclasses import dataclass
        from typing import Any, List, Union


        @dataclass
        class Root:
            class_: str
            def_: int
            mixed: List[Union[int, str]]
            from_: Any
        """
        XCTAssertEqual(try QuickTypeLogic.convert(json, language: .python), expected)
    }

    // MARK: 根类型与别名

    func testRootPrimitivesAndAliases() throws {
        XCTAssertEqual(try QuickTypeLogic.convert(#""hello""#), "export type Root = string;")
        XCTAssertEqual(try QuickTypeLogic.convert("42"), "export type Root = number;")

        XCTAssertEqual(try QuickTypeLogic.convert(#""hello""#, language: .swift), "import Foundation\n\ntypealias Root = String")
        XCTAssertEqual(try QuickTypeLogic.convert("42", language: .swift), "import Foundation\n\ntypealias Root = Int")
        XCTAssertEqual(try QuickTypeLogic.convert(#""hello""#, language: .go), "package main\n\ntype Root string")
        XCTAssertEqual(try QuickTypeLogic.convert("42", language: .go), "package main\n\ntype Root int64")
        XCTAssertEqual(try QuickTypeLogic.convert(#""hello""#, language: .python), "Root = str")
        XCTAssertEqual(try QuickTypeLogic.convert("42", language: .python), "Root = int")

        XCTAssertEqual(try QuickTypeLogic.convert("[1, 2, 3]"), "export type Root = number[];")
        XCTAssertEqual(try QuickTypeLogic.convert("[1, 2, 3]", language: .swift), "import Foundation\n\ntypealias Root = [Int]")
        XCTAssertEqual(try QuickTypeLogic.convert("[1, 2, 3]", language: .go), "package main\n\ntype Root []int64")
        XCTAssertEqual(try QuickTypeLogic.convert("[1, 2, 3]", language: .python), "from typing import List\n\n\nRoot = List[int]")

        XCTAssertEqual(try QuickTypeLogic.convert(#"[1, "a"]"#), "export type Root = (number | string)[];")
        XCTAssertEqual(try QuickTypeLogic.convert(#"[1, "a"]"#, language: .go), "package main\n\ntype Root []interface{}")
        XCTAssertEqual(try QuickTypeLogic.convert(#"[1, "a"]"#, language: .python), "from typing import List, Union\n\n\nRoot = List[Union[int, str]]")
    }

    func testEmptyContainers() throws {
        let emptyObject = "{}"
        XCTAssertEqual(try QuickTypeLogic.convert(emptyObject), "export interface Root {\n}")
        XCTAssertEqual(try QuickTypeLogic.convert(emptyObject, language: .swift), "import Foundation\n\nstruct Root: Codable {\n}")
        XCTAssertEqual(try QuickTypeLogic.convert(emptyObject, language: .go), "package main\n\ntype Root struct {\n}")
        XCTAssertEqual(try QuickTypeLogic.convert(emptyObject, language: .python), "from __future__ import annotations\n\nfrom dataclasses import dataclass\n\n\n@dataclass\nclass Root:\n    pass")

        let emptyArrayField = #"{"items": []}"#
        XCTAssertTrue(try QuickTypeLogic.convert(emptyArrayField).contains("    items: unknown[];"))
        XCTAssertTrue(try QuickTypeLogic.convert(emptyArrayField, language: .go).contains("\tItems []interface{} `json:\"items\"`"))
        let python = try QuickTypeLogic.convert(emptyArrayField, language: .python)
        XCTAssertTrue(python.hasPrefix("from __future__ import annotations\n\nfrom dataclasses import dataclass\nfrom typing import Any, List\n\n\n@dataclass\nclass Root:"))
        XCTAssertTrue(python.contains("    items: List[Any]"))
    }

    func testCustomRootName() throws {
        let options = QuickTypeOptions(rootName: "ApiResponse", language: .typescript)
        XCTAssertEqual(try QuickTypeLogic.convert(#"{"id": 1}"#, options: options), "export interface ApiResponse {\n    id: number;\n}")

        XCTAssertTrue(try QuickTypeLogic.convert(#"{"id": 1}"#, language: .swift, rootName: "User").contains("struct User: Codable {"))
        XCTAssertTrue(try QuickTypeLogic.convert(#"{"id": 1}"#, language: .go, rootName: "User").contains("type User struct {"))
        XCTAssertTrue(try QuickTypeLogic.convert(#"{"id": 1}"#, language: .python, rootName: "User").contains("class User:"))

        let array = try QuickTypeLogic.convert(#"[{"id": 1}]"#, language: .typescript, rootName: "Users")
        XCTAssertTrue(array.contains("export interface UsersElement {"))
        XCTAssertTrue(array.contains("export type Users = UsersElement[];"))
    }

    func testUnicodeEscapesAndNumbers() throws {
        let json = #"{"msg": "caf\u00e9 \u4f60\u597d", "emoji": "\ud83d\ude00", "big": 1e3, "neg": -2.5, "flag": false}"#
        let expected = """
        export interface Root {
            msg: string;
            emoji: string;
            big: number;
            neg: number;
            flag: boolean;
        }
        """
        XCTAssertEqual(try QuickTypeLogic.convert(json), expected)

        XCTAssertEqual(try QuickTypeLogic.convert(#"{"\u0069d": 1}"#), "export interface Root {\n    id: number;\n}")
    }

    // MARK: 错误处理

    func testInvalidInputs() {
        XCTAssertThrowsError(try QuickTypeLogic.convert("   \n")) { error in
            XCTAssertEqual(error as? QuickTypeError, .emptyInput)
        }
        assertInvalidJSON("{")
        assertInvalidJSON(#"{"a": 1,}"#)
        assertInvalidJSON(#"{"a" 1}"#)
        assertInvalidJSON("[1, 2")
        assertInvalidJSON(#"{"a": 01}"#)
        assertInvalidJSON(#"{"a": "unterminated}"#)
        assertInvalidJSON(#"{"a": 1} extra"#)
        assertInvalidJSON("nul")
        assertInvalidJSON(#"{"a": [1,, 2]}"#)

        assertInvalidRootName(#"{"a": 1}"#, rootName: "   ")
        assertInvalidRootName(#"{"a": 1}"#, rootName: "1Root")
        assertInvalidRootName(#"{"a": 1}"#, rootName: "My-Root")
    }

    func testLoneSurrogateEscapesAreRejected() {
        assertInvalidJSON(#"{"a": "\ud83d"}"#)
        assertInvalidJSON(#"{"a": "\ude00"}"#)
        assertInvalidJSON(#"{"a": "\ud83dx"}"#)
        assertInvalidJSON(#"{"a": "\ud83d\u0041"}"#)
    }

    func testErrorPositionCountsLeadingBlankLines() {
        XCTAssertThrowsError(try QuickTypeLogic.convert("\n\n  {\"a\" 1}")) { error in
            XCTAssertEqual(error.localizedDescription, "第 3 行第 8 列：期望 ':'")
        }
    }

    func testIntegerLiteralsOverflowingIntBecomeDouble() throws {
        let json = #"{"max": 9223372036854775807, "over": 9223372036854775808, "neg": -0, "exp": 1e2, "frac": 1.0}"#
        XCTAssertEqual(try QuickTypeLogic.convert(json, language: .swift), """
        import Foundation

        struct Root: Codable {
            let max: Int
            let over: Double
            let neg: Int
            let exp: Double
            let frac: Double
        }
        """)
    }

    func testDuplicateKeysMergeTypes() throws {
        XCTAssertEqual(
            try QuickTypeLogic.convert(#"{"a": 1, "b": true, "a": "x"}"#),
            "export interface Root {\n    a: number | string;\n    b: boolean;\n}"
        )
    }

    private func assertInvalidJSON(_ input: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try QuickTypeLogic.convert(input), file: file, line: line) { error in
            XCTAssertTrue(error is JSONParseError, "期望 JSONParseError，实际 \(error)", file: file, line: line)
        }
    }

    // MARK: 名称与推断

    /// 空数组提供不了元素类型，应采用同一位置其他样本的类型。
    func testEmptyArrayDoesNotWidenElementType() throws {
        XCTAssertEqual(try QuickTypeLogic.convert(#"[{"tags":[]},{"tags":["a"]}]"#), """
        export interface RootElement {
            tags: string[];
        }

        export type Root = RootElement[];
        """)
    }

    /// 根不是对象时，根名留给类型别名，嵌套的 root 字段不能再用它。
    func testRootAliasDoesNotCollideWithNestedType() throws {
        XCTAssertEqual(try QuickTypeLogic.convert(#"[{"root":{"a":1}}]"#, options: .init(language: .swift)), """
        import Foundation

        struct RootElement: Codable {
            let root: RootElementRoot
        }

        struct RootElementRoot: Codable {
            let a: Int
        }

        typealias Root = [RootElement]
        """)
    }

    func testSwiftInvalidIdentifiers() throws {
        XCTAssertEqual(
            try QuickTypeLogic.convert(#"{"²":1,"precedencegroup":2,"a`b":3}"#, options: .init(language: .swift)), """
            import Foundation

            struct Root: Codable {
                let field: Int
                let precedencegroup_: Int
                let aB: Int

                enum CodingKeys: String, CodingKey {
                    case field = "²"
                    case precedencegroup_ = "precedencegroup"
                    case aB = "a`b"
                }
            }
            """
        )
    }

    /// encoding/json 只处理大写字母开头的字段；标签 `-` 表示忽略；标签里的逗号是选项分隔符。
    func testGoFieldsReachableByEncodingJSON() throws {
        let output = try QuickTypeLogic.convert(#"{"名称":1,"-":2,"a,b":3}"#, options: .init(language: .go))
        XCTAssertTrue(output.contains(#"Field名称 int64 `json:"名称"`"#), output)
        XCTAssertTrue(output.contains(#"`json:"-,"`"#), output)
        XCTAssertTrue(output.contains(#"// encoding/json cannot match key "a,b""#), output)
    }

    func testReservedRootNameIsRejected() {
        XCTAssertThrowsError(try QuickTypeLogic.convert("[1]", options: .init(rootName: "String", language: .swift))) { error in
            guard case .invalidRootName? = error as? QuickTypeError else {
                return XCTFail("期望 invalidRootName，实际 \(error)")
            }
        }
    }

    // MARK: 规模

    func testDeepNestingOnSmallStack() throws {
        let json = String(repeating: "[", count: 2000) + "1" + String(repeating: "]", count: 2000)
        let output = try onSmallStack { try QuickTypeLogic.convert(json) }
        XCTAssertEqual(output, "export type Root = number" + String(repeating: "[]", count: 2000) + ";")
    }

    /// 每一层对象都曾重复推断内层，耗时随深度急剧增长。
    func testDeepObjectsScale() throws {
        let json = String(repeating: #"{"a":"#, count: 1500) + "1" + String(repeating: "}", count: 1500)
        try assertScales {
            let output = try onSmallStack { try QuickTypeLogic.convert(json) }
            XCTAssertEqual(output.components(separatedBy: "export interface ").count - 1, 1500)
        }
    }

    func testManyDistinctObjectsScale() throws {
        let members = (0..<20_000).map { #""a\#($0)":{"f\#($0)":{"k\#($0)":1}}"# }
        try assertScales {
            let output = try QuickTypeLogic.convert("{" + members.joined(separator: ",") + "}")
            XCTAssertEqual(output.components(separatedBy: "export interface ").count - 1, 40_001)
        }
    }

    private func assertInvalidRootName(_ json: String, rootName: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try QuickTypeLogic.convert(json, options: QuickTypeOptions(rootName: rootName)), file: file, line: line) { error in
            guard let quickTypeError = error as? QuickTypeError, case .invalidRootName(_) = quickTypeError else {
                XCTFail("期望 invalidRootName，实际 \(error)", file: file, line: line)
                return
            }
        }
    }
}
