module embeddedidtest;

import std.algorithm : any, canFind;

import hibernated.core;

import testrunner : Test;
import hibernatetest : HibernateTest;

// An object representing a composite key, a key with multiple columns to uniquely identify a row.
@Embeddable
class InvoiceId {
    // Each vendor has a unique ID.
    string vendorNo;
    // Vendors independently pick an invoiceNo, which may overlap with other vendors.
    string invoiceNo;

    // Allows session caching to function correctly.
    bool opEquals(const InvoiceId o) const @safe {
        return vendorNo == o.vendorNo && invoiceNo == o.invoiceNo;
    }

    // Useful for debugging.
    override string toString() const @safe {
       return vendorNo ~ ":" ~ invoiceNo;
    }
}

// Keys that get no PRIMARY KEY clause (#169): one with a nullable part, and one too long for MySQL
@Embeddable
class VariantId {
    string code;
    @Null
    string variant;
}

@Entity
class VariantItem {
    @EmbeddedId
    VariantId id;
    string text;
}

@Embeddable
class LongId {
    string a;
    string b;
    string c;
    string d;
}

@Entity
class LongItem {
    @EmbeddedId
    LongId id;
    string text;
}

@Entity
class Depot {
    @Id
    string depotNo;
}

@Embeddable
class ParcelId {
    string depotNo;
    string parcelNo;
}

@Entity
class Parcel {
    // before the key: it defines the column depot_no, with a foreign key. Relations are nullable, but the key
    // decides for a shared column (#175)
    @ManyToOne
    @JoinColumn("depot_no")
    Depot depot;
    @EmbeddedId
    ParcelId parcelId;
}

// The vendor of an invoice: its join column is also a column of the invoice's key.
@Entity
class Vendor {
    @Id
    string vendorNo;
    string name;
}

@Entity
class Invoice {
    @EmbeddedId
    InvoiceId invoiceId;

    // Shares the key column vendor_no: updates must not assign it (with no vendor loaded, they
    // set the key to NULL; ClickHouse refuses to update a sorting-key column at all).
    @ManyToOne
    @JoinColumn("vendor_no")
    Vendor vendor;

    string currency;
    int amountE4;
}

// A composite key with a generator on a part: it must not run, the key is the caller's (#164).
@Embeddable
class ShipmentId {
    long shop;
    @Generator("99L")
    long no;

    bool opEquals(const ShipmentId o) const @safe {
        return shop == o.shop && no == o.no;
    }
}

@Entity
class Shipment {
    @EmbeddedId
    ShipmentId shipmentId;
    string text;
}

// A composite key class with @Id on each field: accepted, an embeddable has no key of its own (#169).
@Embeddable
class SeatId {
    @Id
    long rowNo;
    @Id
    long seat;

    bool opEquals(const SeatId o) const @safe {
        return rowNo == o.rowNo && seat == o.seat;
    }
}

@Entity
class Seat {
    @EmbeddedId
    SeatId seatId;
    string guest;
}

class EmbeddedIdTest : HibernateTest {
    override
    EntityMetaData buildSchema() {
        return new SchemaInfoImpl!(Invoice, InvoiceId, Vendor, Shipment, ShipmentId, Seat, SeatId, VariantId, VariantItem, LongId, LongItem);
    }

    @Test("embeddedid.creation")
    void creationTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();

        Invoice invoice = new Invoice();
        invoice.invoiceId = new InvoiceId();
        invoice.invoiceId.vendorNo = "ABC123";
        invoice.invoiceId.invoiceNo = "L1005-2328";
        invoice.currency = "EUR";
        invoice.amountE4 = 120_3400;
        InvoiceId c1Id = sess.save(invoice).get!InvoiceId;
        assert(c1Id.vendorNo == "ABC123" && c1Id.invoiceNo == "L1005-2328");

