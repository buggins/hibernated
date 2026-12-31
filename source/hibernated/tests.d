/**
 * HibernateD - Object-Relation Mapping for D programming language, with interface similar to Hibernate. 
 * 
 * Hibernate documentation can be found here:
 * $(LINK http://hibernate.org/docs)$(BR)
 * 
 * Source file hibernated/tests.d.
 *
 * This module contains unit tests for functional testing on real DB.
 * 
 * Copyright: Copyright 2013
 * License:   $(LINK www.boost.org/LICENSE_1_0.txt, Boost License 1.0).
 * Author:   Vadim Lopatin
 */
module hibernated.tests;

private import std.algorithm;
private import std.conv;
private import std.stdio;
private import std.datetime;
private import std.typecons;
private import std.exception;
private import std.variant;

private import ddbc.core : Connection, DataSource, Statement;

private import hibernated.core;

version(unittest) {

    //@Entity
    @Table("users") // to override table name - "users" instead of default "user"
    class User {
        
        //@Generated
        long id;
        
        string name;
        
        // property column
        private long _flags;
        @Null // override NotNull which is inferred from long type
        @property void flags(long v) { _flags = v; }
        @property ref long flags() { return _flags; }

        // getter/setter property
        string comment;
        // @Column -- not mandatory, will be deduced
        @Null // override default nullability of string with @Null (instead of using String)
        @Column(null, 1024) // override default length, autogenerate column name)
        string getComment() { return comment; }
        void setComment(string v) { comment = v; }
        
        //@ManyToOne -- not mandatory, will be deduced
        //@JoinColumn("customer_fk")
        Customer customer;
        
        @ManyToMany
        LazyCollection!Role roles;
        
        override string toString() {
            return "id=" ~ to!string(id) ~ ", name=" ~ name ~ ", flags=" ~ to!string(flags) ~ ", comment=" ~ comment ~ ", customerId=" ~ (customer is null ? "NULL" : customer.toString());
        }
        
    }
    
    
    //@Entity
    @Table("customers") // to override table name - "customers" instead of default "customer"
    class Customer {
        //@Generated
        int id;
        // @Column -- not mandatory, will be deduced
        string name;

        // deduced as @Embedded automatically
        Address address;
        
        //@ManyToOne -- not mandatory, will be deduced
        //@JoinColumn("account_type_fk")
        Lazy!AccountType accountType;
        
        //        @OneToMany("customer")
        //        LazyCollection!User users;
        
        //@OneToMany("customer") -- not mandatory, will be deduced
        private User[] _users;
        @property User[] users() { return _users; }
        @property void users(User[] value) { _users = value; }
        
        this() {
            address = new Address();
        }
        override string toString() {
            return "id=" ~ to!string(id) ~ ", name=" ~ name ~ ", address=" ~ address.toString();
        }
    }

    static assert(isEmbeddedObjectMember!(Customer, "address"));
    
    @Embeddable
    class Address {
        hibernated.type.String zip;
        hibernated.type.String city;
        hibernated.type.String streetAddress;
        @Transient // mark field with @Transient to avoid creating column for it
        string someNonPersistentField;

        override string toString() {
            return " zip=" ~ zip ~ ", city=" ~ city ~ ", streetAddress=" ~ streetAddress;
        }
    }
    
    @Entity // need to have at least one annotation to import automatically from module
    class AccountType {
        //@Generated
        int id;
        string name;
    }
    
    //@Entity 
    class Role {
        //@Generated
        int id;
        string name;
        @ManyToMany 
        LazyCollection!User users;
    }
    
    //@Entity
    //@Table("t1")
    class T1 {
        //@Id 
        //@Generated
        int id;
        
        //@NotNull 
        @UniqueKey
        string name;
        
        // property column
        private long _flags;
        // @Column -- not mandatory, will be deduced
        @property long flags() { return _flags; }
        @property void flags(long v) { _flags = v; }
        
        // getter/setter property
        private string comment;
        // @Column -- not mandatory, will be deduced
        @Null
        string getComment() { return comment; }
        void setComment(string v) { comment = v; }
        
        
        override string toString() {
            return "id=" ~ to!string(id) ~ ", name=" ~ name ~ ", flags=" ~ to!string(flags) ~ ", comment=" ~ comment;
        }
    }
    
    @Entity
    static class GeneratorTest {
        //@Generator("std.uuid.randomUUID().toString()")
        @Generator(UUID_GENERATOR)
        string id;
        string name;
    }
    
    // a @Generator on a property that isn't the key: id stays the key (#104)
    @Entity
    static class GeneratedTokenTest {
        @Id long id;
        @Generator(UUID_GENERATOR)
        string token;
        string name;
    }

    // no @Id: the property named id is the key, not the one with a @Generator (#104)
    @Entity
    static class GeneratedTokenNoIdTest {
        long id;
        @Generator(UUID_GENERATOR)
        string token;
    }

    // @Id after another member: a property named id isn't a second key (hasAnyKeyPropertyAnnotation
    // looked at the first public member only, #104)
    @Entity
    static class IdNotFirstTest {
        string name;
        @Id long code;
        long id;
    }

    @Entity
    static class TypeTest {
        //@Generated
        int id;
        string string_field;
        hibernated.type.String nullable_string_field;
        byte byte_field;
        short short_field;
        int int_field;
        long long_field;
        ubyte ubyte_field;
        ushort ushort_field;
        ulong ulong_field;
        DateTime datetime_field;
        Date date_field;
        TimeOfDay time_field;
        Byte nullable_byte_field;
        Short nullable_short_field;
        Int nullable_int_field;
        Long nullable_long_field;
        Ubyte nullable_ubyte_field;
        Ushort nullable_ushort_field;
        Ulong nullable_ulong_field;
        NullableDateTime nullable_datetime_field;
        NullableDate nullable_date_field;
        NullableTimeOfDay nullable_time_field;
        float float_field;
        double double_field;
        Float nullable_float_field;
        Double nullable_double_field;
        byte[] byte_array_field;
        ubyte[] ubyte_array_field;
    }

    // a bool property, set from integers (#124)
    @Entity
    static class BoolTest {
        int id;
        bool flag;
    }

    // transactions after errors (#135)
    @Entity
    static class TxStateTest {
        @Id
        int id;
        string name;
    }

    // a generated property in an embedded object (#114)
    @Embeddable
    static class GeneratedCode {
        @Generator(UUID_GENERATOR)
        string code;
        string label;
    }

    // a generator of a property other than the key that returns no value: the property stays unset (#114)
    @Entity
    static class EmptyTokenGeneratorTest {
        @Id long id;
        @Null @Generator("Variant()")
        string token;
        string name;
    }

    @Entity
    static class GeneratedEmbeddedTest {
        @Id long id;
        GeneratedCode info; // deduced as @Embedded
    }

    // an embedded property named id is no key when the class has an @Id (#111)
    @Entity
    static class EmbeddedNamedIdTest {
        @Id long code;
        Address id; // deduced as @Embedded
        string name;
    }

    // an embedded property named id in an embeddable is no key either: embeddables have none (#111)
    @Embeddable
    static class EmbeddableWithIdTest {
        Address id; // deduced as @Embedded
        string label;
    }

    // a composite key class with @Id on each field: an embeddable has no key of its own (#169)
    @Embeddable
    static class IdFieldsKey {
        @Id long a;
        @Id long b;
    }

    @Entity
    static class IdFieldsKeyTest {
        @EmbeddedId IdFieldsKey key;
        string name;
    }

    // a key with a string, one with a nullable column, one too long for MySQL, and one with a binary column
    @Embeddable
    static class TextKey {
        string code;
        int order;
    }

    @Entity
    static class TextKeyTest {
        string name;
        @EmbeddedId TextKey key;
    }

    @Embeddable
    static class NullableKey {
        long a;
        @Null string b;
    }

    @Entity
    static class NullableKeyTest {
        @EmbeddedId NullableKey key;
    }

    @Embeddable
    static class LongKey {
        string a;
        string b;
        string c;
        string d;
    }

    @Entity
    static class LongKeyTest {
        @EmbeddedId LongKey key;
    }

    // a relation on the first key column, declared before the key: it defines the column and gets a foreign key
    @Entity
    static class KeyRelationTarget {
        @Id string code;
    }

    @Entity
    static class KeyRelationTest {
        @ManyToOne @JoinColumn("code") @NotNull KeyRelationTarget target;
        @EmbeddedId TextKey key;
        @ManyToOne @JoinColumn("other_fk") KeyRelationTarget other;
    }

    // short enough for MySQL by the key's own lengths, but the relation makes the first column longer
    @Embeddable
    static class NearLimitKey {
        @Column("a", 190) string a;
        @Column("b", 190) string b;
        @Column("c", 190) string c;
        @Column("d", 190) string d;
    }

    @Entity
    static class NearLimitTest {
        @EmbeddedId NearLimitKey key;
    }

    @Entity
    static class OverLimitTest {
        @ManyToOne @JoinColumn("a") @NotNull KeyRelationTarget target;
        @EmbeddedId NearLimitKey key;
    }

    // nullable relations declared before the key they share a column with (#175)
    @Entity
    static class RelationFirstTest {
        @ManyToOne @JoinColumn("code") KeyRelationTarget target;
        @EmbeddedId TextKey key;
    }

    @Entity
    static class RelationFirstNullableTest {
        @ManyToOne @JoinColumn("b") @NotNull KeyRelationTarget target;
        @EmbeddedId NullableKey key;
    }

    @Embeddable
    static class BinaryKey {
        ubyte[] hash;
        int no;
    }

    @Entity
    static class BinaryKeyTest {
        @EmbeddedId BinaryKey key;
    }

    // the same class as an ordinary embedded property
    @Entity
    static class IdFieldsPlainTest {
        @Id @Generated long id;
        @Embedded IdFieldsKey r;
        string name;
    }

    // two keys: rejected (#111). @Transient keeps them out of the schema of this whole module, which is built in a
    // module constructor; a unittest builds them through getEntityDef
    @Entity @Transient
    static class TwoIdsTest {
        @Id long a;
        @Id long b;
    }

    @Embeddable
    static class TwoKeysPart {
        long x;
        long y;
    }

    @Entity @Transient
    static class IdAndEmbeddedIdTest {
        @Id long a;
        @EmbeddedId TwoKeysPart k;
    }

    // a generator of a part of an @EmbeddedId key doesn't run: the key is the caller's (#164)
    @Embeddable
    static class GeneratedKeyPart {
        long shop;
        @Generator("99L")
        long no;
    }

    @Entity
    static class GeneratedKeyPartTest {
        @EmbeddedId GeneratedKeyPart key;
        string text;
    }

    // generators of floating point properties: NaN, their default, isn't a set value (#170)
    @Entity
    static class GeneratedFloatTest {
        @Id long id;
        @Generator("1.5")
        double rate;
        @Generator("2.5f")
        float factor;
        @Generator("3.5")
        Nullable!double extra;
        @Generated
        double score;
    }

    // a floating point key with a generator
    @Entity
    static class GeneratedFloatKeyTest {
        @Id @Generator("4.5")
        double id;
        string name;
    }

    // a generator that returns no value (#118)
    @Entity
    static class EmptyGeneratorTest {
        @Generator("Variant()")
        string id;
        string name;
    }

    // the one nullable type TypeTest lacks
    @Entity
    static class NullableUintTest {
        int id;
        Uint value;
    }

    // Nullable properties through a getter/setter pair and an @property pair (#117)
    @Entity
    static class NullableAccessorTest {
        int id;
        private Nullable!int _count;
        private Nullable!Date _day;
        Nullable!int getCount() { return _count; }
        void setCount(Nullable!int v) { _count = v; }
        @property Nullable!Date day() { return _day; }
        @property void day(Nullable!Date v) { _day = v; }
    }
    
    import ddbc.drivers.sqliteddbc;
    import ddbc.common;
    import hibernated.dialects.mysqldialect;
    import hibernated.dialects.sqlitedialect;
    import hibernated.dialects.pgsqldialect;

    
    string[] UNIT_TEST_FILL_TABLES_SCRIPT = 
        [
         "INSERT INTO role (name) VALUES ('admin')",
         "INSERT INTO role (name) VALUES ('viewer')",
         "INSERT INTO role (name) VALUES ('editor')",
         "INSERT INTO account_type (name) VALUES ('Type1')",
         "INSERT INTO account_type (name) VALUES ('Type2')",
         "INSERT INTO customers (name, zip, account_type_fk) VALUES ('customer 1', '12345', 1)",
         "INSERT INTO customers (name, zip) VALUES ('customer 2', '54321')",
         "INSERT INTO customers (name, street_address, account_type_fk) VALUES ('customer 3', 'Baker Street, 24', 2)",
         "INSERT INTO users (name, flags, comment, customer_fk) VALUES ('user 1', 11, 'comments for user 1', 1)",
         "INSERT INTO users (name, flags, comment, customer_fk) VALUES ('user 2', 22, 'this user belongs to customer 1', 1)",
         "INSERT INTO users (name, flags, comment, customer_fk) VALUES ('user 3', NULL, 'this user belongs to customer 2', 2)",
         "INSERT INTO users (name, flags, comment, customer_fk) VALUES ('user 4', 44,   NULL, 3)",
         "INSERT INTO users (name, flags, comment, customer_fk) VALUES ('test user 5', 55, 'this user belongs to customer 3, too', 3)",
         "INSERT INTO users (name, flags, comment, customer_fk) VALUES ('test user 6', 66, 'for checking of Nullable!long reading', null)",
         "INSERT INTO person_info (id, flags) VALUES (3, 123)",
         "INSERT INTO person_info (id, flags) VALUES (4, 234)",
         "INSERT INTO person_info (id, flags) VALUES (5, 345)",
         "INSERT INTO person_info2 (id, flags, person_info_fk) VALUES (10, 1, 3)",
         "INSERT INTO person_info2 (id, flags, person_info_fk) VALUES (11, 2, 4)",
         "INSERT INTO person (first_name, last_name, more_info_fk) VALUES ('Andrei', 'Alexandrescu', 3)",
         "INSERT INTO person (first_name, last_name, more_info_fk) VALUES ('Walter', 'Bright', 4)",
         "INSERT INTO person (first_name, last_name, more_info_fk) VALUES ('John', 'Smith', 5)",
         "INSERT INTO role_users (role_fk, user_fk) VALUES (1, 1)",
         "INSERT INTO role_users (role_fk, user_fk) VALUES (2, 1)",
         "INSERT INTO role_users (role_fk, user_fk) VALUES (2, 2)",
         "INSERT INTO role_users (role_fk, user_fk) VALUES (2, 3)",
         "INSERT INTO role_users (role_fk, user_fk) VALUES (3, 2)",
         "INSERT INTO role_users (role_fk, user_fk) VALUES (3, 3)",
         "INSERT INTO role_users (role_fk, user_fk) VALUES (3, 5)",
         ];

    /// Runs `queries` one after the other (ddbc no longer has this helper either).
    void unitTestExecuteBatch(Connection conn, string[] queries) {
        Statement stmt = conn.createStatement();
        scope(exit) stmt.close();
        foreach (query; queries)
            stmt.executeUpdate(query);
    }

    /// Fills the test tables, which `updateDBSchema` creates from the entity metadata.
    void fillTestTables() {
        DataSource connectionPool = getUnitTestDataSource();
        if (connectionPool is null)
            return; // DB tests disabled
        Connection conn = connectionPool.getConnection();
        scope(exit) conn.close();
        unitTestExecuteBatch(conn, UNIT_TEST_FILL_TABLES_SCRIPT);
    }

    // ddbc no longer defines these switches and data sources (buggins/ddbc#111): the unit tests use SQLite
    // in memory when it's built in. MySQL and PostgreSQL are tested by hdtest, against real servers (#104).
    version (USE_SQLITE)
        immutable bool SQLITE_TESTS_ENABLED = true;
    else
        immutable bool SQLITE_TESTS_ENABLED = false;

    static if (SQLITE_TESTS_ENABLED) {
        /// An in-memory database: the pool keeps its one connection, and with it the data. So only one
        /// connection may be open at a time: opening a second one fails at once (wait time-out 0), where it
        /// happens. Time-to-live 0 (no limit) keeps the connection; the pool would still replace it if it broke
        /// (e.g. failed its check), and the tests after that would find an empty database.
        DataSource createUnitTestSQLITEDataSource() {
            import ddbc.common : createConnectionPool;
            return createConnectionPool("sqlite::memory:", null, 1, 0, 0);
        }
    }

    immutable bool DB_TESTS_ENABLED = SQLITE_TESTS_ENABLED;


    package DataSource _unitTestConnectionPool;
    /// will return null if DB tests are disabled
    DataSource getUnitTestDataSource() {
        if (_unitTestConnectionPool is null) {
            static if (SQLITE_TESTS_ENABLED) {
                pragma(msg, "Will use SQLite for HibernateD unit tests");
                _unitTestConnectionPool = createUnitTestSQLITEDataSource();
            }
        }
        return _unitTestConnectionPool;
    }
    Dialect getUnitTestDialect() {

        static if (SQLITE_TESTS_ENABLED) {
            return new SQLiteDialect();
        } else {
            return null; // disabled
        }
    }

    void closeUnitTestDataSource() {
//        if (!_unitTestConnectionPool is null) {
//            _unitTestConnectionPool.close();
//            _unitTestConnectionPool = null;
//        }
    }
}


unittest {
    // CREATE TABLE text of the MySQL and PostgreSQL dialects: no server needed (hdtest runs them against servers)
    EntityMetaData schema = new SchemaInfoImpl!(User, Customer, AccountType, T1, TypeTest, Address, Role, GeneratorTest, Person, MoreInfo, EvenMoreInfo);
    DBInfo mysql = new DBInfo(new MySQLDialect(), schema);
    assert(mysql["users"].getCreateTableSQL() == "CREATE TABLE users (id BIGINT NOT NULL PRIMARY KEY AUTO_INCREMENT, name VARCHAR(255) NOT NULL, flags BIGINT NULL, comment VARCHAR(1024) NULL, customer_fk INT NULL)");
    assert(mysql["customers"].getCreateTableSQL() == "CREATE TABLE customers (id INT NOT NULL PRIMARY KEY AUTO_INCREMENT, name VARCHAR(255) NOT NULL, zip VARCHAR(255) NULL, city VARCHAR(255) NULL, street_address VARCHAR(255) NULL, account_type_fk INT NULL)");
    assert(mysql["account_type"].getCreateTableSQL() == "CREATE TABLE account_type (id INT NOT NULL PRIMARY KEY AUTO_INCREMENT, name VARCHAR(255) NOT NULL)");
    assert(mysql["t1"].getCreateTableSQL() == "CREATE TABLE t1 (id INT NOT NULL PRIMARY KEY AUTO_INCREMENT, name VARCHAR(255) NOT NULL, flags BIGINT NOT NULL, comment VARCHAR(255) NULL)");
    assert(mysql["role"].getCreateTableSQL() == "CREATE TABLE role (id INT NOT NULL PRIMARY KEY AUTO_INCREMENT, name VARCHAR(255) NOT NULL)");
    assert(mysql["generator_test"].getCreateTableSQL() == "CREATE TABLE generator_test (id VARCHAR(255) NOT NULL PRIMARY KEY, name VARCHAR(255) NOT NULL)");
    assert(mysql["role_users"].getCreateTableSQL() == "CREATE TABLE role_users (role_fk INT NOT NULL, user_fk BIGINT NOT NULL, PRIMARY KEY (role_fk, user_fk), UNIQUE INDEX role_users_reverse_index (user_fk, role_fk))");
    DBInfo pgsql = new DBInfo(new PGSQLDialect(), schema);
    assert(pgsql["users"].getCreateTableSQL() == "CREATE TABLE users (id BIGSERIAL PRIMARY KEY, name TEXT NOT NULL, flags BIGINT NULL, comment TEXT NULL, customer_fk INT NULL)");
    assert(pgsql["customers"].getCreateTableSQL() == "CREATE TABLE customers (id SERIAL PRIMARY KEY, name TEXT NOT NULL, zip TEXT NULL, city TEXT NULL, street_address TEXT NULL, account_type_fk INT NULL)");
    assert(pgsql["account_type"].getCreateTableSQL() == "CREATE TABLE account_type (id SERIAL PRIMARY KEY, name TEXT NOT NULL)");
    assert(pgsql["t1"].getCreateTableSQL() == "CREATE TABLE t1 (id SERIAL PRIMARY KEY, name TEXT NOT NULL, flags BIGINT NOT NULL, comment TEXT NULL)");
    assert(pgsql["role"].getCreateTableSQL() == "CREATE TABLE role (id SERIAL PRIMARY KEY, name TEXT NOT NULL)");
    assert(pgsql["generator_test"].getCreateTableSQL() == "CREATE TABLE generator_test (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL)");
    assert(pgsql["role_users"].getCreateTableSQL() == "CREATE TABLE role_users (role_fk INT NOT NULL, user_fk BIGINT NOT NULL, PRIMARY KEY (role_fk, user_fk), UNIQUE (user_fk, role_fk))");
}

// @NotNull on byte[] and ubyte[] has to reach the column definition (#228)
version (unittest) {
    @Entity
    static class NotNullBlobTest {
        @Id long id;
        @NotNull ubyte[] raw;
        @NotNull byte[] signedRaw;
        ubyte[] optionalRaw;
    }
}

unittest {
    import hibernated.dialects.mysqldialect;
    import hibernated.dialects.pgsqldialect;
    import hibernated.dialects.sqlitedialect;

    EntityMetaData schema = new SchemaInfoImpl!NotNullBlobTest;
    assert(new DBInfo(new SQLiteDialect(), schema)["not_null_blob_test"].getCreateTableSQL()
            == "CREATE TABLE not_null_blob_test (id INTEGER NOT NULL PRIMARY KEY, raw BLOB NOT NULL, signed_raw BLOB NOT NULL, optional_raw BLOB NULL)");
    assert(new DBInfo(new MySQLDialect(), schema)["not_null_blob_test"].getCreateTableSQL()
            == "CREATE TABLE not_null_blob_test (id BIGINT NOT NULL PRIMARY KEY, raw BLOB NOT NULL, signed_raw BLOB NOT NULL, optional_raw BLOB NULL)");
    assert(new DBInfo(new PGSQLDialect(), schema)["not_null_blob_test"].getCreateTableSQL()
            == "CREATE TABLE not_null_blob_test (id BIGINT NOT NULL PRIMARY KEY, raw BYTEA NOT NULL, signed_raw BYTEA NOT NULL, optional_raw BYTEA NULL)");

    DataSource ds = getUnitTestDataSource();
    if (ds is null)
        return; // DB tests disabled
    SessionFactory factory = new SessionFactoryImpl(schema, getUnitTestDialect(), ds);
    scope(exit) factory.close();
    Connection conn = ds.getConnection();
    scope(exit) conn.close();
    factory.getDBMetaData().updateDBSchema(conn, true, true);
    auto stmt = conn.createStatement();
    scope(exit) stmt.close();
    assertThrown!Exception(stmt.executeUpdate("INSERT INTO not_null_blob_test (id, raw, signed_raw) VALUES (1, NULL, X'00')"));
    stmt.executeUpdate("INSERT INTO not_null_blob_test (id, raw, signed_raw, optional_raw) VALUES (2, X'01', X'02', NULL)");
}

// A blob key or a generated blob must not pick up PRIMARY KEY or DEFAULT '': MySQL refuses a BLOB
// key without a length, and MySQL 5.7 and 8.4 refuse BLOB DEFAULT '' (#228).
version (unittest) {
    @Entity
    static class BlobIdKeyTest {
        @Id ubyte[] id;
    }

    @Entity
    static class BlobGeneratedTest {
        @Id long id;
        @Generated ubyte[] g;
    }
}

unittest {
    import hibernated.dialects.mysqldialect;
    import hibernated.dialects.pgsqldialect;
    import hibernated.dialects.sqlitedialect;

    EntityMetaData idSchema = new SchemaInfoImpl!BlobIdKeyTest;
    assert(new DBInfo(new SQLiteDialect(), idSchema)["blob_id_key_test"].getCreateTableSQL()
            == "CREATE TABLE blob_id_key_test (id BLOB NULL)");
    assert(new DBInfo(new MySQLDialect(), idSchema)["blob_id_key_test"].getCreateTableSQL()
            == "CREATE TABLE blob_id_key_test (id BLOB NULL)");
    assert(new DBInfo(new PGSQLDialect(), idSchema)["blob_id_key_test"].getCreateTableSQL()
            == "CREATE TABLE blob_id_key_test (id BYTEA NULL)");

    EntityMetaData genSchema = new SchemaInfoImpl!BlobGeneratedTest;
    assert(new DBInfo(new SQLiteDialect(), genSchema)["blob_generated_test"].getCreateTableSQL()
            == "CREATE TABLE blob_generated_test (id INTEGER NOT NULL PRIMARY KEY, g BLOB NULL)");
    assert(new DBInfo(new MySQLDialect(), genSchema)["blob_generated_test"].getCreateTableSQL()
            == "CREATE TABLE blob_generated_test (id BIGINT NOT NULL PRIMARY KEY, g BLOB NULL)");
    assert(new DBInfo(new PGSQLDialect(), genSchema)["blob_generated_test"].getCreateTableSQL()
            == "CREATE TABLE blob_generated_test (id BIGINT NOT NULL PRIMARY KEY, g BYTEA NULL)");
}

version (unittest) {
    // tables that refer to each other (#174)
    @Entity
    static class CircularA {
        @Id long id;
        @ManyToOne CircularB b;
    }

    @Entity
    static class CircularB {
        @Id long id;
        @ManyToOne CircularA a;
    }
}

unittest {
    // dropping tables that refer to each other (#174)
    EntityMetaData schema = new SchemaInfoImpl!(CircularA, CircularB);
    auto mysql = new DBInfo(new MySQLDialect(), schema).getDropTableSQL();
    assert(mysql.length == 2 && mysql[0].startsWith("DROP TABLE IF EXISTS circular_"), mysql.to!string);
    auto pgsql = new DBInfo(new PGSQLDialect(), schema).getDropTableSQL();
    assert(pgsql.length == 1 && pgsql[0].canFind("circular_a") && pgsql[0].canFind(", "), pgsql.to!string);
    auto sqlite = new DBInfo(new SQLiteDialect(), schema);
    assert(sqlite.getDropTableSQL().length == 2);
    assert(sqlite.getDropTableSQL(["circular_a"]) == ["DROP TABLE IF EXISTS circular_a"]);
    assert(new DBInfo(new MySQLDialect(), schema).getDropTableSQL(["other"]).length == 0);
}

