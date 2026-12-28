module embeddedtest;

import hibernated.core;

import testrunner : Test;
import hibernatetest : HibernateTest;

@Embeddable
class Address {
    string street;
    string city;
}

class Customer {
    @Id @Generated
    long cid;

    string name;

    Address shippingAddress;

    @Embedded("billing")
    Address billingAddress;
}

// @Embedded without parentheses, as in JPA (#158)
class Warehouse {
    @Id
    long code;

    @Embedded
    Address location;

    @Embedded("backup")
    Address backupLocation;
}

// An embedded property named id next to an @Id: the @Id property is the key (#111). It used to be the embedded one,
// silently, so load, update and remove used the wrong columns.
class Depot {
    @Id
    long code;

    string name;

    Address id;
}

// A key with a column prefix (#173)
@Embeddable
class ShelfId {
    long aisle;
    long level;
}

@Entity
class Shelf {
    @EmbeddedId
    @Embedded("shelf")
    ShelfId id;
    string label;
}

class EmbeddedTest : HibernateTest {
    override
    EntityMetaData buildSchema() {
        return new SchemaInfoImpl!(Customer, Address, Warehouse, Depot, Shelf, ShelfId);
    }

    @Test("embedded.named-id-is-no-key")
    void embeddedNamedIdTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();

        Depot d = new Depot();
        d.code = 5;
        d.name = "North";
        d.id = new Address();
        d.id.street = "1 Dock Road";
        d.id.city = "Porto";
        assert(sess.save(d).get!long == 5);

        Depot other = new Depot();
        other.code = 6;
        other.name = "South";
        other.id = new Address();
        other.id.street = "1 Dock Road"; // the same address: it must not identify the row
        other.id.city = "Porto";
        sess.save(other);

        sess.clear();
        Depot loaded = sess.get!Depot(5L);
        assert(loaded !is null && loaded.name == "North" && loaded.id.city == "Porto");
        loaded.name = "North 2";
        sess.update(loaded);
        sess.clear();
        assert(sess.get!Depot(5L).name == "North 2");
        assert(sess.get!Depot(6L).name == "South"); // untouched by the update

