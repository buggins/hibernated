/// What only Oracle does its own way: types, empty strings, dates, keys, literals. Other tests run on it as on every database.
module oracletest;

version (USE_ORACLE):

import std.algorithm : canFind, map, sort;
import std.array : array, join, replace, replicate;
import std.conv : to;
import std.datetime : Date, DateTime, TimeOfDay;
import std.exception : assertThrown;
import std.range : iota;
import std.typecons : Nullable;

import ddbc.core : Connection, SQLException, Statement;
import hibernated.core;

import testrunner : Test;
import hibernatetest : HibernateTest;

@Entity
class Numbers {
    @Id long id;
    byte b;
    ubyte ub;
    short s;
    ushort us;
    int i;
    uint ui;
    long l;
    ulong ul;
    float f;
    double d;
    bool yes;
    @Null Nullable!ulong none;
}

@Entity
class Texts {
    @Id @Generated int id;
    string text;
    @Null string optional;
    @Null @Column("code", 4000) string code;
    @Null @Column("long_text", 5000) string longText;
    @Null ubyte[] bytes;
    @Generated string note; // may be left out
    @Generated DateTime changed;
}

/// Names that need quotes: reserved words, and one that begins with `_`
@Entity @Table("level")
class Level {
    @Id @Generated ulong id;
    @Column("size") int size;
    @Column("_name") string name;
    @UniqueKey @Null @Column("comment") string comment;
}

@Entity
class LevelUser {
    @Id long id;
    @ManyToOne Level level;
}

/// Column names that Oracle reads as functions, and a table name that has no plain upper case
@Entity @Table("stra\u00dfe")
class Street {
    @Id int id;
    Date currentDate;
    @Column("sessiontimezone") string zone;
}

/// The primary key's column has an index already.
@Entity
class IndexedKey {
    @Id @UniqueKey int id;
    @Index int code;
    @UniqueKey @Null string mail;
}

@Entity
class Day {
    @Id Date day;
    string name;
    Shift[] shifts;
    @ManyToMany LazyCollection!Worker workers;
}

@Entity
class Slot {
    @Id TimeOfDay start;
    string name;
}

@Entity
class Shift {
    @Id long id;
    @ManyToOne Day day;
    @ManyToOne Slot slot;
    DateTime changed;
}

@Entity
class Worker {
    @Id long id;
    @ManyToMany LazyCollection!Day days;
}

class OracleTest : HibernateTest {
    override EntityMetaData buildSchema() {
        return new SchemaInfoImpl!(Numbers, Texts, Level, LevelUser, Street, IndexedKey, Day, Slot, Shift, Worker);
    }

    @Test("oracle.number-limits")
    void numbersTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        void fill(string limit)(Numbers n) {
            static foreach (name; ["b", "ub", "s", "us", "i", "ui", "l", "ul"])
                __traits(getMember, n, name) = mixin("typeof(n." ~ name ~ ")." ~ limit);
        }
        Numbers low = new Numbers();
        low.id = 1;
        fill!"min"(low);
        low.f = -1.5f;
        low.d = -double.max;
        sess.save(low);
        Numbers high = new Numbers();
        high.id = long.max;
        fill!"max"(high);
        high.f = float.max;
        high.d = double.min_normal;
        high.yes = true;
        high.none = ulong.max;
        sess.save(high);
        sess.clear();