unittest {
    // Nullable properties set from a Variant: a null Variant makes them null (#117)
    EntityMetaData schema = new SchemaInfoImpl!(TypeTest);
    auto info = schema["TypeTest"];
    auto e = new TypeTest();
    static foreach (f; [
            ["nullable_byte_field", "cast(byte) -5"], ["nullable_short_field", "cast(short) -300"],
            ["nullable_int_field", "-70000"], ["nullable_long_field", "-5_000_000_000L"],
            ["nullable_ubyte_field", "cast(ubyte) 200"], ["nullable_ushort_field", "cast(ushort) 60000"],
            ["nullable_ulong_field", "10_000_000_000UL"], ["nullable_float_field", "1.5f"],
            ["nullable_double_field", "2.25"], ["nullable_datetime_field", "DateTime(2019, 9, 15, 15, 18, 51)"],
            ["nullable_date_field", "Date(2019, 9, 15)"], ["nullable_time_field", "TimeOfDay(15, 18, 51)"]]) {{
        info.setPropertyValue(e, f[0], Variant(mixin(f[1])));
        assert(!__traits(getMember, e, f[0]).isNull && __traits(getMember, e, f[0]).get == mixin(f[1]), f[0]);
        info.setPropertyValue(e, f[0], Variant(null));
        assert(__traits(getMember, e, f[0]).isNull, f[0]);
    }}

    EntityMetaData uintSchema = new SchemaInfoImpl!(NullableUintTest);
    auto u = new NullableUintTest();
    uintSchema["NullableUintTest"].setPropertyValue(u, "value", Variant(4_000_000_000U));
    assert(u.value.get == 4_000_000_000U);
    uintSchema["NullableUintTest"].setPropertyValue(u, "value", Variant(null));
    assert(u.value.isNull);

    EntityMetaData accessorSchema = new SchemaInfoImpl!(NullableAccessorTest);
    auto ai = accessorSchema["NullableAccessorTest"];
    auto a = new NullableAccessorTest();
    ai.setPropertyValue(a, "count", Variant(5));
    assert(a.getCount().get == 5);
    assert(ai.getPropertyValue(a, "count") == 5);
    ai.setPropertyValue(a, "count", Variant(7L)); // a long Variant, as ddbc returns for integers (generated keys)
    assert(a.getCount().get == 7);
    ai.setPropertyValue(a, "count", Variant(null));
    assert(a.getCount().isNull);
    assert(ai.getPropertyValue(a, "count") == null);
    ai.setPropertyValue(a, "day", Variant(Date(2019, 9, 15)));
    assert(a.day.get == Date(2019, 9, 15));
    assert(ai.getPropertyValue(a, "day") == Date(2019, 9, 15));
    ai.setPropertyValue(a, "day", Variant(null));
    assert(a.day.isNull);
    assert(ai.getPropertyValue(a, "day") == null);
}

unittest {
    // an empty Variant (no value) sets a property like Variant(null) does (#118)
    import std.conv : ConvOverflowException;
    import std.exception : assertThrown;
    EntityMetaData schema = new SchemaInfoImpl!(TypeTest);
    auto info = schema["TypeTest"];
    auto e = new TypeTest();
    e.string_field = "a";
    e.int_field = 5;
    e.ulong_field = 6;
    e.date_field = Date(2019, 9, 15);
    e.time_field = TimeOfDay(15, 18, 51);
    e.ubyte_array_field = [1, 2];
    e.nullable_int_field = 7;
    e.nullable_date_field = Date(2019, 9, 15);
    foreach (name; ["string_field", "int_field", "ulong_field", "date_field", "time_field", "ubyte_array_field",
            "nullable_int_field", "nullable_date_field"])
        info.setPropertyValue(e, name, Variant());
    assert(e.string_field is null && e.int_field == 0 && e.ulong_field == 0);
    assert(e.date_field == Date.init && e.time_field == TimeOfDay.init && e.ubyte_array_field is null);
    assert(e.nullable_int_field.isNull && e.nullable_date_field.isNull);

    // integer properties convert with a range check (#119)
    info.setPropertyValue(e, "long_field", Variant(long.max));
    assert(e.long_field == long.max);
    info.setPropertyValue(e, "ulong_field", Variant(ulong.max));
    assert(e.ulong_field == ulong.max);
    info.setPropertyValue(e, "ulong_field", Variant(5L)); // ddbc returns integers (generated keys) as long
    assert(e.ulong_field == 5);
    info.setPropertyValue(e, "byte_field", Variant(-128L));
    assert(e.byte_field == -128);
    assertThrown!ConvOverflowException(info.setPropertyValue(e, "long_field", Variant(ulong.max)));
    assertThrown!ConvOverflowException(info.setPropertyValue(e, "ulong_field", Variant(-1L)));
    assertThrown!ConvOverflowException(info.setPropertyValue(e, "int_field", Variant(uint.max)));
    assertThrown!ConvOverflowException(info.setPropertyValue(e, "byte_field", Variant(128)));
    assertThrown!ConvOverflowException(info.setPropertyValue(e, "ushort_field", Variant(-1)));
    assertThrown!ConvOverflowException(info.setPropertyValue(e, "nullable_long_field", Variant(ulong.max)));
    assertThrown!ConvOverflowException(info.setPropertyValue(e, "nullable_ubyte_field", Variant(256)));
    assert(e.long_field == long.max && e.ulong_field == 5 && e.byte_field == -128); // unchanged
    assert(e.nullable_long_field.isNull);

    // byte arrays of either signedness
    info.setPropertyValue(e, "byte_array_field", Variant(cast(ubyte[]) [1, 255]));
    assert(e.byte_array_field == [1, -1]);
    info.setPropertyValue(e, "ubyte_array_field", Variant(cast(byte[]) [-1]));
    assert(e.ubyte_array_field == [255]);

    // keys above long.max stay ulongs, equal keys of different integer types normalize to the same key
    assert(hibernated.session.normalize(Variant(ulong.max)).get!ulong == ulong.max);
    assert(hibernated.session.normalize(Variant(5UL)) == hibernated.session.normalize(Variant(5)));

    // an empty string or array is a value, not NULL
    info.setPropertyValue(e, "nullable_string_field", Variant(""));
    assert(!e.nullable_string_field.isNull);
    info.setPropertyValue(e, "nullable_string_field", Variant(null));
    assert(e.nullable_string_field.isNull);
}

unittest {
    // a key generator that returns no value fails save instead of storing a default key (#118)
    EntityMetaData schema = new SchemaInfoImpl!(EmptyGeneratorTest);
    DataSource ds = getUnitTestDataSource();
    if (ds is null)
        return; // DB tests disabled
    SessionFactory factory = new SessionFactoryImpl(schema, getUnitTestDialect(), ds);
    scope(exit) factory.close();
    Session sess = factory.openSession();
    scope(exit) sess.close();
    auto e = new EmptyGeneratorTest();
    e.name = "x";
    try {
        sess.save(e);
        assert(false, "save with an empty generated key must fail");
    } catch (HibernatedException ex) {
        assert(ex.msg == "The key generator returned no key for EmptyGeneratorTest", ex.msg);
    }
    assert(e.id is null);
}

version (unittest) {
    // @Generated fields in embedded objects (#172)
    @Embeddable
    static class GeneratedPart {
        @Generated long no;
        string text;
    }

    @Entity
    static class GeneratedPartTest {
        @Id long id;
        @Embedded GeneratedPart part;
    }

    @Embeddable
    static class GeneratedOnly {
        @Generated long no;
    }

    @Entity
    static class GeneratedOnlyTest {
        @Id long id;
        string name;
        @Embedded("p") GeneratedOnly part;
        @Embedded("q") GeneratedOnly nothing;
    }

    @Embeddable
    static class GeneratedPartKey {
        @Id @Generated long a;
        @Id long b;
    }

    @Entity
    static class GeneratedPartKeyTest {
        @EmbeddedId GeneratedPartKey key;
        string name;
    }
}

unittest {
    // unset @Generated fields of embedded objects are left out of inserts and updates, set ones are written (#172)
    EntityMetaData schema = new SchemaInfoImpl!(GeneratedPart, GeneratedPartTest, GeneratedOnly, GeneratedOnlyTest,
            GeneratedPartKey, GeneratedPartKeyTest);
    DataSource ds = getUnitTestDataSource();
    if (ds is null)
        return; // DB tests disabled
    SessionFactory factory = new SessionFactoryImpl(schema, getUnitTestDialect(), ds);
    scope(exit) factory.close();
    {
        Connection conn = ds.getConnection();
        scope(exit) conn.close();
        factory.getDBMetaData().updateDBSchema(conn, true, true);
    }
    Session sess = factory.openSession();
    scope(exit) sess.close();
    auto e = new GeneratedPartTest();
    e.id = 1;
    e.part = new GeneratedPart();
    e.part.text = "unset";
    sess.save(e);
    e.part.text = "updated";
    sess.update(e);
    e = new GeneratedPartTest();
    e.id = 2;
    e.part = new GeneratedPart();
    e.part.no = 7;
    e.part.text = "set";
    sess.save(e);
    sess.clear();
    assert(sess.get!GeneratedPartTest(1).part.text == "updated");
    assert(sess.get!GeneratedPartTest(2).part.no == 7);

    // embedded objects without any column to write, one of them null
    auto o = new GeneratedOnlyTest();
    o.id = 1;
    o.name = "new";
    o.part = new GeneratedOnly();
    sess.save(o);
    o.name = "changed";
    sess.update(o);
    sess.clear();
    assert(sess.get!GeneratedOnlyTest(1).name == "changed");

    // a key works when the caller sets its @Generated part, and is refused otherwise
    auto k = new GeneratedPartKeyTest();
    k.key = new GeneratedPartKey();
    k.key.b = 5;
    k.name = "new";
    assertThrown!TransientObjectException(sess.save(k));
    assertThrown!TransientObjectException(sess.persist(k));
    assertThrown!TransientObjectException(sess.update(k));
    assertThrown!TransientObjectException(sess.remove(k));
    k.key.a = 1;
    sess.save(k);
    k.name = "changed";
    sess.update(k);
    sess.clear();
    auto loaded = sess.get!GeneratedPartKeyTest(k.key);
    assert(loaded !is null && loaded.name == "changed");
    sess.remove(loaded);
    sess.clear();
    assert(sess.get!GeneratedPartKeyTest(k.key) is null);
}

unittest {
    // the generators of float and double properties run for NaN, the default, and for 0 (#170)
    EntityMetaData schema = new SchemaInfoImpl!(GeneratedFloatTest, GeneratedFloatKeyTest);
    // a Nullable is unset when empty: a NaN in it was put there; and update writes a NaN of a @Generated column
    auto nan = new GeneratedFloatTest();
    auto info = schema["GeneratedFloatTest"];
    assert(!info["extra"].isSetFunc(nan));
    nan.extra = double.nan;
    assert(info["extra"].isSetFunc(nan) && info["score"].isSetFunc(nan));
    assert(!info["rate"].isSetFunc(nan) && !info["factor"].isSetFunc(nan));
    DataSource ds = getUnitTestDataSource();
    if (ds is null)
        return; // DB tests disabled
    SessionFactory factory = new SessionFactoryImpl(schema, getUnitTestDialect(), ds);
    scope(exit) factory.close();
    {
        Connection conn = ds.getConnection();
        scope(exit) conn.close();
        factory.getDBMetaData().updateDBSchema(conn, true, true);
    }
    Session sess = factory.openSession();
    scope(exit) sess.close();
    auto unset = new GeneratedFloatTest();
    unset.id = 1;
    unset.score = 1;
    sess.save(unset);
    assert(unset.rate == 1.5 && unset.factor == 2.5f && unset.extra.get == 3.5);
    auto zero = new GeneratedFloatTest();
    zero.id = 3;
    zero.score = 1;
    zero.rate = 0;
    zero.factor = 0;
    sess.save(zero);
    assert(zero.rate == 1.5 && zero.factor == 2.5f);
    auto given = new GeneratedFloatTest();
    given.id = 2;
    given.score = 1;
    given.rate = -0.25; // negative values are set, too
    given.factor = 0.5f;
    sess.save(given);
    sess.clear();
    auto loaded = sess.get!GeneratedFloatTest(1);
    assert(loaded !is null && loaded.rate == 1.5 && loaded.factor == 2.5f);
    loaded = sess.get!GeneratedFloatTest(2);
    assert(loaded !is null && loaded.rate == -0.25 && loaded.factor == 0.5f);
    auto k = new GeneratedFloatKeyTest();
    k.name = "key";
    sess.save(k);
    assert(k.id == 4.5);
}

unittest {
    // save runs the @Generator of properties other than the key when they aren't set (#114), also in embedded
    // objects
    import std.exception : collectException;
    EntityMetaData schema = new SchemaInfoImpl!(GeneratedTokenTest, GeneratedCode, GeneratedEmbeddedTest,
            EmptyTokenGeneratorTest);
    DataSource ds = getUnitTestDataSource();
    if (ds is null)
        return; // DB tests disabled
    SessionFactory factory = new SessionFactoryImpl(schema, getUnitTestDialect(), ds);
    scope(exit) factory.close();
    {
        Connection conn = ds.getConnection();
        scope(exit) conn.close();
        factory.getDBMetaData().updateDBSchema(conn, true, true);
    }
    Session sess = factory.openSession();
    scope(exit) sess.close();

    auto t1 = new GeneratedTokenTest();
    t1.id = 1;
    t1.name = "generated";
    sess.save(t1);
    assert(t1.token.length == 36, t1.token); // a UUID
    auto t2 = new GeneratedTokenTest();
    t2.id = 2;
    t2.token = "given";
    t2.name = "given";
    sess.save(t2);
    assert(t2.token == "given"); // a set value is kept
    // persist runs them too
    auto t3 = new GeneratedTokenTest();
    t3.id = 3;
    t3.name = "persisted";
    sess.persist(t3);
    assert(t3.token.length == 36, t3.token);
    // a save that fails on the key (not set, no generator) generates nothing
    auto t4 = new GeneratedTokenTest();
    t4.name = "no key";
    assert(collectException!PropertyValueException(sess.save(t4)) !is null);
    assert(t4.token is null);
    sess.clear();
    assert(sess.get!GeneratedTokenTest(1).token == t1.token); // stored
    assert(sess.get!GeneratedTokenTest(2).token == "given");
    assert(sess.get!GeneratedTokenTest(3).token == t3.token);

    // a generator that returns no value leaves the property unset: NULL
    auto n = new EmptyTokenGeneratorTest();
    n.id = 1;
    n.name = "no token";
    sess.save(n);
    assert(n.token is null);
    sess.clear();
    auto loaded = sess.get!EmptyTokenGeneratorTest(1);
    assert(loaded !is null && loaded.token is null);

    auto e1 = new GeneratedEmbeddedTest();
    e1.id = 1;
    e1.info = new GeneratedCode();
    e1.info.label = "x";
    sess.save(e1);
    assert(e1.info.code.length == 36, e1.info.code);
    auto e2 = new GeneratedEmbeddedTest();
    e2.id = 2;
    e2.info = new GeneratedCode();
    e2.info.code = "given";
    e2.info.label = "y";
    sess.save(e2);
    assert(e2.info.code == "given");
    sess.clear();
    assert(sess.get!GeneratedEmbeddedTest(1).info.code == e1.info.code);
    assert(sess.get!GeneratedEmbeddedTest(2).info.code == "given");
}

unittest {
    // one key per entity (#111): an embedded property named id is no key next to an @Id, and a second key is an
    // error instead of silently replacing the first
    import std.exception : collectException;
    EntityMetaData schema = new SchemaInfoImpl!(EmbeddedNamedIdTest, Address, EmbeddableWithIdTest);
    assert(schema["EmbeddedNamedIdTest"].getKeyProperty().propertyName == "code");
    assert(!schema["EmbeddedNamedIdTest"]["id"].key);
    assert(!schema["EmbeddableWithIdTest"]["id"].key);
    assert(schema["EmbeddableWithIdTest"].getKeyProperty() is null);

    auto twoIds = collectException!MappingException(mixin(getEntityDef!TwoIdsTest));
    assert(twoIds !is null && twoIds.msg == "Entity TwoIdsTest has more than one key: a and b", twoIds is null ? "" : twoIds.msg);
    auto idAndEmbedded = collectException!MappingException(mixin(getEntityDef!IdAndEmbeddedIdTest));
    assert(idAndEmbedded !is null && idAndEmbedded.msg == "Entity IdAndEmbeddedIdTest has more than one key: a and k",
            idAndEmbedded is null ? "" : idAndEmbedded.msg);

    DataSource ds = getUnitTestDataSource();
    if (ds is null)
        return; // DB tests disabled
    SessionFactory factory = new SessionFactoryImpl(schema, getUnitTestDialect(), ds);
    scope(exit) factory.close();
    {
        Connection conn = ds.getConnection();
        scope(exit) conn.close();
        factory.getDBMetaData().updateDBSchema(conn, true, true);
    }
    Session sess = factory.openSession();
    scope(exit) sess.close();
    auto e = new EmbeddedNamedIdTest();
    e.code = 7;
    e.name = "seven";
    e.id = new Address();
    e.id.city = "Lisbon";
    sess.save(e);
    sess.clear();
    auto loaded = sess.get!EmbeddedNamedIdTest(7L);
    assert(loaded !is null && loaded.name == "seven" && loaded.id.city == "Lisbon");
}

unittest {
    // save and persist don't run the generators of the parts of an @EmbeddedId key (#164)
    EntityMetaData schema = new SchemaInfoImpl!(GeneratedKeyPart, GeneratedKeyPartTest);
    DataSource ds = getUnitTestDataSource();
    if (ds is null)
        return; // DB tests disabled
    SessionFactory factory = new SessionFactoryImpl(schema, getUnitTestDialect(), ds);
    scope(exit) factory.close();
    {
        Connection conn = ds.getConnection();
        scope(exit) conn.close();
        factory.getDBMetaData().updateDBSchema(conn, true, true);
    }
    Session sess = factory.openSession();
    scope(exit) sess.close();
    auto saved = new GeneratedKeyPartTest();
    saved.key = new GeneratedKeyPart();
    saved.key.shop = 1;
    saved.key.no = 0; // a valid key part, though "unset" for a generator
    saved.text = "saved";
    sess.save(saved);
    assert(saved.key.no == 0);
    auto persisted = new GeneratedKeyPartTest();
    persisted.key = new GeneratedKeyPart();
    persisted.key.shop = 2;
    persisted.text = "persisted";
    sess.persist(persisted);
    assert(persisted.key.no == 0);
    sess.clear();
    auto k = new GeneratedKeyPart();
    k.shop = 1;
    auto loaded = sess.get!GeneratedKeyPartTest(k);
    assert(loaded !is null && loaded.text == "saved");
    k.shop = 2;
    loaded = sess.get!GeneratedKeyPartTest(k);
    assert(loaded !is null && loaded.text == "persisted");
}

unittest {
    // the columns of an @EmbeddedId are the primary key, unless one is nullable or MySQL would refuse the key (#169)
    import std.algorithm : canFind, endsWith;
    EntityMetaData schema = new SchemaInfoImpl!(TextKey, TextKeyTest, BinaryKey, BinaryKeyTest, IdFieldsKey,
            IdFieldsKeyTest, IdFieldsPlainTest, NullableKey, NullableKeyTest, LongKey, LongKeyTest,
            KeyRelationTarget, KeyRelationTest, NearLimitKey, NearLimitTest, OverLimitTest,
            RelationFirstTest, RelationFirstNullableTest);
    DBInfo mysql = new DBInfo(new MySQLDialect(), schema);
    assert(mysql["text_key_test"].getCreateTableSQL() == "CREATE TABLE text_key_test (name VARCHAR(255) NOT NULL, "
            ~ "code VARCHAR(255) NOT NULL, `order` INT NOT NULL, PRIMARY KEY (code, `order`))");
    assert(!mysql["binary_key_test"].getCreateTableSQL().canFind("PRIMARY KEY")); // no BLOB in a key
    assert(!mysql["id_fields_plain_test"].getCreateTableSQL().canFind("(a, b)")); // embedded, not the key
    assert(!mysql["nullable_key_test"].getCreateTableSQL().canFind("PRIMARY KEY"));
    assert(!mysql["long_key_test"].getCreateTableSQL().canFind("PRIMARY KEY"));
    assert(mysql["near_limit_test"].getCreateTableSQL().canFind("PRIMARY KEY (a, b, c, d)"));
    assert(!mysql["over_limit_test"].getCreateTableSQL().canFind("PRIMARY KEY"), mysql["over_limit_test"].getCreateTableSQL());
    // the key decides whether a shared column is nullable, whatever the order (#175)
    assert(mysql["relation_first_test"].getCreateTableSQL() == "CREATE TABLE relation_first_test ("
            ~ "code VARCHAR(255) NOT NULL, `order` INT NOT NULL, PRIMARY KEY (code, `order`))");
    assert(mysql["relation_first_nullable_test"].getCreateTableSQL() == "CREATE TABLE relation_first_nullable_test ("
            ~ "b VARCHAR(255) NULL, a BIGINT NOT NULL)");
    // the primary key serves as the index of the relation on its first column: no index of its own to drop
    auto drops = mysql["key_relation_test"].getDropIndexSQL();
    assert(drops.length == 3 && !drops.canFind("DROP INDEX key_relation_test_code_index ON key_relation_test")
            && drops.canFind("DROP INDEX key_relation_test_other_fk_index ON key_relation_test"), drops.to!string);
    DBInfo pgsql = new DBInfo(new PGSQLDialect(), schema);
    assert(!pgsql["nullable_key_test"].getCreateTableSQL().canFind("PRIMARY KEY"));
    assert(pgsql["long_key_test"].getCreateTableSQL().canFind("PRIMARY KEY (a, b, c, d)"));
    assert(pgsql["text_key_test"].getCreateTableSQL().endsWith("(name TEXT NOT NULL, code TEXT NOT NULL, \"order\" INT NOT NULL, "
            ~ "PRIMARY KEY (code, \"order\"))"), pgsql["text_key_test"].getCreateTableSQL());
    DBInfo sqlite = new DBInfo(new SQLiteDialect(), schema);
    assert(sqlite["id_fields_key_test"].getCreateTableSQL().endsWith(", PRIMARY KEY (a, b))"));
    version (USE_CLICKHOUSE) {
        DBInfo clickhouse = new DBInfo(new ClickHouseDialect(), schema);
        auto sql = clickhouse["text_key_test"].getCreateTableSQL();
        assert(!sql.canFind("PRIMARY KEY") && sql.canFind("ORDER BY (code, `order`)"), sql);
    }
}

unittest {
    // @Id on several fields of an @EmbeddedId class is accepted, and the key is the whole object (#169)
    EntityMetaData schema = new SchemaInfoImpl!(IdFieldsKey, IdFieldsKeyTest, IdFieldsPlainTest);
    assert(schema["IdFieldsKeyTest"].getKeyProperty().propertyName == "key");
    assert(schema["IdFieldsPlainTest"].getKeyProperty().propertyName == "id");
    assert(!schema["IdFieldsKey"]["a"].key && !schema["IdFieldsKey"]["b"].key);
    DataSource ds = getUnitTestDataSource();
    if (ds is null)
        return; // DB tests disabled
    SessionFactory factory = new SessionFactoryImpl(schema, getUnitTestDialect(), ds);
    scope(exit) factory.close();
    {
        Connection conn = ds.getConnection();
        scope(exit) conn.close();
        factory.getDBMetaData().updateDBSchema(conn, true, true);
    }
    Session sess = factory.openSession();
    scope(exit) sess.close();
    foreach (long a; 1 .. 3) {
        auto e = new IdFieldsKeyTest();
        e.key = new IdFieldsKey();
        e.key.a = a;
        e.key.b = 5; // the same in both rows: b alone must not identify a row
        e.name = a == 1 ? "one" : "two";
        sess.save(e);
    }
    sess.clear();
    auto k = new IdFieldsKey();
    k.a = 1;
    k.b = 5;
    auto loaded = sess.get!IdFieldsKeyTest(k);
    assert(loaded !is null && loaded.name == "one");
    loaded.name = "changed";
    sess.update(loaded);
    sess.clear();
    k.a = 2;
    loaded = sess.get!IdFieldsKeyTest(k);
    assert(loaded !is null && loaded.name == "two"); // untouched by the update

    // embedded, but not the key: its fields are ordinary columns, inserted and updated
    auto p = new IdFieldsPlainTest();
    p.r = new IdFieldsKey();
    p.r.a = 1;
    p.r.b = 2;
    p.name = "plain";
    sess.save(p);
    p.r.b = 3;
    p.name = "updated";
    sess.update(p);
    auto id = p.id;
    sess.clear();
    p = sess.get!IdFieldsPlainTest(id);
    assert(p !is null && p.r.a == 1 && p.r.b == 3 && p.name == "updated");
}

version (unittest) {
    // a key with a column prefix, and a relation that shares one of its columns (#173)
    @Embeddable
    static class PrefixKey {
        long a;
        long b;
    }

    @Entity
    static class PrefixKeyTest {
        @EmbeddedId @Embedded("k") PrefixKey key;
        string name;
        @ManyToOne @JoinColumn("k_a") PrefixKeyTarget target;
    }

    @Entity
    static class PrefixKeyTarget {
        @Id long id;
    }
}

unittest {
    // update, refresh and remove use the column prefix of an @EmbeddedId (#173)
    EntityMetaData schema = new SchemaInfoImpl!(PrefixKey, PrefixKeyTest, PrefixKeyTarget);
    auto info = schema.findEntity("PrefixKeyTest");
    auto e = new PrefixKeyTest();
    e.key = new PrefixKey();
    Dialect dialect = new MySQLDialect();
    assert(schema.generateUpdateForEntity(e, dialect, info) == "UPDATE prefix_key_test SET name=? WHERE k_a=? AND k_b=?");
    assert(schema.generateFindByPkForEntity(dialect, info)
            == "SELECT k_a, k_b, name, k_a FROM prefix_key_test WHERE k_a= ? AND k_b= ?");
}

unittest {
    // which property is the key (#104)
    EntityMetaData schema = new SchemaInfoImpl!(GeneratorTest, GeneratedTokenTest, GeneratedTokenNoIdTest, IdNotFirstTest);
    assert(schema["GeneratorTest"].getKeyProperty().propertyName == "id");
    assert(!schema["GeneratorTest"]["id"].generated); // the generator makes the values, not the database
    assert(schema["GeneratorTest"]["id"].generatorFunc !is null);
    assert(schema["GeneratedTokenTest"].getKeyProperty().propertyName == "id");
    assert(!schema["GeneratedTokenTest"]["token"].key);
    assert(!schema["GeneratedTokenTest"]["token"].generated);
    assert(schema["GeneratedTokenNoIdTest"].getKeyProperty().propertyName == "id");
    assert(schema["GeneratedTokenNoIdTest"]["id"].generated);
    assert(!schema["GeneratedTokenNoIdTest"]["token"].key);
    assert(schema["IdNotFirstTest"].getKeyProperty().propertyName == "code");
    assert(!schema["IdNotFirstTest"]["id"].key);
}

