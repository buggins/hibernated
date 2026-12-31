module relationkeytest;

import std.algorithm : canFind, filter, map, sort;
import std.array : array;
import std.conv : to;
import std.datetime : Date, days;

import hibernated.core;

import testrunner : Test;
import hibernatetest : dateLiteral, HibernateTest;

// A many-to-many relation between entities keyed by strings and by dates. The join-table statements used to write
// the keys into the SQL: string keys quoted only by doubling ', so a backslash broke them on MySQL and ClickHouse
// (a key ending in \ ran the literal on into the statement), and date keys as Phobos text ('2019-Sep-15') that
// matches no stored value (#122).
@Entity
class Label {
    @Id
    string name;
    int weight;
    @ManyToMany
    LazyCollection!Holiday holidays;
}

@Entity
class Holiday {
    @Id
    Date day;
    string title;
    @ManyToMany
    LazyCollection!Label labels;
}

// A many-to-one reference to an entity keyed by a date: SQLite returns the foreign key as text, which the relation
// loader's key map must match with the Date key of the loaded entity (#122).
@Entity
class Visit {
    @Id
    long id;
    Holiday holiday;
}

// @ManyToMany arrays, loaded with their owner (#97); only Shop knows about the opening days
@Entity
class Shop {
    @Id
    string name;
    @ManyToMany
    OpenDay[] days;
}

@Entity
class OpenDay {
    @Id
    Date day;
}

// References to entities keyed by strings and dates, eager and lazy (#184)
@Entity
class Booking {
    @Id
    long id;
    string note;
    Label label;
    Lazy!Holiday holiday;
    @ManyToOne @JoinColumn("second_fk")
    Lazy!Label second;
}

@Entity
class Depot {
    @Id
    string name;
    @OneToMany("depot")
    Truck[] trucks;
    @OneToMany("home")
    Van[] vans;
}

@Entity
class Truck {
    @Id
    long id;
    int weight;
    Lazy!Depot depot;
}

@Entity
class Van {
    @Id
    long id;
    int weight;
    Depot home;
}

class RelationKeyTest : HibernateTest {
    // ' and \ in every position that matters, including a key that ends in a backslash
    enum quoteName = "O'Brien";
    enum dirName = "C:\\dir\\";
    enum escapedQuoteName = "a\\'b";

    override
    EntityMetaData buildSchema() {
        return new SchemaInfoImpl!(Label, Holiday, Visit, Shop, OpenDay, Booking, Depot, Truck, Van);
    }

    private static string[] labelNames(Holiday h) {
        return h.labels.get().map!(l => l.name).array.sort.array;
    }

    private static Date[] holidayDays(Label l) {
        return l.holidays.get().map!(h => h.day).array.sort.array;
    }