        foreach (expected; [low, high]) {
            Numbers n = sess.get!Numbers(expected.id);
            static foreach (name; ["b", "ub", "s", "us", "i", "ui", "l", "ul", "f", "d", "yes"])
                assert(__traits(getMember, n, name) == __traits(getMember, expected, name), name);
            assert(n !is expected && n.none == expected.none);
        }
        assert(sess.createQuery("FROM Numbers WHERE ul = :V").setParameter("V", ulong.max).uniqueResult!Numbers().yes);
        assert(sess.createQuery("FROM Numbers WHERE yes").list!Numbers().length == 1);
        assert(sess.createQuery("FROM Numbers WHERE NOT yes").list!Numbers().length == 1);
        assert(sess.createQuery("FROM Numbers WHERE yes = :V").setParameter("V", true).list!Numbers().length == 1);
    }

    @Test("oracle.empty-strings-are-null")
    void emptyStringsTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        Texts t = new Texts();
        t.text = "";
        assertThrown!SQLException(sess.save(t));
        t.text = "text";
        t.optional = "";
        t.id = 0;
        sess.save(t);
        sess.clear();
        t = sess.createQuery("FROM Texts WHERE text = 'text' AND optional IS NULL").uniqueResult!Texts();
        assert(t.optional is null && t.note.length == 0 && t.changed == DateTime(1970, 1, 1));
        assert(sess.createQuery("FROM Texts WHERE optional = ''").list!Texts().length == 0);
    }

    @Test("oracle.literals-and-long-text")
    void textsTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        foreach (text; ["\u017e\u044f \U0001F600", "a\\\nb", "it's ? :x [x]_%"]) {
            Texts t = new Texts();
            t.text = text;
            t.longText = "\u044f".replicate(5000) ~ text;
            t.bytes = [0, 255, 7];
            sess.save(t);
            sess.clear();
            Texts[] found = sess.createQuery("FROM Texts WHERE text = '" ~ text.replace("'", "''") ~ "'").list!Texts();
            assert(found.length == 1 && found[0].id == t.id && found[0].text == t.text, text);
            assert(found[0].longText == t.longText && found[0].bytes == t.bytes);
        }
        // up to 4000 bytes it is compared as a string
        foreach (code; ["a".replicate(4000), "\u044f".replicate(2000), "'".replicate(4000)]) {
            Texts t = new Texts();
            t.text = "coded";
            t.code = code;
            sess.save(t);
            assert(sess.createQuery("FROM Texts WHERE code = '" ~ code.replace("'", "''") ~ "'").uniqueResult!Texts() is t);
        }
        assert(sess.createQuery("FROM Texts WHERE longText LIKE '" ~ "\u044f".replicate(3000) ~ "%'").list!Texts().length == 3);
    }

    @Test("oracle.quoted-names")
    void namesTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        foreach (i; 1 .. 4) {
            Level l = new Level();
            l.size = i;
            l.name = "n" ~ i.to!string;
            sess.save(l); // several without a comment
            assert(l.id == i);
        }
        assert(sess.createQuery("FROM Level WHERE size > 1 AND name LIKE 'n%' ORDER BY size DESC").list!Level()
            .map!(l => l.id).array == [3, 2]);
        Level preset = new Level();
        preset.id = 100;
        preset.name = "preset";
        preset.comment = "c";
        sess.save(preset);
        sess.clear();
        assert(sess.get!Level(100uL).comment == "c");
        Level same = new Level();
        same.name = "same";
        same.comment = "c";
        assertThrown!SQLException(sess.save(same)); // the comment is unique
        assert(sess.createQuery("FROM Level WHERE name = 'preset'").uniqueResult!Level() is sess.get!Level(100uL));
        // the tables are found, and not created again
        Connection conn = buildDataSource(connectionParams).getConnection();
        scope(exit) conn.close();
        sessionFactory.getDBMetaData().updateDBSchema(conn, false, true);
    }

    @Test("oracle.function-names")
    void functionNamesTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        Street s = new Street();
        s.id = 1;
        s.currentDate = Date(2001, 2, 3);
        s.zone = "z";
        sess.save(s);
        s.currentDate = Date(2002, 1, 1);
        s.zone = "changed";
        sess.refresh(s);
        assert(s.currentDate == Date(2001, 2, 3) && s.zone == "z");
        // the same without an alias
        Connection conn = buildDataSource(connectionParams).getConnection();
        scope(exit) conn.close();
        Statement stmt = conn.createStatement();
        scope(exit) stmt.close();
        auto rs = stmt.executeQuery("SELECT " ~ buildDialect().quoteIfNeeded("current_date") ~ " FROM stra\u00dfe");
        scope(exit) rs.close();
        assert(rs.next() && rs.getDate(1) == Date(2001, 2, 3));
        assert(sessionFactory.getDBMetaData().getExistingTables(conn).canFind("stra\u00dfe"));
    }

    @Test("oracle.indexes")
    void indexesTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        IndexedKey add(int id, string mail) {
            IndexedKey k = new IndexedKey();
            k.id = id;
            k.mail = mail;
            sess.save(k);
            return k;
        }
        add(1, null);
        add(2, null);
        add(3, "a");
        assertThrown!SQLException(add(4, "a"));
        assertThrown!SQLException(add(3, "b"));

        // a unique index for a column with one that allows duplicates: they are refused then, too
        foreach (id, code; [10: 5, 11: 6, 12: 6]) {
            IndexedKey k = new IndexedKey();
            k.id = id;
            k.code = code;
            sess.save(k);
        }
        void makeUnique() {
            sess.doWork((Connection conn) {
                Statement stmt = conn.createStatement();
                scope(exit) stmt.close();
                stmt.executeUpdate(buildDialect().getUniqueIndexSQL("indexed_key", "indexed_key_code", ["code"]));
            });
        }
        assertThrown!SQLException(makeUnique()); // there are duplicates
        foreach (k; sess.createQuery("FROM IndexedKey WHERE id < 10 OR id = 12").list!IndexedKey())
            sess.remove(k);
        makeUnique();
        makeUnique(); // nothing to do
        IndexedKey k = new IndexedKey();
        k.id = 13;
        k.code = 5;
        assertThrown!SQLException(sess.save(k));
    }

    /// Keys of all types that Oracle stores as DATE
    @Test("oracle.dates-and-times")
    void datesTest() {
        {
            Session sess = sessionFactory.openSession();
            scope(exit) sess.close();
            Slot slot = new Slot();
            slot.start = TimeOfDay(12, 30, 5);
            slot.name = "noon";
            sess.save(slot);
            Worker[] workers;
            foreach (i; 1 .. 4) {
                workers ~= new Worker();
                workers[$ - 1].id = i;
                sess.save(workers[$ - 1]);
            }
            foreach (i; 1 .. 3) {
                Day day = new Day();
                day.day = Date(2024, 1, i);
                day.name = "d" ~ i.to!string;
                day.workers = workers[0 .. i + 1];
                sess.save(day);
                Shift shift = new Shift();
                shift.id = i;
                shift.day = day;
                shift.slot = slot;
                shift.changed = DateTime(2024, 1, i, 10, 20, 30);
                sess.save(shift);
            }
            assert(sess.createQuery("FROM Slot").uniqueResult!Slot() is slot);
        }
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        Shift[] shifts = sess.createQuery("FROM Shift ORDER BY id").list!Shift();
        assert(shifts.length == 2 && shifts[0].slot.name == "noon" && shifts[1].slot is shifts[0].slot);
        assert(shifts[0].day.name == "d1" && shifts[1].day.name == "d2" && shifts[1].changed == DateTime(2024, 1, 2, 10, 20, 30));
        sess.clear();
        Day day = sess.get!Day(Date(2024, 1, 2));
        assert(day.shifts.length == 1 && day.shifts[0].day is day && day.workers.length == 3);
        // links are compared with the stored ones
        day.workers.get().length = 1;
        sess.update(day);
        sess.clear();
        day = sess.get!Day(Date(2024, 1, 2));
        assert(day.workers.get().map!(w => w.id).array == [1]);
        assert(sess.get!Worker(1L).days.get().map!(d => d.day).array.sort.array == [Date(2024, 1, 1), Date(2024, 1, 2)]);

        size_t count(string condition) {
            return sess.createQuery("FROM Shift WHERE " ~ condition).list!Shift().length;
        }
        assert(count("changed > '2024-01-02'") == 1 && count("changed = '2024-01-02 10:20:30'") == 1);
        assert(count("changed < '2024-01-02 10:20:30.5'") == 2 && count("changed BETWEEN '2024-01-01' AND '2024-01-02'") == 1);
        assert(count("day = '2024-01-02'") == 1 && count("slot = '12:30:05'") == 2 && count("day.day IN ('2024-01-02', '2024-01-03')") == 1);
        assert(sess.createQuery("FROM Shift WHERE changed = :T").setParameter("T", DateTime(2024, 1, 1, 10, 20, 30))
            .uniqueResult!Shift().id == 1);
        assert(sess.createQuery("FROM Slot WHERE start = :T").setParameter("T", TimeOfDay(12, 30, 5)).list!Slot().length == 1);
    }

    /// More values than a list may have before 23ai
    /// The driver reads 10 as 1 with the scale -1: the session finds the object it holds all the same.
    @Test("oracle.keys-in-session")
    void keysInSessionTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        foreach (id; [10L, 11L, 5000L, 1_000_000_000_000_000_000L, -20L]) {
            Worker w = new Worker();
            w.id = id;
            sess.save(w);
            assert(sess.createQuery("FROM Worker WHERE id = :I").setParameter("I", id).uniqueResult!Worker() is w, id.to!string);
            sess.remove(w);
        }
        // and as a foreign key
        Level l = new Level();
        l.id = 500;
        l.name = "held";
        sess.save(l);
        LevelUser user = new LevelUser();
        user.id = 30;
        user.level = l;
        sess.save(user);
        assert(sess.createQuery("FROM LevelUser").uniqueResult!LevelUser() is user && user.level is l);
        sess.clear();
        assert(sess.createQuery("FROM LevelUser").uniqueResult!LevelUser().level is sess.get!Level(500uL));
        sess.remove(sess.get!LevelUser(30L));
        sess.remove(sess.get!Level(500uL));
    }

    @Test("oracle.long-in-list")
    void longListTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        foreach (id; [5000, 7500, 9000]) {
            Worker w = new Worker();
            w.id = id;
            sess.save(w);
        }
        immutable list = iota(5000, 7501).map!(i => i.to!string).join(", ");
        assert(sess.createQuery("FROM Worker WHERE id IN (" ~ list ~ ")").list!Worker().length == 2);
        assert(sess.createQuery("FROM Worker WHERE id >= 5000 AND NOT id IN (" ~ list ~ ")").uniqueResult!Worker().id == 9000);
    }

    @Test("oracle.paging")
    void pagingTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        foreach (i; 0 .. 4) {
            Texts t = new Texts();
            t.text = "paged";
            sess.save(t);
        }
        Query query(string order = "") { return sess.createQuery("FROM Texts WHERE text = 'paged'" ~ order); }
        assert(query().setMaxResults(3).list!Texts().length == 3);
        assert(query(" ORDER BY id").setFirstResult(3).list!Texts().length == 1);
        assert(query().setFirstResult(1).setMaxResults(2).list!Texts().length == 2);
        assert(query().setMaxResults(0).list!Texts().length == 0);
        // two columns with the same name
        Slot slot = new Slot();
        slot.start = TimeOfDay(1, 0, 0);
        slot.name = "s";
        sess.save(slot);
        Day day = new Day();
        day.day = Date(2020, 1, 1);
        day.name = "d";
        sess.save(day);
        foreach (id; [100, 101]) {
            Shift shift = new Shift();
            shift.id = id;
            shift.day = day;
            shift.slot = slot;
            sess.save(shift);
        }
        Query shifts() {
            return sess.createQuery("FROM Shift AS s LEFT JOIN FETCH s.day AS d LEFT JOIN FETCH s.slot AS l WHERE s.id >= 100 ORDER BY s.id");
        }
        assert(shifts().setMaxResults(1).uniqueResult!Shift().id == 100);
        assert(shifts().setFirstResult(1).setMaxResults(5).uniqueResult!Shift().day is day);
        assert(sess.createQuery("SELECT d.name, l.name FROM Shift AS s LEFT JOIN s.day AS d LEFT JOIN s.slot AS l WHERE s.id >= 100")
            .setMaxResults(1).listRows().length == 1);
    }
}
