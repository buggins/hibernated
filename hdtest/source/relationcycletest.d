module relationcycletest;

import std.algorithm : map, sort;
import std.array : array;

import hibernated.core;

import testrunner : Test;
import hibernatetest : HibernateTest;

// Arrays that lead back to the same object: a member of a crew can lead it (#196)
@Entity
class Crew {
    @Id long id;
    string name;
    @OneToMany("crew") Sailor[] members;
    @ManyToOne @JoinColumn("leader_fk") Sailor leader;
}

@Entity
class Sailor {
    @Id long id;
    string name;
    @ManyToOne @JoinColumn("crew_fk") Crew crew;
    @OneToMany("leader") Crew[] led;
}

// Two references to a class that refers back through one of them (#197)
@Entity
class Guard {
    @Id long id;
    string name;
    @OneToOne @JoinColumn("badge_fk") GuardBadge badge;
    @OneToOne @JoinColumn("spare_fk") GuardBadge spare;
}

@Entity
class GuardBadge {
    @Id long id;
    string name;
    @OneToOne("badge") Guard owner;
}

// A reference to the same class
@Entity
class Step {
    @Id long id;
    string name;
    @OneToOne @JoinColumn("next_fk") Step next;
    @OneToOne("next") Step previous;
}

// The side without the column is lazy
@Entity
class Cabin {
    @Id long id;
    string name;
    @OneToOne @JoinColumn("key_fk") CabinKey key;
}

@Entity
class CabinKey {
    @Id long id;
    string name;
    @OneToOne("key") Lazy!Cabin cabin;
}

// The same with a reference to the same class
@Entity
class LazyStep {
    @Id long id;
    string name;
    @OneToOne @JoinColumn("next_fk") LazyStep next;
    @OneToOne("next") Lazy!LazyStep previous;
}

// Both sides are lazy
@Entity
class Tent {
    @Id string id;
    string name;
    @OneToOne @JoinColumn("pole_fk") Lazy!TentPole pole;
}

@Entity
class TentPole {
    @Id string id;
    string name;
    @OneToOne("pole") Lazy!Tent tent;
}

class RelationCycleTest : HibernateTest {
    override
    EntityMetaData buildSchema() {
        return new SchemaInfoImpl!(Crew, Sailor, Guard, GuardBadge, Step, Cabin, CabinKey,
                LazyStep, Tent, TentPole);
    }

    private static T make(T, K)(K id) {
        T res = new T();
        res.id = id;
        res.name = "n";
        return res;
    }

    @Test("relationcycles.one-to-many")
    void oneToManyTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        foreach (long id; 1 .. 4) {
            Crew crew = make!Crew(id);
            sess.save(crew);
        }
        foreach (long id; 1 .. 5) {
            Sailor sailor = make!Sailor(id);
            sailor.crew = sess.get!Crew(id < 3 ? 1L : 2L);
            sess.save(sailor);
        }
        sess.clear();
        // sailor 1 leads crew 1 and crew 2, sailor 3 of crew 2 leads crew 3
        foreach (long id; 1 .. 4) {
            Crew crew = sess.get!Crew(id);
            crew.leader = sess.get!Sailor(id < 3 ? 1L : 3L);
            sess.update(crew);
        }

