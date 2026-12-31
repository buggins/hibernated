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

/// Two tables that refer to each other (#174)
@Entity
class Ring1 {
    @Id
    long id;
    @ManyToOne
    Ring2 next;
}

/// ditto
@Entity
class Ring2 {
    @Id
    long id;
    @ManyToOne
    Ring1 next;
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
                stmt.executeUpdate(buildDialect().getDropTableSQL("hdt_a_b"));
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

    /// MySQL with `NO_BACKSLASH_ESCAPES`: the check still finds the table (and not the decoys), so a second
    /// `updateDBSchema` doesn't try to create it again (#163).
    @Test("tableexists.mysql-no-backslash-escapes")
    void mysqlNoBackslashEscapesTest() {
        version (USE_MYSQL) {
            if (cast(MySQLDialect) buildDialect() is null)
                return; // the "full" configuration runs SQLite
            DataSource ds = buildDataSource(connectionParams);
            Connection conn = ds.getConnection();
            scope (exit)
                conn.close();
            Statement stmt = conn.createStatement();
            scope (exit)
                stmt.close();
            string oldMode;
            // where table names are case-sensitive, a table differing only in case is another table
            bool caseSensitive;
            {
                ResultSet rs = stmt.executeQuery("SELECT @@SESSION.sql_mode, @@lower_case_table_names");
                scope (exit)
                    rs.close();
                rs.next();
                oldMode = rs.getString(1);
                caseSensitive = rs.getInt(2) == 0;
            }
            stmt.executeUpdate("SET SESSION sql_mode = CONCAT(@@SESSION.sql_mode, ',NO_BACKSLASH_ESCAPES')");
            // the pooled connection goes back to the pool: restore its mode
            scope (exit)
                stmt.executeUpdate("SET SESSION sql_mode = '" ~ oldMode ~ "'");
            stmt.executeUpdate("DROP TABLE IF EXISTS hdt_a_b");
            if (caseSensitive)
                stmt.executeUpdate("CREATE TABLE IF NOT EXISTS HDT_A_B (id INT)");
            scope (exit)
                if (caseSensitive)
                    stmt.executeUpdate("DROP TABLE IF EXISTS HDT_A_B");

            DBInfo target = new DBInfo(buildDialect(), new SchemaInfoImpl!(TableExistsTarget));
            // the decoys hdt_axb and (case-sensitive servers) HDT_A_B exist
            assert(target.getExistingTables(conn).length == 0, "hdt_a_b reported as existing");
            target.updateDBSchema(conn, false, true);
            assert(target.getExistingTables(conn) == ["hdt_a_b"], "hdt_a_b not found with NO_BACKSLASH_ESCAPES");
            target.updateDBSchema(conn, false, true); // finds it: no second CREATE TABLE
        }
    }

    /// HQL string literals match the stored text, also with MySQL's `NO_BACKSLASH_ESCAPES` (#217)
    @Test("literals.special-characters")
    void literalsTest() {
        import std.array : replace;
        import std.conv : to;

        Session sess = sessionFactory.openSession();
        scope (exit)
            sess.close();
        immutable texts = [`C:\temp`, `C:\\temp`, `\`, `ends with \`, `\'`, `it's`, `\n`, "a\nb", "a\tb\r\n", "\b", `\0`, "é\\ü"];
        foreach (i, text; texts) {
            auto row = new TableExistsDecoy();
            row.id = 100 + i;
            row.name = text;
            sess.save(row);
        }
        // each mode needs query texts of its own: a statement already prepared keeps the mode it was prepared in
        void check(string condition) {
            foreach (i, text; texts) {
                auto found = sess.createQuery("FROM TableExistsDecoy WHERE name='" ~ text.replace("'", "''") ~ "' AND " ~ condition).list!TableExistsDecoy();
                assert(found.length == 1 && found[0].id == 100 + i, "literal " ~ [text].to!string);
            }
        }
        check("id > 0");
        version (USE_MYSQL) {
            if (cast(MySQLDialect) buildDialect() is null)
                return; // the "full" configuration runs SQLite
            void execute(string sql) {
                sess.doWork((Connection conn) {
                    Statement stmt = conn.createStatement();
                    scope (exit)
                        stmt.close();
                    stmt.executeUpdate(sql);
                });
            }
            // an own connection setting: restored before the connection goes back to the pool
            execute("SET @old_mode = @@SESSION.sql_mode");
            execute("SET SESSION sql_mode = CONCAT(@@SESSION.sql_mode, ',NO_BACKSLASH_ESCAPES')");
            scope (exit)
                execute("SET SESSION sql_mode = @old_mode");
            check("id > 1");
        }
    }

    @Test("drop-tables.circular-references")
    void dropCircularTest() {
        DBInfo db = new DBInfo(buildDialect(), new SchemaInfoImpl!(Ring1, Ring2));
        DataSource ds = buildDataSource(connectionParams);
        Connection conn = ds.getConnection();
        scope (exit)
            conn.close();
        db.updateDBSchema(conn, false, true);
        db.updateDBSchema(conn, true, true); // without foreign keys, which updateDBSchema doesn't create
        version (USE_SQLITE) {
            // no ALTER TABLE ... ADD CONSTRAINT
        } else {
            Statement stmt = conn.createStatement();
            scope (exit)
                stmt.close();
            foreach (sql; db.getCreateIndexSQL())
                stmt.executeUpdate(sql);
        }
        db.updateDBSchema(conn, true, false);
        assert(db.getExistingTables(conn).length == 0);

        version (USE_MYSQL) {
            if (cast(MySQLDialect) buildDialect() is null)
                return; // the "full" configuration defines USE_MYSQL, too, but runs on SQLite
            // a table outside the schema that refers to one of its tables: still refused, nothing is left dangling.
            // Its name differs from ring2 only by an accent, which some collations ignore.
            Statement stmt2 = conn.createStatement();
            scope (exit)
                stmt2.close();
            db.updateDBSchema(conn, false, true);
            stmt2.executeUpdate("CREATE TABLE `r\u00efng2` (ring_fk BIGINT, CONSTRAINT hdt_outside_fk"
                    ~ " FOREIGN KEY (ring_fk) REFERENCES ring1 (id))");
            bool refused;
            try {
                db.updateDBSchema(conn, true, false);
            } catch (Exception e) {
                refused = true;
            }
            stmt2.executeUpdate("DROP TABLE `r\u00efng2`");
            assert(refused);
            // foreign keys made by hand, with names that need quoting
            db.updateDBSchema(conn, false, true); // the refused drop may have dropped one of the tables
            stmt2.executeUpdate("ALTER TABLE ring1 ADD CONSTRAINT `fk-ring1``ring2` FOREIGN KEY (ring2_fk) REFERENCES ring2 (id)");
            stmt2.executeUpdate("ALTER TABLE ring2 ADD CONSTRAINT `fk-ring2-ring1` FOREIGN KEY (ring1_fk) REFERENCES ring1 (id)");
            db.updateDBSchema(conn, true, false);
            assert(db.getExistingTables(conn).length == 0);
        }
    }
}
