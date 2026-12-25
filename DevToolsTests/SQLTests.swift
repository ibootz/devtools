import XCTest
@testable import DevTools

final class SQLTests: XCTestCase {

    func testBeautifySelect() throws {
        let input = "select id, name from users where age > 18 and status = 'active' order by name desc limit 10;"
        let expected = "SELECT\n" +
            "  id,\n" +
            "  name\n" +
            "FROM\n" +
            "  users\n" +
            "WHERE\n" +
            "  age > 18\n" +
            "  AND status = 'active'\n" +
            "ORDER BY\n" +
            "  name DESC\n" +
            "LIMIT 10;"
        XCTAssertEqual(try SQLLogic.beautify(input), expected)
    }

    func testBeautifyJoin() throws {
        let input = "select u.id, o.total from users u left join orders o on u.id = o.user_id and o.status = 'paid' where u.age > 18;"
        let expected = "SELECT\n" +
            "  u.id,\n" +
            "  o.total\n" +
            "FROM\n" +
            "  users u\n" +
            "  LEFT JOIN orders o ON u.id = o.user_id\n" +
            "  AND o.status = 'paid'\n" +
            "WHERE\n" +
            "  u.age > 18;"
        XCTAssertEqual(try SQLLogic.beautify(input), expected)
    }

    func testBeautifyInsertUpdateDelete() throws {
        XCTAssertEqual(
            try SQLLogic.beautify("insert into users (id, name) values (1, 'a'), (2, 'b');"),
            "INSERT INTO users (id, name)\nVALUES\n  (1, 'a'),\n  (2, 'b');"
        )
        XCTAssertEqual(
            try SQLLogic.beautify("update users set name = 'x', age = 20 where id = 1;"),
            "UPDATE users\nSET\n  name = 'x',\n  age = 20\nWHERE\n  id = 1;"
        )
        XCTAssertEqual(
            try SQLLogic.beautify("delete from users where id = 1;"),
            "DELETE FROM users\nWHERE\n  id = 1;"
        )
    }

    func testBeautifyCreateTable() throws {
        XCTAssertEqual(
            try SQLLogic.beautify("create table users (id int primary key, name varchar(100));"),
            "CREATE TABLE users (\n  id INT PRIMARY KEY,\n  name VARCHAR(100)\n);"
        )
    }

    func testBeautifySubqueryAndUnion() throws {
        XCTAssertEqual(
            try SQLLogic.beautify("select * from users where id in (select user_id from orders where total > 100);"),
            "SELECT\n" +
            "  *\n" +
            "FROM\n" +
            "  users\n" +
            "WHERE\n" +
            "  id IN (\n" +
            "    SELECT\n" +
            "      user_id\n" +
            "    FROM\n" +
            "      orders\n" +
            "    WHERE\n" +
            "      total > 100\n" +
            "  );"
        )
        XCTAssertEqual(
            try SQLLogic.beautify("select id from a union all select id from b;"),
            "SELECT\n  id\nFROM\n  a\nUNION ALL\nSELECT\n  id\nFROM\n  b;"
        )
    }

    func testBeautifyComments() throws {
        XCTAssertEqual(
            try SQLLogic.beautify("-- get users\nselect * from users /* all */ where id = 1;"),
            "-- get users\nSELECT\n  *\nFROM\n  users /* all */\nWHERE\n  id = 1;"
        )
        XCTAssertEqual(
            try SQLLogic.beautify("select id -- comment\nfrom users;"),
            "SELECT\n  id -- comment\nFROM\n  users;"
        )
    }

    func testBeautifyDistinctCaseAndPagination() throws {
        XCTAssertEqual(
            try SQLLogic.beautify("select distinct name from users;"),
            "SELECT DISTINCT\n  name\nFROM\n  users;"
        )
        XCTAssertEqual(
            try SQLLogic.beautify("select * from t order by id asc limit 10 offset 20;"),
            "SELECT\n  *\nFROM\n  t\nORDER BY\n  id ASC\nLIMIT 10\nOFFSET 20;"
        )
        XCTAssertEqual(
            try SQLLogic.beautify("select id, case when a > 1 then 'x' else 'y' end as label from t;"),
            "SELECT\n  id,\n  CASE WHEN a > 1 THEN 'x' ELSE 'y' END AS label\nFROM\n  t;"
        )
    }

    func testBeautifyIndentOptions() throws {
        let input = "select id from users;"
        XCTAssertEqual(
            try SQLLogic.beautify(input, options: FormatterOptions(indent: .fourSpaces)),
            "SELECT\n    id\nFROM\n    users;"
        )
        XCTAssertEqual(
            try SQLLogic.beautify(input, options: FormatterOptions(indent: .tab)),
            "SELECT\n\tid\nFROM\n\tusers;"
        )
    }

    func testMinify() throws {
        XCTAssertEqual(
            try SQLLogic.minify("SELECT id, name FROM users WHERE age > 18;"),
            "SELECT id,name FROM users WHERE age>18;"
        )
        XCTAssertEqual(
            try SQLLogic.minify("SELECT id -- pk\nFROM users /* all */ WHERE id = 1;"),
            "SELECT id -- pk\nFROM users /* all */ WHERE id=1;"
        )
        XCTAssertEqual(
            try SQLLogic.minify("SELECT\n  id,\n  name\nFROM\n  users\nWHERE\n  a = 1\n  AND b = 2;"),
            "SELECT id,name FROM users WHERE a=1 AND b=2;"
        )
    }

    func testEmptyInputThrows() {
        XCTAssertThrowsError(try SQLLogic.beautify(" ")) { error in
            XCTAssertEqual(error as? FormatterError, .emptyInput)
        }
        XCTAssertThrowsError(try SQLLogic.minify("\n")) { error in
            XCTAssertEqual(error as? FormatterError, .emptyInput)
        }
    }

    func testMalformedInputThrows() {
        XCTAssertThrowsError(try SQLLogic.beautify("select 'abc")) { error in
            XCTAssertEqual(error as? FormatterError, .malformed("字符串未闭合"))
        }
        XCTAssertThrowsError(try SQLLogic.beautify("select * from users where id = 1);")) { error in
            XCTAssertEqual(error as? FormatterError, .malformed("多余的 )"))
        }
        XCTAssertThrowsError(try SQLLogic.minify("select * from users where (id = 1;")) { error in
            XCTAssertEqual(error as? FormatterError, .malformed("括号未闭合：缺少 )"))
        }
        XCTAssertThrowsError(try SQLLogic.beautify("select 1 /* open")) { error in
            XCTAssertEqual(error as? FormatterError, .malformed("块注释未闭合（缺少 */）"))
        }
    }
}