unittest {
    
    // Checking generated metadata
    EntityMetaData schema = new SchemaInfoImpl!(User, Customer, AccountType, T1, TypeTest, Address, Role);
    
    //writeln("metadata test 1");
    assert(schema["TypeTest"].length==29);
    assert(schema.getEntityCount() == 7);
    assert(schema["User"]["name"].columnName == "name");
    assert(schema["User"][0].columnName == "id");
    assert(schema["User"][2].propertyName == "flags");
    assert(schema["User"]["id"].generated == true);
    assert(schema["User"]["id"].key == true);
    assert(schema["User"]["name"].key == false);
    assert(schema["Customer"]["id"].generated == true);
    assert(schema["Customer"]["id"].key == true);
    assert(schema["Customer"]["address"].embedded == true);
    assert(schema["Customer"]["address"].referencedEntity !is null);
    assert(schema["Customer"]["address"].referencedEntity["streetAddress"].columnName == "street_address");
    assert(schema["User"]["customer"].columnName !is null);

    assert(!schema["User"].embeddable); // test if @Embeddable is working
    assert(schema["Address"].embeddable); // test if @Embeddable is working
    assert(schema["Address"].length == 3); // test if @Transient is working

    assert(schema["Customer"]["users"].relation == RelationType.OneToMany);
    assert(schema["User"]["customer"].relation == RelationType.ManyToOne);
    assert(schema["User"]["roles"].relation == RelationType.ManyToMany);
    assert(schema["User"]["roles"].joinTable !is null);
    assert(schema["User"]["roles"].joinTable.tableName == "role_users");
    assert(schema["User"]["roles"].joinTable.column1 == "user_fk");
    assert(schema["User"]["roles"].joinTable.column2 == "role_fk");
    assert(schema["Role"]["users"].joinTable.tableName == "role_users");
    assert(schema["Role"]["users"].joinTable.column1 == "role_fk");
    assert(schema["Role"]["users"].joinTable.column2 == "user_fk");

    assert(schema["Customer"]["users"].collection);

    assert(schema["User"]["id"].readFunc !is null);

    assert(schema["User"]["comment"].length == 1024);
    static assert(isGetterFunction!(__traits(getMember, User, "getComment"), "getComment"));
    static assert(isGetterFunction!(__traits(getMember, T1, "getComment"), "getComment"));
    static assert(hasMemberAnnotation!(User, "getComment", Null));
    static assert(hasMemberAnnotation!(T1, "getComment", Null));
    static assert(!isMainMemberForProperty!(User, "comment"));
    static assert(isMainMemberForProperty!(User, "getComment"));
    static assert(isMainMemberForProperty!(Customer, "users"));

    assert(schema["T1"]["comment"].nullable);
    assert(schema["User"]["comment"].nullable);

    assert(schema["TypeTest"]["id"].key);
    assert(schema["TypeTest"]["id"].key);
    assert(!schema["TypeTest"]["string_field"].nullable);
    assert(schema["TypeTest"]["nullable_string_field"].nullable);
    assert(!schema["TypeTest"]["byte_field"].nullable);
    assert(!schema["TypeTest"]["short_field"].nullable);
    assert(!schema["TypeTest"]["int_field"].nullable);
    assert(!schema["TypeTest"]["long_field"].nullable);
    assert(!schema["TypeTest"]["ubyte_field"].nullable);
    assert(!schema["TypeTest"]["ushort_field"].nullable);
    assert(!schema["TypeTest"]["ulong_field"].nullable);
    assert(!schema["TypeTest"]["datetime_field"].nullable);
    assert(!schema["TypeTest"]["date_field"].nullable);
    assert(!schema["TypeTest"]["time_field"].nullable);
    assert(schema["TypeTest"]["nullable_byte_field"].nullable);
    assert(schema["TypeTest"]["nullable_short_field"].nullable);
    assert(schema["TypeTest"]["nullable_int_field"].nullable);
    assert(schema["TypeTest"]["nullable_long_field"].nullable);
    assert(schema["TypeTest"]["nullable_ubyte_field"].nullable);
    assert(schema["TypeTest"]["nullable_ushort_field"].nullable);
    assert(schema["TypeTest"]["nullable_ulong_field"].nullable);
    assert(schema["TypeTest"]["nullable_datetime_field"].nullable);
    assert(schema["TypeTest"]["nullable_date_field"].nullable);
    assert(schema["TypeTest"]["nullable_time_field"].nullable);
    assert(!schema["TypeTest"]["float_field"].nullable);
    assert(!schema["TypeTest"]["double_field"].nullable);
    assert(schema["TypeTest"]["nullable_float_field"].nullable);
    assert(schema["TypeTest"]["nullable_double_field"].nullable);
    assert(schema["TypeTest"]["byte_array_field"].nullable);
    assert(schema["TypeTest"]["ubyte_array_field"].nullable);

    auto e2 = schema.createEntity("User");
    assert(e2 !is null);
    User e2user = cast(User)e2;
    assert(e2user !is null);




    // TODO:
    //    e2user.customer = new Customer();
    //    e2user.customer.id = 25;
    //    e2user.customer.name = "cust25";
    //    Variant v = schema.getPropertyValue(e2user, "customer");
    //    assert(v.get!Customer().name == "cust25");
    //    e2user.customer = null;
    //    //assert(schema.getPropertyValue(e2user, "customer").to!Object is null); //Variant(cast(Customer)null));
    //    Customer c42 = new Customer();
    //    c42.id = 42;
    //    c42.name = "customer 42";
    //    schema.setPropertyValue(e2user, "customer", Variant(c42));
    //    assert(e2user.customer.id == 42);
    //    //assert(schema.getPropertyValue(e2user, "customer") == 42);
    
    Object e1 = schema.findEntity("User").createEntity();
    assert(e1 !is null);
    User e1user = cast(User)e1;
    assert(e1user !is null);
    e1user.id = 25;
    
    
    
}

unittest {
    if (DB_TESTS_ENABLED) {


        //writeln("metadata test 2");
        
        // Checking generated metadata
        EntityMetaData schema = new SchemaInfoImpl!(User, Customer, AccountType, T1, TypeTest, Address, Role, GeneratorTest, Person, MoreInfo, EvenMoreInfo);
        Dialect dialect = getUnitTestDialect();

        DBInfo db = new DBInfo(dialect, schema);
        string[] createTables = db.getCreateTableSQL();
//        foreach(t; createTables)
//            writeln(t);
        string[] createIndexes = db.getCreateIndexSQL();
//        foreach(t; createIndexes)
//            writeln(t);
        // updateDBSchema creates the indexes of @UniqueKey, and only for new tables (#37)
        assert(db.getCreateColumnIndexSQL() == ["CREATE UNIQUE INDEX t1_name_index ON t1(name)"]);
        assert(db.getCreateColumnIndexSQL(["t1"]).length == 0 && db.getCreateColumnIndexSQL(["users"]).length == 1);
        static if (SQLITE_TESTS_ENABLED) {
            // the SQLite dialect writes INTEGER and AUTOINCREMENT since #96
            assert(db["users"].getCreateTableSQL() == "CREATE TABLE users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, flags INTEGER NULL, comment TEXT NULL, customer_fk INTEGER NULL)");
            assert(db["customers"].getCreateTableSQL() == "CREATE TABLE customers (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, zip TEXT NULL, city TEXT NULL, street_address TEXT NULL, account_type_fk INTEGER NULL)");
            assert(db["account_type"].getCreateTableSQL() == "CREATE TABLE account_type (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL)");
            assert(db["t1"].getCreateTableSQL() == "CREATE TABLE t1 (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, flags INTEGER NOT NULL, comment TEXT NULL)");
            assert(db["role"].getCreateTableSQL() == "CREATE TABLE role (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL)");
            assert(db["generator_test"].getCreateTableSQL() == "CREATE TABLE generator_test (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL)");
            assert(db["role_users"].getCreateTableSQL() == "CREATE TABLE role_users (role_fk INTEGER NOT NULL, user_fk INTEGER NOT NULL, PRIMARY KEY (role_fk, user_fk), UNIQUE (user_fk, role_fk))");
        }



        DataSource ds = getUnitTestDataSource();
        if (ds is null)
            return; // DB tests disabled
        SessionFactory factory = new SessionFactoryImpl(schema, dialect, ds);
        scope(exit) factory.close();
        db = factory.getDBMetaData();
        {
            Connection conn = ds.getConnection();
            scope(exit) conn.close();
            db.updateDBSchema(conn, true, true);
        }
        fillTestTables(); // after closing conn: the in-memory pool has one connection

        {
            Session sess = factory.openSession();
            scope(exit) sess.close();
            
            User u1 = sess.load!User(1);
            //writeln("Loaded value: " ~ u1.toString);
            assert(u1.id == 1);
            assert(u1.name == "user 1");
            assert(u1.customer.name == "customer 1");
            assert(u1.customer.accountType() !is null);
            assert(u1.customer.accountType().name == "Type1");
            Role[] u1roles = u1.roles;
            assert(u1roles.length == 2);
            
            User u2 = sess.load!User(2);
            assert(u2.name == "user 2");
            assert(u2.flags == 22); // NULL is loaded as 0 if property cannot hold nulls
            
            User u3 = sess.get!User(3);
            assert(u3.name == "user 3");
            assert(u3.flags == 0); // NULL is loaded as 0 if property cannot hold nulls
            assert(u3.getComment() !is null);
            assert(u3.customer.name == "customer 2");
            assert(u3.customer.accountType() is null);
            
            User u4 = new User();
            sess.load(u4, 4);
            assert(u4.name == "user 4");
            assert(u4.getComment() is null);
            
            User u5 = new User();
            u5.id = 5;
            sess.refresh(u5);
            assert(u5.name == "test user 5");
            //assert(u5.customer !is null);
            
            u5 = sess.load!User(5);
            assert(u5.name == "test user 5");
            assert(u5.customer !is null);
            assert(u5.customer.id == 3);
            assert(u5.customer.name == "customer 3");
            assert(u5.customer.accountType() !is null);
            assert(u5.customer.accountType().name == "Type2");
            
            User u6 = sess.load!User(6);
            assert(u6.name == "test user 6");
            assert(u6.customer is null);
            
            // 
            //writeln("loading customer 3");
            // testing @Embedded property
            Customer c3 = sess.load!Customer(3);
            assert(c3.address.zip is null);
            assert(c3.address.streetAddress == "Baker Street, 24");
            c3.address.streetAddress = "Baker Street, 24/2";
            c3.address.zip = "55555";
            
            User[] c3users = c3.users;
            //writeln("        ***      customer has " ~ to!string(c3users.length) ~ " users");
            assert(c3users.length == 2);
            assert(c3users[0].customer == c3);
            assert(c3users[1].customer == c3);
            
            //writeln("updating customer 3");
            sess.update(c3);
            Customer c3_reloaded = sess.load!Customer(3);
            assert(c3.address.streetAddress == "Baker Street, 24/2");
            assert(c3.address.zip == "55555");

        }
        {
            Session sess = factory.openSession();
            scope(exit) sess.close();

            
            // check Session.save() when id is filled
            Customer c4 = new Customer();
            c4.id = 4;
            c4.name = "Customer_4";
            sess.save(c4);
            
            Customer c4_check = sess.load!Customer(4);
            assert(c4.id == c4_check.id);
            assert(c4.name == c4_check.name);
            
            sess.remove(c4);
            
            c4 = sess.get!Customer(4);
            assert (c4 is null);
            
            Customer c5 = new Customer();
            c5.name = "Customer_5";
            sess.save(c5);
            
            // Testing generator function (uuid)
            GeneratorTest g1 = new GeneratorTest();
            g1.name = "row 1";
            assert(g1.id is null);
            sess.save(g1);
            assert(g1.id !is null);
            
            
            assertThrown!MappingException(sess.createQuery("SELECT id, name, blabla FROM User ORDER BY name"));
            assertThrown!QuerySyntaxException(sess.createQuery("SELECT id: name FROM User ORDER BY name"));
            
            // test multiple row query
            Query q = sess.createQuery("FROM User ORDER BY name");
            User[] list = q.list!User();
            assert(list.length == 6);
            assert(list[0].name == "test user 5");
            assert(list[1].name == "test user 6");
            assert(list[2].name == "user 1");
            //      writeln("Read " ~ to!string(list.length) ~ " rows from User");
            //      foreach(row; list) {
            //          writeln(row.toString());
            //      }
            Variant[][] rows = q.listRows();
            assert(rows.length == 6);
            //      foreach(row; rows) {
            //          writeln(row);
            //      }
            assertThrown!HibernatedException(q.uniqueResult!User());
            assertThrown!HibernatedException(q.uniqueRow());
            
        }
        {
            Session sess = factory.openSession();
            scope(exit) sess.close();

            // test single row select
            Query q = sess.createQuery("FROM User AS u WHERE id = :Id and (u.name like '%test%' or flags=44)");
            assertThrown!HibernatedException(q.list!User()); // cannot execute w/o all parameters set
            q.setParameter("Id", Variant(6));
            User[] list = q.list!User();
            assert(list.length == 1);
            assert(list[0].name == "test user 6");
            //      writeln("Read " ~ to!string(list.length) ~ " rows from User");
            //      foreach(row; list) {
            //          writeln(row.toString());
            //      }
            User uu = q.uniqueResult!User();
            assert(uu.name == "test user 6");
            Variant[] row = q.uniqueRow();
            assert(row[0] == 6L);
            assert(row[1] == "test user 6");
            
            // test empty SELECT result
            q.setParameter("Id", Variant(7));
            row = q.uniqueRow();
            assert(row is null);
            uu = q.uniqueResult!User();
            assert(uu is null);
            
            q = sess.createQuery("SELECT c.name, c.address.zip FROM Customer AS c WHERE id = :Id").setParameter("Id", Variant(1));
            row = q.uniqueRow();
            assert(row !is null);
            assert(row[0] == "customer 1"); // name
            assert(row[1] == "12345"); // address.zip


        }
        {
            // prepare data
            Session sess = factory.openSession();
            scope(exit) sess.close();

            Role r10 = new Role();
            r10.name = "role10";
            Role r11 = new Role();
            r11.name = "role11";
            Customer c10 = new Customer();
            c10.name = "Customer 10";
            User u10 = new User();
            u10.name = "Alex";
            u10.customer = c10;
            u10.roles = [r10, r11];
            sess.save(r10);
            sess.save(r11);
            sess.save(c10);
            sess.save(u10);
            assert(c10.id != 0);
            assert(u10.id != 0);
            assert(r10.id != 0);
            assert(r11.id != 0);
        }
        {
            // check data in separate session
            Session sess = factory.openSession();
            scope(exit) sess.close();
            User u10 = sess.createQuery("FROM User WHERE name=:Name").setParameter("Name", "Alex").uniqueResult!User();
            assert(u10.roles.length == 2);
            assert(u10.roles[0].name == "role10" || u10.roles.get()[0].name == "role11");
            assert(u10.roles[1].name == "role10" || u10.roles.get()[1].name == "role11");
            assert(u10.customer.name == "Customer 10");
            assert(u10.customer.users.length == 1);
            assert(u10.customer.users[0] == u10);
            assert(u10.roles[0].users.length == 1);
            assert(u10.roles[0].users[0] == u10);
            // removing one role from user
            u10.roles.get().remove(0);
            sess.update(u10);
        }
        {
            // check that only one role left
            Session sess = factory.openSession();
            scope(exit) sess.close();
            User u10 = sess.createQuery("FROM User WHERE name=:Name").setParameter("Name", "Alex").uniqueResult!User();
            assert(u10.roles.length == 1);
            assert(u10.roles[0].name == "role10" || u10.roles.get()[0].name == "role11");
            // remove user
            sess.remove(u10);
        }
        {
            // check that user is removed
            Session sess = factory.openSession();
            scope(exit) sess.close();
            User u10 = sess.createQuery("FROM User WHERE name=:Name").setParameter("Name", "Alex").uniqueResult!User();
            assert(u10 is null);
        }
    }
}


version (unittest) {
    // for testing of Embeddable
    @Embeddable 
    class EMName {
        string firstName;
        string lastName;
    }
    
    //@Entity 
    class EMUser {
        //@Id @Generated
        //@Column
        int id;
        
        // deduced as @Embedded automatically
        EMName userName;
    }

    // @Embedded without parentheses, as in JPA (#158)
    class BareEmbeddedTest {
        int id;
        @Embedded EMName userName;
        @Embedded("alias") EMName aliasName;
    }

    // @Embedded or @EmbeddedId on a type without @Embeddable: rejected at compile time (#160). @Transient keeps them
    // out of the schema of this whole module
    @Transient
    class NotEmbeddableTest {
        int id;
        string city;
    }

    @Transient
    class WrongEmbeddedTest {
        int id;
        @Embedded NotEmbeddableTest bare;
        @Embedded("p") NotEmbeddableTest prefixed;
        @EmbeddedId NotEmbeddableTest key;
        @Embedded string text;
        NotEmbeddableTest reference; // no annotation: @ManyToOne, as before
    }

    struct NotAnEntityStruct {
        int a;
    }

    @Transient
    class EmbeddedStructTest {
        int id;
        @Embedded NotAnEntityStruct s;
    }

    @Transient
    class PlainStructTest {
        int id;
        NotAnEntityStruct s; // not mapped, as before
    }

    @Transient
    class EmbeddedArrayTest {
        int id;
        @Embedded EMName[] names;
    }
    
    // for testing of Embeddable
    //@Entity
    class Person {
        //@Id
        int id;
        
        // @Column @NotNull        
        string firstName;
        // @Column @NotNull        
        string lastName;
        
        @NotNull
        @OneToOne
        @JoinColumn("more_info_fk")
        MoreInfo moreInfo;
    }
    
    
    //@Entity
    @Table("person_info")
    class MoreInfo {
        //@Id @Generated
        int id;
        // @Column 
        long flags;
        @OneToOne("moreInfo")
        Person person;
        @OneToOne("personInfo")
        EvenMoreInfo evenMore;
    }
    
    //@Entity
    @Table("person_info2")
    class EvenMoreInfo {
        //@Id @Generated
        int id;
        //@Column 
        long flags;
        @OneToOne
        @JoinColumn("person_info_fk")
        MoreInfo personInfo;
    }
    
}


unittest {
    static assert(hasAnnotation!(EMName, Embeddable));
    static assert(isEmbeddedObjectMember!(EMUser, "userName"));
    static assert(!hasMemberAnnotation!(EMUser, "userName", OneToOne));
    static assert(getPropertyEmbeddedEntityName!(EMUser, "userName") == "EMName");
    static assert(getPropertyEmbeddedClassName!(EMUser, "userName") == "hibernated.tests.EMName");
    //pragma(msg, getEmbeddedPropertyDef!(EMUser, "userName")());
    
    // Checking generated metadata
    EntityMetaData schema = new SchemaInfoImpl!(EMName, EMUser);

    // a bare @Embedded has no column prefix (#158)
    static assert(getEmbeddedPropertyColumnPrefix!(BareEmbeddedTest, "userName") == "");
    static assert(getEmbeddedPropertyColumnPrefix!(BareEmbeddedTest, "aliasName") == "alias");
    static assert(isEmbeddedObjectMember!(BareEmbeddedTest, "userName"));

    // @Embedded and @EmbeddedId need an @Embeddable type (#160). Each negative case compiled before the fix; a
    // static assert's message can't be checked here, the positive cases guard against unrelated breakage
    static assert(__traits(compiles, getPropertyDef!(BareEmbeddedTest, "userName")()));
    static assert(!__traits(compiles, getPropertyDef!(WrongEmbeddedTest, "bare")()));
    static assert(!__traits(compiles, getPropertyDef!(WrongEmbeddedTest, "prefixed")()));
    static assert(!__traits(compiles, getPropertyDef!(WrongEmbeddedTest, "key")()));
    static assert(!__traits(compiles, getPropertyDef!(WrongEmbeddedTest, "text")()));
    static assert(__traits(compiles, getPropertyDef!(WrongEmbeddedTest, "reference")()));
    static assert(!__traits(compiles, getEntityDef!EmbeddedStructTest()));
    static assert(__traits(compiles, getEntityDef!PlainStructTest()));
    static assert(!__traits(compiles, getPropertyDef!(EmbeddedArrayTest, "names")()));
    
    static assert(hasMemberAnnotation!(Person, "moreInfo", OneToOne));
    static assert(getPropertyReferencedEntityName!(Person, "moreInfo") == "MoreInfo");
    static assert(getPropertyReferencedClassName!(Person, "moreInfo") == "hibernated.tests.MoreInfo");
    //pragma(msg, getOneToOnePropertyDef!(Person, "moreInfo"));
    //pragma(msg, getOneToOnePropertyDef!(MoreInfo, "person"));
    //pragma(msg, "running getOneToOneReferencedPropertyName");
    //pragma(msg, getOneToOneReferencedPropertyName!(MoreInfo, "person"));
    static assert(getJoinColumnName!(Person, "moreInfo") == "more_info_fk");
    static assert(getOneToOneReferencedPropertyName!(MoreInfo, "person") == "moreInfo");
    static assert(getOneToOneReferencedPropertyName!(Person, "moreInfo") is null);
    
    //pragma(msg, "done getOneToOneReferencedPropertyName");
    
    // Checking generated metadata
    //EntityMetaData schema = new SchemaInfoImpl!(Person, MoreInfo);
    //  foreach(e; schema["Person"]) {
    //      writeln("property: " ~ e.propertyName);
    //  }
    schema = new SchemaInfoImpl!(hibernated.tests); //Person, MoreInfo, EvenMoreInfo, 
    
    {
        
        int[Variant] map0;
        map0[Variant(1)] = 3;
        assert(map0[Variant(1)] == 3);
        map0[Variant(1)]++;
        assert(map0[Variant(1)] == 4);
        
        //writeln("map test");
        PropertyLoadMap map = new PropertyLoadMap();
        Person ppp1 = new Person();
        Person ppp2 = new Person();
        Person ppp3 = new Person();
        //writeln("adding first");
        map.add(schema["Person"]["moreInfo"], Variant(1), ppp1);
        //writeln("adding second");
        auto prop1 = schema["Person"]["moreInfo"];
        auto prop2 = schema["Person"]["moreInfo"];
        map.add(prop1, Variant(2), ppp2);
        map.add(prop2, Variant(2), ppp3);
        map.add(prop2, Variant(2), ppp3);
        map.add(prop2, Variant(2), ppp3);
        map.add(prop2, Variant(2), ppp3);
        assert(prop1 == prop2);
        assert(prop1.opHash() == prop2.opHash());
        //writeln("checking length");
        assert(Variant(3) == Variant(3L));
        assert(map.length == 1);
        assert(map.map.length == 1);
        assert(map.keys.length == 1);
        assert(map.map.values.length == 1);
        //writeln("length of moreInfo is " ~ to!string(map[prop1].length));
        auto m = map[prop1];
        assert(m == map[prop2]);
        assert(m.map.length == 2);
        Variant v1 = 1;
        Variant v2 = 2;
        //writeln("length for id 1 " ~ to!string(m[Variant(1)].length));
        //writeln("length for id 2 " ~ to!string(m[Variant(2)].length));
        assert(m.length == 2);
        assert(m[Variant(1)].length == 1);
        assert(m[Variant(2)].length == 2);
    }
    
    if (DB_TESTS_ENABLED) {
        // uses the tables that the previous DB unittest created (updateDBSchema) and filled (fillTestTables),
        // in the same in-memory database
        
        //writeln("metadata test 2");
        
        // Checking generated metadata
        Dialect dialect = getUnitTestDialect();
        DataSource ds = getUnitTestDataSource();
        if (ds is null)
            return; // DB tests disabled
        SessionFactory factory = new SessionFactoryImpl(schema, dialect, ds);
        scope(exit) factory.close();
        {
            Session sess = factory.openSession();
            scope(exit) sess.close();

            auto p1 = sess.get!Person(1);
            assert(p1 !is null, "person 1 missing: this test needs the rows the previous DB unittest inserted");
            assert(p1.firstName == "Andrei");
            

            // all non-null oneToOne relations
            auto q = sess.createQuery("FROM Person WHERE id=:Id").setParameter("Id", Variant(1));
            Person p2 = q.uniqueResult!Person();
            assert(p2 !is null);
            assert(p2.firstName == "Andrei");
            assert(p2.moreInfo !is null);
            assert(p2.moreInfo.person !is null);
            assert(p2.moreInfo.person == p2);
            assert(p2.moreInfo.flags == 123);
            assert(p2.moreInfo.evenMore !is null);
            assert(p2.moreInfo.evenMore.flags == 1);
            assert(p2.moreInfo.evenMore.personInfo !is null);
            assert(p2.moreInfo.evenMore.personInfo == p2.moreInfo);


            // null oneToOne relation
            q = sess.createQuery("FROM Person WHERE id=:Id").setParameter("Id", Variant(3));
            p2 = q.uniqueResult!Person();
            assert(p2 !is null);
            assert(p2.firstName == "John");
            assert(p2.moreInfo !is null);
            assert(p2.moreInfo.person !is null);
            assert(p2.moreInfo.person == p2);
            assert(p2.moreInfo.flags == 345);
            assert(p2.moreInfo.evenMore is null);

        }
        
    }
}

unittest {
    // bool properties accept integers 0 and 1, which several drivers return for booleans (#124)
    import std.conv : ConvOverflowException;
    import std.exception : assertThrown;
    EntityMetaData schema = new SchemaInfoImpl!(BoolTest);
    auto info = schema["BoolTest"];
    auto e = new BoolTest();
    info.setPropertyValue(e, "flag", Variant(1L));
    assert(e.flag);
    info.setPropertyValue(e, "flag", Variant(0));
    assert(!e.flag);
    info.setPropertyValue(e, "flag", Variant(cast(ubyte) 1));
    assert(e.flag);
    info.setPropertyValue(e, "flag", Variant(false));
    assert(!e.flag);
    info.setPropertyValue(e, "flag", Variant(true));
    // out of range: the property stays unchanged
    assertThrown!ConvOverflowException(info.setPropertyValue(e, "flag", Variant(2)));
    assertThrown!ConvOverflowException(info.setPropertyValue(e, "flag", Variant(-1L)));
    assert(e.flag);
    info.setPropertyValue(e, "flag", Variant());
    assert(!e.flag); // NULL sets the default
}

version (unittest) {
    // @ManyToMany arrays (#97): in both classes, and on one side only
    @Entity
    static class ArrayUser {
        @Id long id;
        int visits;
        @ManyToMany ArrayRole[] roles;
        @ManyToMany ArrayTag[] tags;
    }

    @Entity
    static class ArrayRole {
        @Id long id;
        @ManyToMany ArrayUser[] users;
    }

    @Entity
    static class ArrayTag {
        @Id string name;
    }
}

