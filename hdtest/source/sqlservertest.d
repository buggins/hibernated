/// What only SQL Server does its own way: types, IDENTITY keys, literals, paging. Other tests run on it as on every database.
module sqlservertest;

version (USE_MSSQL):

import std.array : replicate;
import std.datetime : TimeOfDay;
import std.exception : assertThrown;
import std.typecons : Nullable;

import ddbc.core : SQLException;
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
    @Column("long_text", 5000) string longText;
    @Null ubyte[] bytes;
}

@Entity
class BigKey {
    @Id @Generated ulong id;
    string name;
}

@Entity
class BigKeyUser {
    @Id long id;
    @ManyToOne BigKey key;
}

@Embeddable
class TwoTexts {
    string country;
    string code;
    override bool opEquals(Object o) const {
        auto other = cast(const TwoTexts) o;
        return other !is null && country == other.country && code == other.code;
    }
    override size_t toHash() const nothrow @safe {
        return hashOf(code, hashOf(country));
    }
}

@Entity
class TextKeyed {
    @EmbeddedId TwoTexts id;
    bool active;
    bool maybe;
}

@Entity
class LongTag {
    @Id string id;
    @ManyToMany LazyCollection!LongPage pages;
}

@Entity
class LongPage {
    @Id string id;
    @ManyToMany LazyCollection!LongTag tags;
}

@Entity
class Slot {
    @Id TimeOfDay start;
    string name;
}

@Entity
class Booking {
    @Id long id;
    @ManyToOne Slot slot;
}

class SQLServerTest : HibernateTest {
    override EntityMetaData buildSchema() {
        return new SchemaInfoImpl!(Numbers, Texts, BigKey, BigKeyUser, TwoTexts, TextKeyed, LongTag, LongPage,
            Slot, Booking);
    }

    @Test("sqlserver.number-limits")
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
        high.id = 2;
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
        assert(sess.createQuery("FROM Numbers WHERE ul = :V").setParameter("V", ulong.max).list!Numbers().length == 1);
    }

    @Test("sqlserver.literals-and-long-text")
    void textsTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        foreach (text; ["\u017e\u044f \U0001F600", "a\\\nb", "a\\\r\nb", "\\\\\n", "it''s [x]_%"]) {
            Texts t = new Texts();
            t.text = text == "it''s [x]_%" ? "it's [x]_%" : text;
            t.longText = "\u044f".replicate(5000);
            t.bytes = [0, 255, 7];
            sess.save(t);
            sess.clear();
            Texts[] found = sess.createQuery("FROM Texts WHERE text = '" ~ text ~ "'").list!Texts();
            assert(found.length == 1 && found[0].id == t.id && found[0].text == t.text, text);
            assert(found[0].longText == t.longText && found[0].bytes == t.bytes);
        }
    }

    @Test("sqlserver.long-literal")
    void longLiteralTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        Texts t = new Texts();
        t.text = "long literal";
        t.longText = "a".replicate(3000) ~ "\\\n" ~ "b".replicate(3000);
        sess.save(t);
        assert(sess.createQuery("FROM Texts WHERE longText = '" ~ t.longText ~ "'").list!Texts().length == 1);
    }

    /// Keys of 1020 bytes are too long for a clustered index.
    @Test("sqlserver.long-keys")
    void longKeysTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        TextKeyed row(bool active) {
            TextKeyed k = new TextKeyed();
            k.id = new TwoTexts();
            k.id.country = "c".replicate(255);
            k.id.code = active ? "d".replicate(255) : "e";
            k.active = active;
            k.maybe = active;
            return k;
        }
        sess.save(row(true));
        sess.save(row(false));
        sess.clear();
        assertThrown!SQLException(sess.save(row(true))); // the key is unique
        // boolean properties as conditions
        size_t count(string condition) {
            return sess.createQuery("FROM TextKeyed WHERE " ~ condition).list!TextKeyed().length;
        }
        assert(count("active") == 1 && count("NOT active") == 1 && count("(active)") == 1);
        assert(count("active OR NOT maybe") == 2 && count("maybe AND active") == 1 && count("NOT (active OR maybe)") == 1);
        assert(count("active = maybe") == 2);

        LongTag tag = new LongTag();
        tag.id = "t".replicate(255);
        sess.save(tag);
        LongPage page = new LongPage();
        page.id = "p".replicate(255);
        page.tags = [tag];
        sess.save(page);
        sess.clear();
        assert(sess.get!LongPage(page.id).tags.length == 1);
    }

    @Test("sqlserver.time-key")
    void timeKeyTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        Slot slot = new Slot();
        slot.start = TimeOfDay(12, 30, 5);
        slot.name = "lunch";
        sess.save(slot);
        Booking booking = new Booking();
        booking.id = 1;
        booking.slot = slot;
        sess.save(booking);
        assert(sess.createQuery("FROM Slot").uniqueResult!Slot() is slot);
        sess.clear();
        assert(sess.get!Booking(1).slot.name == "lunch");
    }

    /// IDENTITY_INSERT is on only for an insert with a key, also after one that fails.
    @Test("sqlserver.preset-keys")
    void presetKeysTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        BigKey add(ulong id, bool persist = false) {
            BigKey k = new BigKey();
            k.id = id;
            k.name = "k";
            if (persist)
                sess.persist(k);
            else
                sess.save(k);
            return k;
        }
        assert(add(0).id == 1);
        add(100);
        assert(add(0).id == 101);
        assertThrown!SQLException(add(100));
        assert(add(0).id > 101);
        add(200, true);
        Transaction tx = sess.beginTransaction();
        add(300);
        immutable generated = add(0).id;
        assert(generated == 301);
        tx.rollback();
        assert(sess.createQuery("FROM BigKey WHERE id >= 300").list!BigKey().length == 0);
    }

    /// The session recognizes the objects it holds by their DECIMAL keys.
    @Test("sqlserver.unsigned-key-in-session")
    void unsignedKeyTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        BigKey k = new BigKey();
        k.name = "held";
        sess.save(k);
        assert(sess.createQuery("FROM BigKey WHERE name = 'held'").uniqueResult!BigKey() is k);
        BigKeyUser user = new BigKeyUser();
        user.id = 1;
        user.key = k;
        sess.save(user);
        sess.clear();
        user = sess.get!BigKeyUser(1);
        assert(user.key.name == "held" && user.key.id == k.id);
        assert(sess.createQuery("FROM BigKey WHERE name = 'held'").uniqueResult!BigKey() is user.key);
        foreach (ulong id; [1000, 50_001, 70_000]) {
            BigKey preset = new BigKey();
            preset.id = id;
            preset.name = "preset";
            sess.save(preset);
            assert(sess.createQuery("FROM BigKey WHERE id = :I").setParameter("I", id).uniqueResult!BigKey() is preset);
            sess.remove(preset);
        }
    }

    @Test("sqlserver.paging-without-order")
    void pagingTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        foreach (i; 0 .. 4) {
            Texts t = new Texts();
            t.text = "paged";
            t.longText = "short"; // and no bytes: a NULL in a binary column
            sess.save(t);
        }
        Query query() { return sess.createQuery("FROM Texts WHERE text = 'paged'"); }
        assert(query().setMaxResults(3).list!Texts().length == 3);
        assert(query().setFirstResult(3).list!Texts().length == 1);
        assert(query().setMaxResults(0).list!Texts().length == 0);
    }
}