        sess.remove(sess.get!Depot(5L));
        sess.clear();
        assert(sess.get!Depot(5L) is null);
        assert(sess.get!Depot(6L) !is null); // untouched by the remove
    }

    @Test("embedded.creation")
    void creationTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();

        Customer c1 = new Customer();
        c1.name = "Kickflip McOllie";
        c1.shippingAddress = new Address();
        c1.shippingAddress.street = "1337 Rad Street";
        c1.shippingAddress.city = "Awesomeville";
        c1.billingAddress = new Address();
        c1.billingAddress.street = "101001 Robotface";
        c1.billingAddress.city = "Lametown";

        long c1Id = sess.save(c1).get!long;
        assert(c1Id > 0);

        Customer c2 = new Customer();
        // Single quotes (') are quoted as ('') in SQL.
        c2.name = "Erdrick O'Henry";
        c2.shippingAddress = new Address();
        c2.shippingAddress.street = "21 Grassy Knoll";
        c2.shippingAddress.city = "Warrenton";
        c2.billingAddress = new Address();
        c2.billingAddress.street = "327 Industrial Way";
        c2.billingAddress.city = "Megatropolis";
        long c2Id = sess.save(c2).get!long;
        assert(c2Id > 0);
    }

    @Test("embedded.read")
    void readTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();

        auto r1 = sess.createQuery("FROM Customer WHERE shippingAddress.city = :City")
                .setParameter("City", "Awesomeville");
        Customer c1 = r1.uniqueResult!Customer();
        assert(c1 !is null);
        assert(c1.shippingAddress.street == "1337 Rad Street");

        auto r2 = sess.createQuery("FROM Customer WHERE billingAddress.city = :City")
                .setParameter("City", "Lametown");
        Customer c2 = r2.uniqueResult!Customer();
        assert(c2 !is null);
        assert(c2.billingAddress.street == "101001 Robotface");

        // Make sure queries on strings with (') characters work.
        auto r3 = sess.createQuery("FROM Customer WHERE name = :Name")
                .setParameter("Name", "Erdrick O'Henry");
        Customer c3 = r3.uniqueResult!Customer();
        assert(c3.name == "Erdrick O'Henry");
        assert(c3.shippingAddress.city == "Warrenton");
    }

    @Test("embedded.read.query-order-by")
    void readQueryOrderByTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();

        auto r1 = sess.createQuery("FROM Customer ORDER BY shippingAddress.street DESC");
        Customer[] customers = r1.list!Customer();
        assert(customers.length == 2);
        assert(customers[0].shippingAddress.street == "21 Grassy Knoll");

        auto r2 = sess.createQuery("FROM Customer c ORDER BY c.billingAddress.street ASC");
        customers = r2.list!Customer();
        assert(customers.length == 2);
        assert(customers[0].billingAddress.street == "101001 Robotface");
    }

    @Test("embedded.update")
    void updateTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();

        auto r1 = sess.createQuery("FROM Customer WHERE billingAddress.city = :City")
                .setParameter("City", "Lametown");
        Customer c1 = r1.uniqueResult!Customer();
        assert(c1 !is null);

        c1.billingAddress.street = "17 Neat Street";
        sess.update(c1);

        // Create a new session to prevent caching.
        sess.close();
        sess = sessionFactory.openSession();

        r1 = sess.createQuery("FROM Customer WHERE billingAddress.city = :City")
                .setParameter("City", "Lametown");
        c1 = r1.uniqueResult!Customer();
        assert(c1 !is null);
        assert(c1.billingAddress.street == "17 Neat Street");
    }

    @Test("embedded.delete")
    void deleteTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();

        auto r1 = sess.createQuery("FROM Customer WHERE billingAddress.city = :City")
                .setParameter("City", "Lametown");
        Customer c1 = r1.uniqueResult!Customer();
        assert(c1 !is null);

        sess.remove(c1);

        // Create a new session to prevent caching.
        sess.close();
        sess = sessionFactory.openSession();

        r1 = sess.createQuery("FROM Customer WHERE billingAddress.city = :City")
                .setParameter("City", "Lametown");
        c1 = r1.uniqueResult!Customer();
        assert(c1 is null);
    }

    @Test("embedded.bare-annotation")
    void bareAnnotationTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();

        Warehouse w = new Warehouse();
        w.code = 7;
        w.location = new Address();
        w.location.street = "2 Quay Street";
        w.location.city = "Faro";
        w.backupLocation = new Address();
        w.backupLocation.street = "9 Hill Road";
        w.backupLocation.city = "Braga";
        long wId = sess.save(w).get!long;
        assert(wId == 7);

        sess.clear();
        Warehouse loaded = sess.createQuery("FROM Warehouse WHERE location.city = :City")
                .setParameter("City", "Faro").uniqueResult!Warehouse();
        assert(loaded !is null && loaded.code == 7);
        assert(loaded.location.street == "2 Quay Street");
        assert(loaded.backupLocation.city == "Braga");

        loaded.location.city = "Lagos";
        sess.update(loaded);
        sess.clear();
        loaded = sess.get!Warehouse(7L);
        assert(loaded.location.city == "Lagos" && loaded.backupLocation.city == "Braga");

        sess.remove(loaded);
        sess.clear();
        assert(sess.get!Warehouse(7L) is null);
    }

    @Test("embedded.key-with-prefix")
    void keyWithPrefixTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();

        foreach (long aisle; 1 .. 3) {
            Shelf s = new Shelf();
            s.id = new ShelfId();
            s.id.aisle = aisle;
            s.id.level = 4;
            s.label = "new";
            sess.save(s);
        }
        sess.clear();
        ShelfId k = new ShelfId();
        k.aisle = 1;
        k.level = 4;
        Shelf s = sess.get!Shelf(k);
        s.label = "changed";
        sess.update(s);
        s.label = "";
        sess.refresh(s);
        assert(s.label == "changed", s.label);
        sess.remove(s);
        sess.clear();
        assert(sess.get!Shelf(k) is null);
        k.aisle = 2;
        assert(sess.get!Shelf(k).label == "new"); // the other row is untouched
    }
}