unittest {
    // @ManyToMany arrays are loaded through the join table (#97, #45)
    import std.algorithm : map;
    import std.array : array;
    import std.exception : assertThrown;
    import std.range : iota;
    EntityMetaData schema = new SchemaInfoImpl!(ArrayUser, ArrayRole, ArrayTag);
    DataSource ds = getUnitTestDataSource();
    if (ds is null)
        return; // DB tests disabled
    SessionFactory factory = new SessionFactoryImpl(schema, getUnitTestDialect(), ds);
    scope(exit) factory.close();
    {
        Connection conn = ds.getConnection();
        scope(exit) conn.close();
        factory.getDBMetaData().updateDBSchema(conn, true, true);
    }
    {
        Session sess = factory.openSession();
        scope(exit) sess.close();
        ArrayRole[] roles;
        foreach (long id; 1 .. 4) {
            auto r = new ArrayRole();
            r.id = id;
            sess.save(r);
            roles ~= r;
        }
        auto tag = new ArrayTag();
        tag.name = "it's";
        sess.save(tag);
        foreach (long id; 1 .. 1204) { // more owners than one statement gets as parameters
            auto u = new ArrayUser();
            u.id = id;
            if (id != 3)
                u.roles = id == 2 ? roles[0 .. 2] : roles[0 .. 1];
            if (id == 2)
                u.tags = [tag];
            sess.save(u);
        }
    }
    long[] roleIds(ArrayUser u) {
        return u.roles.map!(r => r.id).array.sort.array;
    }
    {
        Session sess = factory.openSession();
        scope(exit) sess.close();
        auto u = sess.createQuery("FROM ArrayUser WHERE id=:ID").setParameter("ID", 2L).uniqueResult!ArrayUser();
        assert(roleIds(u) == [1, 2] && u.tags.length == 1 && u.tags[0].name == "it's");
        // the other side is loaded, too, and refers to the same objects
        foreach (r; u.roles)
            assert(r.users.canFind!(x => x is u) && r.users.length == (r.id == 1 ? 1202 : 1));
    }
    {
        Session sess = factory.openSession();
        scope(exit) sess.close();
        assert(sess.get!ArrayUser(3L).roles.length == 0);
        auto all = sess.createQuery("FROM ArrayUser ORDER BY id").list!ArrayUser();
        assert(all.length == 1203 && roleIds(all[1]) == [1, 2] && all[2].roles.length == 0);
        assert(iota(3, 1203).all!(i => roleIds(all[i]) == [1]));
        assert(sess.get!ArrayRole(3L).users.length == 0);
        // a loaded array can be changed and saved
        all[1].roles = all[1].roles.filter!(r => r.id == 2).array;
        sess.update(all[1]);
    }
    void execute(string sql) {
        Connection conn = ds.getConnection();
        scope(exit) conn.close();
        Statement stmt = conn.createStatement();
        scope(exit) stmt.close();
        stmt.executeUpdate(sql);
    }
    {
        Session sess = factory.openSession();
        scope(exit) sess.close();
        ArrayUser u = sess.get!ArrayUser(2L);
        assert(roleIds(u) == [2]);
        // a query that returns the object again keeps a change of the array
        u.roles = [sess.get!ArrayRole(1L), sess.get!ArrayRole(3L)];
        assert(sess.createQuery("FROM ArrayUser WHERE id=2").uniqueResult!ArrayUser() is u);
        assert(roleIds(u) == [1, 3]);
        sess.update(u);
    }
    {
        execute("DELETE FROM array_role_array_users WHERE array_user_fk=2");
        Session sess = factory.openSession();
        scope(exit) sess.close();
        assert(sess.get!ArrayUser(2L).roles.length == 0);
        // more objects than one statement loads
        assert(sess.get!ArrayRole(1L).users.length == 1201);
    }
    {
        // when loading an array fails, the session forgets the object: the next query loads all of it
        Session sess = factory.openSession();
        scope(exit) sess.close();
        void rename(string from, string to) {
            sess.doWork((Connection conn) {
                Statement stmt = conn.createStatement();
                scope(exit) stmt.close();
                stmt.executeUpdate("ALTER TABLE " ~ from ~ " RENAME TO " ~ to);
            });
        }
        rename("array_role_array_users", "links_away");
        assertThrown!Exception(sess.get!ArrayUser(4L));
        rename("links_away", "array_role_array_users");
        assert(roleIds(sess.get!ArrayUser(4L)) == [1]);
    }
}

version (unittest) {
    // @ManyToMany arrays on both sides, an array and a lazy collection, arrays behind a reference
    @Entity
    static class ArrayNode {
        @Id long id;
        int weight;
        @ManyToMany ArrayLink[] links;
        @ManyToMany ArrayGroup[] groups;
    }

    @Entity
    static class ArrayLink {
        @Id long id;
        @ManyToMany ArrayNode[] nodes;
    }

    @Entity
    static class ArrayGroup {
        @Id long id;
        @ManyToMany LazyCollection!ArrayNode nodes;
    }

    @Entity
    static class ArrayRef {
        @Id long id;
        @ManyToOne ArrayNode node;
    }
}

unittest {
    // @ManyToMany arrays: what `update` writes, and loads that fail (#97)
    import std.algorithm : map;
    import std.array : array;
    import std.exception : assertThrown;
    EntityMetaData schema = new SchemaInfoImpl!(ArrayNode, ArrayLink, ArrayGroup, ArrayRef);
    DataSource ds = getUnitTestDataSource();
    if (ds is null)
        return; // DB tests disabled
    SessionFactory factory = new SessionFactoryImpl(schema, getUnitTestDialect(), ds);
    scope(exit) factory.close();
    {
        Connection conn = ds.getConnection();
        scope(exit) conn.close();
        factory.getDBMetaData().updateDBSchema(conn, true, true);
    }
    void execute(Session sess, string sql) {
        sess.doWork((Connection conn) {
            Statement stmt = conn.createStatement();
            scope(exit) stmt.close();
            stmt.executeUpdate(sql);
        });
    }
    long[] linksOf(ArrayNode n) {
        return n.links.map!(x => x.id).array.sort.array;
    }
    long[] groupsOf(ArrayNode n) {
        return n.groups.map!(x => x.id).array.sort.array;
    }
    // node 1 has the links 2 and 3, node 2 has link 2; both are in group 1; reference 1 is to node 1
    void run(void delegate(Session) test) {
        Session sess = factory.openSession();
        scope(exit) sess.close();
        foreach (table; ["array_link_array_nodes", "array_group_array_nodes", "array_node", "array_link", "array_group", "array_ref"])
            execute(sess, "DELETE FROM " ~ table);
        execute(sess, "INSERT INTO array_node (id, weight) VALUES (1, 0), (2, 0), (3, 0), (4, 0)");
        execute(sess, "INSERT INTO array_link (id) VALUES (1), (2), (3), (4)");
        execute(sess, "INSERT INTO array_group (id) VALUES (1), (2)");
        execute(sess, "INSERT INTO array_ref (id, array_node_fk) VALUES (1, 1)");
        execute(sess, "INSERT INTO array_link_array_nodes (array_node_fk, array_link_fk) VALUES (1, 2), (1, 3), (2, 2)");
        execute(sess, "INSERT INTO array_group_array_nodes (array_group_fk, array_node_fk) VALUES (1, 1), (1, 2)");
        test(sess);
    }
    long[] stored(Session sess, long node) {
        long[] res;
        sess.doWork((Connection conn) {
            Statement stmt = conn.createStatement();
            scope(exit) stmt.close();
            ResultSet rs = stmt.executeQuery("SELECT array_link_fk FROM array_link_array_nodes WHERE array_node_fk=" ~ to!string(node) ~ " ORDER BY 1");
            scope(exit) rs.close();
            while (rs.next())
                res ~= rs.getLong(1);
        });
        return res;
    }
    run((sess) {
        auto n = sess.get!ArrayRef(1L).node; // arrays of a referenced object
        assert(linksOf(n) == [2, 3] && groupsOf(n) == [1]);
        assert(n.links.all!(l => l.nodes.length == (l.id == 2 ? 2 : 1) && l.nodes.canFind!(x => x is n)));
        assert(sess.get!ArrayNode(2L).groups[0] is n.groups[0]);
        assert(n.groups[0].nodes.get().length == 2); // the lazy side of the same relation
    });
    run((sess) {
        // only the changes are written: a link added elsewhere stays, one removed elsewhere isn't added again (#190)
        auto n = sess.get!ArrayNode(1L);
        execute(sess, "INSERT INTO array_link_array_nodes (array_node_fk, array_link_fk) VALUES (1, 4)");
        execute(sess, "DELETE FROM array_link_array_nodes WHERE array_node_fk=1 AND array_link_fk=3");
        sess.update(n);
        assert(stored(sess, 1) == [2, 4]);
        n.links = n.links.filter!(x => x.id != 2).array ~ sess.get!ArrayLink(1L);
        sess.update(n);
        assert(stored(sess, 1) == [1, 4]);
        n.links[0 .. $] = sess.get!ArrayLink(2L); // changed in place
        sess.update(n);
        assert(stored(sess, 1) == [2, 4]);
        n.links = null;
        sess.update(n);
        assert(stored(sess, 1) == [4]);
    });
    run((sess) {
        // another object for a row that the session knows: it can be saved, too
        auto n = sess.get!ArrayNode(1L);
        auto copy = new ArrayNode();
        sess.load(copy, 1L);
        assert(linksOf(copy) == [2, 3]);
        copy.links = copy.links.filter!(x => x.id == 2).array;
        assert(linksOf(n) == [2, 3]);
        execute(sess, "INSERT INTO array_link_array_nodes (array_node_fk, array_link_fk) VALUES (1, 4)");
        sess.update(copy);
        assert(stored(sess, 1) == [2, 4]);
    });
    run((sess) {
        // after a rollback, the objects are read again
        auto tx = sess.beginTransaction();
        auto n = sess.get!ArrayNode(1L);
        n.links = null;
        sess.update(n);
        tx.rollback();
        assert(linksOf(sess.get!ArrayNode(1L)) == [2, 3]);
    });
    run((sess) {
        // Reading the links of a node fails after the node was read: the session keeps no object without its links
        execute(sess, "ALTER TABLE array_link_array_nodes RENAME TO links_away");
        auto own = new ArrayNode();
        assertThrown!Exception(sess.load(own, 1L));
        assertThrown!Exception(sess.get!ArrayRef(1L));
        execute(sess, "ALTER TABLE links_away RENAME TO array_link_array_nodes");
        own.id = 1;
        sess.update(own); // its arrays are empty because they weren't loaded
        assert(stored(sess, 1) == [2, 3]);
        auto n = sess.get!ArrayRef(1L).node;
        assert(n !is own && linksOf(n) == [2, 3] && groupsOf(n) == [1]);
        assert(sess.get!ArrayGroup(1L).nodes.get().canFind!(x => x is n));
        // assigned links replace the stored ones
        own.links = [sess.get!ArrayLink(1L)];
        sess.update(own);
        assert(stored(sess, 1) == [1]);
        // the session can load it into the same object after all
        sess.clear();
        sess.load(own, 1L);
        assert(linksOf(own) == [1] && own.links[0].nodes[0] is own && groupsOf(own) == [1]);
    });
    run((sess) {
        // The failure comes later, for the nodes of the links in the array: objects whose arrays were loaded already refer to
        // objects that weren't, so they are forgotten, too. The ones loaded before stay.
        auto known = sess.get!ArrayGroup(2L);
        execute(sess, "ALTER TABLE array_group RENAME TO group_away");
        assertThrown!Exception(sess.get!ArrayNode(1L));
        execute(sess, "ALTER TABLE group_away RENAME TO array_group");
        auto n = sess.get!ArrayNode(1L);
        assert(linksOf(n) == [2, 3] && groupsOf(n) == [1]);
        assert(n.links.all!(l => l.nodes.length == (l.id == 2 ? 2 : 1)));
        assert(groupsOf(sess.get!ArrayNode(2L)) == [1]);
        assert(sess.get!ArrayGroup(2L) is known);
    });
    run((sess) {
        // loading another row into the same object fails: `update` doesn't write the links of the row before
        auto n = new ArrayNode();
        sess.load(n, 1L);
        sess.clear();
        execute(sess, "ALTER TABLE array_link_array_nodes RENAME TO links_away");
        assertThrown!Exception(sess.load(n, 2L));
        execute(sess, "ALTER TABLE links_away RENAME TO array_link_array_nodes");
        assert(n.id == 2 && n.links.length == 0);
        sess.update(n);
        assert(stored(sess, 2) == [2] && stored(sess, 1) == [2, 3]);
    });
    run((sess) {
        // two objects for one row don't share their arrays
        auto n = sess.get!ArrayNode(1L);
        auto copy = new ArrayNode();
        sess.load(copy, 1L);
        copy.links[0 .. $] = sess.get!ArrayLink(4L);
        assert(linksOf(n) == [2, 3]);
        sess.update(n);
        assert(stored(sess, 1) == [2, 3]);
        sess.update(copy);
        assert(stored(sess, 1) == [4]);
        // nor does a lazy collection that is loaded
        auto g = sess.get!ArrayGroup(1L);
        assert(g.nodes.get().length == 2);
        // (a query resets the collection of an object that the session knows, so it's loaded again for the copy)
        auto groupCopy = new ArrayGroup();
        sess.load(groupCopy, 1L);
        groupCopy.nodes.get()[0 .. $] = sess.get!ArrayNode(3L);
        assert(g.nodes.get().length == 2 && g.nodes.get().all!(x => x.id != 3));
    });
    run((sess) {
        // a long chain is loaded without deep recursion
        enum count = 3000;
        execute(sess, "INSERT INTO array_node (id, weight) WITH RECURSIVE c(i) AS (SELECT 1001 UNION ALL SELECT i+1 FROM c WHERE i < "
                ~ to!string(1000 + count) ~ ") SELECT i, 0 FROM c");
        execute(sess, "INSERT INTO array_link (id) SELECT id FROM array_node WHERE id > 1000");
        foreach (step; ["0", "1"]) // node n has the links n and n+1
            execute(sess, "INSERT INTO array_link_array_nodes (array_node_fk, array_link_fk) SELECT id, id + " ~ step
                    ~ " FROM array_node WHERE id > 1000 AND id + " ~ step ~ " <= " ~ to!string(1000 + count));
        size_t length;
        // on a stack that recursion would overflow
        import core.thread : Fiber;
        auto fiber = new Fiber({
            ArrayNode n = sess.get!ArrayNode(1001L);
            while (n !is null) {
                length++;
                ArrayNode next;
                foreach (l; n.links)
                    foreach (other; l.nodes)
                        if (other.id == n.id + 1)
                            next = other;
                n = next;
            }
        }, 1024 * 1024);
        fiber.call();
        assert(fiber.state == Fiber.State.TERM && length == count);
    });
}

version (unittest) {
    // relations with unsaved changes, which queries must keep (#184)
    @Entity
    static class KeepUser {
        @Id long id;
        string name;
        @ManyToOne @JoinColumn("main_fk") KeepRole main;
        @ManyToOne @JoinColumn("second_fk") Lazy!KeepRole second;
        @ManyToMany LazyCollection!KeepRole roles;
        @ManyToMany KeepTag[] tags;
        KeepTeam team;
        @ManyToMany LazyCollection!KeepTeam follows;
    }

    @Entity
    static class KeepRole {
        @Id long id;
        string name;
        @ManyToMany LazyCollection!KeepUser users;
    }

    @Embeddable
    static class KeepPageId {
        long bookNo;
        int pageNo;
        bool opEquals(const KeepPageId o) const @safe {
            return bookNo == o.bookNo && pageNo == o.pageNo;
        }
        override bool opEquals(Object o) const @safe {
            auto id = cast(KeepPageId) o;
            return id !is null && opEquals(id);
        }
        override size_t toHash() const @safe nothrow {
            return cast(size_t) bookNo * 31 + pageNo;
        }
    }

    @Entity
    static class KeepPage {
        @EmbeddedId KeepPageId pageId;
        int n;
        @ManyToOne @JoinColumn("book_no") KeepBook book; // a column of the key
    }

    @Entity
    static class KeepBook {
        @Id long id;
        int n;
        @OneToMany("book") KeepPage[] pages;
    }

    // Loading role 1 reads its team, whose members include the user with the reference to the role.
    @Entity
    static class StaleTeam {
        @Id long id;
        int n;
        StaleUser[] members;
    }

    @Entity
    static class StaleRole {
        @Id long id;
        int n;
        StaleTeam team;
        @ManyToMany KeepTag[] tags;
    }

    @Entity
    static class StaleUser {
        @Id long id;
        int n;
        StaleTeam team;
        Lazy!StaleRole role;
    }

    @Entity
    static class KeepOwner {
        @Id long id;
        int age;
        @OneToOne @JoinColumn("badge_fk") KeepBadge badge;
    }

    @Entity
    static class KeepBadge {
        @Id long id;
        int color;
        @OneToOne("badge") KeepOwner owner;
    }

    // the side without the column is lazy (#201)
    @Entity
    static class KeepSeat {
        @Id long id;
        int n;
        @ManyToOne @JoinColumn("role_fk") KeepRole role;
        @OneToOne("seat") Lazy!KeepChair chair;
    }

    @Entity
    static class KeepChair {
        @Id long id;
        int n;
        @OneToOne @JoinColumn("seat_fk") KeepSeat seat;
    }

    // for refresh (#191)
    @Entity
    static class KeepBox {
        @Id long id;
        int n;
        @ManyToOne @JoinColumn("role_fk") KeepRole role;
        LazyCollection!KeepItem items;
    }

    @Entity
    static class KeepItem {
        @Id long id;
        int n;
        KeepBox box;
    }

    @Entity
    static class KeepNamed {
        @Id long id;
        int n;
        this(long id) { this.id = id; }
    }

    // The unit test creates their tables so that keys ignore the case.
    @Entity
    static class KeepCity {
        @Id string name;
        int n;
        KeepHouse[] houses;
        @ManyToMany KeepTag[] tags;
        @OneToMany("city") KeepStreet[] streets;
    }

    @Embeddable
    static class KeepStreetId {
        string cityName;
        int streetNo;
        override bool opEquals(Object o) const {
            auto id = cast(KeepStreetId) o;
            return id !is null && cityName == id.cityName && streetNo == id.streetNo;
        }
        override size_t toHash() const @safe nothrow {
            return streetNo;
        }
    }

    @Entity
    static class KeepStreet {
        @EmbeddedId KeepStreetId streetId;
        int n;
        @ManyToOne @JoinColumn("city_name") Lazy!KeepCity city; // a column of the key
    }

    // A key class without toHash: the session doesn't find its objects by the key
    @Embeddable
    static class KeepLineId {
        long billNo;
        int lineNo;
        override bool opEquals(Object o) const {
            auto id = cast(KeepLineId) o;
            return id !is null && billNo == id.billNo && lineNo == id.lineNo;
        }
    }

    @Entity
    static class KeepLine {
        @EmbeddedId KeepLineId lineId;
        int n;
        @ManyToOne @JoinColumn("bill_fk") KeepBill bill;
    }

    @Entity
    static class KeepBill {
        @Id long id;
        int n;
        @OneToMany("bill") KeepLine[] lines;
    }

    @Entity
    static class KeepHouse {
        @Id long id;
        int n;
        @ManyToOne @JoinColumn("city_fk") Lazy!KeepCity city;
    }

    @Entity
    static class KeepTeam {
        @Id long id;
        string name;
        KeepUser[] members;
    }

    @Entity
    static class KeepTag {
        @Id long id;
        string name;
        @ManyToMany KeepUser[] users;
    }
}

