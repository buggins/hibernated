module enumtest;

import std.algorithm : canFind, map;
import std.array : array;
import std.exception : assertThrown, collectExceptionMsg;
import std.typecons : Nullable;
import std.variant : Variant;

import hibernated.core;

import testrunner : Test;
import hibernatetest : HibernateTest;

enum Status { draft, inReview = 5, published }
enum Severity : ubyte { low = 1, high = 200 }
enum Balance : long { debt = long.min + 1, none = 0, huge = long.max }
enum Colour : string { red = "#f00", green = "#0f0" }
enum Access { read = 1, write = 2, admin = 4 }

@Embeddable
class Review {
    @Enumerated(EnumType.STRING) Status before;
    @Enumerated Status after;
}

@Entity
class Ticket {
    @Id long id;
    @Column Status byColumn; // ORDINAL
    @Enumerated(EnumType.STRING) @Column("state_name", 20) Status byName;
    @Enumerated(EnumType.ORDINAL) Severity severity = Severity.low;
    @Enumerated Balance balance = Balance.none;
    @Enumerated(EnumType.STRING) Colour colour;
    @Enumerated Nullable!Status maybe;
    @Enumerated(EnumType.STRING) Nullable!Status maybeName;
    @Enumerated Access access = Access.read;
    Review review;
    Status notMapped; // no annotation

    private Status _hidden;
    @Enumerated(EnumType.STRING) Status getHidden() { return _hidden; }
    void setHidden(Status value) { _hidden = value; }
    @Enumerated(EnumType.ORDINAL) void getHidden(int) {} // not the getter

    @Enumerated @Generator("enumtest.Status.published") Status generated;

    this() { review = new Review(); }
}

/// Enum properties, by value and by name (#24)
class EnumTest : HibernateTest {
    override EntityMetaData buildSchema() {
        return new SchemaInfoImpl!(Ticket, Review);
    }

    private long[] ids(Session sess, string where, void delegate(Query) set = null) {
        Query q = sess.createQuery("SELECT t FROM Ticket AS t WHERE " ~ where ~ " ORDER BY t.id");
        if (set !is null)
            set(q);
        return q.list!Ticket().map!(t => t.id).array;
    }

