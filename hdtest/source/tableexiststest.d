module tableexiststest;

import hibernated.core;

import testrunner : Test;
import hibernatetest : HibernateTest;

/// A table whose name matches `hdt_a_b` when `_` is a `LIKE` wildcard.
@Entity
@Table("hdt_axb")
class TableExistsDecoy {
    @Id
    long id;
    string name;
}

/// The table that must be created next to the decoy.
@Entity
@Table("hdt_a_b")
class TableExistsTarget {
    @Id
    long id;
    string name;
}

/// The table-exists check matches the table name exactly: `_` in a name doesn't match other tables (#134).
class TableExistsTest : HibernateTest {
    override EntityMetaData buildSchema() {
        return new SchemaInfoImpl!(TableExistsDecoy);
    }

    @Test("tableexists.underscore-is-no-wildcard")
    void underscoreIsNoWildcardTest() {
        // the decoy hdt_axb exists (created by setup); hdt_a_b must not
        DataSource ds = buildDataSource(connectionParams);
        {
            Connection conn = ds.getConnection();
            scope (exit)
                conn.close(); // back to the pool (one connection by default), which the session below uses
            {
                Statement stmt = conn.createStatement();
                scope (exit)
                    stmt.close();
                stmt.executeUpdate("DROP TABLE IF EXISTS hdt_a_b");
            }
            DBInfo target = new DBInfo(buildDialect(), new SchemaInfoImpl!(TableExistsTarget));
            assert(target.getExistingTables(conn).length == 0, "hdt_a_b reported as existing");
            target.updateDBSchema(conn, false, true);
            assert(target.getExistingTables(conn) == ["hdt_a_b"]);
        }

        // the new table works
        SessionFactory factory = new SessionFactoryImpl(new SchemaInfoImpl!(TableExistsTarget), buildDialect(), ds);
        scope (exit)
            factory.close();
        Session sess = factory.openSession();
        scope (exit)
            sess.close();
        TableExistsTarget t = new TableExistsTarget();
        t.id = 1;
        t.name = "target";
        sess.save(t);
        TableExistsTarget loaded = sess.createQuery("FROM TableExistsTarget WHERE id = 1").uniqueResult!TableExistsTarget();
        assert(loaded !is null && loaded.name == "target");
    }
}