    @Test("relationkeys.string-and-date-keys")
    void stringAndDateKeysTest() {
        immutable Date d1 = Date(2019, 9, 15); // an immutable key: ddbc binds it as a Date since 0.17 (buggins/ddbc#238)
        Date d2 = Date(1901, 2, 3);
        {
            Session sess = sessionFactory.openSession();
            scope(exit) sess.close();
            Holiday h1 = new Holiday();
            h1.day = d1;
            h1.title = "one";
            sess.save(h1);
            Holiday h2 = new Holiday();
            h2.day = d2;
            h2.title = "two";
            sess.save(h2);

            Label l1 = new Label();
            l1.name = quoteName;
            l1.holidays = [h1, h2];
            sess.save(l1);
            Label l2 = new Label();
            l2.name = dirName;
            l2.holidays = [h1];
            sess.save(l2);
            Label l3 = new Label();
            l3.name = escapedQuoteName;
            l3.holidays = [h2];
            sess.save(l3);
        }
        {
            // a new session: read from the database, not from the session cache
            Session sess = sessionFactory.openSession();
            scope(exit) sess.close();
            Label l1 = sess.get!Label(quoteName);
            assert(l1 !is null);
            assert(holidayDays(l1) == [d2, d1], to!string(holidayDays(l1)));
            Label l2 = sess.get!Label(dirName);
            assert(l2 !is null);
            assert(holidayDays(l2) == [d1], to!string(holidayDays(l2)));
            Holiday h1 = sess.get!Holiday(d1);
            assert(h1 !is null);
            assert(labelNames(h1) == [quoteName, dirName].sort.array, to!string(labelNames(h1)));
            Holiday h2 = sess.get!Holiday(d2);
            assert(h2 !is null);
            assert(labelNames(h2) == [quoteName, escapedQuoteName].sort.array, to!string(labelNames(h2)));

            // update: l1 loses d2, l2 gains d2
            l1.holidays = [h1];
            l1.weight = 1;
            sess.update(l1);
            l2.holidays = [h1, h2];
            l2.weight = 2;
            sess.update(l2);
        }
        {
            Session sess = sessionFactory.openSession();
            scope(exit) sess.close();
            Label l1 = sess.get!Label(quoteName);
            assert(l1 !is null);
            assert(holidayDays(l1) == [d1], to!string(holidayDays(l1)));
            Label l2 = sess.get!Label(dirName);
            assert(l2 !is null);
            assert(holidayDays(l2) == [d2, d1], to!string(holidayDays(l2)));
            Holiday h2 = sess.get!Holiday(d2);
            assert(h2 !is null);
            assert(labelNames(h2) == [dirName, escapedQuoteName].sort.array, to!string(labelNames(h2)));

            // removing an entity deletes its join-table rows
            sess.remove(l2);
        }
        {
            Session sess = sessionFactory.openSession();
            scope(exit) sess.close();
            assert(sess.get!Label(dirName) is null);
            Holiday h1 = sess.get!Holiday(d1);
            assert(h1 !is null);
            assert(labelNames(h1) == [quoteName], to!string(labelNames(h1)));
            Holiday h2 = sess.get!Holiday(d2);
            assert(h2 !is null);
            assert(labelNames(h2) == [escapedQuoteName], to!string(labelNames(h2)));
            foreach (name; [quoteName, escapedQuoteName])
                sess.remove(sess.get!Label(name));
            foreach (day; [d1, d2])
                sess.remove(sess.get!Holiday(day));
        }
    }

    @Test("relationkeys.many-to-one-date-key")
    void manyToOneDateKeyTest() {
        Date day = Date(2020, 2, 29);
        {
            Session sess = sessionFactory.openSession();
            scope(exit) sess.close();
            Holiday h = new Holiday();
            h.day = day;
            h.title = "leap";
            sess.save(h);
            Visit v = new Visit();
            v.id = 1;
            v.holiday = h;
            sess.save(v);
        }
        {
            Session sess = sessionFactory.openSession();
            scope(exit) sess.close();
            Visit v = sess.get!Visit(1L);
            assert(v !is null);
            assert(v.holiday !is null, "the many-to-one reference to a date-keyed entity wasn't loaded");
            assert(v.holiday.day == day);
            sess.remove(v);
            sess.remove(v.holiday);
        }
    }

    // more relations than one join-table statement takes: they are sent in chunks of 450 rows
    @Test("relationkeys.many-relations")
    void manyRelationsTest() {
        enum count = 460;
        Date first = Date(2000, 1, 1);
        {
            Session sess = sessionFactory.openSession();
            scope(exit) sess.close();
            Holiday[] holidays;
            foreach (i; 0 .. count) {
                Holiday h = new Holiday();
                h.day = first + days(i);
                h.title = "h";
                sess.save(h);
                holidays ~= h;
            }
            Label l = new Label();
            l.name = "many";
            l.holidays = holidays;
            sess.save(l);
        }
        {
            Session sess = sessionFactory.openSession();
            scope(exit) sess.close();
            Label l = sess.get!Label("many");
            assert(l !is null);
            Date[] loaded = holidayDays(l);
            assert(loaded.length == count, to!string(loaded.length));
            assert(loaded[0] == first && loaded[$ - 1] == first + days(count - 1));
            // deletes its 460 join rows; the holidays (2000-01-01 to 2001-04-04) stay until the next schema rebuild:
            // one DELETE each is slow on ClickHouse
            sess.remove(l);
        }
    }