    @Test("enum.save-load-query")
    void saveLoadQueryTest() {
        {
            Session sess = sessionFactory.openSession();
            scope(exit) sess.close();
            Ticket t = new Ticket();
            t.id = 1; // the defaults
            sess.save(t);
            t = new Ticket();
            t.id = 2;
            t.byColumn = Status.published;
            t.byName = Status.inReview;
            t.severity = Severity.high;
            t.balance = Balance.huge;
            t.colour = Colour.green;
            t.maybe = Status.inReview;
            t.maybeName = Status.published;
            t.access = Access.read | Access.admin; // no member
            t.review.before = Status.published;
            t.review.after = Status.inReview;
            t.notMapped = Status.published;
            t.generated = Status.inReview;
            t.setHidden(Status.inReview);
            sess.save(t);
            t = new Ticket();
            t.id = 3;
            t.balance = Balance.debt;
            sess.save(t);
        }
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        Ticket t = sess.get!Ticket(1L);
        assert(t.byColumn == Status.draft && t.byName == Status.draft && t.severity == Severity.low);
        assert(t.balance == Balance.none && t.colour == Colour.red && t.maybe.isNull && t.maybeName.isNull);
        assert(t.generated == Status.published);
        assert(t.access == Access.read && t.review.before == Status.draft && t.getHidden == Status.draft);
        t = sess.get!Ticket(2L);
        assert(t.byColumn == Status.published && t.byName == Status.inReview && t.severity == Severity.high);
        assert(t.balance == Balance.huge && t.colour == Colour.green);
        assert(t.maybe.get == Status.inReview && t.maybeName.get == Status.published);
        assert(t.access == (Access.read | Access.admin));
        assert(t.review.before == Status.published && t.review.after == Status.inReview);
        assert(t.generated == Status.inReview);
        assert(t.notMapped == Status.draft && t.getHidden == Status.inReview);
        assert(sess.get!Ticket(3L).balance == Balance.debt);

        // what is in the database
        Variant[][] rows = sess.createQuery(
            "SELECT t.byColumn, t.byName, t.colour, t.hidden FROM Ticket AS t WHERE t.id = 2").listRows();
        assert(rows.length == 1 && rows[0][0].get!Status == Status.published);
        assert(rows[0][1].get!Status == Status.inReview && rows[0][2].get!Colour == Colour.green);
        assert(rows[0][3].get!Status == Status.inReview);

        // the values of a row as parameters
        assert(ids(sess, "t.byColumn = :s", q => cast(void) q.setParameter("s", rows[0][0])) == [2]);
        assert(ids(sess, "t.byName = :s", q => cast(void) q.setParameter("s", rows[0][1])) == [2]);
        assert(ids(sess, "t.colour = :s", q => cast(void) q.setParameter("s", rows[0][2])) == [2]);
        assertThrown!HibernatedException(ids(sess, "t.colour = :s", q => cast(void) q.setParameter("s", rows[0][0])));

        // a parameter is compared as the property is stored
        void both(Query q) { q.setParameter("s", Status.inReview); }
        assert(ids(sess, "t.byName = :s", q => both(q)) == [2]);
        assert(ids(sess, "(:s) = (t.byName)", q => both(q)) == [2]);
        assert(ids(sess, "t.byColumn > :s AND t.byName = :s AND t.maybe = :s", q => both(q)) == [2]);
        assert(ids(sess, "t.review.after = :s OR t.review.before = :s", q => both(q)) == [2]);
        assert(ids(sess, "t.hidden <> :s", q => both(q)) == [1, 3]);
        assert(ids(sess, "t.byName IN (:s, :d)", (Query q) { both(q); q.setParameter("d", Status.draft); }) == [1, 2, 3]);
        assert(ids(sess, "t.byColumn BETWEEN :s AND :p",
            (Query q) { both(q); q.setParameter("p", Status.published); }) == [2]);
        assert(ids(sess, "t.colour = :c", q => cast(void) q.setParameter("c", Colour.green)) == [2]);
        assert(ids(sess, "t.severity = :v", q => cast(void) q.setParameter("v", Severity.high)) == [2]);
        version (USE_CLICKHOUSE) {} else { // 23.8 has no columns in an IN list, and can't compare a number with a NULL parameter
            assert(ids(sess, "t.maybe = :m", q => cast(void) q.setParameter("m", Nullable!Status.init)) == []);
            assert(ids(sess, ":s IN (t.byColumn, t.maybe)", q => both(q)) == [2]);
            assert(ids(sess, ":s IN (t.byName, t.hidden)", q => both(q)) == [2]);
        }
        assert(ids(sess, "t.maybe = :m", q => cast(void) q.setParameter("m", t.maybe)) == [2]);
        assert(ids(sess, "t.maybeName = :m", q => cast(void) q.setParameter("m", t.maybeName)) == [2]);
        // the stored values
        assert(ids(sess, "t.byName = 'inReview' AND t.byColumn = 6") == [2]);
        assert(ids(sess, "t.byName = :n", q => cast(void) q.setParameter("n", "inReview")) == [2]);
        assert(ids(sess, "t.maybe IS NULL AND t.maybeName IS NULL") == [1, 3]);
        // not compared with an enum property: the number or the name is needed
        assertThrown!QueryParameterException(ids(sess, "t.id = :s", q => cast(void) q.setParameter("s", Severity.low)));
        assertThrown!QueryParameterException(ids(sess, "t.id = :s", q => cast(void) q.setParameter("s", rows[0][0])));
        assert(ids(sess, "t.id = :s", q => cast(void) q.setParameter("s", cast(int) Severity.low)) == [1]);
        // another enum
        assertThrown!QueryParameterException(ids(sess, "t.byName = :s",
            q => cast(void) q.setParameter("s", Severity.low)));

        // update, also to NULL
        t = sess.get!Ticket(2L);
        t.byName = Status.published;
        t.maybeName = Nullable!Status.init;
        sess.update(t);
        sess.clear();
        t = sess.get!Ticket(2L);
        assert(t.byName == Status.published && t.maybeName.isNull && t.maybe.get == Status.inReview);
    }

    @Test("enum.no-member")
    void noMemberTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        Ticket t = new Ticket();
        t.id = 10;
        t.byName = cast(Status) 77;
        assertThrown!HibernatedException(sess.save(t));
        t.byName = Status.draft;
        sess.save(t);
        // a name that the enum doesn't have (any more)
        {
            Connection conn = buildDataSource(connectionParams).getConnection();
            scope(exit) conn.close();
            Statement stmt = conn.createStatement();
            scope(exit) stmt.close();
            version (USE_CLICKHOUSE)
                stmt.executeUpdate("ALTER TABLE ticket UPDATE state_name = 'gone' WHERE id = 10 SETTINGS mutations_sync = 1");
            else
                stmt.executeUpdate("UPDATE ticket SET state_name = 'gone' WHERE id = 10");
        }
        sess.clear();
        immutable msg = collectExceptionMsg(sess.get!Ticket(10L));
        assert(msg.canFind("Status has no member 'gone'"), msg);
    }
}
