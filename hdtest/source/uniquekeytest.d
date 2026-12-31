module uniquekeytest;

import std.exception : assertThrown;

import hibernated.core;

import testrunner : Test;
import hibernatetest : HibernateTest;

@Entity
class BadgeOwner {
    @Id long id;
    string name;
}

/// Used twice in one table: each use needs its own index, on its own column
@Embeddable
class BadgeCode {
    @UniqueKey int serial;
    int series;
}

@Entity
class Badge {
    @Id long id;
    @UniqueKey string label;
    @UniqueKey("badge_mail_uq") @Null string mail;
    @ManyToOne @JoinColumn("owner_fk") @UniqueKey("badge_owner_uq") BadgeOwner owner;
    @Index string city;
    @Index("badge_issuer") @ManyToOne @JoinColumn("issuer_fk") BadgeOwner issuer;
    BadgeCode code;
    @Embedded("old") BadgeCode oldCode;
}

/// `@UniqueKey` columns get a unique index with their table (#37). ClickHouse has none.
class UniqueKeyTest : HibernateTest {
    override EntityMetaData buildSchema() {
        return new SchemaInfoImpl!(BadgeOwner, Badge, BadgeCode);
    }

    private static Badge badge(long id, BadgeOwner owner) {
        Badge b = new Badge();
        b.id = id;
        b.label = "label " ~ cast(char)('a' + id);
        b.owner = owner;
        b.city = "Lisbon"; // the same for all
        b.issuer = owner;
        b.code = new BadgeCode();
        b.code.serial = cast(int) id;
        b.oldCode = new BadgeCode();
        b.oldCode.serial = cast(int) id;
        return b;
    }

    /// Saves a badge that repeats a value of the first one.
    private void saveDuplicate(Badge b) {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        version (USE_CLICKHOUSE)
            sess.save(b);
        else
            assertThrown!Exception(sess.save(b));
    }

    @Test("uniquekey.duplicates-are-refused")
    void duplicatesTest() {
        BadgeOwner[] owners;
        {
            Session sess = sessionFactory.openSession();
            scope(exit) sess.close();
            foreach (long id; 0 .. 7) {
                owners ~= new BadgeOwner();
                owners[$ - 1].id = id + 1;
                owners[$ - 1].name = "owner";
                sess.save(owners[$ - 1]);
            }
            // equal values in columns without the annotation, and several NULLs in one with it
            sess.save(badge(1, owners[0]));
            sess.save(badge(2, owners[1]));
            Badge withMail = badge(3, owners[2]);
            withMail.mail = "x@example.com";
            sess.save(withMail);
        }
        Badge b = badge(4, owners[3]);
        b.label = "label b"; // as badge 1
        saveDuplicate(b);
        b = badge(5, owners[4]);
        b.mail = "x@example.com";
        saveDuplicate(b);
        b = badge(6, owners[0]);
        saveDuplicate(b);
        b = badge(7, owners[5]);
        b.code.serial = 1;
        saveDuplicate(b);
        b = badge(8, owners[6]);
        b.oldCode.serial = 1;
        saveDuplicate(b);

        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        version (USE_CLICKHOUSE)
            enum expected = 8;
        else
            enum expected = 3;
        assert(sess.createQuery("FROM Badge").list!Badge().length == expected);
    }

    /// @Index: created with the table, and duplicates are fine (#28)
    @Test("index.created")
    void indexTest() {
        Connection conn = buildDataSource(connectionParams).getConnection();
        scope(exit) conn.close();
        Statement stmt = conn.createStatement();
        scope(exit) stmt.close();
        version (USE_SQLITE)
            enum query = "SELECT count(*) FROM sqlite_master WHERE type = 'index' AND name IN ('badge_city_index', 'badge_issuer')";
        else version (USE_MYSQL)
            enum query = "SELECT count(*) FROM information_schema.statistics WHERE table_schema = database()"
                ~ " AND non_unique = 1 AND index_name IN ('badge_city_index', 'badge_issuer')";
        else version (USE_PGSQL)
            enum query = "SELECT count(*) FROM pg_indexes WHERE indexname IN ('badge_city_index', 'badge_issuer')";
        else version (USE_MSSQL)
            enum query = "SELECT count(*) FROM sys.indexes WHERE is_unique = 0 AND name IN ('badge_city_index', 'badge_issuer')";
        else version (USE_ORACLE)
            enum query = "SELECT count(*) FROM user_indexes WHERE uniqueness = 'NONUNIQUE'"
                ~ " AND index_name IN ('BADGE_CITY_INDEX', 'BADGE_ISSUER')";
        else // none
            enum query = "SELECT 2 + count() FROM system.data_skipping_indices WHERE table = 'badge'";
        auto rs = stmt.executeQuery(query);
        scope(exit) rs.close();
        assert(rs.next() && rs.getLong(1) == 2);
    }

    @Test("uniquekey.existing-tables")
    void existingTablesTest() {
        // nothing to create: the indexes exist too, and creating them again would fail
        DataSource ds = buildDataSource(connectionParams);
        Connection conn = ds.getConnection();
        scope(exit) conn.close();
        sessionFactory.getDBMetaData().updateDBSchema(conn, false, true);
    }
}
