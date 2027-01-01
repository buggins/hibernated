module rowtypestest;

import std.conv : to;
import std.datetime : Date, DateTime, TimeOfDay;
import std.typecons : Nullable;
import std.variant : Variant;

import hibernated.core;

import testrunner : Test;
import hibernatetest : HibernateTest;

enum Mood { calm = 3, angry = 7 }

@Embeddable
class Measure {
    ulong amount;
    @Null Nullable!Date taken;
}

@Entity
class Holiday {
    @Id Date day;
    string title;
}

@Entity
class Sample {
    @Id long id;
    bool flag;
    byte int8;
    ubyte uint8;
    short int16;
    ushort uint16;
    int int32;
    uint uint32;
    long int64;
    ulong uint64;
    float single;
    double twice;
    string text;
    @Null String remark;
    DateTime moment;
    Date day;
    TimeOfDay clock;
    @Null byte[] signedData;
    @Null ubyte[] data;
    @Enumerated Mood mood;
    @Enumerated(EnumType.STRING) Mood moodName;
    @Null Nullable!int maybeNumber;
    @Null Nullable!ulong maybeBig;
    @Null Nullable!double maybeReal;
    @Null Nullable!DateTime maybeMoment;
    @Null Nullable!TimeOfDay maybeClock;
    @Null @Enumerated(EnumType.STRING) Nullable!Mood maybeMood;
    @Embedded Measure measure;
    @Null @ManyToOne Holiday holiday;

    this() { measure = new Measure(); }
}

/// The values of `listRows` and `uniqueRow` have the types of the properties on every database (#235)
class RowTypesTest : HibernateTest {
    override EntityMetaData buildSchema() {
        return new SchemaInfoImpl!(Sample, Measure, Holiday);
    }

    private void check(T)(Session sess, long id, string property, T expected) {
        Variant[] row = sess.createQuery("SELECT s." ~ property ~ " FROM Sample AS s WHERE s.id = :Id")
            .setParameter("Id", id).uniqueRow();
        assert(row.length == 1);
        assert(row[0].type == typeid(T), property ~ ": " ~ row[0].type.toString() ~ " instead of " ~ T.stringof);
        assert(row[0].get!T == expected, property ~ ": " ~ row[0].toString());
    }

    @Test("rowtypes.values")
    void valuesTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();

        Holiday h = new Holiday();
        h.day = Date(2024, 12, 25);
        h.title = "Christmas";
        sess.save(h);
        Sample s = new Sample();
        s.id = 1;
        s.flag = true;
        s.int8 = -5;
        s.uint8 = 200;
        s.int16 = -300;
        s.uint16 = 30_000; // PostgreSQL has no unsigned types
        s.int32 = -70_000;
        s.uint32 = 2_000_000_000;
        s.int64 = long.min + 1;
        s.uint64 = 9_000_000_000_000_000_000;
        s.single = 1.5;
        s.twice = 2; // a whole number
        s.text = "text";
        s.remark = "remark";
        s.moment = DateTime(2024, 1, 2, 3, 4, 5);
        s.day = Date(2024, 1, 2);
        s.clock = TimeOfDay(3, 4, 5);
        s.signedData = [1, -1];
        s.data = [0, 255];
        s.mood = Mood.angry;
        s.moodName = Mood.calm;
        s.maybeNumber = 10;
        s.maybeBig = 20;
        s.maybeReal = 0.25;
        s.maybeMoment = DateTime(2023, 1, 2, 0, 0, 0);
        s.maybeClock = TimeOfDay(0, 0, 1); // mysql-native fails to read 00:00:00
        s.maybeMood = Mood.angry;
        s.measure.amount = 10;
        s.measure.taken = Date(2022, 2, 3);
        s.holiday = h;
        sess.save(s);
        Sample empty = new Sample();
        empty.id = 2;
        empty.text = "x";
        empty.single = empty.twice = 0;
        empty.mood = empty.moodName = Mood.calm;
        empty.moment = DateTime(2024, 1, 1, 0, 0, 0);
        empty.day = Date(2024, 1, 1);
        sess.save(empty);