unittest {
    // a query that returns an object the session knows keeps its unsaved changes and refreshes the rest (#184)
    import std.algorithm : map;
    import std.array : array, join;
    import std.exception : assertThrown;
    EntityMetaData schema = new SchemaInfoImpl!(KeepUser, KeepRole, KeepTag, KeepTeam, KeepOwner, KeepBadge, KeepPageId, KeepPage, KeepBook,
            StaleTeam, StaleRole, StaleUser, KeepBox, KeepItem, KeepNamed, KeepCity, KeepHouse, KeepLineId, KeepLine, KeepBill, KeepStreetId, KeepStreet,
            KeepSeat, KeepChair);
    DataSource ds = getUnitTestDataSource();
    if (ds is null)
        return; // DB tests disabled
    SessionFactory factory = new SessionFactoryImpl(schema, getUnitTestDialect(), ds);
    scope(exit) factory.close();
    {
        Connection conn = ds.getConnection();
        scope(exit) conn.close();
        factory.getDBMetaData().updateDBSchema(conn, true, true);
    }
    void execute(Session sess, string[] sqls...) {
        sess.doWork((Connection conn) {
            foreach (sql; sqls) {
                Statement stmt = conn.createStatement();
                scope(exit) stmt.close();
                stmt.executeUpdate(sql);
            }
        });
    }
    // "main second roles tags" of a user in the database, 0 for null
    string stored(Session sess, long id = 1) {
        string res;
        sess.doWork((Connection conn) {
            foreach (sql; ["SELECT COALESCE(main_fk, 0) FROM keep_user WHERE id=", "SELECT COALESCE(second_fk, 0) FROM keep_user WHERE id=",
                    "SELECT keep_role_fk FROM keep_role_keep_users WHERE keep_user_fk=", "SELECT keep_tag_fk FROM keep_tag_keep_users WHERE keep_user_fk="]) {
                Statement stmt = conn.createStatement();
                scope(exit) stmt.close();
                ResultSet rs = stmt.executeQuery(sql ~ to!string(id) ~ " ORDER BY 1");
                scope(exit) rs.close();
                res ~= res.length > 0 ? " " : "";
                while (rs.next())
                    res ~= to!string(rs.getLong(1));
            }
        });
        return res;
    }
    // the same for an object
    string state(KeepUser u) {
        string ids(T)(T[] list) {
            return list.map!(o => to!string(o.id)).array.sort.release.join;
        }
        return to!string(u.main is null ? 0 : u.main.id) ~ " " ~ to!string(u.second.get() is null ? 0 : u.second.get().id)
            ~ " " ~ ids(u.roles.get()) ~ " " ~ ids(u.tags);
    }
    void run(void delegate(Session, KeepUser) test, bool loaded = true) {
        Session sess = factory.openSession();
        scope(exit) sess.close();
        foreach (table; ["keep_team_keep_users", "keep_role_keep_users", "keep_tag_keep_users", "keep_user", "keep_role", "keep_tag", "keep_team"])
            execute(sess, "DELETE FROM " ~ table);
        execute(sess, "INSERT INTO keep_role (id, name) VALUES (1, 'r'), (2, 'r'), (3, 'r')",
            "INSERT INTO keep_tag (id, name) VALUES (1, 't'), (2, 't'), (3, 't')",
            "INSERT INTO keep_team (id, name) VALUES (1, 't'), (2, 't')",
            "INSERT INTO keep_user (id, name, main_fk, second_fk, keep_team_fk) VALUES (1, 'old', 1, 1, 1), (2, 'other', 2, 2, 2)",
            "INSERT INTO keep_role_keep_users (keep_role_fk, keep_user_fk) VALUES (1, 1), (2, 2)",
            "INSERT INTO keep_tag_keep_users (keep_tag_fk, keep_user_fk) VALUES (1, 1), (2, 2)");
        auto u = sess.get!KeepUser(1L);
        if (loaded)
            assert(state(u) == "1 1 1 1");
        test(sess, u);
    }
    void query(Session sess, KeepUser u) {
        foreach (hql; ["FROM KeepUser WHERE id=1", "FROM KeepUser AS u LEFT JOIN FETCH u.main AS m WHERE u.id=1",
                "FROM KeepUser AS u LEFT JOIN FETCH u.second AS s WHERE u.id=1"])
            assert(sess.createQuery(hql).uniqueResult!KeepUser() is u);
        assert(sess.createQuery("FROM KeepUser").list!KeepUser().canFind!(x => x is u));
    }
    void change(Session sess, KeepUser u, long id) {
        u.name = "new";
        u.main = sess.get!KeepRole(id);
        u.second = sess.get!KeepRole(id);
        u.roles = [sess.get!KeepRole(id)];
        u.tags = [sess.get!KeepTag(id)];
    }
    void changeStored(Session sess, long id) {
        const key = to!string(id);
        execute(sess, "UPDATE keep_user SET main_fk=" ~ key ~ ", second_fk=" ~ key ~ " WHERE id=1",
            "UPDATE keep_role_keep_users SET keep_role_fk=" ~ key ~ " WHERE keep_user_fk=1",
            "UPDATE keep_tag_keep_users SET keep_tag_fk=" ~ key ~ " WHERE keep_user_fk=1");
    }
    foreach (loaded; [true, false]) {
        run((sess, u) {
            // changes are kept and saved
            change(sess, u, 2);
            query(sess, u);
            assert(state(u) == "2 2 2 2" && u.name == "new");
            sess.update(u);
            assert(stored(sess) == "2 2 2 2");
            // what was saved isn't a change any more
            changeStored(sess, 3);
            query(sess, u);
            assert(state(u) == "3 3 3 3" && u.name == "new");
        }, loaded);
        run((sess, u) {
            // without changes, the relations are read again, as before
            changeStored(sess, 3);
            query(sess, u);
            assert(state(u) == "3 3 3 3");
            // a change back to the stored state isn't one, either
            change(sess, u, 2);
            change(sess, u, 3);
            changeStored(sess, 1);
            query(sess, u);
            assert(state(u) == "1 1 1 1");
        }, loaded);
        run((sess, u) {
            // removed relations stay removed
            u.main = null;
            u.second = cast(KeepRole) null;
            u.roles = (KeepRole[]).init;
            u.tags = null;
            query(sess, u);
            assert(state(u) == "0 0  ");
            sess.update(u);
            assert(stored(sess) == "0 0  ");
            query(sess, u);
            assert(state(u) == "0 0  ");
            execute(sess, "UPDATE keep_user SET main_fk=2, second_fk=2 WHERE id=1");
            query(sess, u);
            assert(state(u) == "2 2  ");
        }, loaded);
    }
    run((sess, u) {
        // each relation for itself: the changed one stays, the others are read again
        u.main = sess.get!KeepRole(2L);
        u.tags ~= sess.get!KeepTag(2L);
        changeStored(sess, 3);
        query(sess, u);
        assert(state(u) == "2 3 3 12");
        sess.update(u);
        assert(stored(sess) == "2 3 3 23");
    });
    run((sess, u) {
        // changed in place
        u.roles.get()[0] = sess.get!KeepRole(2L);
        u.tags[0] = sess.get!KeepTag(2L);
        query(sess, u);
        assert(state(u) == "1 1 2 2");
    });
    run((sess, u) {
        // the unloaded reference and collection of another object; nothing else loads role 3
        execute(sess, "UPDATE keep_user SET second_fk=3 WHERE id=2");
        auto other = sess.get!KeepUser(2L);
        u.second = other.second;
        u.roles = other.roles;
        assert(!u.second.loaded && !u.roles.loaded);
        assert(sess.createQuery("FROM KeepUser WHERE id=1").uniqueResult!KeepUser() is u);
        assert(state(u) == "1 3 2 1");
        assert(sess.createQuery("FROM KeepUser WHERE id=1").uniqueResult!KeepUser() is u);
        sess.update(u);
        assert(stored(sess) == "1 3 2 1" && stored(sess, 2) == "2 3 2 2");
        assert(state(other) == "2 3 2 2");
    }, false);
    run((sess, u) {
        // saved objects: the other sides, saved or loaded before, get the links saved since
        auto r = new KeepRole();
        r.id = 4;
        r.name = "r";
        auto t = new KeepTag();
        t.id = 4;
        t.name = "t";
        sess.save(r);
        sess.save(t);
        assert(r.users.get().length == 0);
        auto added = new KeepUser();
        added.id = 5;
        added.name = "added";
        added.main = r;
        added.second = r;
        added.roles = [r];
        added.tags = [t];
        sess.save(added);
        assert(sess.get!KeepRole(4L) is r && sess.get!KeepTag(4L) is t);
        assert(r.users.get() == [added] && t.users == [added]);
        // the saved object itself
        added.main = u.main;
        added.tags = u.tags.dup;
        assert(sess.get!KeepUser(5L) is added && state(added) == "1 4 4 1");
        sess.update(added);
        assert(stored(sess, 5) == "1 4 4 1");
    });
    run((sess, u) {
        // the referenced row doesn't exist: null, until it does; a change is kept
        execute(sess, "UPDATE keep_user SET main_fk=9 WHERE id=2");
        auto other = sess.get!KeepUser(2L);
        assert(other.main is null);
        execute(sess, "INSERT INTO keep_role (id, name) VALUES (9, 'r')");
        assert(sess.get!KeepUser(2L) is other && other.main.id == 9);
        execute(sess, "UPDATE keep_user SET main_fk=10 WHERE id=2");
        assert(sess.get!KeepUser(2L) is other && other.main is null);
        sess.clear();
        other = sess.get!KeepUser(2L);
        other.main = sess.get!KeepRole(3L);
        assert(sess.get!KeepUser(2L) is other && other.main.id == 3);
        execute(sess, "INSERT INTO keep_role (id, name) VALUES (10, 'r')");
        assert(sess.get!KeepUser(2L) is other && other.main.id == 3);
    });
    run((sess, u) {
        // @OneToMany arrays hold what is stored, also when an object in them has an unsaved change
        auto t1 = sess.get!KeepTeam(1L);
        auto t2 = sess.get!KeepTeam(2L);
        assert(u.team is t1 && t1.members == [u] && t2.members.length == 1);
        u.team = t2;
        t1.members = null;
        auto teams = sess.createQuery("FROM KeepTeam ORDER BY id").list!KeepTeam();
        assert(teams[0] is t1 && t1.members == [u] && t2.members.length == 1 && t2.members[0].id == 2);
        assert(u.team is t2);
        sess.update(u);
        sess.createQuery("FROM KeepTeam ORDER BY id").list!KeepTeam();
        assert(t2.members.length == 2 && t1.members.length == 0);
    });
    run((sess, u) {
        // loading a collection runs a query that returns its owner: it still counts as unchanged afterwards
        execute(sess, "INSERT INTO keep_team_keep_users (keep_team_fk, keep_user_fk) VALUES (1, 1)");
        assert(!u.follows.loaded && u.follows.get() == [u.team]);
        execute(sess, "INSERT INTO keep_team_keep_users (keep_team_fk, keep_user_fk) VALUES (2, 1)");
        sess.update(u); // writes no links
        assert(sess.get!KeepUser(1L) is u && u.follows.get().length == 2);
    });
    run((sess, u) {
        // a @OneToMany array without stored members keeps those that aren't saved yet
        auto team = sess.get!KeepTeam(2L);
        auto old = team.members[0];
        old.team = null;
        sess.update(old);
        auto added = new KeepUser();
        added.id = 5;
        added.name = "added";
        added.team = team;
        u.team = team;
        team.members = [old, u, added];
        assert(sess.get!KeepTeam(2L) is team && team.members == [u, added]);
        sess.update(u);
        assert(sess.get!KeepTeam(2L) is team && team.members == [u]);
        // u now refers to another team, unsaved, and isn't stored in this one any more
        u.team = sess.get!KeepTeam(1L);
        execute(sess, "UPDATE keep_user SET keep_team_fk=NULL WHERE id=1");
        assert(sess.get!KeepTeam(2L) is team && team.members.length == 0);
    });
    run((sess, u) {
        // a query fails after it set relations of objects known before: they get the old ones back
        sess.clear();
        execute(sess, "INSERT INTO keep_tag_keep_users (keep_tag_fk, keep_user_fk) VALUES (3, 2)");
        u = sess.get!KeepUser(1L);
        auto role = u.main;
        auto tag = u.tags[0];
        execute(sess, "UPDATE keep_user SET main_fk=3 WHERE id=1",
            "UPDATE keep_tag_keep_users SET keep_tag_fk=3 WHERE keep_user_fk=1",
            "ALTER TABLE keep_role_keep_users RENAME TO links_away");
        // tag 3 is new, and so is user 2 in it, whose reference to role 2 can't be read
        execute(sess, "ALTER TABLE keep_role RENAME TO role_away");
        assertThrown!Exception(sess.createQuery("FROM KeepUser WHERE id=1").uniqueResult!KeepUser());
        assert(u.main is role && u.tags == [tag]);
        execute(sess, "ALTER TABLE role_away RENAME TO keep_role", "ALTER TABLE keep_tag RENAME TO tag_away");
        // now role 3 is read, then the tags fail
        assertThrown!Exception(sess.createQuery("FROM KeepUser WHERE id=1").uniqueResult!KeepUser());
        assert(u.main is role && u.tags == [tag]);
        assert(u.second.get() is role);
        execute(sess, "ALTER TABLE tag_away RENAME TO keep_tag", "ALTER TABLE links_away RENAME TO keep_role_keep_users");
        // nothing counts as changed
        query(sess, u);
        assert(state(u) == "3 1 1 3");
        assert(u.tags[0].users.length == 2);
    });
    run((sess, u) {
        // another object for a known row gets the relations as they are stored now, and the unsaved changes
        changeStored(sess, 3);
        u.tags = [sess.get!KeepTag(2L)];
        auto copy = new KeepUser();
        sess.load(copy, 1L);
        assert(state(copy) == "3 3 3 2" && state(u) == "3 3 3 2" && copy.tags !is u.tags);
    });
    run((sess, u) {
        // it may have a @OneToOne reference, whose object is read by the same query and may be known, too
        execute(sess, "DELETE FROM keep_badge", "DELETE FROM keep_owner", "INSERT INTO keep_badge (id, color) VALUES (1, 5), (2, 6)",
            "INSERT INTO keep_owner (id, age, badge_fk) VALUES (1, 30, 1)");
        auto owner = sess.get!KeepOwner(1L);
        assert(owner.badge.color == 5 && owner.badge.owner is owner);
        auto copy = new KeepOwner();
        sess.load(copy, 1L);
        assert(copy.id == 1 && copy.age == 30 && copy.badge is owner.badge);
        auto badge = new KeepBadge();
        sess.load(badge, 1L);
        assert(badge.id == 1 && badge.color == 5 && badge.owner is owner);
        // a change of the reference is kept, the other side shows what is stored
        auto badge2 = sess.get!KeepBadge(2L);
        owner.badge = badge2;
        assert(sess.get!KeepOwner(1L) is owner && owner.badge is badge2);
        owner.badge = null;
        assert(sess.get!KeepOwner(1L) is owner && owner.badge is null);
        assert(sess.get!KeepBadge(1L).owner is owner && owner.badge is null);
    });
    run((sess, u) {
        // loading a lazy reference returns its owner with another foreign key than before: that one counts
        execute(sess, "DELETE FROM stale_user", "DELETE FROM stale_role", "DELETE FROM stale_team",
            "INSERT INTO stale_team (id, n) VALUES (1, 0), (2, 0)",
            "INSERT INTO stale_role (id, n, stale_team_fk) VALUES (1, 0, 2), (3, 0, 1)",
            "INSERT INTO stale_user (id, n, stale_team_fk, stale_role_fk) VALUES (1, 0, 1, 1)");
        auto user = sess.get!StaleUser(1L);
        assert(!user.role.loaded);
        execute(sess, "UPDATE stale_user SET stale_team_fk=2, stale_role_fk=3 WHERE id=1");
        assert(user.role.get().id == 3 && user.team.id == 2);
        execute(sess, "UPDATE stale_user SET stale_role_fk=1 WHERE id=1");
        assert(sess.get!StaleUser(1L) is user && user.role.get().id == 1);
        // copied to another object before, it's still the one from before there
        execute(sess, "INSERT INTO stale_team (id, n) VALUES (3, 0)", "UPDATE stale_role SET stale_team_fk=3 WHERE id=3",
            "INSERT INTO stale_user (id, n, stale_team_fk, stale_role_fk) VALUES (2, 0, 1, 3)");
        sess.clear();
        user = sess.get!StaleUser(1L);
        auto other = sess.get!StaleUser(2L);
        assert(!other.role.loaded);
        user.role = other.role;
        execute(sess, "UPDATE stale_user SET stale_team_fk=3, stale_role_fk=1 WHERE id=2");
        assert(user.role.get().id == 3 && other.role.get().id == 1);
        // a copy of an object loads its lazy references, with their arrays
        execute(sess, "DELETE FROM keep_tag_stale_roles", "INSERT INTO keep_tag_stale_roles (stale_role_fk, keep_tag_fk) VALUES (1, 1), (1, 2)",
            "UPDATE stale_user SET stale_team_fk=NULL, stale_role_fk=1 WHERE id=1");
        sess.clear();
        user = sess.get!StaleUser(1L);
        assert(!user.role.loaded);
        auto copy = new StaleUser();
        sess.load(copy, 1L);
        assert(copy.role.get().tags.length == 2);
    });
    run((sess, u) {
        // the unloaded reference of another object, which has changed since: it's the one from before
        auto other = sess.get!KeepUser(2L);
        execute(sess, "UPDATE keep_user SET second_fk=3 WHERE id=2");
        sess.clear();
        u = sess.get!KeepUser(1L);
        other = sess.get!KeepUser(2L);
        assert(!other.second.loaded);
        u.second = other.second;
        other.second = other.main;
        assert(u.second.get().id == 3 && other.second.get().id == 2);
    });
    run((sess, u) {
        // null elements, to be filled in later
        u.tags.length = 2;
        assert(sess.get!KeepUser(1L) is u && u.tags.length == 2 && u.tags[0].id == 1 && u.tags[1] is null);
        u.tags[1] = sess.get!KeepTag(2L);
        sess.update(u);
        assert(stored(sess) == "1 1 1 12");
    });
    run((sess, u) {
        // an object that is used again for a row without members
        auto team = u.team;
        execute(sess, "INSERT INTO keep_team (id, name) VALUES (3, 't')");
        assert(team.members.length == 1);
        sess.clear();
        sess.load(team, 3L);
        assert(team.id == 3 && team.members.length == 0);
    });
    run((sess, u) {
        // members whose reference is a column of their @EmbeddedId
        execute(sess, "DELETE FROM keep_page", "DELETE FROM keep_book", "INSERT INTO keep_book (id, n) VALUES (1, 0)",
            "INSERT INTO keep_page (book_no, page_no, n) VALUES (1, 1, 0), (1, 2, 0)");
        auto book = sess.get!KeepBook(1L);
        assert(book.pages.length == 2);
        execute(sess, "DELETE FROM keep_page");
        auto added = new KeepPage();
        book.pages ~= added;
        assert(sess.get!KeepBook(1L) is book && book.pages == [added]);
        added.pageId = new KeepPageId();
        added.pageId.bookNo = 1;
        added.pageId.pageNo = 3;
        assert(sess.get!KeepBook(1L) is book && book.pages == [added]);
        added.book = book;
        sess.save(added);
        assert(sess.get!KeepBook(1L) is book && book.pages == [added]);
        execute(sess, "DELETE FROM keep_page");
        assert(sess.get!KeepBook(1L) is book && book.pages.length == 0);
    });
    // runs a query that fails because the table is missing
    void failingQuery(Session sess, string hql, string table) {
        execute(sess, "ALTER TABLE " ~ table ~ " RENAME TO table_away");
        assertThrown!Exception(sess.createQuery(hql).listObjects());
        execute(sess, "ALTER TABLE table_away RENAME TO " ~ table);
    }
    foreach (loaded; [true, false]) {
        run((sess, u) {
            // refresh discards the changes, also when what is stored was changed (#191)
            change(sess, u, 2);
            sess.refresh(u);
            assert(state(u) == "1 1 1 1" && u.name == "old");
            change(sess, u, 2);
            changeStored(sess, 3);
            sess.refresh(u);
            assert(state(u) == "3 3 3 3" && u.name == "old");
            assert(sess.get!KeepUser(1L) is u);
            sess.update(u);
            assert(stored(sess) == "3 3 3 3");
            u.main = null;
            u.second = cast(KeepRole) null;
            u.roles = (KeepRole[]).init;
            u.tags = null;
            sess.refresh(u);
            assert(state(u) == "3 3 3 3");
            // changed in place
            u.roles.get()[0] = sess.get!KeepRole(2L);
            u.tags[0] = sess.get!KeepTag(2L);
            sess.refresh(u);
            assert(state(u) == "3 3 3 3");
            // and queries know what it read
            changeStored(sess, 1);
            query(sess, u);
            assert(state(u) == "1 1 1 1");
        }, loaded);
        run((sess, u) {
            // an object the session doesn't know becomes the session's one
            change(sess, u, 2);
            sess.clear();
            sess.refresh(u);
            assert(state(u) == "1 1 1 1" && u.name == "old" && sess.get!KeepUser(1L) is u);
            // with another object for the row: only the simple properties
            auto copy = new KeepUser();
            copy.id = 1;
            u.name = "new";
            sess.refresh(copy);
            assert(copy.name == "old" && u.name == "new" && sess.get!KeepUser(1L) is u && copy.main is null);
            // no such row
            execute(sess, "DELETE FROM keep_user WHERE id=1");
            assertThrown!ObjectNotFoundException(sess.refresh(u));
            assert(u.name == "new" && u.main.id == 1 && u.tags.length == 1);
        }, loaded);
    }
    run((sess, u) {
        // refresh discards the unloaded reference and collection of another object, too
        auto other = sess.get!KeepUser(2L);
        u.second = other.second;
        u.roles = other.roles;
        sess.refresh(u);
        assert(state(u) == "1 1 1 1" && state(other) == "2 2 2 2");
    }, false);
    run((sess, u) {
        // the loaded @OneToMany arrays follow a refreshed member
        auto t1 = sess.get!KeepTeam(1L);
        auto t2 = sess.get!KeepTeam(2L);
        auto other = t2.members[0];
        assert(t1.members == [u] && other.id == 2);
        execute(sess, "UPDATE keep_user SET keep_team_fk=2 WHERE id=1");
        sess.refresh(u);
        assert(u.team is t2 && t1.members.length == 0 && t2.members == [other, u]);
        sess.refresh(u);
        assert(t2.members == [other, u]);
        // an unsaved move is discarded
        u.team = t1;
        t2.members = [other];
        t1.members = [u];
        sess.refresh(u);
        assert(u.team is t2 && t1.members.length == 0 && t2.members == [other, u]);
        execute(sess, "UPDATE keep_user SET keep_team_fk=NULL WHERE id=1");
        sess.refresh(u);
        assert(u.team is null && t2.members == [other]);
        // removed from the object, and moved in the database
        execute(sess, "UPDATE keep_user SET keep_team_fk=1 WHERE id=1");
        sess.refresh(u);
        assert(t1.members == [u]);
        u.team = null;
        execute(sess, "UPDATE keep_user SET keep_team_fk=2 WHERE id=1");
        sess.refresh(u);
        assert(u.team is t2 && t1.members.length == 0 && t2.members == [other, u]);
        execute(sess, "UPDATE keep_user SET keep_team_fk=NULL WHERE id=1");
        sess.refresh(u);
        // the array of the refreshed object itself: without members that aren't saved
        other.team = null;
        auto added = new KeepUser();
        added.team = t1;
        t1.members = [added];
        t2.members = null;
        sess.refresh(t1);
        sess.refresh(t2);
        assert(t1.members.length == 0 && t2.members == [other] && other.team is null);
    });
    run((sess, u) {
        // the array of an object from before clear, for the same row and for another one
        auto old = u.team;
        sess.clear();
        sess.refresh(u);
        assert(u.team !is old && u.team.id == 1 && u.team.members == [u] && old.members == [u]);
        u.team = old;
        sess.clear();
        execute(sess, "UPDATE keep_user SET keep_team_fk=2 WHERE id=1");
        sess.refresh(u);
        assert(u.team.id == 2 && old.members.length == 0);
    });
    run((sess, u) {
        // both sides of a @OneToOne
        execute(sess, "DELETE FROM keep_owner", "DELETE FROM keep_badge",
            "INSERT INTO keep_badge (id, color) VALUES (1, 1), (2, 2)", "INSERT INTO keep_owner (id, age, badge_fk) VALUES (1, 20, 1)");
        auto owner = sess.get!KeepOwner(1L);
        auto b1 = owner.badge;
        auto b2 = sess.get!KeepBadge(2L);
        owner.age = 21;
        owner.badge = b2;
        b1.owner = null;
        sess.refresh(owner);
        sess.refresh(b1);
        assert(owner.age == 20 && owner.badge is b1 && b1.owner is owner && b2.owner is null);
    });
    void failingRefresh(Session sess, Object obj, string table) {
        execute(sess, "ALTER TABLE " ~ table ~ " RENAME TO table_away");
        assertThrown!Exception(sess.refresh(obj));
        execute(sess, "ALTER TABLE table_away RENAME TO " ~ table);
    }
    run((sess, u) {
        // a loaded lazy @OneToMany collection keeps its unsaved member when refresh fails, and loses it otherwise
        execute(sess, "DELETE FROM keep_item", "DELETE FROM keep_box", "INSERT INTO keep_box (id, n, role_fk) VALUES (1, 1, 1)",
            "INSERT INTO keep_item (id, n, keep_box_fk) VALUES (1, 1, 1)");
        auto box = sess.get!KeepBox(1L);
        box.items = box.items.get() ~ new KeepItem();
        execute(sess, "UPDATE keep_box SET role_fk=3");
        failingRefresh(sess, box, "keep_role");
        assert(box.items.loaded && box.items.length == 2 && box.role.id == 1);
        sess.refresh(box);
        assert(box.items.length == 1 && box.role.id == 3);
    });
    run((sess, u) {
        // the lazy side of a @OneToOne without the column stays as it was when refresh fails, too
        execute(sess, "DELETE FROM keep_chair", "DELETE FROM keep_seat", "INSERT INTO keep_seat (id, n, role_fk) VALUES (1, 1, 1)",
            "INSERT INTO keep_chair (id, n, seat_fk) VALUES (1, 1, 1)");
        auto seat = sess.get!KeepSeat(1L);
        assert(!seat.chair.loaded);
        execute(sess, "UPDATE keep_seat SET role_fk=3");
        failingRefresh(sess, seat, "keep_role");
        assert(!seat.chair.loaded);
        auto chair = new KeepChair();
        seat.chair = chair;
        failingRefresh(sess, seat, "keep_role");
        assert(seat.chair.loaded && seat.chair.get() is chair && seat.role.id == 1);
        sess.refresh(seat);
        assert(!seat.chair.loaded && seat.chair.get().id == 1 && seat.chair.get().seat is seat && seat.role.id == 3);
    });
    run((sess, u) {
        // a class without a default constructor
        execute(sess, "DELETE FROM keep_named");
        auto named = new KeepNamed(1);
        named.n = 1;
        sess.save(named);
        named.n = 2;
        sess.refresh(named);
        assert(named.n == 1);
        // two rows with the key, as is possible on ClickHouse
        execute(sess, "DROP TABLE keep_named", "CREATE TABLE keep_named (id INTEGER, n INTEGER)", "INSERT INTO keep_named (id, n) VALUES (1, 3), (1, 3)");
        sess.refresh(named);
        assert(named.n == 3);
    });
    run((sess, u) {
        // keys that ignore the case
        execute(sess, "DROP TABLE keep_house", "DROP TABLE keep_city",
            "CREATE TABLE keep_city (name TEXT COLLATE NOCASE PRIMARY KEY, n INTEGER)",
            "CREATE TABLE keep_house (id INTEGER PRIMARY KEY, n INTEGER, city_fk TEXT COLLATE NOCASE)",
            "INSERT INTO keep_city (name, n) VALUES ('Aa', 1), ('Bb', 2)", "INSERT INTO keep_house (id, n, city_fk) VALUES (1, 1, 'aA')");
        auto aa = sess.get!KeepCity("Aa");
        auto bb = sess.get!KeepCity("Bb");
        auto house = sess.get!KeepHouse(1L);
        foreach (load; [true, false]) {
            assert(!load || house.city.get() is aa);
            sess.refresh(house); // it stays in the array
            assert(aa.houses == [house] && bb.houses.length == 0);
        }
        foreach (load; [true, false]) {
            assert(!load || house.city.get() is aa);
            execute(sess, "UPDATE keep_house SET city_fk='bB'");
            sess.refresh(house);
            assert(aa.houses.length == 0 && bb.houses == [house]);
            execute(sess, "UPDATE keep_house SET city_fk='aA'");
            sess.refresh(house);
            assert(aa.houses == [house] && bb.houses.length == 0);
        }
        // a reference that is part of the key
        execute(sess, "DROP TABLE keep_street", "CREATE TABLE keep_street (city_name TEXT COLLATE NOCASE, street_no INTEGER, n INTEGER)",
            "INSERT INTO keep_street (city_name, street_no, n) VALUES ('aA', 1, 1)");
        sess.clear();
        aa = sess.get!KeepCity("Aa");
        assert(aa.streets.length == 1);
        auto street = aa.streets[0];
        assert(street.city.get() is aa);
        sess.refresh(street);
        assert(aa.streets == [street]);
        // reading it first: its city has an array that leads back to it, and the references of the others in the array
        // stay lazy, without a query for each (#199)
        execute(sess, "INSERT INTO keep_street (city_name, street_no, n) VALUES ('AA', 2, 1), ('aa', 3, 1)");
        sess.clear();
        street = sess.createQuery("FROM KeepStreet WHERE streetId.streetNo=1").uniqueResult!KeepStreet();
        assert(!street.city.loaded);
        aa = street.city.get();
        assert(aa.name == "Aa" && aa.streets.length == 3);
        foreach (other; aa.streets) {
            assert(other is street || !other.city.loaded);
            assert(other.city.get() is aa);
        }
        assert(sess.createQuery("FROM KeepStreet").list!KeepStreet().length == 3 && street.city.get() is aa && aa.streets.length == 3);
        execute(sess, "DELETE FROM keep_street WHERE street_no > 1");
        sess.clear();
        aa = sess.get!KeepCity("Aa");
        house = aa.houses[0];
        // another object for a row that the session knows by another spelling: only the stored simple properties
        aa.n = 99;
        auto copy = new KeepCity();
        copy.name = "aa";
        sess.refresh(copy);
        assert(copy.n == 1 && copy.houses.length == 0 && aa.n == 99 && sess.get!KeepCity("Aa") is aa);
        assert(sess.get!KeepCity("aa") is aa);
        // references that are spelled like the key of the copy still are to the session's object
        execute(sess, "UPDATE keep_house SET city_fk='aa'");
        sess.refresh(copy);
        assert(house.city.get() is aa);
        // a failure leaves the object as it was, and with it its links, whatever the spelling
        execute(sess, "INSERT INTO keep_city_keep_tags (keep_city_fk, keep_tag_fk) VALUES ('Aa', 1)");
        sess.clear();
        copy.name = "aa";
        copy.n = 5;
        copy.tags = [sess.get!KeepTag(1L)];
        failingRefresh(sess, copy, "keep_tag");
        assert(copy.name == "aa" && copy.n == 5 && copy.tags.length == 1);
        copy.name = "Aa";
        sess.update(copy);
        sess.clear();
        assert(sess.get!KeepCity("Aa").tags.length == 1);
        // without one, it's the session's object with the stored spelling
        sess.clear();
        copy.name = "aa";
        sess.refresh(copy);
        assert(copy.name == "Aa" && copy.houses.length == 1 && sess.get!KeepCity("Aa") is copy);
        assert((cast(SessionImpl) sess).peekFromCache("KeepCity", Variant("aa")) is null);
    });
    run((sess, u) {
        // two different rows with the key: everything comes from the same one
        execute(sess, "DROP TABLE keep_box", "CREATE TABLE keep_box (id INTEGER, n INTEGER, role_fk INTEGER)", "INSERT INTO keep_box (id, n, role_fk) VALUES (1, 1, 1)");
        auto roles = [sess.get!KeepRole(1L), sess.get!KeepRole(2L)];
        auto box = sess.get!KeepBox(1L);
        execute(sess, "INSERT INTO keep_box (id, n, role_fk) VALUES (1, 2, 2)");
        sess.refresh(box);
        assert(box.n == box.role.id && roles[box.n - 1] is box.role);
    });
    run((sess, u) {
        // the same when the query for a relation, here the members of the new team, returns the rows again
        execute(sess, "ALTER TABLE keep_user RENAME TO keep_user_old", "CREATE TABLE keep_user AS SELECT * FROM keep_user_old",
            "UPDATE keep_user SET keep_team_fk=2 WHERE id=1",
            "INSERT INTO keep_user (id, name, main_fk, second_fk, keep_team_fk) VALUES (1, 'two', 2, 2, 2)");
        scope(exit) execute(sess, "DROP TABLE keep_user", "ALTER TABLE keep_user_old RENAME TO keep_user");
        auto role2 = sess.get!KeepRole(2L);
        sess.refresh(u);
        const long role = u.name == "two" ? 2 : 1;
        assert(u.main.id == role && u.second.get().id == role && u.team.id == 2 && role2.id == 2);
    }, false);
    run((sess, u) {
        // the array holds another object for the row of the refreshed one, which the session doesn't find by its key
        execute(sess, "INSERT INTO keep_bill (id, n) VALUES (1, 1)", "INSERT INTO keep_line (bill_no, line_no, n, bill_fk) VALUES (1, 1, 1, 1)");
        auto bill = sess.get!KeepBill(1L);
        assert(bill.lines.length == 1);
        auto line = new KeepLine();
        line.lineId = new KeepLineId();
        line.lineId.billNo = 1;
        line.lineId.lineNo = 1;
        sess.refresh(line);
        assert(line.n == 1 && line.bill is bill && bill.lines.length == 1);
        // a failure leaves it as it was, too
        sess.clear();
        execute(sess, "UPDATE keep_line SET n=2");
        failingRefresh(sess, line, "keep_bill");
        assert(line.n == 1 && line.bill is bill);
    });
    foreach (table; ["keep_role", "keep_tag"]) {
        run((sess, u) {
            // an object that the session doesn't know stays as it was, too, and unknown
            change(sess, u, 2);
            auto tags = u.tags;
            sess.clear();
            failingRefresh(sess, u, table);
            assert(u.name == "new" && u.main.id == 2 && u.second.get().id == 2 && u.tags is tags && u.roles.get()[0].id == 2);
            assert(sess.get!KeepUser(1L) !is u);
        });
    }
    foreach (table; ["keep_role", "keep_tag", "keep_tag_keep_users", "keep_team"]) {
        run((sess, u) {
            // a refresh that fails leaves the object as it was, with its unsaved changes
            change(sess, u, 2);
            auto team = u.team;
            execute(sess, "INSERT INTO keep_role (id, name) VALUES (4, 'r')", "INSERT INTO keep_tag (id, name) VALUES (4, 't')",
                "INSERT INTO keep_team (id, name) VALUES (4, 't')", "UPDATE keep_user SET keep_team_fk=4 WHERE id=1");
            changeStored(sess, 4);
            failingRefresh(sess, u, table);
            assert(u.name == "new" && state(u) == "2 2 2 2" && u.team is team && team.members == [u]);
            assert(sess.get!KeepUser(1L) is u && u.name == "new" && state(u) == "2 2 2 2");
            sess.update(u);
            assert(stored(sess) == "2 2 24 24"); // links added elsewhere stay
        });
    }
    run((sess, u) {
        // the array of tags is set, then role 2 of user 2, who has the new tag, can't be loaded; u.second isn't loaded
        // and gets a role that the session knows
        execute(sess, "INSERT INTO keep_tag_keep_users (keep_tag_fk, keep_user_fk) VALUES (3, 2)");
        execute(sess, "UPDATE keep_user SET second_fk=2 WHERE id=1");
        sess.clear();
        u = sess.get!KeepUser(1L);
        auto tags = u.tags;
        auto role3 = sess.get!KeepRole(3L);
        assert(tags.length == 1 && !u.second.loaded);
        execute(sess, "UPDATE keep_tag_keep_users SET keep_tag_fk=3 WHERE keep_user_fk=1");
        execute(sess, "UPDATE keep_user SET second_fk=3 WHERE id=1");
        failingQuery(sess, "FROM KeepUser WHERE id=1", "keep_role");
        assert(u.tags is tags && !u.second.loaded);
        assert(u.second.get().id == 2);
        assert(sess.get!KeepUser(1L) is u && state(u) == "1 3 1 3" && u.second.get() is role3);
    }, false);
    run((sess, u) {
        // the members of a team are set, then the tag of the new one can't be loaded
        auto team = u.team;
        auto members = team.members;
        assert(members == [u]);
        execute(sess, "INSERT INTO keep_user (id, name, keep_team_fk) VALUES (3, 'new', 1)",
            "INSERT INTO keep_tag_keep_users (keep_tag_fk, keep_user_fk) VALUES (3, 3)");
        failingQuery(sess, "FROM KeepTeam WHERE id=1", "keep_tag");
        assert(team.members is members);
        assert(sess.get!KeepTeam(1L) is team && team.members.length == 2);
    });
    run((sess, u) {
        // an object changed right after it was saved
        auto added = new KeepUser();
        added.id = 5;
        added.name = "added";
        added.main = added.second = u.main;
        sess.save(added);
        added.main = null;
        added.second = cast(KeepRole) null;
        assert(sess.get!KeepUser(5L) is added && state(added) == "0 0  ");
    });
    run((sess, u) {
        // unchanged arrays stay the same, and the unloaded collection of another object isn't loaded
        auto tags = u.tags;
        u.roles = sess.get!KeepUser(2L).roles;
        query(sess, u);
        assert(u.tags is tags && !u.roles.loaded && state(u) == "1 1 2 1");
        // with another key, the collections aren't replaced by those of that row
        u.id = 7;
        assert(sess.createQuery("FROM KeepUser WHERE id=1").uniqueResult!KeepUser() is u);
        assert(state(u) == "1 1 2 1");
        // an object that is used again for another row: its changes are gone
        u.main = sess.get!KeepRole(3L);
        sess.clear();
        auto n = sess.get!KeepUser(1L);
        n.main = sess.get!KeepRole(3L);
        n.tags = [sess.get!KeepTag(3L)];
        execute(sess, "INSERT INTO keep_user (id, name, main_fk) VALUES (8, 'x', 1)");
        sess.load(n, 8L);
        assert(n.id == 8 && state(n) == "1 0  ");
    });
    run((sess, u) {
        // a failed update or save leaves a change that queries keep
        u.tags = [sess.get!KeepTag(2L)];
        execute(sess, "CREATE TRIGGER no_tags BEFORE INSERT ON keep_tag_keep_users BEGIN SELECT RAISE(ABORT, 'no'); END");
        assertThrown!Exception(sess.update(u));
        auto added = new KeepUser();
        added.id = 6;
        added.name = "added";
        added.roles = [u.main];
        added.tags = [sess.get!KeepTag(3L)];
        assertThrown!Exception(sess.save(added));
        execute(sess, "DROP TRIGGER no_tags");
        query(sess, u);
        assert(state(u) == "1 1 1 2");
        assert(sess.get!KeepUser(6L) is added && added.tags.length == 1);
        sess.update(u);
        sess.update(added);
        assert(stored(sess) == "1 1 1 2" && stored(sess, 6) == "0 0 1 3");
    });
}

