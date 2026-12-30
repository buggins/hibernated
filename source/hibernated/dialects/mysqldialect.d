/**
 * HibernateD - Object-Relation Mapping for D programming language, with interface similar to Hibernate. 
 * 
 * Source file hibernated/dialects/mysqldialect.d.
 *
 * This module contains implementation of MySQLDialect class which provides implementation specific SQL syntax information.
 * 
 * Copyright: Copyright 2013
 * License:   $(LINK www.boost.org/LICENSE_1_0.txt, Boost License 1.0).
 * Author:   Vadim Lopatin
 */
module hibernated.dialects.mysqldialect;

import std.conv;

import hibernated.dialect : Dialect;
import hibernated.metadata;
import hibernated.type;
import ddbc.core : SqlType;

string[] MYSQL_RESERVED_WORDS = 
	[
	"ACCESSIBLE", "ADD", "ALL",
	"ALTER", "ANALYZE", "AND",
	"AS", "ASC", "ASENSITIVE",
	"BEFORE", "BETWEEN", "BIGINT",
	"BINARY", "BLOB", "BOTH",
	"BY", "CALL", "CASCADE",
	"CASE", "CHANGE", "CHAR",
	"CHARACTER", "CHECK", "COLLATE",
	"COLUMN", "CONDITION", "CONSTRAINT",
	"CONTINUE", "CONVERT", "CREATE",
	"CROSS", "CURRENT_DATE", "CURRENT_TIME",
	"CURRENT_TIMESTAMP", "CURRENT_USER", "CURSOR",
	"DATABASE", "DATABASES", "DAY_HOUR",
	"DAY_MICROSECOND", "DAY_MINUTE", "DAY_SECOND",
	"DEC", "DECIMAL", "DECLARE",
	"DEFAULT", "DELAYED", "DELETE",
	"DESC", "DESCRIBE", "DETERMINISTIC",
	"DISTINCT", "DISTINCTROW", "DIV",
	"DOUBLE", "DROP", "DUAL",
	"EACH", "ELSE", "ELSEIF",
	"ENCLOSED", "ESCAPED", "EXISTS",
	"EXIT", "EXPLAIN", "FALSE",
	"FETCH", "FLOAT", "FLOAT4",
	"FLOAT8", "FOR", "FORCE",
	"FOREIGN", "FROM", "FULLTEXT",
	"GET", "GRANT", "GROUP",
	"HAVING", "HIGH_PRIORITY", "HOUR_MICROSECOND",
	"HOUR_MINUTE", "HOUR_SECOND", "IF",
	"IGNORE", "IN", "INDEX",
	"INFILE", "INNER", "INOUT",
	"INSENSITIVE", "INSERT", "INT",
	"INT1", "INT2", "INT3",
	"INT4", "INT8", "INTEGER",
	"INTERVAL", "INTO", "IO_AFTER_GTIDS",
	"IO_BEFORE_GTIDS", "IS", "ITERATE",
	"JOIN", "KEY", "KEYS",
	"KILL", "LEADING", "LEAVE",
	"LEFT", "LIKE", "LIMIT",
	"LINEAR", "LINES", "LOAD",
	"LOCALTIME", "LOCALTIMESTAMP", "LOCK",
	"LONG", "LONGBLOB", "LONGTEXT",
	"LOOP", "LOW_PRIORITY", "MASTER_BIND",
	"MASTER_SSL_VERIFY_SERVER_CERT", "MATCH", "MAXVALUE",
	"MEDIUMBLOB", "MEDIUMINT", "MEDIUMTEXT",
	"MIDDLEINT", "MINUTE_MICROSECOND", "MINUTE_SECOND",
	"MOD", "MODIFIES", "NATURAL",
	"NOT", "NO_WRITE_TO_BINLOG", "NULL",
	"NUMERIC", "ON", "OPTIMIZE",
	"OPTION", "OPTIONALLY", "OR",
	"ORDER", "OUT", "OUTER",
	"OUTFILE", "PARTITION", "PRECISION",
	"PRIMARY", "PROCEDURE", "PURGE",
	"RANGE", "READ", "READS",
	"READ_WRITE", "REAL", "REFERENCES",
	"REGEXP", "RELEASE", "RENAME",
	"REPEAT", "REPLACE", "REQUIRE",
	"RESIGNAL", "RESTRICT", "RETURN",
	"REVOKE", "RIGHT", "RLIKE",
	"SCHEMA", "SCHEMAS", "SECOND_MICROSECOND",
	"SELECT", "SENSITIVE", "SEPARATOR",
	"SET", "SHOW", "SIGNAL",
	"SMALLINT", "SPATIAL", "SPECIFIC",
	"SQL", "SQLEXCEPTION", "SQLSTATE",
	"SQLWARNING", "SQL_BIG_RESULT", "SQL_CALC_FOUND_ROWS",
	"SQL_SMALL_RESULT", "SSL", "STARTING",
	"STRAIGHT_JOIN", "TABLE", "TERMINATED",
	"THEN", "TINYBLOB", "TINYINT",
	"TINYTEXT", "TO", "TRAILING",
	"TRIGGER", "TRUE", "UNDO",
	"UNION", "UNIQUE", "UNLOCK",
	"UNSIGNED", "UPDATE", "USAGE",
	"USE", "USING", "UTC_DATE",
	"UTC_TIME", "UTC_TIMESTAMP", "VALUES",
	"VARBINARY", "VARCHAR", "VARCHARACTER",
	"VARYING", "WHEN", "WHERE",
	"WHILE", "WITH", "WRITE",
	"XOR", "YEAR_MONTH", "ZEROFILL",
	"GET", "IO_AFTER_GTIDS", "IO_BEFORE_GTIDS",
	"MASTER_BIND", "ONE_SHOT", "PARTITION",
	"SQL_AFTER_GTIDS", "SQL_BEFORE_GTIDS",
	// reserved since MySQL 5.7 or 8 (checked on 5.7 and 8.4, #218)
	"CUBE", "CUME_DIST", "DENSE_RANK",
	"EMPTY", "EXCEPT", "FIRST_VALUE",
	"FUNCTION", "GENERATED", "GROUPING",
	"GROUPS", "INTERSECT", "JSON_TABLE",
	"LAG", "LAST_VALUE", "LATERAL",
	"LEAD", "NTH_VALUE", "NTILE",
	"OF", "OPTIMIZER_COSTS", "OVER",
	"PERCENT_RANK", "QUALIFY", "RANK",
	"RECURSIVE", "ROW", "ROWS",
	"ROW_NUMBER", "STORED", "SYSTEM",
	"TABLESAMPLE", "VIRTUAL", "WINDOW",
	// reserved only by MariaDB (checked on 11.4, #218)
	"CURRENT_ROLE", "DELETE_DOMAIN_ID", "DO_DOMAIN_IDS",
	"IGNORE_DOMAIN_IDS", "MASTER_DEMOTE_TO_REPLICA", "MASTER_DEMOTE_TO_SLAVE",
	"OFFSET", "PAGE_CHECKSUM", "PARSE_VCOL_EXPR",
	"PORTION", "REF_SYSTEM_ID", "RETURNING",
	"STATS_AUTO_RECALC", "STATS_PERSISTENT", "STATS_SAMPLE_PAGES",
];

