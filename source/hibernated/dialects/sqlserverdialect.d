/**
 * HibernateD - Object-Relation Mapping for D programming language, with interface similar to Hibernate.
 *
 * Source file hibernated/dialects/sqlserverdialect.d.
 *
 * This module contains the dialect for Microsoft SQL Server 2017 and later, used with ddbc's native driver (the
 * `MSSQL` configuration).
 *
 * What differs from the other databases:
 * $(UL
 *   $(LI With SQL Server's default collation, comparing strings ignores case, also in unique indexes and keys.)
 *   $(LI In a `LIKE` pattern, `[` starts a set of characters; write `[[]` for the character itself.)
 *   $(LI Strings are `NVARCHAR(n)`, 255 characters if the property has no length, and `NVARCHAR(MAX)` for a length
 *     above 4000. A `NVARCHAR(MAX)` column can't be a key or have an index.)
 *   $(LI There are no unsigned types except for one byte: `ushort` is stored as `INT`, `uint` as `BIGINT`, `ulong` as
 *     `DECIMAL(20, 0)`, and `byte` as `SMALLINT`.)
 *   $(LI The same property twice in ORDER BY is an error.)
 * )
 *
 * Copyright: Copyright 2026
 * License:   $(LINK www.boost.org/LICENSE_1_0.txt, Boost License 1.0).
 * Author:   Vadim Lopatin
 */
module hibernated.dialects.sqlserverdialect;

import std.conv : to;

import hibernated.dialect : Dialect;
import hibernated.metadata;
import hibernated.type;
import ddbc.core : SqlType;

/// The words SQL Server doesn't accept as names without quotes (asked from SQL Server 2022), and the other reserved
/// ones of its documentation.
immutable string[] SQLSERVER_RESERVED_WORDS = [
    "ADD", "ALL", "ALTER", "AND", "ANY", "AS", "ASC", "AUTHORIZATION", "BACKUP", "BEGIN", "BETWEEN", "BREAK",
    "BROWSE", "BULK", "BY", "CASCADE", "CASE", "CHECK", "CHECKPOINT", "CLOSE", "CLUSTERED", "COALESCE",
    "COLLATE", "COLUMN", "COMMIT", "COMPUTE", "CONSTRAINT", "CONTAINS", "CONTAINSTABLE", "CONTINUE", "CONVERT",
    "CREATE", "CROSS", "CURRENT", "CURRENT_DATE", "CURRENT_TIME", "CURRENT_TIMESTAMP", "CURRENT_USER", "CURSOR",
    "DATABASE", "DBCC", "DEALLOCATE", "DECLARE", "DEFAULT", "DELETE", "DENY", "DESC", "DISK", "DISTINCT",
    "DISTRIBUTED", "DOUBLE", "DROP", "DUMP", "ELSE", "END", "ERRLVL", "ESCAPE", "EXCEPT", "EXEC", "EXECUTE",
    "EXISTS", "EXIT", "EXTERNAL", "FETCH", "FILE", "FILLFACTOR", "FOR", "FOREIGN", "FREETEXT", "FREETEXTTABLE",
    "FROM", "FULL", "FUNCTION", "GOTO", "GRANT", "GROUP", "HAVING", "HOLDLOCK", "IDENTITY", "IDENTITYCOL",
    "IDENTITY_INSERT", "IF", "IN", "INDEX", "INNER", "INSERT", "INTERSECT", "INTO", "IS", "JOIN", "KEY", "KILL",
    "LEFT", "LIKE", "LINENO", "LOAD", "MERGE", "NATIONAL", "NOCHECK", "NONCLUSTERED", "NOT", "NULL", "NULLIF",
    "OF", "OFF", "OFFSETS", "ON", "OPEN", "OPENDATASOURCE", "OPENQUERY", "OPENROWSET", "OPENXML", "OPTION",
    "OR", "ORDER", "OUTER", "OVER", "PERCENT", "PIVOT", "PLAN", "PRECISION", "PRIMARY", "PRINT", "PROC",
    "PROCEDURE", "PUBLIC", "RAISERROR", "READ", "READTEXT", "RECONFIGURE", "REFERENCES", "REPLICATION",
    "RESTORE", "RESTRICT", "RETURN", "REVERT", "REVOKE", "RIGHT", "ROLLBACK", "ROWCOUNT", "ROWGUIDCOL", "RULE",
    "SAVE", "SCHEMA", "SECURITYAUDIT", "SELECT", "SEMANTICKEYPHRASETABLE", "SEMANTICSIMILARITYDETAILSTABLE",
    "SEMANTICSIMILARITYTABLE", "SESSION_USER", "SET", "SETUSER", "SHUTDOWN", "SOME", "STATISTICS",
    "SYSTEM_USER", "TABLE", "TABLESAMPLE", "TEXTSIZE", "THEN", "TO", "TOP", "TRAN", "TRANSACTION", "TRIGGER",
    "TRUNCATE", "TRY_CONVERT", "TSEQUAL", "UNION", "UNIQUE", "UNPIVOT", "UPDATE", "UPDATETEXT", "USE", "USER",
    "VALUES", "VARYING", "VIEW", "WAITFOR", "WHEN", "WHERE", "WHILE", "WITH", "WITHIN", "WRITETEXT",
];

