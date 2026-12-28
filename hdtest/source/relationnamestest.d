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

class RelationNamesTest : HibernateTest {
    override
    EntityMetaData buildSchema() {
        return new SchemaInfoImpl!(Course, Student, Club, Match, Goal);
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