class MySQLDialect : Dialect {
    /// There is no OFFSET without a LIMIT.
    override string getLimitSQL(int firstResult, int maxResults) {
        if (firstResult > 0 && maxResults < 0)
            return "LIMIT 18446744073709551615 " ~ super.getLimitSQL(firstResult, maxResults);
        return super.getLimitSQL(firstResult, maxResults);
    }

    ///The character specific to this dialect used to close a quoted identifier.
    override char closeQuote() const { return '`'; }
    ///The character specific to this dialect used to begin a quoted identifier.
    override char  openQuote() const { return '`'; }

    /// `s` as an SQL string expression that means the same with and without the `sql_mode` `NO_BACKSLASH_ESCAPES`,
    /// which the dialect can't know (#217): `'` is doubled, control characters are written as they are, and with a
    /// backslash in `s` it is `REPLACE('C:\\temp', '\\', LEFT('\\', 1))`. `LEFT` gives one backslash in both modes, so
    /// `REPLACE` does nothing where the server reads escapes, and otherwise halves the doubled backslashes. The
    /// character set and collation stay those of a plain literal, and indexes are used as with one.
    override string quoteSqlString(string s) {
        import std.array : replace;
        import std.string : indexOf;

        immutable literal = "'" ~ s.replace("\\", "\\\\").replace("'", "''") ~ "'";
        return s.indexOf('\\') < 0 ? literal : "REPLACE(" ~ literal ~ `, '\\', LEFT('\\', 1))`;
    }

