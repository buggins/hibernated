module pagingtest;

import std.algorithm : map;
import std.array : array;
import std.conv : to;
import std.exception : assertThrown;

import hibernated.core;

import testrunner : Test;
import hibernatetest : HibernateTest;

@Entity
class Shelfmark {
    @Id long id;
    string name;
    @OneToMany LazyCollection!Volume volumes;
}

@Entity
class Volume {
    @Id long id;
    string title;
    @ManyToOne Shelfmark shelfmark;
}

/// Query.setFirstResult and setMaxResults (#54)
class PagingTest : HibernateTest {
    override EntityMetaData buildSchema() {
        return new SchemaInfoImpl!(Shelfmark, Volume);
    }

    private static long[] ids(Query q) {
        return q.list!Volume().map!(v => v.id).array;
    }

    @Test("paging.first-and-max-results")
    void pagingTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        foreach (long s; 1 .. 3) {
            Shelfmark shelf = new Shelfmark();
            shelf.id = s;
            shelf.name = "s" ~ s.to!string;
            sess.save(shelf);
            foreach (long v; 0 .. 5) {
                Volume volume = new Volume();
                volume.id = s * 10 + v;
                volume.title = "v" ~ v.to!string;
                volume.shelfmark = shelf;
                sess.save(volume);
            }
        }
        sess.clear();

        Query all() { return sess.createQuery("FROM Volume ORDER BY id"); }
        assert(all().getFirstResult() == 0 && all().getMaxResults() == -1);
        assert(ids(all()) == [10, 11, 12, 13, 14, 20, 21, 22, 23, 24]);
        assert(ids(all().setMaxResults(3)) == [10, 11, 12]);
        assert(ids(all().setFirstResult(8)) == [23, 24]);
        assert(ids(all().setFirstResult(8).setMaxResults(int.max)) == [23, 24]);
        assert(ids(all().setMaxResults(0)) == []);
        assert(ids(all().setFirstResult(100).setMaxResults(5)) == []);

        // one query, page by page, with a parameter
        Query q = sess.createQuery("FROM Volume WHERE id > :Id ORDER BY id DESC").setParameter("Id", 11).setMaxResults(3);
        assert(ids(q) == [24, 23, 22]);
        assert(ids(q.setFirstResult(3)) == [21, 20, 14]);
        assert(ids(q.setFirstResult(6)) == [13, 12]);
        assert(q.getFirstResult() == 6 && q.getMaxResults() == 3);

        // the references are loaded as usual
        Volume[] page = all().setFirstResult(4).setMaxResults(2).list!Volume();
        assert(page[0].shelfmark.name == "s1" && page[1].shelfmark.name == "s2");
        assert(page[1].shelfmark.volumes.length == 5);

        // the other methods
        assert(all().setFirstResult(1).setMaxResults(1).uniqueResult!Volume().id == 11);
        assert(all().setMaxResults(0).uniqueResult!Volume() is null);
        assert(sess.createQuery("SELECT v.title FROM Volume AS v ORDER BY v.id").setFirstResult(9).uniqueRow()[0] == "v4");
        assert(sess.createQuery("SELECT v.id FROM Volume AS v ORDER BY v.id").setMaxResults(4).listRows().length == 4);

        // a joined collection gives a row for each member
        Query joined = sess.createQuery("FROM Shelfmark WHERE volumes.id > 10 ORDER BY id").setMaxResults(5);
        assert(joined.list!Shelfmark().map!(s => s.id).array == [1, 1, 1, 1, 2]);

        assertThrown!QueryException(all().setFirstResult(-1));
        assertThrown!QueryException(all().setMaxResults(-1));
    }
}