unittest {
    // join-table statements bind the keys as parameters; HQL key literals write dates in ISO form (#122)
    import hibernated.dialects.mysqldialect : MySQLDialect;
    auto jt = new JoinTableInfo("role_users", "role_fk", "user_fk");
    Dialect d = new MySQLDialect();
    assert(jt.getOtherKeySelectSQL(d) == "SELECT user_fk FROM role_users WHERE role_fk=?");
    assert(jt.getInsertSQL(d, 2) == "INSERT INTO role_users(role_fk, user_fk) VALUES (?, ?), (?, ?)");
    assert(jt.getDeleteSQL(d, 3) == "DELETE FROM role_users WHERE role_fk=? AND user_fk IN (?, ?, ?)");
    assert(jt.getDeleteAllSQL(d) == "DELETE FROM role_users WHERE role_fk=?");

    assert(keyText(Variant(Date(2019, 9, 15))) == "2019-09-15");
    assert(keyText(Variant(DateTime(2019, 9, 15, 1, 2, 3))) == "2019-09-15 01:02:03");
    assert(keyText(Variant(TimeOfDay(1, 2, 3))) == "01:02:03");
    assert(keyText(Variant(cast(const) Date(2019, 9, 15))) == "2019-09-15");
    assert(keyText(Variant(cast(immutable) DateTime(2019, 9, 15, 1, 2, 3))) == "2019-09-15 01:02:03");
    assert(keyText(Variant(cast(const) TimeOfDay(1, 2, 3))) == "01:02:03");
    // ClickHouse reads a DateTime key back as a SysTime in the column timezone
    immutable plusOne = new immutable SimpleTimeZone(dur!"hours"(1));
    assert(keyText(Variant(SysTime(DateTime(2019, 9, 15, 1, 2, 3), plusOne))) == "2019-09-15 01:02:03");
    assert(keyText(Variant(5)) == keyText(Variant(5L)));
    // SQLite reads a date key back as text: updateRelations must see the same key
    assert(keyText(Variant(Date(2019, 9, 15))) == keyText(Variant("2019-09-15")));

    assert(createKeySQL(Variant(42L)) == "42");
    assert(createKeySQL(Variant("O'Brien")) == "'O''Brien'");
    assert(createKeySQL(Variant("C:\\dir\\")) == "'C:\\dir\\'"); // HQL: the dialect quotes the value again
    assert(createKeySQL(Variant(Date(2019, 9, 15))) == "'2019-09-15'");
    assert(createKeySQL(Variant(DateTime(2019, 9, 15, 1, 2, 3))) == "'2019-09-15 01:02:03'");
}

unittest {
    // transactions after errors (#135): rollback() ends the transaction also when it fails, and clears the
    // session cache; Session.close() rolls an active transaction back
    import std.exception : assertThrown, collectException;
    import ddbc.common : createConnection;
    EntityMetaData schema = new SchemaInfoImpl!(TxStateTest);
    DataSource ds = getUnitTestDataSource();
    if (ds is null)
        return; // DB tests disabled
    SessionFactory factory = new SessionFactoryImpl(schema, getUnitTestDialect(), ds);
    scope(exit) factory.close();
    {
        Connection conn = ds.getConnection();
        scope(exit) conn.close();
        factory.getDBMetaData().updateDBSchema(conn, true, true);
    }
    {
        Session sess = factory.openSession();
        scope(exit) sess.close();
        auto e = new TxStateTest();
        e.id = 3;
        e.name = "committed";
        auto t = sess.beginTransaction();
        sess.save(e);
        t.commit();

        // a change rolled back: the cached object must not keep it
        t = sess.beginTransaction();
        e.name = "rolled back";
        sess.update(e);
        t.rollback();
        auto loaded = sess.get!TxStateTest(3);
        assert(loaded !is null && loaded.name == "committed", "the session cache kept the rolled-back change");

        // a rollback that fails (here: a closed connection) still ends the transaction
        auto impl = cast(SessionImpl) sess;
        auto good = impl.conn;
        auto dead = createConnection("sqlite::memory:");
        dead.close();
        t = sess.beginTransaction();
        impl.conn = dead;
        assert(collectException(t.rollback()) !is null);
        impl.conn = good;
        assert(!t.isActive(), "a failed rollback left the transaction active");
        good.rollback(); // the real connection's transaction (begin turned auto-commit off on it)
        good.setAutoCommit(true);
        t = sess.beginTransaction(); // begin works again
        t.rollback();
    }
    {
        Session sess = factory.openSession();
        auto t = sess.beginTransaction();
        auto e = new TxStateTest();
        e.id = 4;
        e.name = "never committed";
        sess.save(e);
        sess.close(); // with the transaction active
        assert(!t.isActive(), "closing the session left its transaction active");
    }
    {
        Session sess = factory.openSession();
        scope(exit) sess.close();
        assert(sess.get!TxStateTest(4) is null, "closing the session committed its transaction");
    }
}

unittest {
    // a bare @Embedded maps like a deduced one: columns without a prefix (#158)
    EntityMetaData schema = new SchemaInfoImpl!(EMName, BareEmbeddedTest);
    assert(schema["BareEmbeddedTest"]["userName"].embedded);
    assert(schema["BareEmbeddedTest"]["userName"].columnName == "");
    assert(schema["BareEmbeddedTest"]["aliasName"].columnName == "alias");
    DataSource ds = getUnitTestDataSource();
    if (ds is null)
        return; // DB tests disabled
    SessionFactory factory = new SessionFactoryImpl(schema, getUnitTestDialect(), ds);
    scope(exit) factory.close();
    {
        Connection conn = ds.getConnection();
        scope(exit) conn.close();
        factory.getDBMetaData().updateDBSchema(conn, true, true);
        Statement stmt = conn.createStatement();
        scope(exit) stmt.close();
        stmt.executeUpdate("INSERT INTO bare_embedded_test (id, first_name, last_name, alias_first_name, alias_last_name) "
                ~ "VALUES (2, 'Ann', 'Lee', 'Al', 'Bee')");
    }
    Session sess = factory.openSession();
    scope(exit) sess.close();
    auto u = new BareEmbeddedTest();
    u.id = 1;
    u.userName = new EMName();
    u.userName.firstName = "John";
    u.userName.lastName = "Smith";
    u.aliasName = new EMName();
    u.aliasName.firstName = "Jack";
    u.aliasName.lastName = "Black";
    sess.save(u);
    sess.clear();
    auto loaded = sess.get!BareEmbeddedTest(1);
    assert(loaded.userName.firstName == "John" && loaded.userName.lastName == "Smith");
    assert(loaded.aliasName.firstName == "Jack" && loaded.aliasName.lastName == "Black");
    loaded = sess.get!BareEmbeddedTest(2);
    assert(loaded.userName.firstName == "Ann" && loaded.aliasName.lastName == "Bee");
}

version (unittest) {
    // collections whose links the session remembers (update writes only what changed)
    @Entity
    static class LinkUser {
        @Id long id;
        string name;
        @ManyToMany LazyCollection!LinkRole roles;
    }

    @Entity
    static class LinkRole {
        @Id long id;
        string name;
        @ManyToMany LazyCollection!LinkUser users;
    }
}

unittest {
    // update writes the links that changed since the session read or wrote the collection, and leaves others alone
    import std.algorithm : map;
    import std.array : array;
    import std.exception : assertThrown;
    EntityMetaData schema = new SchemaInfoImpl!(LinkUser, LinkRole);
    DataSource ds = getUnitTestDataSource();
    if (ds is null)
        return; // DB tests disabled
    SessionFactory factory = new SessionFactoryImpl(schema, getUnitTestDialect(), ds);
    scope(exit) factory.close();
    {
        Connection conn = ds.getConnection();
        scope(exit) conn.close();
        factory.getDBMetaData().updateDBSchema(conn, true, true);
    }
    T create(T)(long id) {
        T res = new T();
        res.id = id;
        res.name = "x";
        return res;
    }
    // Every statement runs on the session's connection: the pool may have one only.
    void execute(Session sess, string sql) {
        sess.doWork((Connection conn) {
            Statement stmt = conn.createStatement();
            scope(exit) stmt.close();
            stmt.executeUpdate(sql);
        });
    }
    long[] stored(Session sess, long user = 1) {
        long[] res;
        sess.doWork((Connection conn) {
            Statement stmt = conn.createStatement();
            scope(exit) stmt.close();
            ResultSet rs = stmt.executeQuery("SELECT link_role_fk FROM link_role_link_users WHERE link_user_fk="
                    ~ to!string(user) ~ " ORDER BY link_role_fk");
            scope(exit) rs.close();
            while (rs.next())
                res ~= rs.getLong(1);
        });
        return res;
    }
    // what another session or program does meanwhile
    void link(Session sess, long role) {
        execute(sess, "INSERT INTO link_role_link_users (link_role_fk, link_user_fk) VALUES (" ~ to!string(role) ~ ", 1)");
    }
    void unlink(Session sess, long role) {
        execute(sess, "DELETE FROM link_role_link_users WHERE link_user_fk=1 AND link_role_fk=" ~ to!string(role));
    }
    void run(void delegate(Session, LinkUser, LinkRole[]) test) {
        Session sess = factory.openSession();
        scope(exit) sess.close();
        execute(sess, "DELETE FROM link_role_link_users");
        link(sess, 1);
        LinkRole[] roles = sess.createQuery("FROM LinkRole ORDER BY id").list!LinkRole();
        test(sess, sess.get!LinkUser(1L), roles);
    }
    {
        Session sess = factory.openSession();
        scope(exit) sess.close();
        LinkRole[] roles;
        foreach (long id; 1 .. 5) {
            roles ~= create!LinkRole(id);
            sess.save(roles[$ - 1]);
        }
        auto u = create!LinkUser(1);
        u.roles = [roles[0], roles[1]];
        sess.save(u);
        assert(stored(sess) == [1, 2]);
        // saved in this session: a link added since stays, a removed one is deleted
        link(sess, 3);
        u.roles = [roles[0]];
        sess.update(u);
        assert(stored(sess) == [1, 3]);
        // the role was saved without users: updating it keeps the link
        sess.update(roles[0]);
        assert(stored(sess) == [1, 3]);
    }
    run((sess, u, roles) {
        // the other side of the relation adds a link; the user's collection, loaded before, doesn't have it
        assert(u.roles.get().map!(r => r.id).array == [1]);
        roles[1].users.get() ~= u;
        sess.update(roles[1]);
        assert(stored(sess) == [1, 2]);
        sess.update(u);
        assert(stored(sess) == [1, 2]);
        // both sides get the same link
        u.roles.get() ~= roles[2];
        roles[2].users.get() ~= u;
        sess.update(u);
        sess.update(roles[2]);
        assert(stored(sess) == [1, 2, 3]);
        // a link that was there already when it was added can be removed
        link(sess, 4);
        u.roles.get() ~= roles[3];
        sess.update(u);
        u.roles = u.roles.get()[0 .. $ - 1];
        sess.update(u);
        assert(stored(sess) == [1, 2, 3]);
        // both sides lose it
        u.roles = [roles[0]];
        roles[2].users = (LinkUser[]).init;
        sess.update(roles[2]);
        sess.update(u);
        assert(stored(sess) == [1, 2]);
    });
    run((sess, u, roles) {
        // a link that another program deleted isn't written again; changes are written once
        assert(u.roles.get().length == 1);
        unlink(sess, 1);
        u.roles.get() ~= roles[3];
        sess.update(u);
        assert(stored(sess) == [4]);
        unlink(sess, 4);
        sess.update(u);
        assert(stored(sess) == []);
    });
    run((sess, u, roles) {
        // a collection that isn't loaded is left alone and not loaded
        sess.update(u);
        assert(!u.roles.loaded);
        assert(stored(sess) == [1]);
        // assigned without loading: it replaces all links
        link(sess, 2);
        u.roles = [roles[1], roles[2]];
        sess.update(u);
        assert(stored(sess) == [2, 3]);
        // from then on only changes are written
        link(sess, 4);
        sess.update(u);
        assert(stored(sess) == [2, 3, 4]);
        unlink(sess, 4);
        // a query sets the collection to be loaded again, with the links stored then
        assert(sess.createQuery("FROM LinkUser").uniqueResult!LinkUser() is u);
        link(sess, 4);
        assert(u.roles.get().length == 3);
        u.roles = [roles[3]];
        sess.update(u);
        assert(stored(sess) == [4]);
        // not loaded again after the query: what was known before doesn't count
        sess.createQuery("FROM LinkUser").uniqueResult!LinkUser();
        link(sess, 1);
        u.roles = [roles[1]];
        sess.update(u);
        assert(stored(sess) == [2]);
    });
    run((sess, u, roles) {
        // an object that this session didn't read or save: the links become those of the collection
        auto copy = create!LinkUser(1);
        link(sess, 3);
        copy.roles = [roles[1]];
        sess.update(copy);
        assert(stored(sess) == [2]);
        link(sess, 3);
        sess.update(copy);
        assert(stored(sess) == [2]);
    });
    run((sess, u, roles) {
        // read into an object of the caller's while the session has another one
        foreach (loaded; [false, true]) {
            if (loaded)
                assert(u.roles.get().length == 1);
            auto copy = new LinkUser();
            sess.load(copy, 1L);
            assert(copy !is u && copy.roles.get().length == 1);
            link(sess, 2);
            copy.roles.get() ~= roles[2];
            sess.update(copy);
            assert(stored(sess) == [1, 2, 3]);
            unlink(sess, 2);
            unlink(sess, 3);
        }
    });
    run((sess, u, roles) {
        // the links written in a transaction that is rolled back are written again
        if (!getUnitTestDialect().supportsTransactions())
            return;
        assert(u.roles.get().length == 1);
        Transaction tx = sess.beginTransaction();
        u.roles.get() ~= roles[1];
        sess.update(u);
        tx.rollback();
        assert(stored(sess) == [1]);
        sess.update(u);
        assert(stored(sess) == [1, 2]);
    });
    run((sess, u, roles) {
        // removed and saved again
        assert(u.roles.get().length == 1);
        sess.remove(u);
        assert(stored(sess) == []);
        sess.save(u);
        assert(stored(sess) == [1]);
    });
    run((sess, u, roles) {
        // a failed update writes the rest when it's repeated
        assert(u.roles.get().length == 1);
        u.roles = [roles[1]];
        execute(sess, "CREATE TRIGGER no_links BEFORE INSERT ON link_role_link_users BEGIN SELECT RAISE(ABORT, 'no'); END");
        assertThrown!Exception(sess.update(u));
        assert(stored(sess) == []); // the removed link is deleted first
        execute(sess, "DROP TRIGGER no_links");
        sess.update(u);
        assert(stored(sess) == [2]);
    });
    // Inserting a link to `role` fails until `undo` is called.
    void failInsert(Session sess, long role) {
        execute(sess, "CREATE TRIGGER no_links BEFORE INSERT ON link_role_link_users WHEN NEW.link_role_fk=" ~ to!string(role)
                ~ " BEGIN SELECT RAISE(ABORT, 'no'); END");
    }
    void undo(Session sess) {
        execute(sess, "DROP TRIGGER no_links");
    }
    run((sess, u, roles) {
        // the collection as it was before a failed update: the link that it deleted is written again
        u.roles.get();
        u.roles = [roles[1]];
        failInsert(sess, 2);
        assertThrown!Exception(sess.update(u));
        undo(sess);
        u.roles = [roles[0]];
        sess.update(u);
        assert(stored(sess) == [1]);
    });
    {
        // more links than one statement writes: the ones written before a failure can be removed
        Session sess = factory.openSession();
        scope(exit) sess.close();
        LinkRole[] many;
        foreach (long id; 1000 .. 1500) {
            many ~= create!LinkRole(id);
            sess.save(many[$ - 1]);
        }
        auto u = create!LinkUser(9);
        sess.save(u);
        u.roles = many;
        execute(sess, "CREATE TRIGGER no_links BEFORE INSERT ON link_role_link_users WHEN (SELECT COUNT(*) FROM link_role_link_users WHERE link_user_fk=9) >= 450 BEGIN SELECT RAISE(ABORT, 'no'); END");
        assertThrown!Exception(sess.update(u));
        undo(sess);
        assert(stored(sess, 9).length == 450);
        u.roles = (LinkRole[]).init;
        sess.update(u);
        assert(stored(sess, 9) == []);
        sess.remove(u);
        foreach (r; many)
            sess.remove(r);
    }
    // another user with role 3
    LinkUser otherUser(Session sess, long id) {
        sess.save(create!LinkUser(id));
        execute(sess, "INSERT INTO link_role_link_users (link_role_fk, link_user_fk) VALUES (3, " ~ to!string(id) ~ ")");
        sess.clear();
        return sess.get!LinkUser(id);
    }
    run((sess, u, roles) {
        // the unloaded collection of another object: it's loaded and replaces the links
        auto b = otherUser(sess, 2);
        auto a = sess.get!LinkUser(1L);
        a.roles = b.roles;
        assert(!a.roles.loaded && !b.roles.loaded);
        sess.update(a);
        assert(stored(sess) == [3]);
        assert(!b.roles.loaded);
        sess.update(b);
        assert(stored(sess, 2) == [3]);
        sess.remove(b);
    });
    foreach (loaded; [true, false]) {
        run((sess, u, roles) {
            // with the key of another row: that row gets the links, loaded or not
            auto b = otherUser(sess, 2);
            auto a = sess.get!LinkUser(1L);
            if (loaded)
                a.roles.get();
            a.id = 2;
            sess.update(a);
            assert(stored(sess, 2) == [1]);
            assert(stored(sess) == [1]);
            sess.remove(b);
        });
        run((sess, u, roles) {
            // saved as a new row, which fails after the collection was loaded: update writes the links
            if (loaded)
                u.roles.get();
            u.id = 5;
            failInsert(sess, 1);
            assertThrown!Exception(sess.save(u));
            undo(sess);
            assert(stored(sess, 5) == []);
            sess.update(u);
            assert(stored(sess, 5) == [1]);
            sess.remove(u);
        });
    }
    run((sess, u, roles) {
        // saved again after the row was deleted elsewhere, which fails: update writes the links
        u.roles.get();
        execute(sess, "DELETE FROM link_user WHERE id=1");
        unlink(sess, 1);
        failInsert(sess, 1);
        assertThrown!Exception(sess.save(u));
        undo(sess);
        sess.update(u);
        assert(stored(sess) == [1]);
    });
    run((sess, u, roles) {
        // two objects for one row: each has its own known links
        u.roles.get();
        auto copy = new LinkUser();
        sess.load(copy, 1L);
        copy.roles = (LinkRole[]).init;
        u.roles.get(); // loaded again: the query for the copy reset it
        sess.update(copy);
        sess.update(u);
        assert(stored(sess) == []);
    });
    run((sess, u, roles) {
        // a copy of the unloaded collection, loaded after the original: the original keeps its own known links
        auto a = otherUser(sess, 2);
        auto b = sess.get!LinkUser(1L);
        a.roles = b.roles;
        assert(b.roles.get().length == 1);
        link(sess, 2);
        assert(a.roles.get().length == 2);
        sess.update(b);
        assert(stored(sess) == [1, 2]);
        sess.update(a);
        assert(stored(sess, 2) == [1, 2]);
        sess.remove(a);
    });
}

// In a struct, as another test makes a schema of all entities in this module.
version (unittest) struct WrongNames {
    // Both sides name the same columns in the same order
    @Entity static class WrongCourse {
        @Id long id;
        @ManyToMany("wrong_enrolment", "course_id", "student_id") WrongStudent[] students;
    }

    @Entity static class WrongStudent {
        @Id long id;
        @ManyToMany("wrong_enrolment", "course_id", "student_id") WrongCourse[] courses;
    }

    // Relations of a class to itself: the columns have the same name, or two relations the same table (#183)
    @Entity static class WrongPeer {
        @Id long id;
        @ManyToMany("peers", "peer_fk", "Peer_FK") WrongPeer[] peers;
    }

    @Entity static class WrongNode {
        @Id long id;
        @ManyToMany WrongNode[] next;
        @ManyToMany WrongNode[] linked;
    }

    // The other direction doesn't swap the columns
    @Entity static class WrongTrader {
        @Id long id;
        @ManyToMany("trade", "customer_fk", "supplier_fk") WrongTrader[] suppliers;
        @ManyToMany("trade", "customer_fk", "supplier_fk") WrongTrader[] customers;
    }

    // Only the first column has a name: the second one keeps the generated name of the class
    @Entity static class PartPeer {
        @Id long id;
        @ManyToMany("part_peers", "owner_fk") PartPeer[] peers;
    }

    // The two directions spell a column differently, which is the same one for the database
    @Entity static class SpelledTrader {
        @Id long id;
        @ManyToMany("trade", "Customer_fk", "supplier_fk") SpelledTrader[] suppliers;
        @ManyToMany("trade", "supplier_fk", "customer_fk") SpelledTrader[] customers;
    }

    // @OneToMany names a reference to another class, or a property that is no reference
    @Entity static class WrongStadium {
        @Id long id;
    }

    @Entity static class WrongClub {
        @Id long id;
        @OneToMany("home") WrongMatch[] matches;
    }

    @Entity static class WrongLeague {
        @Id long id;
        @OneToMany("number") WrongMatch[] matches;
    }

    @Entity static class WrongMatch {
        @Id long id;
        int number;
        WrongStadium home;
    }

    // Two references with the same column: by default, by name, and with one of the @EmbeddedId (allowed)
    @Entity static class WrongTransfer {
        @Id long id;
        @ManyToOne WrongStadium from;
        @ManyToOne WrongStadium to;
    }

    @Entity static class WrongLoan {
        @Id long id;
        @ManyToOne @JoinColumn("place") WrongStadium from;
        @OneToOne @JoinColumn("place") Lazy!WrongStadium to;
    }

    // different columns on ClickHouse
    @Entity static class CasedLoan {
        @Id long id;
        @ManyToOne @JoinColumn("place") WrongStadium from;
        @ManyToOne @JoinColumn("Place") WrongStadium to;
    }

    @Entity static class NamedTransfer {
        @Id long id;
        @ManyToOne WrongStadium from;
        @ManyToOne @JoinColumn WrongStadium to;
    }

    @Embeddable static class SeatId {
        @Column("stadium_no") long stadiumNo;
        long number;
    }

    @Entity static class Seat {
        @EmbeddedId SeatId id;
        @ManyToOne @JoinColumn("stadium_no") WrongStadium stadium;
        @ManyToOne @JoinColumn("stadium_no") Lazy!WrongStadium lazyStadium;
    }

    // The lazy reference is a private field behind a property
    @Entity static class PartOwner {
        @Id long id;
        HiddenPart[] hidden;
    }

    @Entity static class HiddenPart {
        @Id long id;
        private Lazy!PartOwner _owner;
        @ManyToOne @JoinColumn("owner_fk") @property PartOwner owner() { return _owner; }
        @property void owner(PartOwner value) { _owner = value; }
    }

}