        void check(Crew c1) {
            assert(c1.members.map!(s => s.id).array.sort.array == [1L, 2L]);
            Sailor s1 = c1.leader;
            assert(s1.id == 1 && s1.crew is c1);
            assert(s1.led.map!(c => c.id).array.sort.array == [1L, 2L]);
            Crew c2 = s1.led[0] is c1 ? s1.led[1] : s1.led[0];
            assert(c2.leader is s1 && c2.members.map!(s => s.id).array.sort.array == [3L, 4L]);
            Sailor s3 = c2.members[0].id == 3 ? c2.members[0] : c2.members[1];
            assert(s3.crew is c2 && s3.led.length == 1 && s3.led[0].leader is s3 && s3.led[0].members.length == 0);
        }
        sess.clear();
        check(sess.get!Crew(1L));
        check(sess.get!Crew(1L)); // known to the session
        sess.clear();
        check(sess.get!Sailor(1L).crew);
        sess.clear();
        Crew[] all = sess.createQuery("FROM Crew ORDER BY id").list!Crew();
        assert(all.length == 3);
        check(all[0]);
    }

    @Test("relationcycles.one-to-one")
    void oneToOneTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        GuardBadge[] badges = [null];
        foreach (long id; 1 .. 6) {
            badges ~= make!GuardBadge(id);
            sess.save(badges[$ - 1]);
        }
        // the spare badge of guard 1 is the badge of guard 2, whose spare one has no owner; guard 3 has the same twice
        long[2][] rows = [[1, 2], [2, 3], [4, 4]];
        foreach (i, row; rows) {
            Guard guard = make!Guard(i + 1);
            guard.badge = badges[cast(size_t) row[0]];
            guard.spare = badges[cast(size_t) row[1]];
            sess.save(guard);
        }

        void check(Guard g1) {
            assert(g1.id == 1 && g1.badge.id == 1 && g1.badge.owner is g1);
            assert(g1.spare.id == 2);
            Guard g2 = g1.spare.owner;
            assert(g2 !is null && g2.id == 2 && g2.badge is g1.spare);
            assert(g2.spare.id == 3 && g2.spare.owner is null);
        }
        sess.clear();
        check(sess.get!Guard(1L));
        check(sess.get!Guard(1L)); // known to the session
        sess.clear();
        check(sess.get!GuardBadge(1L).owner);
        sess.clear();
        Guard[] all = sess.createQuery("FROM Guard ORDER BY id").list!Guard();
        assert(all.length == 3);
        check(all[0]);
        assert(all[2].badge is all[2].spare && all[2].badge.owner is all[2]);
        sess.clear();
        assert(sess.get!GuardBadge(5L).owner is null);

        // writing a guard back changes nothing
        Guard g1 = sess.get!Guard(1L);
        g1.name = "changed";
        sess.update(g1);
        sess.clear();
        g1 = sess.get!Guard(1L);
        check(g1);

        // badge 2 is taken from guard 2 through an object that the session doesn't know
        Guard g2 = make!Guard(2);
        g2.badge = sess.get!GuardBadge(5L);
        g2.spare = sess.get!GuardBadge(3L);
        sess.update(g2);
        assert(sess.get!Guard(1L) is g1 && g1.spare.id == 2 && g1.spare.owner is null);
    }

    @Test("relationcycles.same-class")
    void sameClassTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        // 1 -> 2 -> 3, and 4 -> 5 -> 4
        Step[] steps = [null];
        foreach (long id; 1 .. 6) {
            steps ~= make!Step(id);
            sess.save(steps[$ - 1]);
        }
        foreach (pair; [[1, 2], [2, 3], [4, 5], [5, 4]]) {
            steps[pair[0]].next = steps[pair[1]];
            sess.update(steps[pair[0]]);
        }
        foreach (long id; 1 .. 4) {
            sess.clear();
            Step s = sess.get!Step(id);
            Step first = id == 1 ? s : id == 2 ? s.previous : s.previous.previous;
            assert(first.id == 1 && first.previous is null);
            assert(first.next.id == 2 && first.next.previous is first);
            Step last = first.next.next;
            assert(last.id == 3 && last.previous is first.next && last.next is null);
        }
        sess.clear();
        Step s4 = sess.get!Step(4L);
        assert(s4.next.id == 5 && s4.next.next is s4 && s4.previous is s4.next && s4.next.previous is s4);
        sess.clear();
        assert(sess.createQuery("FROM Step ORDER BY id").list!Step().length == 5);
    }

    @Test("relationcycles.lazy-side-without-column")
    void lazyInverseTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        foreach (long id; 1 .. 3)
            sess.save(make!CabinKey(id));
        Cabin cabin = make!Cabin(1);
        cabin.key = sess.get!CabinKey(1L);
        sess.save(cabin);
        sess.clear();
        CabinKey key = sess.get!CabinKey(1L);
        assert(!key.cabin.loaded); // loaded when it's used (#201)
        assert(sess.createQuery("FROM CabinKey WHERE id=1").uniqueResult!CabinKey() is key && !key.cabin.loaded);
        assert(key.cabin.get().id == 1 && key.cabin.get().key is key && key.cabin.loaded);
        assert(sess.get!CabinKey(2L).cabin.get() is null);
        sess.clear();
        cabin = sess.get!Cabin(1L);
        assert(cabin.key.cabin.loaded && cabin.key.cabin.get() is cabin);
        CabinKey[] keys = sess.createQuery("FROM CabinKey ORDER BY id").list!CabinKey();
        assert(keys.length == 2 && keys[0].cabin.get() is cabin && keys[1].cabin.get() is null);

        // writing a key doesn't load its cabin, and changes nothing there
        sess.clear();
        key = sess.get!CabinKey(1L);
        key.name = "changed";
        sess.update(key);
        assert(!key.cabin.loaded);
        assert(key.cabin.get().id == 1 && key.cabin.get().key.name == "changed");

        // refresh discards what was assigned
        key.cabin = cast(Cabin) null;
        sess.refresh(key);
        assert(key.cabin.get() is sess.get!Cabin(1L));

        // an object of the caller, new to the session or not
        CabinKey own = new CabinKey();
        sess.load(own, 1L);
        assert(own.name == "changed" && own.cabin.get().id == 1);
        sess.clear();
        own = new CabinKey();
        sess.load(own, 1L);
        assert(own.cabin.get().id == 1 && own.cabin.get().key is own);

        // a loader from before clear
        sess.clear();
        key = sess.get!CabinKey(1L);
        sess.clear();
        assert(key.cabin.get().id == 1);

        // the cabin gets the other key before the first one is asked for its cabin
        sess.clear();
        key = sess.get!CabinKey(1L);
        CabinKey key2 = sess.get!CabinKey(2L);
        cabin = make!Cabin(1L);
        cabin.key = key2;
        sess.update(cabin);
        assert(key.cabin.get() is null && key2.cabin.get().id == 1);
        // read again, although the ids of the two objects differ
        assert(sess.get!CabinKey(2L) is key2 && !key2.cabin.loaded && key2.cabin.get().id == 1);
    }

    @Test("relationcycles.lazy-same-class")
    void lazySameClassTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        // 1 -> 2 -> 3, and 4 -> 4
        LazyStep[] steps = [null];
        foreach (long id; 1 .. 5) {
            steps ~= make!LazyStep(id);
            sess.save(steps[$ - 1]);
        }
        foreach (pair; [[1, 2], [2, 3], [4, 4]]) {
            steps[pair[0]].next = steps[pair[1]];
            sess.update(steps[pair[0]]);
        }
        sess.clear();
        LazyStep s3 = sess.get!LazyStep(3L);
        assert(!s3.previous.loaded);
        LazyStep s2 = s3.previous.get();
        assert(s2.id == 2 && s2.next is s3 && !s2.previous.loaded);
        LazyStep s1 = s2.previous.get();
        assert(s1.id == 1 && s1.next is s2 && s1.previous.get() is null);
        LazyStep s4 = sess.get!LazyStep(4L);
        assert(s4.next is s4 && s4.previous.get() is s4);
        sess.clear();
        assert(s4.previous.get() is s4);
        s4 = sess.get!LazyStep(4L);
        sess.clear();
        assert(s4.previous.get().id == 4);
    }

    @Test("relationcycles.lazy-both-sides")
    void lazyBothSidesTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        foreach (id; ["it's", "p2"])
            sess.save(make!TentPole(id));
        Tent tent = make!Tent("t1");
        tent.pole = sess.get!TentPole("it's");
        sess.save(tent);
        sess.clear();
        TentPole pole = sess.get!TentPole("it's");
        assert(!pole.tent.loaded);
        tent = pole.tent.get();
        assert(tent.id == "t1" && tent.pole.get() is pole);
        assert(sess.get!TentPole("p2").tent.get() is null);
        sess.clear();
        tent = sess.get!Tent("t1");
        assert(!tent.pole.loaded);
        pole = tent.pole.get();
        assert(!pole.tent.loaded && pole.tent.get() is tent);
    }
}