    @Test("relationkeys.links-added-elsewhere")
    void linksAddedElsewhereTest() {
        Date[] days = [Date(1901, 2, 4), Date(2019, 9, 16), Date(2020, 2, 29)];
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        Holiday[] holidays;
        foreach (d; days) {
            Holiday h = new Holiday();
            h.day = d;
            h.title = "day";
            sess.save(h);
            holidays ~= h;
        }
        Label saved = new Label();
        saved.name = "it's\\";
        saved.holidays = [holidays[0]];
        sess.save(saved);
        sess.close();

        Date[] stored() {
            Session s = sessionFactory.openSession();
            scope(exit) s.close();
            return holidayDays(s.get!Label(saved.name));
        }

        sess = sessionFactory.openSession();
        Label l = sess.get!Label(saved.name);
        assert(holidayDays(l) == days[0 .. 1]);
        // the other side adds a link after the collection was loaded: update keeps it (#190)
        Holiday h = sess.get!Holiday(days[1]);
        h.labels.get() ~= l;
        sess.update(h);
        l.weight = 1;
        sess.update(l);
        // a link that both sides add is stored once
        h = sess.get!Holiday(days[2]);
        h.labels.get() ~= l;
        sess.update(h);
        l.holidays.get() ~= h;
        sess.update(l);
        sess.close();
        assert(stored() == days, to!string(stored()));

        sess = sessionFactory.openSession();
        l = sess.get!Label(saved.name);
        l.holidays = l.holidays.get().filter!(o => o.day != days[1]).array;
        sess.update(l);
        sess.update(l);
        sess.close();
        assert(stored() == [days[0], days[2]], to!string(stored()));

        version (USE_MYSQL) {
            // A link that was added elsewhere with another spelling of the key, the same for MySQL: adding it here
            // replaces that row. The stored key reads back in a form that differs from the entity's.
            if (cast(MySQLDialect) buildDialect() !is null) { // not in the "full" configuration
                sess = sessionFactory.openSession();
                Label abc = new Label();
                abc.name = "Abc";
                sess.save(abc);
                h = sess.get!Holiday(days[0]);
                assert(labelNames(h) == [saved.name]);
                sess.doWork((Connection conn) {
                    Statement stmt = conn.createStatement();
                    scope(exit) stmt.close();
                    stmt.executeUpdate("INSERT INTO holiday_labels (holiday_fk, label_fk) VALUES ('1901-02-04', 'aBC')");
                });
                h.labels.get() ~= abc;
                sess.update(h);
                sess.close();
                sess = sessionFactory.openSession();
                assert(labelNames(sess.get!Holiday(days[0])) == ["Abc", saved.name]);
                sess.remove(sess.get!Label("Abc"));
                sess.close();
            }
        }

        sess = sessionFactory.openSession();
        sess.remove(sess.get!Label(saved.name));
        foreach (d; days)
            sess.remove(sess.get!Holiday(d));
    }

    @Test("relationkeys.many-to-many-arrays")
    void manyToManyArraysTest() {
        Date d1 = Date(2019, 9, 15);
        Date d2 = Date(1901, 2, 3);
        {
            Session sess = sessionFactory.openSession();
            scope(exit) sess.close();
            OpenDay[] days;
            foreach (d; [d1, d2]) {
                OpenDay o = new OpenDay();
                o.day = d;
                sess.save(o);
                days ~= o;
            }
            foreach (i, name; [quoteName, dirName, escapedQuoteName]) {
                Shop s = new Shop();
                s.name = name;
                s.days = days[0 .. i]; // none, one, two
                sess.save(s);
            }
        }
        {
            Session sess = sessionFactory.openSession();
            scope(exit) sess.close();
            Shop[] shops = sess.createQuery("FROM Shop").list!Shop();
            assert(shops.length == 3);
            foreach (s; shops) {
                Date[] expected = s.name == quoteName ? null : s.name == dirName ? [d1] : [d2, d1];
                assert(s.days.map!(o => o.day).array.sort.array == expected, s.name ~ ": " ~ to!string(s.days.length));
            }
        }
        {
            Session sess = sessionFactory.openSession();
            scope(exit) sess.close();
            assert(sess.get!Shop(escapedQuoteName).days.length == 2);
            void execute(string sql) {
                sess.doWork((Connection conn) {
                    Statement stmt = conn.createStatement();
                    scope(exit) stmt.close();
                    stmt.executeUpdate(sql);
                });
            }
            Shop s = new Shop();
            s.name = "Abc";
            sess.save(s);
            string other = "Abc";
            version (USE_MYSQL) {
                if (cast(MySQLDialect) buildDialect() !is null) // not in the "full" configuration
                    other = "aBC"; // the same key for MySQL
            }
            execute("INSERT INTO open_day_shops (shop_fk, open_day_fk) VALUES ('" ~ other ~ "', " ~ dateLiteral("2019-09-15") ~ ")");
            version (USE_CLICKHOUSE) // has no unique keys: a link may exist twice
                execute("INSERT INTO open_day_shops (shop_fk, open_day_fk) VALUES ('Abc', '2019-09-15')");
        }
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        assert(sess.get!Shop("Abc").days.map!(o => o.day).array == [d1]);
    }

