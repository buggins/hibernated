module relationnamestest;

import std.algorithm : map, sort;
import std.array : array;

import hibernated.core;

import testrunner : Test;
import hibernatetest : HibernateTest;

// The names of the join table and its columns, with the columns swapped on the other side (#194).
// These two have only a key and collections (#182).
@Entity
class Course {
    @Id long id;
    @ManyToMany("enrolment", "taken_course", "enrolled_student") LazyCollection!Student students;
    @ManyToMany("course_waiting", "") Student[] waiting; // only the name of the table
}

@Entity
class Student {
    @Id long id;
    @ManyToMany("enrolment", "enrolled_student", "taken_course") Course[] courses;
}

// Two references to the same class: @OneToMany names the one it belongs to (#195)
@Entity
class Club {
    @Id long id;
    string name;
    @OneToMany("home") Match[] homeMatches;
    @OneToMany("guest") LazyCollection!Match guestMatches;
}

@Entity
class Match {
    @Id long id;
    string name;
    @ManyToOne @JoinColumn("home_fk") Club home;
    @ManyToOne @JoinColumn("guest_fk") Club guest;
    Goal[] goals;
}

// The only reference is lazy: Match.goals finds it without a name
@Entity
class Goal {
    @Id long id;
    int minute;
    @ManyToOne @JoinColumn("match_fk") Lazy!Match match;
}

// Relations of a class to itself (#183): with generated names, and the two directions of one
@Entity
class Shop {
    @Id string name;
    @ManyToMany LazyCollection!Shop partners;
    @ManyToMany("shop_supply", "customer_fk", "supplier_fk") Shop[] suppliers;
    @ManyToMany("shop_supply", "supplier_fk", "customer_fk") LazyCollection!Shop customers;
}

// Names that some database reserves (#218), also those of the tables groups and empty
@Entity
class Groups {
    @Id long id;
    int row;
    int rank;
    int window;
    int array;
    int nothing;
    int returning;
    @UniqueKey int system;
    @ManyToOne @JoinColumn("lead") Groups over;
    @ManyToMany("empty", "of", "rows") Groups[] except;
}

class RelationNamesTest : HibernateTest {
    override
    EntityMetaData buildSchema() {
        return new SchemaInfoImpl!(Course, Student, Club, Match, Goal, Shop, Groups);
    }

    private static long[] ids(T)(T[] list) {
        return list.map!(x => x.id).array.sort.array;
    }

    private static string links(Session sess, string sql) {
        string res;
        sess.doWork((Connection conn) {
            Statement stmt = conn.createStatement();
            scope(exit) stmt.close();
            ResultSet rs = stmt.executeQuery(sql);
            while (rs.next())
                res ~= rs.getString(1) ~ "-" ~ rs.getString(2) ~ " ";
        });
        return res;
    }

    @Test("relationnames.many-to-many")
    void manyToManyTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        const relation = buildSchema()["Course"]["students"].joinTable;
        assert(relation.tableName == "enrolment" && relation.column1 == "taken_course" && relation.column2 == "enrolled_student");

        Course[] courses;
        Student[] students;
        foreach (long id; 1 .. 4) {
            courses ~= new Course();
            courses[$ - 1].id = id;
            sess.save(courses[$ - 1]);
            students ~= new Student();
            students[$ - 1].id = id + 10;
        }
        students[0].courses = courses[0 .. 2];
        foreach (student; students)
            sess.save(student);
        enum enrolled = "SELECT taken_course, enrolled_student FROM enrolment ORDER BY taken_course, enrolled_student";
        assert(links(sess, enrolled) == "1-11 2-11 ", links(sess, enrolled));

        // update of objects without columns, from both sides
        sess.clear();
        Course c1 = sess.get!Course(1L);
        assert(ids(c1.students.get()) == [11L] && ids(c1.students.get()[0].courses) == [1L, 2L]);
        c1.students = c1.students.get() ~ sess.get!Student(12L);
        c1.waiting = [sess.get!Student(13L)];
        sess.update(c1);
        assert(links(sess, enrolled) == "1-11 1-12 2-11 ", links(sess, enrolled));
        assert(links(sess, "SELECT course_fk, student_fk FROM course_waiting") == "1-13 ");
        sess.clear();
        Student s11 = sess.get!Student(11L);
        s11.courses = [sess.get!Course(3L)];
        sess.update(s11);
        assert(links(sess, enrolled) == "1-12 3-11 ", links(sess, enrolled));