    /// Not for a key MySQL would refuse: with a BLOB or TEXT column, more than 16 columns, or longer than InnoDB's
    /// 3072 bytes, counting 4 bytes (utf8mb4) per character.
    override bool embeddedIdPrimaryKey(const PropertyInfo[] keyProperties) {
        long bytes = 0;
        foreach (pi; keyProperties) {
            immutable SqlType sqlType = pi.columnType.getSqlType();
            if (sqlType == SqlType.BLOB || sqlType == SqlType.CLOB || sqlType == SqlType.NCLOB)
                return false;
            if (auto text = cast(StringType) pi.columnType)
                bytes += 4L * (text.length > 0 ? text.length : 255);
            else
                bytes += 8;
        }
        return keyProperties.length <= 16 && bytes <= 3072;
    }

    /// MySQL 5.7 and MariaDB refuse to drop a referenced table even when one statement drops all of them. Names are
    /// compared by their bytes, in lower case where the server ignores case: its collation would also match a table
    /// whose name differs only by an accent.
    override string getDropForeignKeysQuery(string[] tableNames) {
        import std.format : format;

        string hex;
        foreach (name; tableNames)
            hex ~= (hex.length > 0 ? ", " : "") ~ format("X'%(%02X%)'", cast(const(ubyte)[]) name);
        string sameName(string column) {
            return "IF(@@lower_case_table_names <> 0, CAST(LOWER(" ~ column ~ ") AS BINARY) IN (" ~ lowerNames(tableNames)
                ~ "), CAST(" ~ column ~ " AS BINARY) IN (" ~ hex ~ "))";
        }
        // the names come from the database and can be any: always quoted
        return "SELECT DISTINCT CONCAT('ALTER TABLE `', REPLACE(TABLE_NAME, '`', '``'), '` DROP FOREIGN KEY `',"
            ~ " REPLACE(CONSTRAINT_NAME, '`', '``'), '`') FROM information_schema.KEY_COLUMN_USAGE"
            ~ " WHERE TABLE_SCHEMA = DATABASE() AND REFERENCED_TABLE_SCHEMA = DATABASE()"
            ~ " AND " ~ sameName("TABLE_NAME") ~ " AND " ~ sameName("REFERENCED_TABLE_NAME");
    }

    private static string lowerNames(string[] tableNames) {
        import std.format : format;

        string res;
        foreach (name; tableNames)
            res ~= (res.length > 0 ? ", " : "") ~ format("CAST(LOWER(_utf8mb3 X'%(%02X%)') AS BINARY)", cast(const(ubyte)[]) name);
        return res;
    }

