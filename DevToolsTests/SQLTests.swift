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

    func testImplicitJoinAliasIsNotDuplicated() throws {
        XCTAssertEqual(
            try SQLLogic.beautify("select 1 from a join b on a.id = b.id"),
            "SELECT\n  1\nFROM\n  a\n  JOIN b ON a.id = b.id"
        )
    }

    /// 提示注释位于关键字之间时不能丢。
    func testCommentsInsidePhrasesAreKept() throws {
        XCTAssertEqual(
            try SQLLogic.beautify("select /*+ hint */ distinct a from t"),
            "SELECT\n  /*+ hint */ DISTINCT a\nFROM\n  t"
        )
    }

    /// `#` 注释到行尾为止，换行丢了会把后面的语句一起注释掉。
    func testHashCommentEndsAtLineBreak() throws {
        XCTAssertEqual(try SQLLogic.minify("# c\nselect 1"), "# c\nselect 1")
    }

    /// PostgreSQL 的 `$tag$ … $tag$` 是字符串，内容原样保留。
    func testDollarQuotedStrings() throws {
        XCTAssertEqual(try SQLLogic.minify("select $q$it's  a$q$"), "select $q$it's  a$q$")
        XCTAssertEqual(try SQLLogic.minify("select $$ a  b $$"), "select $$ a  b $$")
    }

    /// 标准 SQL 里 `'\\'` 是只含一个反斜杠的字符串。
    func testBackslashIsOrdinaryCharacterInStandardStrings() throws {
        XCTAssertEqual(
            try SQLLogic.minify("select * from t where a like 'x' escape '\\'"),
            "select *from t where a like 'x' escape '\\'"
        )
    }

    /// `E'…'`、`N'…'`、`x'…'` 的前缀与引号之间不能有空格。
    func testStringPrefixesStayAttached() throws {
        XCTAssertEqual(try SQLLogic.minify("select E'a\\n', N'b', x'0F'"), "select E'a\\n',N'b',x'0F'")
    }

    /// `- -1` 去掉空格会变成 `--` 注释。
    func testDoubleMinusIsNotTurnedIntoComment() throws {
        XCTAssertEqual(try SQLLogic.beautify("select - - b"), "SELECT\n  - -b")
    }

    func testMultiCharacterOperatorsStayTogether() throws {
        XCTAssertEqual(
            try SQLLogic.beautify("select a #>> b, a <@ b, a !~* b, a << 1, a == b"),
            "SELECT\n  a #>> b,\n  a <@ b,\n  a !~* b,\n  a << 1,\n  a == b"
        )
    }

    /// MyBatis、模板与驱动的占位符不能拆开。
    func testPlaceholdersStayTogether() throws {
        XCTAssertEqual(
            try SQLLogic.beautify("select * from t where a = #{x} and b = ${y} and c = %(z)s and d = %s"),
            "SELECT\n  *\nFROM\n  t\nWHERE\n  a = #{x}\n  AND b = ${y}\n  AND c = %(z)s\n  AND d = %s"
        )
    }

    /// 限定名里的关键字是标识符，标识符可能区分大小写。
    func testQualifiedNamesKeepCase() throws {
        XCTAssertEqual(
            try SQLLogic.beautify("select t.date, t.order from db.values t"),
            "SELECT\n  t.date,\n  t.order\nFROM\n  db.values t"
        )
    }
}