        check(sess, 1, "id", 1L);
        check(sess, 1, "flag", true);
        check(sess, 2, "flag", false);
        check(sess, 1, "int8", s.int8);
        check(sess, 1, "uint8", s.uint8);
        check(sess, 1, "int16", s.int16);
        check(sess, 1, "uint16", s.uint16);
        check(sess, 1, "int32", s.int32);
        check(sess, 1, "uint32", s.uint32);
        check(sess, 1, "int64", s.int64);
        check(sess, 1, "uint64", s.uint64);
        check(sess, 1, "single", s.single);
        check(sess, 1, "twice", s.twice);
        check(sess, 1, "text", s.text);
        check(sess, 1, "remark", "remark");
        check(sess, 1, "moment", s.moment);
        check(sess, 1, "day", s.day);
        check(sess, 1, "clock", s.clock);
        check(sess, 1, "signedData", s.signedData);
        check(sess, 1, "data", s.data);
        check(sess, 1, "mood", s.mood);
        check(sess, 1, "moodName", s.moodName);
        check(sess, 1, "maybeNumber", 10);
        check(sess, 1, "maybeBig", 20UL);
        check(sess, 1, "maybeReal", 0.25);
        check(sess, 1, "maybeMoment", s.maybeMoment.get);
        check(sess, 1, "maybeClock", s.maybeClock.get);
        check(sess, 1, "maybeMood", Mood.angry);
        check(sess, 1, "measure.amount", 10UL);
        check(sess, 1, "measure.taken", Date(2022, 2, 3));
        check(sess, 1, "holiday", h.day); // the key

        // a NULL is an empty Variant
        foreach (property; ["remark", "signedData", "data", "maybeNumber", "maybeBig", "maybeReal",
                "maybeMoment", "maybeClock", "maybeMood", "measure.taken", "holiday"]) {
            Variant[] row = sess.createQuery("SELECT s." ~ property ~ " FROM Sample AS s WHERE s.id = 2").uniqueRow();
            assert(row.length == 1 && !row[0].hasValue, property ~ ": " ~ row[0].toString());
        }

        // several properties, also of a joined object that isn't there
        Variant[][] rows = sess.createQuery("SELECT s.moodName, h.title, h.day, s.uint16 FROM Sample AS s "
            ~ "LEFT JOIN s.holiday AS h ORDER BY s.id").listRows();
        assert(rows.length == 2);
        assert(rows[0][0].get!Mood == Mood.calm && rows[0][1].get!string == "Christmas");
        assert(rows[0][2].get!Date == h.day && rows[0][3].get!ushort == 30_000);
        assert(!rows[1][1].hasValue && !rows[1][2].hasValue && rows[1][3].get!ushort == 0);

        version (USE_SQLITE) {
            // its columns take any number: one that doesn't fit is an error, not another number
            import ddbc.core : SQLException;
            import std.conv : ConvOverflowException;
            import std.exception : assertThrown;
            sess.doWork((Connection conn) {
                Statement stmt = conn.createStatement();
                scope(exit) stmt.close();
                stmt.executeUpdate("UPDATE sample SET int32 = 5000000000, maybe_number = 5000000000, mood = 5000000000 WHERE id = 2");
            });
            foreach (property; ["int32", "maybeNumber", "mood"])
                assertThrown!ConvOverflowException(
                    sess.createQuery("SELECT s." ~ property ~ " FROM Sample AS s WHERE s.id = 2").uniqueRow());
            assertThrown!SQLException(sess.refresh(empty)); // in an object, ddbc refuses it
        }
    }

    @Test("rowtypes.object")
    void objectTest() {
        // a query for objects gives all their columns, those of the objects that are read with them too
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        Variant[] row = sess.createQuery("SELECT h FROM Holiday AS h").uniqueRow();
        assert(row.length == 2 && row[0].get!Date == Date(2024, 12, 25) && row[1].get!string == "Christmas");
        row = sess.createQuery("SELECT s FROM Sample AS s LEFT JOIN FETCH s.holiday AS h WHERE s.id = 1").uniqueRow();
        TypeInfo[] types;
        foreach (value; row)
            types ~= value.type;
        assert(types == [typeid(long), typeid(bool), typeid(byte), typeid(ubyte), typeid(short), typeid(ushort), typeid(int),
            typeid(uint), typeid(long), typeid(ulong), typeid(float), typeid(double), typeid(string), typeid(string),
            typeid(DateTime), typeid(Date), typeid(TimeOfDay), typeid(byte[]), typeid(ubyte[]), typeid(Mood), typeid(Mood),
            typeid(int), typeid(ulong), typeid(double), typeid(DateTime), typeid(TimeOfDay), typeid(Mood),
            typeid(ulong), typeid(Date), typeid(Date), typeid(Date), typeid(string)], types.to!string);
        byte[] signedData = [1, -1];
        assert(sess.get!Sample(1L).signedData == signedData); // failed on MySQL
    }
}