    @Test("relationkeys.unsaved-changes")
    void unsavedChangesTest() {
        Date d1 = Date(1902, 3, 5);
        Date d2 = Date(2021, 10, 17);
        void execute(Session sess, string sql) {
            sess.doWork((Connection conn) {
                Statement stmt = conn.createStatement();
                scope(exit) stmt.close();
                stmt.executeUpdate(sql);
            });
        }
        {
            Session sess = sessionFactory.openSession();
            scope(exit) sess.close();
            Label[] labels;
            Holiday[] holidays;
            foreach (name; ["Bk1'\\", "Bk2"]) {
                Label l = new Label();
                l.name = name;
                sess.save(l);
                labels ~= l;
            }
            foreach (d; [d1, d2]) {
                Holiday h = new Holiday();
                h.day = d;
                h.title = "day";
                sess.save(h);
                holidays ~= h;
            }
            Booking b = new Booking();
            b.id = 1;
            b.note = "old";
            b.label = labels[0];
            b.holiday = holidays[0];
            sess.save(b);
        }
        {
            // a new object whose key isn't set yet is a change, too
            Session sess = sessionFactory.openSession();
            scope(exit) sess.close();
            Booking b = new Booking();
            b.id = 2;
            b.note = "none";
            sess.save(b);
            Label l = new Label();
            b.label = l;
            assert(sess.get!Booking(2L) is b && b.label is l);
            sess.remove(b);
        }
        foreach (loaded; [true, false]) {
            // a query refreshes the references without changes
            Session sess = sessionFactory.openSession();
            scope(exit) sess.close();
            Booking b = sess.get!Booking(1L);
            if (loaded)
                assert(b.label.name == "Bk1'\\" && b.holiday.get().day == d1);
            version (USE_CLICKHOUSE) { // updates need settings there: insert the row again
                execute(sess, "DELETE FROM booking WHERE id=1");
                execute(sess, "INSERT INTO booking (id, note, label_fk, holiday_fk) VALUES (1, 'old', 'Bk2', '2021-10-17')");
            } else {
                execute(sess, "UPDATE booking SET label_fk='Bk2', holiday_fk=" ~ dateLiteral("2021-10-17") ~ " WHERE id=1");
            }
            assert(sess.createQuery("FROM Booking").uniqueResult!Booking() is b);
            assert(b.label.name == "Bk2" && b.holiday.get().day == d2);
            // and keeps the changed ones
            b.note = "new";
            b.label = sess.get!Label("Bk1'\\");
            b.holiday = sess.get!Holiday(d1);
            assert(sess.createQuery("FROM Booking").uniqueResult!Booking() is b);
            assert(b.label.name == "Bk1'\\" && b.holiday.get().day == d1);
            // until refresh discards them (#191)
            b.note = "changed";
            sess.refresh(b);
            assert(b.note != "changed" && b.label.name == "Bk2" && b.holiday.get().day == d2);
            Label bk1 = sess.get!Label("Bk1'\\");
            const days = holidayDays(bk1);
            bk1.holidays = [sess.get!Holiday(d2)];
            sess.refresh(bk1);
            assert(holidayDays(bk1) == days);
            b.note = "new";
            b.label = bk1;
            b.holiday = sess.get!Holiday(d1);
            sess.update(b);
            // the collections of the labels and holidays, too
            b.label.holidays = [b.holiday.get()];
            sess.createQuery("FROM Label").list!Label();
            assert(holidayDays(b.label) == [d1]);
            sess.update(b.label);
            sess.createQuery("FROM Holiday").list!Holiday();
            assert(labelNames(b.holiday.get()) == ["Bk1'\\"]);
        }
        version (USE_MYSQL) {
            // A foreign key with another spelling, the same for MySQL: loading the reference isn't a change
            if (cast(MySQLDialect) buildDialect() !is null) { // not in the "full" configuration
                Session s = sessionFactory.openSession();
                scope(exit) s.close();
                execute(s, "UPDATE booking SET second_fk='bK2' WHERE id=1");
                Booking spelled = s.get!Booking(1L);
                assert(spelled.second.get().name == "Bk2");
                execute(s, "UPDATE booking SET second_fk=label_fk WHERE id=1");
                assert(s.createQuery("FROM Booking").uniqueResult!Booking() is spelled);
                assert(spelled.second.get().name == "Bk1'\\");
                // refresh, with the objects loaded and not
                execute(s, "UPDATE booking SET label_fk='bK2', second_fk='bK2' WHERE id=1");
                foreach (i; 0 .. 2) {
                    s.refresh(spelled);
                    assert(spelled.label.name == "Bk2" && spelled.second.get().name == "Bk2");
                    s.clear();
                }
                execute(s, "UPDATE booking SET label_fk='Bk1''\\\\', second_fk='Bk1''\\\\' WHERE id=1");
            }
        }
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        Booking b = sess.get!Booking(1L);
        assert(b.note == "new" && b.label.name == "Bk1'\\" && b.holiday.get().day == d1);
        assert(holidayDays(b.label) == [d1]);
        sess.remove(b);
        foreach (name; ["Bk1'\\", "Bk2"])
            sess.remove(sess.get!Label(name));
        foreach (d; [d1, d2])
            sess.remove(sess.get!Holiday(d));
    }