/// The dialect for Microsoft SQL Server; see the module's description.
class SQLServerDialect : Dialect {
    /// SQL Server reads `"name"` as well as `[name]`: ddbc's connections have `QUOTED_IDENTIFIER` on.
    override char closeQuote() const { return '"'; }
    /// ditto
    override char openQuote() const { return '"'; }

    this() {
        foreach (word; SQLSERVER_RESERVED_WORDS)
            keywordList[word] = 1;
    }

    /// The definition of a column, without its name: e.g. `BIGINT IDENTITY(1,1) NOT NULL PRIMARY KEY`.
    override string getColumnTypeDefinition(const PropertyInfo pi, const PropertyInfo overrideTypeFrom = null) {
        immutable Type type = overrideTypeFrom !is null ? overrideTypeFrom.columnType : pi.columnType;
        immutable SqlType sqlType = type.getSqlType();
        immutable bool fk = pi is null;
        string modifiers = !fk && pi.nullable ? " NULL" : " NOT NULL";
        if (!fk && pi.key)
            modifiers ~= keyBytes(pi) > maxClusteredKey ? " PRIMARY KEY NONCLUSTERED" : " PRIMARY KEY";
        if (!fk && pi.generated) {
            if (pi.key && isIntegerType(sqlType))
                modifiers = " IDENTITY(1,1)" ~ modifiers;
            else if (sqlType != SqlType.BLOB) // without a generator: optional for insert and update
                modifiers ~= " DEFAULT " ~ getImplicitDefaultByType(sqlType);
        }
        return getTypeName(type, sqlType) ~ modifiers;
    }

    private static string getTypeName(immutable Type type, SqlType sqlType) {
        auto number = cast(NumberType) type;
        auto text = cast(StringType) type;
        immutable bool unsigned = number !is null && number.unsigned;
        switch (sqlType) {
            case SqlType.BIGINT:
                return unsigned ? "DECIMAL(20, 0)" : "BIGINT";
            case SqlType.INTEGER:
                return unsigned ? "BIGINT" : "INT";
            case SqlType.SMALLINT:
                return unsigned ? "INT" : "SMALLINT";
            case SqlType.TINYINT: // 0 to 255
                return unsigned ? "TINYINT" : "SMALLINT";
            case SqlType.BIT:
            case SqlType.BOOLEAN:
                return "BIT";
            case SqlType.FLOAT:
                return "REAL";
            case SqlType.DOUBLE:
                return "FLOAT(53)";
            case SqlType.NUMERIC:
            case SqlType.DECIMAL:
                return "DECIMAL(38, 10)";
            case SqlType.DATE:
                return "DATE";
            case SqlType.DATETIME:
                return "DATETIME2";
            case SqlType.TIME:
                return "TIME";
            case SqlType.BLOB:
                return "VARBINARY(MAX)";
            default:
                immutable int length = text !is null && text.length > 0 ? text.length : defaultLength;
                return length > maxLength ? "NVARCHAR(MAX)" : "NVARCHAR(" ~ length.to!string ~ ")";
        }
    }

    private enum defaultLength = 255;
    private enum maxLength = 4000; // of an NVARCHAR(n)

    private static bool isIntegerType(SqlType sqlType) {
        return sqlType == SqlType.BIGINT || sqlType == SqlType.INTEGER || sqlType == SqlType.SMALLINT
            || sqlType == SqlType.TINYINT;
    }