        sess.clear();
        auto found = sess.createQuery("SELECT s FROM Student AS s JOIN s.courses AS c WHERE c.id=:Id").setParameter("Id", 3L).list!Student();
        assert(ids(found) == [11L]);
        c1 = sess.get!Course(1L);
        assert(ids(c1.students.get()) == [12L] && ids(c1.waiting) == [13L]);
        sess.remove(c1);
        assert(links(sess, enrolled) == "3-11 ", links(sess, enrolled));
    }

    @Test("relationnames.reserved-words")
    void reservedWordsTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        Groups[] groups;
        foreach (int id; 1 .. 4) {
            groups ~= new Groups();
            groups[$ - 1].id = id;
            groups[$ - 1].row = 10 - id;
            groups[$ - 1].rank = id * 2;
            groups[$ - 1].system = id;
            groups[$ - 1].window = groups[$ - 1].array = groups[$ - 1].nothing = groups[$ - 1].returning = id * 3;
            if (id > 1) {
                groups[$ - 1].over = groups[0];
                groups[$ - 1].except = groups[0 .. id - 1].dup;
            }
            sess.save(groups[$ - 1]);
        }
        groups[2].rank = 1;
        sess.update(groups[2]);
        sess.clear();

        auto found = sess.createQuery("FROM Groups WHERE rank<5 AND over.row=9 AND window=array AND nothing=returning ORDER BY row").list!Groups();
        assert(found.length == 2 && found[0].id == 3 && found[0].rank == 1 && found[0].window == 9 && found[1].id == 2);
        assert(found[0].over is found[1].over && ids(found[0].except) == [1L, 2L]);
        found = sess.createQuery("SELECT g FROM Groups AS g JOIN g.except AS e WHERE e.system=2").list!Groups();
        assert(ids(found) == [3L]);
        sess.remove(found[0]);
        sess.clear();
        assert(sess.createQuery("SELECT g FROM Groups AS g JOIN g.except AS e WHERE e.system=2").list!Groups().length == 0);
        assert(ids(sess.get!Groups(2L).except) == [1L]);
    }

    @Test("relationnames.many-to-many-same-class")
    void sameClassTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        const relation = buildSchema()["Shop"]["partners"].joinTable;
        assert(relation.tableName == "shop_shops" && relation.column1 == "shop_fk" && relation.column2 == "partners_fk");

        static string[] names(Shop[] list) {
            return list.map!(x => x.name).array.sort.array;
        }
        Shop[string] shops;
        foreach (name; ["a", "b", "c"]) {
            shops[name] = new Shop();
            shops[name].name = name;
            sess.save(shops[name]);
        }
        shops["a"].partners = [shops["b"], shops["c"]];
        shops["b"].partners = [shops["b"]]; // itself
        shops["a"].suppliers = [shops["c"]];
        shops["b"].suppliers = [shops["c"], shops["a"]];
        sess.update(shops["a"]);
        sess.update(shops["b"]);
        enum partners = "SELECT shop_fk, partners_fk FROM shop_shops ORDER BY shop_fk, partners_fk";
        assert(links(sess, partners) == "a-b a-c b-b ", links(sess, partners));

        sess.clear();
        Shop a = sess.get!Shop("a");
        Shop b = sess.get!Shop("b");
        Shop c = sess.get!Shop("c");
        assert(names(a.partners.get()) == ["b", "c"] && b.partners.get() == [b] && c.partners.length == 0);
        assert(a.suppliers == [c] && names(b.suppliers) == ["a", "c"] && c.suppliers.length == 0);
        assert(a.customers.get() == [b] && names(c.customers.get()) == ["a", "b"]);

        auto found = sess.createQuery("SELECT s FROM Shop AS s JOIN s.partners AS p WHERE p.name=:Name").setParameter("Name", "c").list!Shop();
        assert(found == [a]);

        // written from the other side
        c.customers = [a];
        sess.update(c);
        a.partners = [b];
        sess.update(a);
        sess.clear();
        assert(names(sess.get!Shop("b").suppliers) == ["a"] && names(sess.get!Shop("a").suppliers) == ["c"]);
        assert(links(sess, partners) == "a-b b-b ", links(sess, partners));
        sess.remove(sess.get!Shop("a"));
        assert(links(sess, partners) == "b-b ", links(sess, partners));
    }

    @Test("relationnames.one-to-many")
    void oneToManyTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();
        Club[] clubs;
        foreach (long id; 1 .. 3) {
            clubs ~= new Club();
            clubs[$ - 1].id = id;
            clubs[$ - 1].name = "c";
            sess.save(clubs[$ - 1]);
        }
        // club 1 is at home in matches 1 and 2, club 2 in match 3
        foreach (long id; 1 .. 4) {
            Match match = new Match();
            match.id = id;
            match.name = "m";
            match.home = clubs[id < 3 ? 0 : 1];
            match.guest = clubs[id < 3 ? 1 : 0];
            sess.save(match);
        }
        foreach (long id; 1 .. 3) {
            Goal goal = new Goal();
            goal.id = id;
            goal.minute = 10;
            goal.match = sess.get!Match(1L);
            sess.save(goal);
        }
        sess.clear();
        Club c1 = sess.get!Club(1L);
        assert(ids(c1.homeMatches) == [1L, 2L] && ids(c1.guestMatches.get()) == [3L]);
        Match m1 = sess.get!Match(1L);
        assert(m1.home is c1 && m1.guest.id == 2);
        assert(ids(m1.guest.homeMatches) == [3L] && ids(m1.guest.guestMatches.get()) == [1L, 2L]);
        assert(ids(m1.goals) == [1L, 2L] && m1.goals[0].match.get() is m1);
        assert(sess.get!Match(2L).goals.length == 0);
    }
}