    // returns string like "BIGINT(20) NOT NULL" or "VARCHAR(255) NULL"
    override string getColumnTypeDefinition(const PropertyInfo pi, const PropertyInfo overrideTypeFrom = null) {
        immutable Type type = overrideTypeFrom !is null ? overrideTypeFrom.columnType : pi.columnType;
        immutable SqlType sqlType = type.getSqlType();
        bool fk = pi is null;
        string nullablility = !fk && pi.nullable ? " NULL" : " NOT NULL";
        string pk = !fk && pi.key ? " PRIMARY KEY" : "";
        // MySQL only supports AUTO_INCREMENT for integer types of PRIMARY KEY or UNIQUE.
        string autoinc = (!fk && pi.generated)
                ? (sqlType == SqlType.INTEGER || sqlType == SqlType.BIGINT
                    ? (pi.key
                         ? " AUTO_INCREMENT"
                         : " AUTO_INCREMENT UNIQUE")
                    // Without a generator, use a default so that it it is optional for insert/update.
                    : " DEFAULT " ~ getImplicitDefaultByType(sqlType))
                : "";
        string def = "";
        int len = 0;
        string unsigned = "";
        if (cast(NumberType)type !is null) {
            len = (cast(NumberType)type).length;
            unsigned = (cast(NumberType)type).unsigned ? " UNSIGNED" : "";
        }
        if (cast(StringType)type !is null) {
            len = (cast(StringType)type).length;
        }
        string modifiers = unsigned ~ nullablility ~ def ~ pk ~ autoinc;
        string lenmodifiers = "(" ~ to!string(len > 0 ? len : 255) ~ ")" ~ modifiers;
        switch (sqlType) {
            case SqlType.BIGINT:
                return "BIGINT" ~ modifiers;
                ///sometimes referred to as a type code, that identifies the generic SQL type BINARY.
                //BINARY,
                //sometimes referred to as a type code, that identifies the generic SQL type BIT.
            case SqlType.BIT:
                return "TINYINT" ~ modifiers;
                ///sometimes referred to as a type code, that identifies the generic SQL type BLOB.
            case SqlType.BLOB:
                return "BLOB" ~ nullablility;
                ///somtimes referred to as a type code, that identifies the generic SQL type BOOLEAN.
            case SqlType.BOOLEAN:
                return "TINYINT" ~ modifiers;
                ///sometimes referred to as a type code, that identifies the generic SQL type CHAR.
            case SqlType.CHAR:
                return "CHAR" ~ lenmodifiers;
                ///sometimes referred to as a type code, that identifies the generic SQL type CLOB.
            case SqlType.CLOB:
                return "MEDIUMTEXT";
                //somtimes referred to as a type code, that identifies the generic SQL type DATALINK.
                    //DATALINK,
                    ///sometimes referred to as a type code, that identifies the generic SQL type DATE.
            case SqlType.DATE:
                return "DATE" ~ modifiers;
                ///sometimes referred to as a type code, that identifies the generic SQL type DATETIME.
            case SqlType.DATETIME:
                return "DATETIME" ~ modifiers;
                ///sometimes referred to as a type code, that identifies the generic SQL type DECIMAL.
            case SqlType.DECIMAL:
                return "DOUBLE" ~ modifiers;
                //sometimes referred to as a type code, that identifies the generic SQL type DISTINCT.
                    //DISTINCT,
                    ///sometimes referred to as a type code, that identifies the generic SQL type DOUBLE.
            case SqlType.DOUBLE:
                return "DOUBLE" ~ modifiers;
                ///sometimes referred to as a type code, that identifies the generic SQL type FLOAT.
            case SqlType.FLOAT:
                return "FLOAT" ~ modifiers;
                ///sometimes referred to as a type code, that identifies the generic SQL type INTEGER.
            case SqlType.INTEGER:
                return "INT" ~ modifiers;
                //sometimes referred to as a type code, that identifies the generic SQL type JAVA_OBJECT.
                    //JAVA_OBJECT,
                    ///sometimes referred to as a type code, that identifies the generic SQL type LONGNVARCHAR.
            case SqlType.LONGNVARCHAR:
                return "VARCHAR" ~ lenmodifiers;
                ///sometimes referred to as a type code, that identifies the generic SQL type LONGVARBINARY.
            case SqlType.LONGVARBINARY:
                return "VARCHAR" ~ lenmodifiers;
                ///sometimes referred to as a type code, that identifies the generic SQL type LONGVARCHAR.
            case SqlType.LONGVARCHAR:
                return "VARCHAR" ~ lenmodifiers;
                ///sometimes referred to as a type code, that identifies the generic SQL type NCHAR
            case SqlType.NCHAR:
                return "NCHAR" ~ lenmodifiers;
                ///sometimes referred to as a type code, that identifies the generic SQL type NCLOB.
            case SqlType.NCLOB:
                return "MEDIUMTEXT";
                ///sometimes referred to as a type code, that identifies the generic SQL type NUMERIC.
            case SqlType.NUMERIC:
                return "DOUBLE" ~ modifiers;
                ///sometimes referred to as a type code, that identifies the generic SQL type NVARCHAR.
            case SqlType.NVARCHAR:
                return "NVARCHAR" ~ lenmodifiers;
                ///sometimes referred to as a type code, that identifies the generic SQL type SMALLINT.
            case SqlType.SMALLINT:
                return "SMALLINT" ~ modifiers;
                //sometimes referred to as a type code, that identifies the generic SQL type XML.
                    //SQLXML,
                    //sometimes referred to as a type code, that identifies the generic SQL type STRUCT.
                    //STRUCT,
                    ///sometimes referred to as a type code, that identifies the generic SQL type TIME.
            case SqlType.TIME:
                return "TIME" ~ modifiers;
                //sometimes referred to as a type code, that identifies the generic SQL type TIMESTAMP.
                    //TIMESTAMP,
                    ///sometimes referred to as a type code, that identifies the generic SQL type TINYINT.
            case SqlType.TINYINT:
                return "TINYINT" ~ modifiers;
                ///sometimes referred to as a type code, that identifies the generic SQL type VARBINARY.
            case SqlType.VARBINARY:
                return "VARCHAR" ~ lenmodifiers;
                ///sometimes referred to as a type code, that identifies the generic SQL type VARCHAR.
            case SqlType.VARCHAR:
                return "VARCHAR" ~ lenmodifiers;
            default:
                return "VARCHAR(255)";
        }
    }