        Invoice invoice2 = new Invoice();
        invoice2.invoiceId = new InvoiceId();
        invoice2.invoiceId.vendorNo = "ABC123";
        invoice2.invoiceId.invoiceNo = "L1005-2329";
        invoice2.currency = "EUR";
        invoice2.amountE4 = 80_1200;
        InvoiceId c2Id = sess.save(invoice2).get!InvoiceId;
        assert(c2Id.vendorNo == "ABC123" && c2Id.invoiceNo == "L1005-2329");
    }

    @Test("embeddedid.read.query.uniqueResult")
    void readQueryUniqueTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();

        auto r1 = sess.createQuery("FROM Invoice WHERE invoiceId.vendorNo = :VendorNo AND invoiceId.invoiceNo = :InvoiceNo")
                .setParameter("VendorNo", "ABC123")
                .setParameter("InvoiceNo", "L1005-2328");
        Invoice i1 = r1.uniqueResult!Invoice();
        assert(i1 !is null);
        assert(i1.invoiceId.vendorNo == "ABC123");
        assert(i1.invoiceId.invoiceNo == "L1005-2328");
        assert(i1.currency == "EUR");
        assert(i1.amountE4 == 120_3400);
    }

    @Test("embeddedid.read.query.list")
    void readQueryListTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();

        // A query that only partially covers the primary key.
        auto r2 = sess.createQuery("FROM Invoice WHERE invoiceId.vendorNo = :VendorNo")
                .setParameter("VendorNo", "ABC123");
        Invoice[] i2List = r2.list!Invoice();
        assert(i2List.length == 2);
        assert(i2List.any!((Invoice inv) => inv.invoiceId.vendorNo == "ABC123" && inv.invoiceId.invoiceNo == "L1005-2328"));
        assert(i2List.any!(inv => inv.invoiceId.vendorNo == "ABC123" && inv.invoiceId.invoiceNo == "L1005-2329"));
    }

    @Test("embeddedid.read.get")
    void readGetTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();

        InvoiceId id1 = new InvoiceId();
        id1.vendorNo = "ABC123";
        id1.invoiceNo = "L1005-2328";
        Invoice i1 = sess.get!Invoice(id1);
        assert(i1 !is null);
        assert(i1.invoiceId.vendorNo == "ABC123");
        assert(i1.invoiceId.invoiceNo == "L1005-2328");
        assert(i1.currency == "EUR");
        assert(i1.amountE4 == 120_3400);
    }

    @Test("embeddedid.update")
    void updateTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();

        // Get a record that we will be updating.
        InvoiceId id1 = new InvoiceId();
        id1.vendorNo = "ABC123";
        id1.invoiceNo = "L1005-2328";
        Invoice i1 = sess.get!Invoice(id1);
        assert(i1 !is null);

        i1.currency = "USD";
        sess.update(i1);

        // Create a new session to prevent caching.
        sess.close();
        sess = sessionFactory.openSession();

        Invoice i2 = sess.get!Invoice(id1);
        assert(i2 !is null);
        assert(i2.currency == "USD");
    }

    @Test("embeddedid.delete")
    void deleteTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();

        // Get an entity to delete.
        InvoiceId id1 = new InvoiceId();
        id1.vendorNo = "ABC123";
        id1.invoiceNo = "L1005-2328";
        Invoice i1 = sess.get!Invoice(id1);
        assert(i1 !is null);

        sess.remove(i1);

        // Create a new session to prevent caching.
        sess.close();
        sess = sessionFactory.openSession();

        i1 = sess.get!Invoice(id1);
        assert(i1 is null);
    }

    @Test("embeddedid.refresh")
    void refreshTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();

        // Create a new record that we can mutate outside the session.
        Invoice invoice = new Invoice();
        invoice.invoiceId = new InvoiceId();
        invoice.invoiceId.vendorNo = "ABC123";
        invoice.invoiceId.invoiceNo = "L1005-2330";
        invoice.currency = "EUR";
        invoice.amountE4 = 54_3200;
        sess.save(invoice).get!InvoiceId;

        // Modify this entity outside the session using a raw SQL query.
        sess.doWork(
                (Connection c) {
                    Statement stmt = c.createStatement();
                    scope (exit) stmt.close();
                    version (USE_CLICKHOUSE)
                        stmt.executeUpdate("ALTER TABLE invoice UPDATE currency = 'USD' "
                                ~ "WHERE vendor_no = 'ABC123' AND invoice_no = 'L1005-2330' SETTINGS mutations_sync = 2");
                    else
                        stmt.executeUpdate("UPDATE invoice SET currency = 'USD' "
                                ~ "WHERE vendor_no = 'ABC123' AND invoice_no = 'L1005-2330'");
                });

        // Make sure that the entity picks up the out-of-session changes.
        sess.refresh(invoice);
        assert(invoice.currency == "USD");
    }

    @Test("embeddedid.no-generator-in-key")
    void noGeneratorInKeyTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();

        Shipment s1 = new Shipment();
        s1.shipmentId = new ShipmentId();
        s1.shipmentId.shop = 1;
        s1.shipmentId.no = 0; // a valid key part, though "unset" for a generator
        s1.text = "saved";
        sess.save(s1);
        assert(s1.shipmentId.no == 0);

        Shipment s2 = new Shipment();
        s2.shipmentId = new ShipmentId();
        s2.shipmentId.shop = 2;
        s2.text = "persisted";
        sess.persist(s2);
        assert(s2.shipmentId.no == 0);

        sess.clear();
        ShipmentId k = new ShipmentId();
        k.shop = 1;
        Shipment loaded = sess.get!Shipment(k);
        assert(loaded !is null && loaded.text == "saved");
        k.shop = 2;
        loaded = sess.get!Shipment(k);
        assert(loaded !is null && loaded.text == "persisted");
    }

    @Test("embeddedid.id-on-key-fields")
    void idOnKeyFieldsTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();

        foreach (long row; 1 .. 3) {
            Seat s = new Seat();
            s.seatId = new SeatId();
            s.seatId.rowNo = row;
            s.seatId.seat = 5; // the same in both rows: it alone must not identify a row
            s.guest = row == 1 ? "Ann" : "Bob";
            sess.save(s);
        }
        sess.clear();
        SeatId k = new SeatId();
        k.rowNo = 1;
        k.seat = 5;
        Seat loaded = sess.get!Seat(k);
        assert(loaded !is null && loaded.guest == "Ann");
        sess.remove(loaded);
        sess.clear();
        assert(sess.get!Seat(k) is null);
        k.rowNo = 2;
        loaded = sess.get!Seat(k);
        assert(loaded !is null && loaded.guest == "Bob"); // untouched by the remove

        // the key columns are the table's primary key; ClickHouse has no unique keys
        if (sessionFactory.getDBMetaData()["seat"].getCreateTableSQL().canFind("PRIMARY KEY")) {
            sess.clear();
            Seat again = new Seat();
            again.seatId = k;
            again.guest = "Eve";
            bool refused;
            try {
                sess.save(again);
            } catch (Exception e) {
                refused = true;
            }
            assert(refused, "a second row with the same key was accepted");
        }
    }

    @Test("embeddedid.no-primary-key")
    void noPrimaryKeyTest() {
        Session sess = sessionFactory.openSession();
        scope(exit) sess.close();

        VariantItem v = new VariantItem();
        v.id = new VariantId();
        v.id.code = "x"; // no variant: NULL
        v.text = "plain";
        sess.save(v);
        LongItem l = new LongItem();
        l.id = new LongId();
        l.id.a = "a";
        l.id.b = "b";
        l.id.c = "c";
        l.id.d = "d";
        l.text = "long";
        sess.save(l);
        sess.clear();
        assert(sess.get!LongItem(l.id).text == "long");
        assert(sess.createQuery("FROM VariantItem").uniqueResult!VariantItem().id.variant is null);
    }

    // MySQL creates an index for a foreign key, unless the primary key starts with its column
    version (USE_MYSQL)
    @Test("embeddedid.drop-foreign-key-on-key-column")
    void dropForeignKeyTest() {
        if (cast(MySQLDialect) buildDialect() is null)
            return; // the "full" configuration defines USE_MYSQL, too, but runs on SQLite
        DBInfo db = new DBInfo(buildDialect(), new SchemaInfoImpl!(Depot, ParcelId, Parcel));
        DataSource ds = buildDataSource(connectionParams);
        Connection conn = ds.getConnection();
        scope(exit) conn.close();
        db.updateDBSchema(conn, true, true);
        assert(db["parcel"].getCreateTableSQL().canFind("PRIMARY KEY (depot_no, parcel_no)"));
        string[] drops = db["parcel"].getDropIndexSQL();
        assert(drops.length > 0);
        {
            Statement stmt = conn.createStatement();
            scope(exit) stmt.close();
            foreach (sql; db.getCreateIndexSQL() ~ drops)
                stmt.executeUpdate(sql);
        }
        db.updateDBSchema(conn, true, false);
    }
}