    @Test("relationkeys.spelling")
    void spellingTest() {
        // Foreign keys that are spelled differently than the key, the same for MySQL
        bool ignoresCase = false;
        version (USE_MYSQL)
            ignoresCase = cast(MySQLDialect) buildDialect() !is null; // not in the "full" configuration
        const string other = ignoresCase ? "dP1" : "Dp1";
        {
            // several spellings in one query
            Session sess = sessionFactory.openSession();
            scope(exit) sess.close();
            void execute(string sql) {
                sess.doWork((Connection conn) {
                    Statement stmt = conn.createStatement();
                    scope(exit) stmt.close();
                    stmt.executeUpdate(sql);
                });
            }
            foreach (name; ["Zz1", "Zz2", "Ze3"])
                execute("INSERT INTO depot (name) VALUES ('" ~ name ~ "')");
            string[] keys = ignoresCase ? ["zZ1", "Zz1", "ZZ1", "Zz2", "z\u00e93", "Ze3"] : ["Zz1", "Zz1", "Zz1", "Zz2", "Ze3", "Ze3"];
            foreach (i, key; keys)
                execute("INSERT INTO van (id, weight, depot_fk) VALUES (" ~ to!string(i + 1) ~ ", 0, '" ~ key ~ "')");
            Van[] vans = sess.createQuery("FROM Van ORDER BY id").list!Van();
            assert(vans.map!(v => v.home is null ? "" : v.home.name).array == ["Zz1", "Zz1", "Zz1", "Zz2", "Ze3", "Ze3"],
                to!string(vans.map!(v => v.home is null ? "" : v.home.name)));
            // their arrays, for one depot and for several
            size_t[string] counts = ["Zz1": 3, "Zz2": 1, "Ze3": 2];
            foreach (name, count; counts) {
                sess.clear();
                assert(sess.get!Depot(name).vans.length == count);
            }
            sess.clear();
            foreach (d; sess.createQuery("FROM Depot WHERE name IN ('Zz1', 'Zz2', 'Ze3')").list!Depot()) {
                assert(d.vans.length == counts[d.name], d.name ~ " " ~ to!string(d.vans.length));
                foreach (v; d.vans)
                    assert(v.home is d);
            }
            // with depot 1 in the session already
            sess.clear();
            Depot z1 = sess.get!Depot("Zz1");
            foreach (v; sess.createQuery("FROM Van WHERE id < 4 ORDER BY id").list!Van())
                assert(v.home is z1);
            foreach (v; sess.createQuery("FROM Van").list!Van())
                sess.remove(v);
            foreach (name; ["Zz1", "Zz2", "Ze3"])
                sess.remove(sess.get!Depot(name));
        }
        foreach (bool both; [false, true]) { // the depots loaded by one query
            Session sess = sessionFactory.openSession();
            scope(exit) sess.close();
            foreach (name; ["Dp1", "Dp2"]) {
                Depot d = new Depot();
                d.name = name;
                sess.save(d);
            }
            sess.doWork((Connection conn) {
                foreach (table; ["truck", "van"])
                    foreach (i, key; [other, "Dp1", other]) {
                        Statement stmt = conn.createStatement();
                        scope(exit) stmt.close();
                        stmt.executeUpdate("INSERT INTO " ~ table ~ " (id, weight, depot_fk) VALUES ("
                            ~ to!string(i + 1) ~ ", 0, '" ~ key ~ "')");
                    }
            });
            sess.clear();
            Depot load() {
                foreach (d; sess.createQuery(both ? "FROM Depot" : "FROM Depot WHERE name='Dp1'").list!Depot())
                    if (d.name == "Dp1")
                        return d;
                assert(false);
            }
            Depot d = load();
            assert(d.trucks.length == 3 && d.vans.length == 3, to!string(d.trucks.length) ~ " " ~ to!string(d.vans.length));
            Truck t = sess.get!Truck(1L);
            Van v = sess.get!Van(1L);
            assert(t.depot.get() is d && v.home is d);
            // loading a reference isn't a change: another query reads it again
            assert(load() is d && d.trucks.length == 3 && d.vans.length == 3);
            // refreshed objects stay in the arrays (#191)
            assert(t.depot.get() is d);
            sess.refresh(t);
            sess.refresh(v);
            assert(d.trucks.length == 3 && d.vans.length == 3 && t.depot.get() is d && v.home is d);
            version (USE_CLICKHOUSE) {} else { // updates need settings there
                void setDepot(string name) {
                    sess.doWork((Connection conn) {
                        foreach (table; ["truck", "van"]) {
                            Statement stmt = conn.createStatement();
                            scope(exit) stmt.close();
                            stmt.executeUpdate("UPDATE " ~ table ~ " SET depot_fk='" ~ name ~ "' WHERE id=1");
                        }
                    });
                }
                setDepot("Dp2");
                assert(sess.get!Truck(1L) is t && t.depot.get().name == "Dp2");
                assert(sess.get!Van(1L) is v && v.home.name == "Dp2");
                setDepot(other);
                assert(sess.get!Truck(1L) is t && t.depot.get() is d);
                assert(sess.get!Van(1L) is v && v.home is d);
            }
            // the depot loaded through one of them: the others in its arrays refer to it, too
            sess.clear();
            v = sess.get!Van(1L);
            d = v.home;
            assert(d !is null && d.vans.length == 3 && d.vans.filter!(x => x.home is d).array.length == 3);
            t = sess.get!Truck(1L);
            assert(d !is null && t.depot.get() is d && d.trucks.length == 3 && d.vans.length == 3);
            assert(d.trucks.canFind!(x => x is t) && d.vans.canFind!(x => x is v));
            foreach (i; 0 .. 3)
                assert(d.trucks[i].depot.get() is d && d.vans[i].home is d);
            // with an unsaved change they still are in the array of the depot that is stored
            t.depot = sess.get!Depot("Dp2");
            v.home = sess.get!Depot("Dp2");
            assert(load() is d && d.trucks.length == 3 && d.vans.length == 3);
            assert(t.depot.get().name == "Dp2" && v.home.name == "Dp2");
            foreach (long id; 1 .. 4) {
                sess.remove(sess.get!Truck(id));
                sess.remove(sess.get!Van(id));
            }
            assert(load() is d && d.trucks.length == 0 && d.vans.length == 0);
            foreach (name; ["Dp1", "Dp2"])
                sess.remove(sess.get!Depot(name));
        }
    }
}