    private enum maxClusteredKey = 900; // bytes
    private enum maxNonclusteredKey = 1700;

    /// The longest value of key columns with the types of these properties, in bytes.
    private static long keyBytes(const PropertyInfo[] keyProperties...) {
        long bytes = 0;
        foreach (pi; keyProperties) {
            if (pi.columnType.getSqlType() == SqlType.BLOB)
                bytes += int.max;
            else if (auto text = cast(StringType) pi.columnType)
                bytes += 2L * (text.length > 0 ? text.length : defaultLength);
            else
                bytes += 13; // the longest of the others: DECIMAL(20, 0)
        }
        return bytes;
    }

    /// Not for a key SQL Server would refuse, now or for long values: with more than 32 columns, or longer than 1700 bytes.
    override bool embeddedIdPrimaryKey(const PropertyInfo[] keyProperties) {
        return keyProperties.length <= 32 && keyBytes(keyProperties) <= maxNonclusteredKey;
    }

    /// The rows are ordered by the key (clustered) if it can't be longer than the 900 bytes allowed for that.
    override string getPrimaryKeySQL(string[] columnNames, const PropertyInfo[] keyProperties) {
        return (keyBytes(keyProperties) > maxClusteredKey ? "PRIMARY KEY NONCLUSTERED " : "PRIMARY KEY ")
            ~ createFieldListSQL(columnNames);
    }

    /// A `BIT` column is a value, not a condition.
    override string getBooleanConditionSQL(string column) {
        return column ~ " = 1";
    }

    /// `s` as a Unicode literal, `N'...'`: without the `N`, characters outside the database's code page would be
    /// lost. A backslash before a line break continues the literal on the next line, and both would be dropped, so the
    /// literal is split between them: `(N'a\' + N'<line break>b')`. A long one is joined as `NVARCHAR(MAX)`, as the
    /// result would be cut to 4000 characters.
    /// Throws: `HibernatedException` if `s` contains a NUL character.
    override string quoteSqlString(string s) {
        import std.array : replace;

        immutable literal = "N" ~ quoteSqlStringStandard(s);
        immutable split = literal.replace("\\\n", "\\' + N'\n").replace("\\\r", "\\' + N'\r");
        if (split.length == literal.length)
            return literal;
        return (s.length > maxLength ? "(CAST(N'' AS NVARCHAR(MAX)) + " : "(") ~ split ~ ")";
    }

    /// Looks in the user's default schema, where names without a schema are created.
    override string getCheckTableExistsSQL(string tableName) {
        return "SELECT name FROM sys.tables WHERE schema_id = SCHEMA_ID() AND name = " ~ quoteSqlString(tableName);
    }

    override string getUniqueIndexItemSQL(string indexName, string[] columnNames) {
        return "UNIQUE " ~ createFieldListSQL(columnNames);
    }

    /// SQL Server counts NULLs as equal: the index leaves out the rows that have one.
    override string getNullableUniqueIndexSQL(string tableName, string indexName, string[] columnNames, string[] nullableColumnNames) {
        string condition;
        foreach (name; nullableColumnNames)
            condition ~= (condition.length > 0 ? " AND " : " WHERE ") ~ quoteIfNeeded(name) ~ " IS NOT NULL";
        return getUniqueIndexSQL(tableName, indexName, columnNames) ~ condition;
    }

    /// `IF EXISTS`: SQL Server creates no index for a foreign key.
    override string getDropIndexSQL(string tableName, string indexName) {
        return "DROP INDEX IF EXISTS " ~ quoteIfNeeded(indexName) ~ " ON " ~ quoteIfNeeded(tableName);
    }

    override string getDropForeignKeySQL(string tableName, string indexName) {
        return "ALTER TABLE " ~ quoteIfNeeded(tableName) ~ " DROP CONSTRAINT " ~ quoteIfNeeded(indexName);
    }

    /// SQL Server refuses to drop a table that a foreign key refers to, even together with the other table.
    override string getDropForeignKeysQuery(string[] tableNames) {
        string names;
        foreach (name; tableNames)
            names ~= (names.length > 0 ? ", " : "") ~ quoteSqlString(name);
        return "SELECT N'ALTER TABLE ' + QUOTENAME(t.name) + N' DROP CONSTRAINT ' + QUOTENAME(fk.name)"
            ~ " FROM sys.foreign_keys AS fk"
            ~ " INNER JOIN sys.tables AS t ON t.object_id = fk.parent_object_id"
            ~ " INNER JOIN sys.tables AS r ON r.object_id = fk.referenced_object_id"
            ~ " WHERE t.schema_id = SCHEMA_ID() AND r.schema_id = SCHEMA_ID()"
            ~ " AND t.name IN (" ~ names ~ ") AND r.name IN (" ~ names ~ ")";
    }