unittest {
    // relations whose names don't fit are refused (#194, #195)
    import std.algorithm : canFind;
    import std.exception : collectException;
    auto e = collectException!MappingException(new SchemaInfoImpl!(WrongNames.WrongCourse, WrongNames.WrongStudent));
    assert(e !is null && e.msg.canFind("wrong_enrolment"));
    e = collectException!MappingException(new SchemaInfoImpl!(WrongNames.WrongPeer));
    assert(e !is null && e.msg.canFind("peer_fk"));
    e = collectException!MappingException(new SchemaInfoImpl!(WrongNames.WrongNode));
    assert(e !is null && e.msg.canFind("wrong_node_wrong_nodes") && e.msg.canFind("WrongNode.linked"));
    e = collectException!MappingException(new SchemaInfoImpl!(WrongNames.WrongTrader));
    assert(e !is null && e.msg.canFind("WrongTrader.customers") && e.msg.canFind("swap the columns"));
    new SchemaInfoImpl!(WrongNames.SpelledTrader);
    EntityMetaData peers = new SchemaInfoImpl!(WrongNames.PartPeer);
    assert(peers["PartPeer"]["peers"].joinTable.column1 == "owner_fk" && peers["PartPeer"]["peers"].joinTable.column2 == "part_peer_fk");
    e = collectException!MappingException(new SchemaInfoImpl!(WrongNames.WrongStadium, WrongNames.WrongClub, WrongNames.WrongMatch));
    assert(e !is null && e.msg.canFind("WrongMatch.home"));
    e = collectException!MappingException(new SchemaInfoImpl!(WrongNames.WrongStadium, WrongNames.WrongLeague, WrongNames.WrongMatch));
    assert(e !is null && e.msg.canFind("WrongMatch.number"));

    // two references with the same column (#216)
    e = collectException!MappingException(new SchemaInfoImpl!(WrongNames.WrongStadium, WrongNames.WrongTransfer));
    assert(e !is null && e.msg.canFind("WrongTransfer.from and WrongTransfer.to") && e.msg.canFind("wrong_stadium_fk"));
    e = collectException!MappingException(new SchemaInfoImpl!(WrongNames.WrongStadium, WrongNames.WrongLoan));
    assert(e !is null && e.msg.canFind("WrongLoan.from and WrongLoan.to"));
    EntityMetaData named = new SchemaInfoImpl!(WrongNames.WrongStadium, WrongNames.NamedTransfer);
    assert(named["NamedTransfer"]["from"].columnName == "wrong_stadium_fk" && named["NamedTransfer"]["to"].columnName == "to_fk");
    new SchemaInfoImpl!(WrongNames.WrongStadium, WrongNames.SeatId, WrongNames.Seat);
    new SchemaInfoImpl!(WrongNames.WrongStadium, WrongNames.CasedLoan);

    EntityMetaData schema = new SchemaInfoImpl!(WrongNames.PartOwner, WrongNames.HiddenPart);
    assert(schema["PartOwner"]["hidden"].referencedPropertyName == "owner");
}

version (unittest) {
    /// Counts the queries of its connections, and can make one of them fail.
    private class CountingDataSource : DataSource {
        import ddbc.common : ConnectionCloseHandler, ConnectionWrapper;
        import ddbc.core : PreparedStatement;
        DataSource base;
        int queries;
        int failAt; // the number of the query that fails, 0 for none

        this(DataSource base) {
            this.base = base;
        }

        override Connection getConnection() {
            return new CountingConnection(this);
        }

        private static class CloseHandler : ConnectionCloseHandler {
            override void onConnectionClosed(Connection connection) {
                connection.close();
            }
        }

        private static class CountingConnection : ConnectionWrapper {
            CountingDataSource counter;
            this(CountingDataSource counter) {
                super(new CloseHandler(), counter.base.getConnection());
                this.counter = counter;
            }
            override PreparedStatement prepareStatement(string query) {
                if (++counter.queries == counter.failAt)
                    throw new Exception("query " ~ to!string(counter.queries) ~ " fails");
                return super.prepareStatement(query);
            }
        }
    }

    @Entity
    static class SpellOwner {
        @Id string name;
        int n;
        @OneToMany("owner") SpellItem[] items;
    }

    @Entity
    static class SpellItem {
        @Id long id;
        int n;
        @ManyToOne @JoinColumn("owner_fk") SpellOwner owner;
    }
}

unittest {
    // many foreign keys that are spelled differently than the key, or have another type (#199)
    import std.format : format;
    DataSource ds = getUnitTestDataSource();
    if (ds is null)
        return; // DB tests disabled
    auto counting = new CountingDataSource(ds);
    SessionFactory factory = new SessionFactoryImpl(new SchemaInfoImpl!(SpellOwner, SpellItem), getUnitTestDialect(), counting);
    scope(exit) factory.close();
    Session sess = factory.openSession();
    scope(exit) sess.close();
    void execute(string[] sqls...) {
        sess.doWork((Connection conn) {
            foreach (sql; sqls) {
                Statement stmt = conn.createStatement();
                scope(exit) stmt.close();
                stmt.executeUpdate(sql);
            }
        });
    }
    void create(string keyType, string foreignKeyType) {
        sess.clear();
        execute("DROP TABLE IF EXISTS spell_item", "DROP TABLE IF EXISTS spell_owner",
            "CREATE TABLE spell_owner (name " ~ keyType ~ " PRIMARY KEY, n INTEGER)",
            "CREATE TABLE spell_item (id INTEGER PRIMARY KEY, n INTEGER, owner_fk " ~ foreignKeyType ~ ")");
    }
    scope(exit) execute("DROP TABLE spell_item", "DROP TABLE spell_owner");
    // loads all owners or all items; item i belongs to owner (i - 1) % owners
    void check(int owners, int items, int maxQueries, string expected) {
        foreach (hql; ["FROM SpellOwner ORDER BY name", "FROM SpellItem ORDER BY id"]) {
            sess.clear();
            counting.queries = 0;
            SpellOwner[] all;
            if (hql == "FROM SpellOwner ORDER BY name")
                all = sess.createQuery(hql).list!SpellOwner();
            else
                foreach (item; sess.createQuery(hql).list!SpellItem()[0 .. owners])
                    all ~= item.owner;
            assert(counting.queries <= maxQueries, hql ~ ": " ~ to!string(counting.queries) ~ " queries");
            assert(all.length == owners);
            foreach (i, owner; all) {
                assert(owner !is null && owner.name == format(expected, i + 1), hql ~ " " ~ to!string(i));
                assert(owner.items.length == items / owners, hql ~ " " ~ owner.name ~ " " ~ to!string(owner.items.length));
                foreach (item; owner.items)
                    assert(item.owner is owner && (item.id - 1) % owners == i);
            }
        }
    }

    // only the case differs, in two ways for each owner; more keys than one query asks about
    create("TEXT COLLATE NOCASE", "TEXT COLLATE NOCASE");
    foreach (i; 1 .. 151)
        execute(format("INSERT INTO spell_owner (name, n) VALUES ('Own%03d''\\', 0)", i),
            format("INSERT INTO spell_item (id, n, owner_fk) VALUES (%d, 0, 'OWN%03d''\\'), (%d, 0, 'own%03d''\\')", i, i, i + 150, i));
    check(150, 300, 12, "Own%03d'\\");

    // rows that don't exist: one query tells so, however many there are
    execute("DELETE FROM spell_owner WHERE name <> 'Own001''\\'", "DELETE FROM spell_item WHERE id > 150", "UPDATE spell_item SET owner_fk='Own001''\\' WHERE id=1");
    sess.clear();
    counting.queries = 0;
    foreach (item; sess.createQuery("FROM SpellItem").list!SpellItem())
        assert((item.owner !is null) == (item.id == 1));
    assert(counting.queries <= 4, to!string(counting.queries));

    // an integer that refers to a text, and the other way round
    foreach (types; [["TEXT", "INTEGER"], ["INTEGER", "TEXT"]]) {
        create(types[0], types[1]);
        foreach (i; 1 .. 4)
            execute(format("INSERT INTO spell_owner (name, n) VALUES ('%d', 0)", i),
                format("INSERT INTO spell_item (id, n, owner_fk) VALUES (%d, 0, '%d'), (%d, 0, '%d')", i, i, i + 3, i));
        check(3, 6, 8, "%d");
    }

    // The database ignores spaces at the end, but not the case: 'k1' isn't the key 'K1 ' refers to
    create("TEXT COLLATE RTRIM", "TEXT COLLATE RTRIM");
    execute("INSERT INTO spell_owner (name, n) VALUES ('K1', 0), ('K2', 0), ('K3', 0)",
        "INSERT INTO spell_item (id, n, owner_fk) VALUES (1, 0, 'K1 '), (2, 0, 'K2  '), (3, 0, 'K3 '), (4, 0, 'k1'), (5, 0, 'k3 ')");
    foreach (item; sess.createQuery("FROM SpellItem ORDER BY id").list!SpellItem())
        assert(item.id < 4 ? item.owner.name == "K" ~ to!string(item.id) : item.owner is null);
    sess.clear();
    foreach (i, owner; sess.createQuery("FROM SpellOwner ORDER BY name").list!SpellOwner())
        assert(owner.items.length == 1 && owner.items[0].id == i + 1);
}

version (unittest) {
    @Entity
    static class ChainStep {
        @Id string id;
        int n;
        @ManyToOne @JoinColumn("next_fk") ChainStep next;
    }

    @Entity
    static class ChainWagon {
        @Id long id;
        @OneToOne @JoinColumn("next_fk") ChainWagon next;
        @OneToOne("next") ChainWagon previous;
    }

    @Entity
    static class ChainFolder {
        @Id long id;
        @ManyToOne @JoinColumn("parent_fk") ChainFolder parent;
        @OneToMany("parent") ChainFolder[] children;
    }

    @Entity
    static class GraphNode {
        @Id long id;
        @ManyToOne @JoinColumn("a_fk") GraphNode a;
        @ManyToOne @JoinColumn("b_fk") Lazy!GraphNode b;
        @OneToOne @JoinColumn("c_fk") GraphNode c;
        @OneToOne("c") GraphNode back;
        @OneToMany("a") GraphNode[] members;
        @OneToMany("b") LazyCollection!GraphNode lazyMembers;
        @ManyToMany("graph_link", "from_fk", "to_fk") GraphNode[] links;
    }
}

unittest {
    // relations that form long chains don't need a deep stack (#200)
    import core.thread : Thread;
    import std.algorithm : canFind, map, sort;
    import std.array : array;
    import std.exception : assertThrown;
    import std.format : format;
    import std.random : Mt19937, uniform;
    DataSource ds = getUnitTestDataSource();
    if (ds is null)
        return; // DB tests disabled
    auto counting = new CountingDataSource(ds);
    SessionFactory factory = new SessionFactoryImpl(new SchemaInfoImpl!(ChainStep, ChainWagon, ChainFolder, GraphNode), getUnitTestDialect(), counting);
    scope(exit) factory.close();
    Session sess = factory.openSession();
    scope(exit) sess.close();
    void execute(string[] sqls...) {
        sess.doWork((Connection conn) {
            Statement stmt = conn.createStatement();
            scope(exit) stmt.close();
            foreach (sql; sqls)
                stmt.executeUpdate(sql);
        });
    }
    enum tables = ["chain_step", "chain_wagon", "chain_folder", "graph_link", "graph_node"];
    void dropTables() {
        foreach (table; tables)
            execute("DROP TABLE IF EXISTS " ~ table);
    }
    dropTables();
    scope(exit) dropTables();
    execute("CREATE TABLE chain_step (id TEXT COLLATE NOCASE PRIMARY KEY, n INTEGER, next_fk TEXT COLLATE NOCASE)",
        "CREATE TABLE chain_wagon (id INTEGER PRIMARY KEY, next_fk INTEGER)", "CREATE INDEX chain_wagon_next ON chain_wagon (next_fk)",
        "CREATE TABLE chain_folder (id INTEGER PRIMARY KEY, parent_fk INTEGER)", "CREATE INDEX chain_folder_parent ON chain_folder (parent_fk)",
        "CREATE TABLE graph_node (id INTEGER PRIMARY KEY, a_fk INTEGER, b_fk INTEGER, c_fk INTEGER)",
        "CREATE TABLE graph_link (from_fk INTEGER, to_fk INTEGER)");
    // Runs `test` with a small stack: less than a nested call for each of the objects would need.
    void run(int maxQueries, void delegate() test) {
        sess.clear();
        counting.queries = 0;
        Throwable error;
        auto thread = new Thread({
            try
                test();
            catch (Throwable e) // the test fails in this thread, with the same error
                error = e;
        }, 512 * 1024);
        thread.start();
        thread.join();
        if (error !is null)
            throw error;
        assert(counting.queries <= maxQueries, to!string(counting.queries));
    }

    enum count = 2000;
    string[] rows;
    foreach (i; 1 .. count + 1) {
        // the chain of steps ends in a cycle: the last one refers to the one 9 before it
        rows ~= format("INSERT INTO chain_step (id, n, next_fk) VALUES ('Step%d', 0, '%s%d')", i, i % 3 == 0 ? "STEP" : i % 3 == 1 ? "step" : "Step",
            i == count ? count - 9 : i + 1);
        rows ~= format("INSERT INTO chain_wagon (id, next_fk) VALUES (%d, %s)", i, i == count ? "NULL" : to!string(i + 1));
        rows ~= format("INSERT INTO chain_folder (id, parent_fk) VALUES (%d, %s)", i, i == 1 ? "NULL" : to!string(i - 1));
    }
    execute(rows);
    void checkSteps(ChainStep first) {
        ChainStep[] all = [first];
        while (all.length < count)
            all ~= all[$ - 1].next;
        foreach (i, step; all)
            assert(step.id == format("Step%d", i + 1));
        assert(all[$ - 1].next is all[$ - 10]);
    }
    // for the spelled keys, one more query for each step
    run(2 * count + 10, { checkSteps(sess.get!ChainStep("Step1")); });
    foreach (long start; [1, count / 2, count]) {
        run(2 * count + 10, {
            auto wagon = sess.get!ChainWagon(start);
            foreach_reverse (i; 1 .. start) {
                assert(wagon.previous.id == i && wagon.previous.next is wagon);
                wagon = wagon.previous;
            }
            assert(wagon.previous is null);
            foreach (i; 2 .. count + 1) {
                assert(wagon.next.id == i && wagon.next.previous is wagon);
                wagon = wagon.next;
            }
            assert(wagon.next is null);
        });
        run(2 * count + 10, {
            auto folder = sess.get!ChainFolder(start);
            foreach_reverse (i; 1 .. start) {
                assert(folder.parent.id == i && folder.parent.children == [folder]);
                folder = folder.parent;
            }
            assert(folder.parent is null);
            foreach (i; 2 .. count + 1) {
                assert(folder.children.length == 1 && folder.children[0].id == i && folder.children[0].parent is folder);
                folder = folder.children[0];
            }
            assert(folder.children.length == 0);
        });
    }

    // a query that fails in the middle of a chain leaves nothing half loaded, and known objects as they were
    execute("UPDATE chain_step SET next_fk=NULL WHERE id='Step1'");
    run(2 * count + 10, {
        auto first = sess.get!ChainStep("Step1");
        assert(first.next is null);
        execute("UPDATE chain_step SET next_fk='sTEP2' WHERE id='Step1'");
        foreach (failAt; [2, 3, 1000]) {
            counting.queries = 0;
            counting.failAt = failAt;
            assertThrown!Exception(sess.get!ChainStep("Step1"));
            counting.failAt = 0;
            assert(counting.queries == failAt && first.next is null);
            foreach (i; [2, 3, 400])
                assert((cast(SessionImpl) sess).peekFromCache("ChainStep", Variant(format("Step%d", i))) is null);
        }
        counting.queries = 0;
        assert(sess.get!ChainStep("Step1") is first);
        checkSteps(first);
        // refresh follows the chain, too
        sess.clear();
        counting.queries = 0;
        auto own = new ChainStep();
        own.id = "Step1";
        sess.refresh(own);
        checkSteps(own);
    });

    // relations of all kinds between random objects, read in different ways and changed by others in between
    foreach (seed; 0 .. 40) {
        auto random = Mt19937(seed);
        enum nodes = 14;
        long[nodes + 1] a, b, c; // the stored foreign keys, 0 for null
        long[][nodes + 1] links;
        void store() {
            execute("DELETE FROM graph_node", "DELETE FROM graph_link");
            c[] = 0;
            foreach (long i; 1 .. nodes + 1) {
                a[i] = uniform(0, nodes + 1, random);
                b[i] = uniform(0, nodes + 1, random);
                const target = uniform(0, nodes + 1, random);
                if (!c[].canFind(target)) // one-to-one
                    c[i] = target;
                links[i] = null;
                foreach (_; 0 .. uniform(0, 3, random)) {
                    const link = uniform(1, nodes + 1, random);
                    if (!links[i].canFind(link))
                        links[i] ~= link;
                }
                string text(long id) { return id == 0 ? "NULL" : to!string(id); }
                execute(format("INSERT INTO graph_node (id, a_fk, b_fk, c_fk) VALUES (%d, %s, %s, %s)", i, text(a[i]), text(b[i]), text(c[i])));
                foreach (link; links[i])
                    execute(format("INSERT INTO graph_link (from_fk, to_fk) VALUES (%d, %d)", i, link));
            }
        }
        long[] ids(GraphNode[] list) {
            return list.map!(o => o.id).array.sort.array;
        }
        long[] referring(long[] foreignKeys, long id) {
            long[] res;
            foreach (i, key; foreignKeys)
                if (i > 0 && key == id)
                    res ~= i;
            return res;
        }
        // the objects in `open` and all that can be reached from them are as stored, with one object for each row
        void check(GraphNode[] open) {
            GraphNode[long] known;
            foreach (node; open)
                known[node.id] = node;
            assert(known.length == open.length);
            void see(GraphNode node, long id) {
                assert((node is null ? 0 : node.id) == id, format("seed %d", seed));
                if (node is null)
                    return;
                if (auto other = id in known) {
                    assert(*other is node);
                    return;
                }
                known[id] = node;
                open ~= node;
            }
            void seeAll(GraphNode[] list, long[] expected) {
                assert(ids(list) == expected.dup.sort.array, format("seed %d: %s %s", seed, ids(list), expected));
                foreach (node; list)
                    see(node, node.id);
            }
            while (open.length > 0) {
                auto node = open[$ - 1];
                open = open[0 .. $ - 1];
                const id = node.id;
                see(node.a, a[id]);
                see(node.c, c[id]);
                const back = referring(c[], id);
                see(node.back, back.length > 0 ? back[0] : 0);
                seeAll(node.members, referring(a[], id));
                seeAll(node.links, links[id]);
                see(node.b.get(), b[id]);
                seeAll(node.lazyMembers.get(), referring(b[], id));
            }
        }
        store();
        sess.clear();
        const long start = uniform(1, nodes + 1, random);
        check([sess.get!GraphNode(start)]);
        sess.clear();
        check(sess.createQuery("FROM GraphNode").list!GraphNode());
        // changed by others: a query for all objects reads all relations again
        store();
        check(sess.createQuery("FROM GraphNode").list!GraphNode());
        // the same after a query that fails, at any point
        store();
        counting.queries = 0;
        counting.failAt = uniform(1, 6, random);
        try
            sess.createQuery("FROM GraphNode").list!GraphNode();
        catch (Exception e)
            assert(e.msg.canFind("fails"), e.msg); // it may need fewer queries, too
        counting.failAt = 0;
        check(sess.createQuery("FROM GraphNode").list!GraphNode());
    }
}

version (unittest) {
    @Entity static class UniqueParent {
        @Id long id;
    }
    @Embeddable static class UniqueKeyId {
        long parent;
        long line;
    }
    @Embeddable static class UniquePart {
        @UniqueKey int serial;
        @UniqueKey("tag_uq") string tag;
    }
    // equal chosen names: order + item_code and order_item + code
    @Entity @Table("uq_order") static class UniqueOrder {
        @Id long id;
        @UniqueKey string itemCode;
    }
    @Entity @Table("uq_order_item") static class UniqueOrderItem {
        @Id long id;
        @UniqueKey string code;
        UniquePart part;
        @ManyToOne UniqueParent parent;
    }
    // the relation shares a column with the key before it
    @Entity @Table("uq_shared") static class UniqueShared {
        @EmbeddedId UniqueKeyId id;
        @ManyToOne @JoinColumn("parent") @UniqueKey UniqueParent owner;
    }
    @Entity @Table("`uq-quoted table`") static class UniqueQuoted {
        @Id long id;
        @Column("`a-b`") @UniqueKey int value;
    }
    @Entity @Table("a_table_with_a_rather_long_name_in_the_schema") static class UniqueLong {
        @Id long id;
        @UniqueKey int alsoARatherLongName;
        @UniqueKey int alsoARatherLongNote;
    }
    // one given name for two tables, from a base class
    static class UniqueBase {
        @Id long id;
        @UniqueKey("uq_same") int value;
    }
    @Entity static class UniqueFirst : UniqueBase {
        @UniqueKey("uq_once") int other;
    }
    @Entity static class UniqueSecond : UniqueBase {
        @UniqueKey string name;
    }
    // named like the default index of UniqueSecond.name
    @Entity static class UniqueSecondNameIndex {
        @Id long id;
    }
    @Entity static class UniqueTaken {
        @Id long id;
        @UniqueKey("uq_taken") int value;
    }
}

// The names of unique indexes, and which columns get one (#37)
unittest {
    import std.algorithm : canFind, filter, map, startsWith;
    import std.array : array, split;
    import hibernated.dialects.clickhousedialect : ClickHouseDialect;

    string[] names(DBInfo db, string table) {
        return db.getCreateColumnIndexSQL().filter!(s => s.canFind(" ON " ~ table ~ "(")).map!(s => s.split(" ")[3]).array;
    }
    EntityMetaData schema = new SchemaInfoImpl!(UniqueParent, UniqueKeyId, UniquePart, UniqueOrder, UniqueOrderItem,
        UniqueShared, UniqueQuoted, UniqueLong);
    foreach (Dialect dialect; [cast(Dialect) new MySQLDialect(), new PGSQLDialect(), new SQLiteDialect()]) {
        DBInfo db = new DBInfo(dialect, schema);
        const order = names(db, "uq_order");
        const item = names(db, "uq_order_item");
        assert(order.length == 1 && order[0].startsWith("uq_order_item_code_index_"), order[0]);
        assert(item.length == 3 && item[0].startsWith("uq_order_item_code_index_") && item[0] != order[0], item[0]);
        assert(item[1 .. $] == ["uq_order_item_serial_index", "uq_order_item_tag_uq"]); // embedded
        assert(names(db, "uq_shared") == ["uq_shared_parent_index"]);
        const lengthy = names(db, "a_table_with_a_rather_long_name_in_the_schema");
        assert(lengthy.length == 2 && lengthy[0].length == 63 && lengthy[1].length == 63 && lengthy[0] != lengthy[1]);
        // foreign keys apart from the indexes
        const foreignKeys = db.getCreateForeignKeySQL();
        assert(foreignKeys.length == 1);
        foreach (sql; foreignKeys)
            assert(sql.startsWith("ALTER TABLE") && sql.canFind("FOREIGN KEY"), sql);
        assert(db.getCreateIndexSQL().length == foreignKeys.length + db.getCreateColumnIndexSQL().length);
    }
    DBInfo db = new DBInfo(new MySQLDialect(), schema);
    assert(db.getCreateColumnIndexSQL().canFind(
        "CREATE UNIQUE INDEX uq_quoted_table_a_b_index ON `uq-quoted table`(`a-b`)"));
    assert(new DBInfo(new ClickHouseDialect(), schema).getCreateColumnIndexSQL().length == 0);
}

// Names that PostgreSQL and SQLite would refuse: given twice, or taken by a table (#37)
unittest {
    import std.algorithm : canFind, startsWith;

    DBInfo db = new DBInfo(new SQLiteDialect(), new SchemaInfoImpl!(UniqueFirst, UniqueSecond, UniqueSecondNameIndex));
    const sql = db.getCreateColumnIndexSQL();
    assert(sql.length == 4);
    assert(sql.canFind("CREATE UNIQUE INDEX unique_first_uq_same ON unique_first(value)"), sql.to!string);
    assert(sql.canFind("CREATE UNIQUE INDEX unique_second_uq_same ON unique_second(value)"), sql.to!string);
    assert(sql.canFind("CREATE UNIQUE INDEX uq_once ON unique_first(other)"), sql.to!string);
    assert(sql.canFind!(s => s.startsWith("CREATE UNIQUE INDEX unique_second_name_index_")), sql.to!string);
}

// A table whose unique index can't be created isn't kept, or the next call would take it for complete (#37)
unittest {
    import std.algorithm : canFind;

    if (!DB_TESTS_ENABLED)
        return;
    DataSource ds = getUnitTestDataSource();
    if (ds is null)
        return;
    static if (SQLITE_TESTS_ENABLED) {
        static class NoDropDialect : SQLiteDialect {
            private bool indexFailed;
            override string getUniqueIndexSQL(string tableName, string indexName, string[] columnNames) {
                scope(exit) indexFailed = true;
                return super.getUniqueIndexSQL(tableName, indexName, columnNames);
            }
            override string quoteIfNeeded(string ident) const {
                return indexFailed ? "no valid name" : super.quoteIfNeeded(ident);
            }
        }
        auto schema = new SchemaInfoImpl!(UniqueTaken);
        DBInfo db = new DBInfo(new SQLiteDialect(), schema);
        Connection conn = ds.getConnection();
        scope(exit) conn.close();
        unitTestExecuteBatch(conn, ["DROP TABLE IF EXISTS uq_other", "CREATE TABLE uq_other (a int)",
            "CREATE UNIQUE INDEX uq_taken ON uq_other(a)"]);
        foreach (dropTables; [true, false]) {
            assertThrown(db.updateDBSchema(conn, dropTables, true));
            assert(db.getExistingTables(conn).length == 0);
        }
        // when it can't be dropped either, the error says so
        const e = collectException(new DBInfo(new NoDropDialect(), schema).updateDBSchema(conn, false, true));
        assert(e !is null && e.msg.canFind("unique_taken was created without") && e.msg.canFind("uq_taken"), e.msg);
        assert(db.getExistingTables(conn) == ["unique_taken"]);
        db.updateDBSchema(conn, true, false);
        unitTestExecuteBatch(conn, ["DROP TABLE uq_other"]);
        db.updateDBSchema(conn, false, true);
        db.updateDBSchema(conn, true, false);
    }
}