	this() {
		addKeywords(MYSQL_RESERVED_WORDS);
	}
}


unittest {
	Dialect dialect = new MySQLDialect();
	assert(dialect.quoteSqlString("abc") == "'abc'");
	assert(dialect.quoteSqlString("a'b'c") == "'a''b''c'"); // the SQL standard form since #95
	assert(dialect.quoteSqlString("a\nc\0\t") == "'a\nc\0\t'"); // the same in every sql_mode (#217)
	assert(dialect.quoteSqlString(`a\b'c\`) == `REPLACE('a\\b''c\\', '\\', LEFT('\\', 1))`);
	assert(dialect.quoteIfNeeded("blabla") == "blabla");
	assert(dialect.quoteIfNeeded("true") == "`true`");
	foreach (word; ["row", "rank", "groups", "Window", "offset"]) // #218
		assert(dialect.quoteIfNeeded(word) == "`" ~ word ~ "`");
	// the table name is compared exactly, without LIKE (#134), as hex literals, which every sql_mode and charset
	// reads the same (#163)
	assert(dialect.getCheckTableExistsSQL("a_b") == "SELECT TABLE_NAME FROM information_schema.TABLES"
		~ " WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = _utf8mb3 X'615F62'"
		~ " AND (@@lower_case_table_names <> 0 OR CAST(TABLE_NAME AS BINARY) = X'615F62')");
	import std.algorithm.searching : canFind;
	assert(dialect.getCheckTableExistsSQL("a\\b'\u0431").canFind("_utf8mb3 X'615C6227D0B1'")); // UTF-8 bytes
}

private string getImplicitDefaultByType(SqlType sqlType) {
    switch (sqlType) {
        case SqlType.BIGINT:
        case SqlType.BIT:
        case SqlType.DECIMAL:
        case SqlType.DOUBLE:
        case SqlType.FLOAT:
        case SqlType.INTEGER:
        case SqlType.NUMERIC:
        case SqlType.SMALLINT:
        case SqlType.TINYINT:
            return "0";
        case SqlType.BOOLEAN:
            return "false";
        case SqlType.CHAR:
        case SqlType.LONGNVARCHAR:
        case SqlType.LONGVARBINARY:
        case SqlType.LONGVARCHAR:
        case SqlType.NCHAR:
        case SqlType.NCLOB:
        case SqlType.NVARCHAR:
        case SqlType.VARBINARY:
        case SqlType.VARCHAR:
            return "''";
        case SqlType.DATE:
        case SqlType.DATETIME:
            return "'1970-01-01'";
        case SqlType.TIME:
            return "'00:00:00'";
        default:
            return "''";
    }
}