    /// The clause belongs to ORDER BY, so a query without one gets one that orders nothing. FETCH takes no 0: for no rows,
    /// all of them are skipped.
    override string getPagingSQL(int firstResult, int maxResults, bool ordered) {
        if (firstResult <= 0 && maxResults < 0)
            return "";
        string res = ordered ? "" : "ORDER BY (SELECT NULL) ";
        if (maxResults == 0)
            return res ~ "OFFSET " ~ long.max.to!string ~ " ROWS";
        res ~= "OFFSET " ~ (firstResult > 0 ? firstResult : 0).to!string ~ " ROWS";
        return maxResults < 0 ? res : res ~ " FETCH NEXT " ~ maxResults.to!string ~ " ROWS ONLY";
    }

    /// An `IDENTITY` column accepts a value only while `IDENTITY_INSERT` is on. ddbc runs a statement with parameters,
    /// which this one has, through `sp_executesql`: the option is off again after it, also when the insert fails.
    override string getInsertWithKeySQL(string query, const EntityInfo entity) {
        if (!isIntegerType(entity.getKeyProperty().columnType.getSqlType()))
            return query; // not an IDENTITY column
        return "SET IDENTITY_INSERT " ~ quoteIfNeeded(entity.tableName) ~ " ON; " ~ query;
    }
}

private string getImplicitDefaultByType(SqlType sqlType) {
    switch (sqlType) {
        case SqlType.BIGINT:
        case SqlType.BIT:
        case SqlType.BOOLEAN:
        case SqlType.DECIMAL:
        case SqlType.DOUBLE:
        case SqlType.FLOAT:
        case SqlType.INTEGER:
        case SqlType.NUMERIC:
        case SqlType.SMALLINT:
        case SqlType.TINYINT:
            return "0";
        case SqlType.DATE:
        case SqlType.DATETIME:
            return "'1970-01-01'";
        case SqlType.TIME:
            return "'00:00:00'";
        default:
            return "''";
    }
}

unittest {
    // string literals
    import std.exception : assertThrown;
    Dialect d = new SQLServerDialect();
    assert(d.quoteSqlString("a'b\\c\n") == "N'a''b\\c\n'");
    assert(d.quoteSqlString("a\\\nb") == "(N'a\\' + N'\nb')");
    assert(d.quoteSqlString("\\\\\r\n\\\n'") == "(N'\\\\' + N'\r\n\\' + N'\n''')");
    assertThrown!HibernatedException(d.quoteSqlString("a\0b"));
}

unittest {
    // names
    Dialect d = new SQLServerDialect();
    assert(d.quoteIfNeeded("user") == `"user"` && d.quoteIfNeeded("users") == "users");
    assert(d.quoteIfNeeded(`"a b"`) == `"a b"`);
}

unittest {
    // a part of the rows
    Dialect d = new SQLServerDialect();
    assert(d.getPagingSQL(0, -1, false) == "" && d.getPagingSQL(0, -1, true) == "");
    assert(d.getPagingSQL(0, 10, true) == "OFFSET 0 ROWS FETCH NEXT 10 ROWS ONLY");
    assert(d.getPagingSQL(5, -1, true) == "OFFSET 5 ROWS");
    assert(d.getPagingSQL(5, 10, false) == "ORDER BY (SELECT NULL) OFFSET 5 ROWS FETCH NEXT 10 ROWS ONLY");
    assert(d.getPagingSQL(5, 0, true) == "OFFSET 9223372036854775807 ROWS");
}

unittest {
    // indexes and foreign keys
    Dialect d = new SQLServerDialect();
    assert(d.getNullableUniqueIndexSQL("t", "i", ["a", "key"], ["a", "key"])
        == `CREATE UNIQUE INDEX i ON t(a, "key") WHERE a IS NOT NULL AND "key" IS NOT NULL`);
    assert(d.getDropForeignKeySQL("t", "fk") == "ALTER TABLE t DROP CONSTRAINT fk");
}