version (unittest) {
    enum EnumState { off, on = 3 }
    enum EnumText : string { a = "x" }
    @Entity static class EnumEntity {
        @Id long id;
        @Column EnumState plain;
        @Enumerated EnumState ordinal;
        @Enumerated(EnumType.STRING) @Column("named", 20) EnumState named;
        @Enumerated(EnumType.STRING) Nullable!EnumText text;
        EnumState skipped;
    }
    // refused when compiling; @Transient keeps them out of the schema of this whole module
    @Transient static class WrongEnums {
        int number;
        @Id @Column EnumState key;
        @Column EnumText byValue;
        @Generated @Column EnumState generated;
    }
    @Transient static class EnumeratedInt {
        @Id long id;
        @Enumerated int number;
    }
}

// Which enum properties are mapped, and to which columns (#24)
unittest {
    import std.algorithm : canFind;

    EntityMetaData schema = new SchemaInfoImpl!(EnumEntity);
    const entity = schema.findEntity("EnumEntity");
    assert(entity.getPropertyCount == 5);
    immutable sql = new DBInfo(new MySQLDialect(), schema).getCreateTableSQL()[0];
    assert(sql.canFind("plain INT NOT NULL") && sql.canFind("ordinal INT NOT NULL"), sql);
    assert(sql.canFind("named VARCHAR(20) NOT NULL") && sql.canFind("text VARCHAR(255) NULL"), sql);
    static assert(__traits(compiles, getPropertyDef!(EnumEntity, "plain")()));
    static assert(!__traits(compiles, getPropertyDef!(WrongEnums, "key")()));
    static assert(!__traits(compiles, getPropertyDef!(WrongEnums, "byValue")()));
    static assert(!__traits(compiles, getPropertyDef!(WrongEnums, "generated")()));
    static assert(__traits(compiles, getEntityDef!EnumEntity()));
    static assert(!__traits(compiles, getEntityDef!EnumeratedInt()));
}

// The clause for a part of the rows, before the dialect's settings (#54)
unittest {
    import hibernated.dialects.clickhousedialect : ClickHouseDialect;
    import hibernated.query : QueryParser;
    import std.algorithm : endsWith;

    EntityMetaData schema = new SchemaInfoImpl!(EnumEntity);
    string sql(Dialect dialect, int first, int max) {
        auto query = new QueryParser(schema, "SELECT e.id FROM EnumEntity AS e ORDER BY e.id").makeSQL(dialect);
        immutable res = query.limitedSql(dialect, first, max);
        import std.string : indexOf;
        return res[res.indexOf("ORDER BY") .. $];
    }
    assert(sql(new PGSQLDialect(), 0, -1) == "ORDER BY _t1.id");
    assert(sql(new PGSQLDialect(), 0, 0) == "ORDER BY _t1.id LIMIT 0");
    assert(sql(new PGSQLDialect(), 5, 10) == "ORDER BY _t1.id LIMIT 10 OFFSET 5");
    assert(sql(new PGSQLDialect(), 5, -1) == "ORDER BY _t1.id OFFSET 5");
    assert(sql(new MySQLDialect(), 5, -1) == "ORDER BY _t1.id LIMIT 18446744073709551615 OFFSET 5");
    assert(sql(new SQLiteDialect(), 5, -1) == "ORDER BY _t1.id LIMIT -1 OFFSET 5");
    assert(sql(new ClickHouseDialect(), 5, 10) == "ORDER BY _t1.id LIMIT 10 OFFSET 5 SETTINGS join_use_nulls = 1");
    auto query = new QueryParser(schema, "FROM EnumEntity WHERE text IS NULL").makeSQL(new ClickHouseDialect());
    immutable limited = query.limitedSql(new ClickHouseDialect(), 0, 1);
    assert(limited.endsWith("IS NULL LIMIT 1 SETTINGS join_use_nulls = 1"), limited);
}

version (unittest) {
    @Embeddable static class IndexedPart {
        @Index int code;
    }
    @Entity static class IndexedParent {
        @Id long id;
        @Index string name;
    }
    @Entity static class SearchedRow : IndexedParent {
        @Index("indexed_title") string title;
        @Index @UniqueKey string twice;
        @ManyToOne @JoinColumn("parent_fk") @Index("by_parent") IndexedParent parent;
        @ManyToOne @JoinColumn("other_fk") IndexedParent other;
        @Embedded("a") IndexedPart partA;
        @Embedded("b") IndexedPart partB;
        private int _depth;
        @Index int getDepth() { return _depth; }
        void setDepth(int depth) { _depth = depth; }
    }
    @Embeddable static class IndexedKey {
        @Index long parent;
        long line;
    }
    // a key and a reference that share a column, in both orders
    @Entity static class IndexedKeyFirst {
        @EmbeddedId IndexedKey id;
        @ManyToOne @JoinColumn("parent") @UniqueKey IndexedParent owner;
    }
    @Entity static class IndexedKeyLast {
        @ManyToOne @JoinColumn("parent") @UniqueKey IndexedParent owner;
        @EmbeddedId IndexedKey id;
    }
    @Entity static class IndexedKeyColumn {
        @ManyToOne @JoinColumn("parent") @Index("by_key") IndexedParent owner;
        @EmbeddedId IndexedKey id;
    }
    // refused when compiling; @Transient keeps it out of the schema of this whole module
    @Transient static class WrongIndexes {
        @Id long id;
        @Index @Embedded IndexedPart part;
        @Index @OneToMany IndexedParent[] parents;
        @Index @OneToOne("x") IndexedParent inverse;
        @Index IndexedParent reference;
    }
}

// @Index (#28)
unittest {
    import std.algorithm : canFind, sort;
    import hibernated.dialects.clickhousedialect : ClickHouseDialect;

    EntityMetaData schema = new SchemaInfoImpl!(SearchedRow, IndexedParent, IndexedPart);
    foreach (Dialect dialect; [cast(Dialect) new MySQLDialect(), new PGSQLDialect(), new SQLiteDialect()]) {
        DBInfo db = new DBInfo(dialect, schema);
        assert(db.getCreateColumnIndexSQL().sort.release == [
            "CREATE INDEX by_parent ON searched_row(parent_fk)",
            "CREATE INDEX indexed_parent_name_index ON indexed_parent(name)",
            "CREATE INDEX indexed_title ON searched_row(title)",
            "CREATE INDEX searched_row_a_code_index ON searched_row(a_code)",
            "CREATE INDEX searched_row_b_code_index ON searched_row(b_code)",
            "CREATE INDEX searched_row_depth_index ON searched_row(depth)",
            "CREATE INDEX searched_row_name_index ON searched_row(name)",
            "CREATE UNIQUE INDEX searched_row_twice_index ON searched_row(twice)"], db.getCreateColumnIndexSQL().to!string);
        assert(db.getCreateForeignKeySQL().length == 2);
    }
    // the foreign key uses the index of its column
    const drops = new DBInfo(new MySQLDialect(), schema)["searched_row"].getDropIndexSQL();
    assert(drops.canFind("DROP INDEX by_parent ON searched_row") && drops.canFind("DROP INDEX searched_row_other_fk_index ON searched_row"),
        drops.to!string);
    assert(new DBInfo(new ClickHouseDialect(), schema).getCreateIndexSQL().length == 0);

    // a shared column has one index, the unique one if there is any
    DBInfo shared_ = new DBInfo(new MySQLDialect(),
        new SchemaInfoImpl!(IndexedKeyFirst, IndexedKeyLast, IndexedKeyColumn, IndexedParent, IndexedKey));
    assert(shared_.getCreateColumnIndexSQL().sort.release == [
        "CREATE INDEX by_key ON indexed_key_column(parent)",
        "CREATE INDEX indexed_parent_name_index ON indexed_parent(name)",
        "CREATE UNIQUE INDEX indexed_key_first_parent_index ON indexed_key_first(parent)",
        "CREATE UNIQUE INDEX indexed_key_last_parent_index ON indexed_key_last(parent)"],
        shared_.getCreateColumnIndexSQL().to!string);
    // dropped with the foreign key, also when the column begins the primary key
    assert(shared_["indexed_key_column"].getDropIndexSQL().canFind("DROP INDEX by_key ON indexed_key_column"));

    static assert(__traits(compiles, getPropertyDef!(WrongIndexes, "reference")()));
    static assert(!__traits(compiles, getPropertyDef!(WrongIndexes, "part")()));
    static assert(!__traits(compiles, getPropertyDef!(WrongIndexes, "parents")()));
    static assert(!__traits(compiles, getPropertyDef!(WrongIndexes, "inverse")()));
}

version (unittest) {
    @Entity @Table("hook_row") static class HookRow {
        @Id @Generated long id;
        @UniqueKey string name;
        @UniqueKey @Null string mail;
        @ManyToOne @UniqueKey HookParent parent;
    }
    @Entity @Table("hook_parent") static class HookParent {
        @Id long id;
    }
}

// The hooks for databases such as SQL Server: they are told what they need, and by default change nothing (#233)
unittest {
    import hibernated.query : QueryParser;
    import std.algorithm : canFind, filter;
    import std.array : array;

    EntityMetaData schema = new SchemaInfoImpl!(HookRow, HookParent);
    static class HookDialect : SQLiteDialect {
        string[] log;
        override string getNullableUniqueIndexSQL(string tableName, string indexName, string[] columnNames, string[] nullable) {
            assert(columnNames == nullable);
            return super.getNullableUniqueIndexSQL(tableName, indexName, columnNames, nullable) ~ " WHERE "
                ~ nullable[0] ~ " IS NOT NULL";
        }
        override string getPagingSQL(int firstResult, int maxResults, bool ordered) {
            return (ordered ? "ordered " : "unordered ") ~ super.getPagingSQL(firstResult, maxResults, ordered);
        }
        override string getInsertWithKeySQL(string query, const EntityInfo entity) {
            log ~= entity.name;
            return super.getInsertWithKeySQL(query, entity);
        }
    }
    auto dialect = new HookDialect();

    // unique indexes of columns that can be NULL, a reference among them
    string[] uniqueIndexes(Dialect d) {
        return new DBInfo(d, schema).getCreateIndexSQL().filter!(s => s.canFind("UNIQUE")).array;
    }
    const plain = uniqueIndexes(new SQLiteDialect()), hooked = uniqueIndexes(dialect);
    assert(plain.length == 3 && hooked.length == 3);
    foreach (i, sql; plain) {
        immutable column = sql.canFind("(name)") ? null : sql.canFind("(mail)") ? "mail" : "hook_parent_fk";
        assert(hooked[i] == sql ~ (column is null ? "" : " WHERE " ~ column ~ " IS NOT NULL"), hooked[i]);
    }

    // whether a query is ordered
    string paged(string hql) {
        return new QueryParser(schema, hql).makeSQL(dialect).limitedSql(dialect, 0, 3);
    }
    assert(paged("FROM HookParent ORDER BY id").canFind(" ordered LIMIT 3"));
    assert(paged("FROM HookParent WHERE id > 1").canFind(" unordered LIMIT 3"));

    // inserts with a key that is set, where the database could generate it
    if (!DB_TESTS_ENABLED)
        return;
    DataSource ds = getUnitTestDataSource();
    if (ds is null)
        return;
    static if (SQLITE_TESTS_ENABLED) {
        SessionFactory factory = new SessionFactoryImpl(schema, new SQLiteDialect(), ds);
        void updateSchema(bool create) {
            Connection conn = ds.getConnection(); // the pool's only one
            scope(exit) conn.close();
            factory.getDBMetaData().updateDBSchema(conn, true, create);
        }
        updateSchema(true);
        scope(exit) updateSchema(false);
        SessionFactory hookedFactory = new SessionFactoryImpl(schema, dialect, ds);
        Session sess = hookedFactory.openSession();
        scope(exit) sess.close();
        void add(long id, string name, bool persist = false) {
            auto row = new HookRow();
            row.id = id;
            row.name = name;
            if (persist)
                sess.persist(row);
            else
                sess.save(row);
            assert(id == 0 ? row.id != 0 : row.id == id);
        }
        add(0, "generated");
        auto parent = new HookParent();
        parent.id = 1;
        sess.save(parent); // the database generates no key here
        assert(dialect.log.length == 0);
        add(20, "saved");
        add(30, "persisted", true);
        assert(dialect.log == ["HookRow", "HookRow"]);
    }
}

version (unittest) {
    @Entity @Table("ms_types") static class MsTypes {
        @Id @Generated uint id;
        byte b;
        ubyte ub;
        ulong ul;
        string text;
        @Column("code", 4000) string code;
        @Column("note", 4001) string note;
        @UniqueKey @Null string mail;
        @Generated int counter;
        bool user;
        @Null ubyte[] data;
        DateTime at;
    }
}

// The SQL for SQL Server (#66)
unittest {
    import hibernated.dialects.sqlserverdialect : SQLServerDialect;

    EntityMetaData schema = new SchemaInfoImpl!(MsTypes);
    DBInfo db = new DBInfo(new SQLServerDialect(), schema);
    assert(db.getCreateTableSQL() == ["CREATE TABLE ms_types (id BIGINT IDENTITY(1,1) NOT NULL PRIMARY KEY, "
        ~ "b SMALLINT NOT NULL, ub TINYINT NOT NULL, ul DECIMAL(20, 0) NOT NULL, text NVARCHAR(255) NOT NULL, "
        ~ "code NVARCHAR(4000) NOT NULL, note NVARCHAR(MAX) NOT NULL, mail NVARCHAR(255) NULL, "
        ~ `counter INT NOT NULL DEFAULT 0, "user" BIT NOT NULL, data VARBINARY(MAX) NULL, at DATETIME2 NOT NULL)`],
        db.getCreateTableSQL()[0]);
    assert(db.getCreateIndexSQL() == ["CREATE UNIQUE INDEX ms_types_mail_index ON ms_types(mail) WHERE mail IS NOT NULL"]);
    auto dialect = new SQLServerDialect();
    assert(dialect.getInsertWithKeySQL("INSERT ...", schema.findEntity("MsTypes")) == "SET IDENTITY_INSERT ms_types ON; INSERT ...");
}

version (unittest) {
    @Embeddable static class MsPairKey {
        string country;
        string code;
    }
    @Entity @Table("ms_pair") static class MsPair {
        @EmbeddedId MsPairKey id;
        bool active;
        bool hidden;
    }
    @Entity @Table("ms_left") static class MsLeft {
        @Id string id;
        @ManyToMany LazyCollection!MsRight rights;
    }
    @Entity @Table("ms_right") static class MsRight {
        @Id @Column("id", 600) string id;
        @ManyToMany LazyCollection!MsLeft lefts;
    }
}

// Long keys, and boolean properties as conditions: only SQL Server needs something else (#66)
unittest {
    import hibernated.dialects.sqlserverdialect : SQLServerDialect;
    import hibernated.query : QueryParser;
    import std.algorithm : canFind, endsWith;

    EntityMetaData schema = new SchemaInfoImpl!(MsPairKey, MsPair, MsLeft, MsRight);
    string create(Dialect dialect, string table) {
        return new DBInfo(dialect, schema)[table].getCreateTableSQL();
    }
    assert(create(new SQLServerDialect(), "ms_pair").endsWith(", PRIMARY KEY NONCLUSTERED (country, code))"));
    assert(create(new PGSQLDialect(), "ms_pair").endsWith(", PRIMARY KEY (country, code))"));
    assert(create(new SQLServerDialect(), "ms_right").canFind("id NVARCHAR(600) NOT NULL PRIMARY KEY NONCLUSTERED"));
    assert(create(new SQLServerDialect(), "ms_left").endsWith("id NVARCHAR(255) NOT NULL PRIMARY KEY)"));
    string where(Dialect dialect, string condition) {
        import std.string : indexOf;
        const sql = new QueryParser(schema, "FROM MsPair WHERE " ~ condition).makeSQL(dialect).sql;
        return sql[sql.indexOf("WHERE ") + 6 .. $];
    }
    foreach (condition; ["active", "NOT active", "(active)", "active AND NOT hidden", "active = hidden", "active IS NULL"]) {
        assert(!where(new PGSQLDialect(), condition).canFind("= 1"), condition);
        assert(where(new SQLServerDialect(), condition).canFind("= 1") == !(condition.canFind("=") || condition.canFind("IS")),
            where(new SQLServerDialect(), condition));
    }
    assert(where(new SQLServerDialect(), "active AND NOT hidden").canFind("_t1.active = 1 AND NOT _t1.hidden = 1"));
}

version (unittest) {
    @Entity @Table("ora_day") static class OraDay {
        @Id Date day;
        DateTime changed;
        TimeOfDay opens;
        string name;
        OraVisit[] visits;
        @ManyToMany LazyCollection!OraGuest guests;
    }
    @Entity @Table("ora_visit") static class OraVisit {
        @Id long id;
        @ManyToOne OraDay day;
    }
    @Entity @Table("ora_guest") static class OraGuest {
        @Id long id;
        @ManyToMany LazyCollection!OraDay days;
    }
}

// The hooks for databases such as Oracle: they are used everywhere, and by default change nothing (#66)
unittest {
    import hibernated.query : QueryParser;
    import std.algorithm : canFind, count, map, sort;
    import std.array : array, join, replicate;

    static class OraLikeDialect : SQLiteDialect {
        string[] dropped;
        override string quoteAlias(string tableAlias) const {
            return `"` ~ tableAlias ~ `"`;
        }
        override string getAliasedTableSQL(string quotedTableName, string quotedAlias) const {
            return quotedTableName ~ " " ~ quotedAlias;
        }
        override string getDateTimeLiteralSQL(string text, SqlType type) {
            return "TRIM(" ~ quoteSqlString(text ~ " ") ~ ")";
        }
        override string getDropTableSQL(string tableName) {
            dropped ~= tableName;
            return super.getDropTableSQL(tableName);
        }
        override string getInsertRowsSQL(string tableName, const string[] columnNames, size_t rows) const {
            return "INSERT INTO " ~ quoteIfNeeded(tableName) ~ "(" ~ columnNames.join(", ") ~ ") "
                ~ replicate(["SELECT ?, ?"], rows).join(" UNION ALL ");
        }
    }
    EntityMetaData schema = new SchemaInfoImpl!(OraDay, OraVisit, OraGuest);
    auto dialect = new OraLikeDialect();
    const plain = new SQLiteDialect();

    string where(Dialect d, string condition) {
        import std.string : indexOf;
        const sql = new QueryParser(schema, "FROM OraDay WHERE " ~ condition).makeSQL(d).sql;
        return sql[sql.indexOf("WHERE ") + 6 .. $];
    }
    // only what is compared with a date or time property, and no patterns
    assert(where(dialect, "day = '2024-01-31'") == `"_t1".day = TRIM('2024-01-31 ')`);
    assert(where(new SQLiteDialect(), "day = '2024-01-31'") == "_t1.day = '2024-01-31'");
    foreach (condition; ["'2024-01-31' < day", "day IN ('2024-01-31', '2024-02-01')", "(day) >= ('2024-01-31')",
            "changed BETWEEN '2024-01-31' AND '2024-02-01'", "opens != '10:00:00'"])
        assert(where(dialect, condition).count("TRIM('") * 2 == condition.count("'"), condition); // every literal
    foreach (condition; ["name = '2024-01-31'", "day LIKE '2024%'", "name = 'a' AND day = :day"])
        assert(!where(dialect, condition).canFind("TRIM"), condition);

    // a relation has the key of the other entity
    const visits = "FROM OraVisit WHERE day = '2024-01-31' AND id = '1'";
    assert(new QueryParser(schema, visits).makeSQL(dialect).sql.canFind(`"_t1".ora_day_fk = TRIM('2024-01-31 ') AND "_t1".id = '1'`),
        new QueryParser(schema, visits).makeSQL(dialect).sql);
    // tables that refer to each other
    assert(dialect.getDropCircularTablesSQL(["a", "b"]) == ["DROP TABLE IF EXISTS a", "DROP TABLE IF EXISTS b"]);
    assert(dialect.dropped == ["a", "b"]);
    dialect.dropped = null;

    const joinTable = schema.findEntity("OraDay").findProperty("guests").joinTable;
    assert(joinTable.getInsertSQL(plain, 2)
        == "INSERT INTO ora_day_ora_guests(ora_day_fk, ora_guest_fk) VALUES (?, ?), (?, ?)", joinTable.getInsertSQL(plain, 2));
    assert(joinTable.getLinksSelectSQL(plain, 1) == "SELECT _t1.day, _t2.id FROM ora_day AS _t1"
        ~ " INNER JOIN ora_day_ora_guests AS _t1_t2 ON _t1.day=_t1_t2.ora_day_fk"
        ~ " INNER JOIN ora_guest AS _t2 ON _t1_t2.ora_guest_fk=_t2.id WHERE _t1.day IN (?)", joinTable.getLinksSelectSQL(plain, 1));

    if (!DB_TESTS_ENABLED)
        return;
    DataSource ds = getUnitTestDataSource();
    if (ds is null)
        return;
    static if (SQLITE_TESTS_ENABLED) {
        SessionFactory factory = new SessionFactoryImpl(schema, dialect, ds);
        void updateSchema(bool create) {
            Connection conn = ds.getConnection(); // the pool's only one
            scope(exit) conn.close();
            factory.getDBMetaData().updateDBSchema(conn, true, create);
        }
        updateSchema(true);
        scope(exit) updateSchema(false);
        assert(dialect.dropped.dup.sort.array == ["ora_day", "ora_day_ora_guests", "ora_guest", "ora_visit"]);

        Session sess = factory.openSession();
        scope(exit) sess.close();
        OraDay day = new OraDay();
        day.day = Date(2024, 1, 31);
        day.changed = DateTime(2024, 1, 31, 10, 20, 30);
        day.opens = TimeOfDay(9, 0, 0);
        day.name = "d";
        foreach (id; 1 .. 4) {
            OraGuest guest = new OraGuest();
            guest.id = id;
            sess.save(guest);
            day.guests ~= guest;
        }
        sess.save(day);
        OraVisit visit = new OraVisit();
        visit.id = 1;
        visit.day = day;
        sess.save(visit);
        sess.clear();

        visit = sess.get!OraVisit(1); // the key is a literal in the query for the day
        assert(visit.day.name == "d" && visit.day.visits == [visit]);
        assert(visit.day.guests[].map!(g => g.id).array.sort.array == [1, 2, 3]);
        assert(sess.createQuery("SELECT g FROM OraDay AS d JOIN d.guests AS g WHERE d.changed > '2024-01-31' ORDER BY g.id")
            .list!OraGuest().length == 3);
        assert(sess.createQuery("SELECT v FROM OraVisit AS v LEFT JOIN v.day AS d WHERE d.opens = '09:00:00'")
            .uniqueResult!OraVisit() is visit);
        assert(sess.createQuery("FROM OraVisit WHERE day = '2024-01-31'").uniqueResult!OraVisit() is visit);
    }
}

version (unittest) {
    @Entity @Table("ora_types") static class OraTypes {
        @Id @Generated uint id;
        byte b;
        ushort us;
        long l;
        ulong ul;
        float f;
        double d;
        string text;
        @Column("code", 4000) string code;
        @Column("note", 4001) string note;
        @UniqueKey @Null string mail;
        @Generated int counter;
        @Generated string remark;
        @Generated Date since;
        bool level;
        @Null ubyte[] data;
        Date day;
        DateTime at;
        TimeOfDay time;
    }
    @Embeddable static class OraShortKey {
        string a, b, c, d, e, f;
    }
    @Embeddable static class OraLongKey {
        string a, b, c, d, e, f, g;
    }
    @Entity @Table("ora_short") static class OraShort {
        @EmbeddedId OraShortKey id;
        bool active;
    }
    @Entity @Table("ora_long") static class OraLong {
        @EmbeddedId OraLongKey id;
    }
}

// The SQL for Oracle (#66)
unittest {
    import hibernated.dialects.oracledialect : OracleDialect;
    import hibernated.query : QueryParser;
    import std.algorithm : canFind, count, map;
    import std.array : join;
    import std.conv : to;
    import std.range : iota;

    EntityMetaData schema = new SchemaInfoImpl!(OraTypes, OraShortKey, OraLongKey, OraShort, OraLong);
    auto dialect = new OracleDialect();
    DBInfo db = new DBInfo(dialect, schema);
    assert(db["ora_types"].getCreateTableSQL() == "CREATE TABLE ora_types (id NUMBER(10) GENERATED BY DEFAULT AS IDENTITY NOT NULL PRIMARY KEY, "
        ~ "b NUMBER(3) NOT NULL, us NUMBER(5) NOT NULL, l NUMBER(19) NOT NULL, ul NUMBER(20) NOT NULL, f BINARY_FLOAT NOT NULL, "
        ~ "d BINARY_DOUBLE NOT NULL, text VARCHAR2(255 CHAR) NOT NULL, code VARCHAR2(4000 CHAR) NOT NULL, note CLOB NOT NULL, "
        ~ "mail VARCHAR2(255 CHAR) NULL, counter NUMBER(10) DEFAULT 0 NOT NULL, remark VARCHAR2(255 CHAR) NULL, "
        ~ `since DATE DEFAULT DATE '1970-01-01' NOT NULL, "level" NUMBER(1) NOT NULL, data BLOB NULL, day DATE NOT NULL, `
        ~ "at DATE NOT NULL, time DATE NOT NULL)", db["ora_types"].getCreateTableSQL());
    assert(db["ora_short"].getCreateTableSQL().canFind("PRIMARY KEY (a, b, c, d, e, f)"));
    assert(!db["ora_long"].getCreateTableSQL().canFind("PRIMARY KEY"));
    assert(dialect.appendInsertToFetchGeneratedKey("INSERT ...", schema.findEntity("OraTypes")) == "INSERT ... RETURNING id INTO ?");

    string query(Dialect d, string hql) {
        return new QueryParser(schema, hql).makeSQL(d).sql;
    }
    assert(query(dialect, "SELECT t.id FROM OraTypes AS t WHERE t.level AND t.day = '2024-01-31' ORDER BY t.id")
        == `SELECT "_t1".id FROM ora_types "_t1" WHERE "_t1"."level" = 1 AND "_t1".day = TO_DATE('2024-01-31', 'YYYY-MM-DD HH24:MI:SS')`
        ~ ` ORDER BY "_t1".id`, query(dialect, "SELECT t.id FROM OraTypes AS t WHERE t.level AND t.day = '2024-01-31' ORDER BY t.id"));
    // long lists
    string list(int n) { return "SELECT t.id FROM OraTypes AS t WHERE NOT t.id IN (" ~ iota(n).map!(i => i.to!string).join(", ") ~ ")"; }
    assert(query(dialect, list(1000)).count(" IN (") == 1);
    immutable split = query(dialect, list(2001));
    assert(split.count(" IN (") == 3 && split.count(") OR ") == 2 && split.canFind("NOT (") && split.canFind("( 2000)"), split[$ - 60 .. $]);
    assert(query(new SQLiteDialect(), list(2001)).count(" IN (") == 1);
}
