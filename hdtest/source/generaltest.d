module generaltest;

import std.typecons;
import std.stdio;
import std.format;
import std.conv;
import std.algorithm : canFind;

import hibernated.core;

import testrunner : BeforeClass, Test, AfterClass, runTests;
import hibernatetest : HibernateTest;

// Annotations of entity classes
@Table( "gebruiker" )
class User {
  long id;
  string name;
  int some_field_with_underscore;
  @ManyToMany // cannot be inferred, requires annotation
  LazyCollection!Role roles;
  //@ManyToOne
  MyGroup group;

  @OneToMany
  Address[] addresses;

  Asset[] assets;

  override string toString() {
    return format("{id: %s, name: %s, roles: %s, group: %s}",
        id, name, roles, group);
  }
}

class Role {
  int id;
  string name;
  @ManyToMany // w/o this annotation will be OneToMany by convention
  LazyCollection!User users;

  override string toString() {
    return format("{id: %s, name: %s}", id, name);
  }
}

class Address {
  @Generated @Id int addressId;
  User user;
  string street;
  string town;
  string country;

  override string toString() {
    return format("{id: %s, user: %s, street: %s, town: %s, country: %s}", addressId, user, street, town, country);
  }
}

class Asset {
  @Generated @Id int id;
  User user;
  string name;

  override string toString() {
    return format("{id: %s, name: %s}", id, name);
  }
}

@Entity
class MyGroup {
  long id;
  string name;
  @OneToMany
  LazyCollection!User users;

  override string toString() {
    return format("{id: %s, name: %s}", id, name);
  }
}

class GeneralTest : HibernateTest {
  override
  EntityMetaData buildSchema() {
    return new SchemaInfoImpl!(User, Role, Address, Asset, MyGroup);
  }

  @Test("session_close")
  void sessionCloseTest() {
    assert((cast(SessionFactoryImpl) sessionFactory).activeSessions.length == 0);
    Session sess = sessionFactory.openSession();
    assert((cast(SessionFactoryImpl) sessionFactory).activeSessions.length == 1);
    sess.close();
    assert((cast(SessionFactoryImpl) sessionFactory).activeSessions.length == 0);
  }

  @Test("general test")
  void generalTest() {
    // create session
    Session sess = sessionFactory.openSession();
    scope(exit) sess.close();

    // use session to access DB

    writeln("Querying empty DB");
    Query q = sess.createQuery("FROM User ORDER BY name");
    User[] list = q.list!User();
    writeln("Result size is " ~ to!string(list.length));
    assert(list.length == 0);

    // create sample data
    writeln("Creating sample schema");
    MyGroup grp1 = new MyGroup();
    grp1.name = "Group-1";
    MyGroup grp2 = new MyGroup();
    grp2.name = "Group-2";
    MyGroup grp3 = new MyGroup();
    grp3.name = "Group-3";

    Role r10 = new Role();
    r10.name = "role10";
    Role r11 = new Role();
    r11.name = "role11";

    // create a user called Alex with an address and an asset
    User u10 = new User();
    u10.name = "Alex";
    u10.roles = [r10, r11];
    u10.group = grp3;

    auto address = new Address();
    address.street = "Some Street";
    address.town = "Big Town";
    address.country = "Alaska";
    address.user = u10;
    writefln("Saving Address: %s", address);
    sess.save(address);

    u10.addresses = [address];

    auto asset = new Asset();
    asset.name = "Something Precious";
    asset.user = u10;
    writefln("Saving Asset: %s", asset);
    sess.save(asset);
    u10.assets = [asset];

    User u12 = new User();
    u12.name = "Arjan";
    u12.roles = [r10, r11];
    u12.group = grp2;

    User u13 = new User();
    u13.name = "Wessel";
    u13.roles = [r10, r11];
    u13.group = grp2;

    writeln("saving group 1-2-3" );
    sess.save( grp1 );
    sess.save( grp2 );
    sess.save( grp3 );

    writeln("Saving Role r10: " ~ r10.name);
    sess.save(r10);

    writeln("Saving Role r11: " ~ r11.name);
    sess.save(r11);

    {
      writeln("Saving User u10: " ~ u10.name ~ "...");
      long id = sess.save(u10).get!long;
      assert(id > 0L);
      writeln("\tuser saved with id: " ~ to!string(id));
    }

    {
      writeln("Saving User u12: " ~ u12.name ~ "...");
      long id = sess.save(u12).get!long;
      assert(id > 0L);
      writeln("\tuser saved with id: " ~ to!string(id));
    }

    {
      writeln("Saving User u13: " ~ u13.name ~ "...");
      long id = sess.save(u13).get!long;
      assert(id > 0L);
      writeln("\tuser saved with id: " ~ to!string(id));
    }

    writeln("Querying User by name 'Alex'...");
    // load and check data
    auto qresult = sess.createQuery("FROM User WHERE name=:Name and some_field_with_underscore != 42").setParameter("Name", "Alex");
    writefln( "\tquery result: %s", qresult.listRows() );
    User u11 = qresult.uniqueResult!User();
    writefln("\tChecking fields for User 11 : %s", u11);
    assert(u11.roles.length == 2);
    assert(u11.roles[0].name == "role10" || u11.roles.get()[0].name == "role11");
    assert(u11.roles[1].name == "role10" || u11.roles.get()[1].name == "role11");
    assert(u11.roles[0].users.length == 3);
    // no ORDER BY: the order of the joined rows is unspecified
    assert(u11.roles[0].users.get().canFind(u10));

    assert(u11.addresses.length == 1);
    assert(u11.addresses[0].street == "Some Street");
    assert(u11.addresses[0].town == "Big Town");
    assert(u11.addresses[0].country == "Alaska");

    assert(u11.assets.length == 1);
    assert(u11.assets[0].name == "Something Precious");

    // selecting all from address table should return a row that joins to the user table
    auto allAddresses = sess.createQuery("FROM Address").list!Address();
    assert(allAddresses.length == 1);
    writefln("Found address : %s", allAddresses[0]);
    assert(allAddresses[0].street == "Some Street");
    assert(allAddresses[0].user == u11);

    // selecting all from asset table should return a row that joins to the user table
    auto allAssets = sess.createQuery("FROM Asset").list!Asset();
    assert(allAssets.length == 1);
    writefln("Found asset : %s", allAssets[0]);
    assert(allAssets[0].name == "Something Precious");
    assert(allAssets[0].user == u11);

    // now test something else
    writeln("Test retrieving users by group... (ManyToOne relationship)");
    auto qUsersByGroup = sess.createQuery("FROM User WHERE group=:group_id").setParameter("group_id", grp2.id);
    User[] usersByGroup = qUsersByGroup.list!User();
    assert(usersByGroup.length == 2); // user 2 and user 2

    {
      writeln("Updating User u10 name (from Alex to Alexander)...");
      u10.name = "Alexander";
      sess.update(u10);

      User u = sess.createQuery("FROM User WHERE id=:uid")
          .setParameter("uid", u10.id)
          .uniqueResult!User();
      assert(u.id == u10.id);
      assert(u.name == "Alexander");
    }

    // remove reference
    //std.algorithm.remove(u11.roles.get(), 0);
    //sess.update(u11);

    {
      auto allUsers = sess.createQuery("FROM User").list!User();
      assert(allUsers.length == 3); // Should be 3 user nows
    }
    writeln("Removing User u11");
    sess.remove(u11);

    {
      auto allUsers = sess.createQuery("FROM User").list!User();
      assert(allUsers.length == 2); // Should only be 2 users now
    }
  }

  @Test("left join without a match")
  void leftJoinWithoutMatchTest() {
    Session sess = sessionFactory.openSession();
    scope(exit) sess.close();

    User loner = new User();
    loner.name = "Loner"; // no group
    sess.save(loner);
    scope(exit) sess.remove(loner);

    // The unmatched side of a LEFT JOIN must be NULL (ClickHouse gives 0 and '' without join_use_nulls)
    User[] users = sess.createQuery("SELECT u FROM User AS u LEFT JOIN u.group AS g WHERE g.id IS NULL")
        .list!User();
    assert(users.length == 1, "users without a group: " ~ to!string(users.length));
    assert(users[0].name == "Loner");
    assert(users[0].group is null);
  }

  @Test("numbers in HQL")
  void hqlNumbersTest() {
    Session sess = sessionFactory.openSession();
    scope(exit) sess.close();

    User u = new User();
    u.name = "Numbers";
    u.some_field_with_underscore = 25;
    sess.save(u);
    scope(exit) sess.remove(u);

    // a fraction and an exponent are one number each (#130: 12.5 was split in two, 1e5 rejected)
    long count(string where) {
      return sess.createQuery("FROM User WHERE name = 'Numbers' AND " ~ where).list!User().length;
    }
    assert(count("some_field_with_underscore > 24.5") == 1);
    assert(count("some_field_with_underscore < 25.5") == 1);
    assert(count("some_field_with_underscore > 25.5") == 0);
    assert(count("some_field_with_underscore = 2.5e1") == 1);
    assert(count("some_field_with_underscore < 1e2") == 1);
    assert(count("some_field_with_underscore > 2.4E+1") == 1);
    assert(count("some_field_with_underscore > 250E-1") == 0);
    assert(count("some_field_with_underscore > .5") == 1);
  }

  @Test("quote escape test")
  void quoteEscapeTest() {
      Session sess = sessionFactory.openSession();
      scope(exit) sess.close();

      auto a1 = new Asset();
      a1.name = "Bucky O'Hare";
      int id = sess.save(a1).get!int;
      scope(exit) sess.remove(a1); // other tests count all assets

      auto result = sess.createQuery("FROM Asset WHERE name=:Name")
              .setParameter("Name", "Bucky O'Hare")
              .list!Asset();
      assert(result.length == 1);

      result = sess.createQuery("FROM Asset WHERE name='Bucky O''Hare'")
              .list!Asset();
      assert(result.length == 1);

      // a backslash, a double quote and control characters in an HQL string literal mean themselves on every
      // database (#113: they used to be written with MySQL backslash escapes)
      auto a2 = new Asset();
      a2.name = "C:\\dir \"x\"\nline\ttab\r";
      sess.save(a2);
      scope(exit) sess.remove(a2);
      result = sess.createQuery("FROM Asset WHERE name='C:\\dir \"x\"\nline\ttab\r'")
              .list!Asset();
      assert(result.length == 1, "assets matched by a literal with escapes: " ~ to!string(result.length));
      assert(result[0].name == a2.name);

      // a literal ending in '' and the empty literal (#125: the HQL lexer rejected both)
      auto a3 = new Asset();
      a3.name = "O'";
      sess.save(a3);
      scope(exit) sess.remove(a3);
      result = sess.createQuery("FROM Asset WHERE name='O'''").list!Asset();
      assert(result.length == 1 && result[0].name == "O'", "assets named O': " ~ to!string(result.length));
      version (USE_ORACLE) {} else { // an empty string is NULL there: see oracletest.d
      auto a4 = new Asset();
      a4.name = "";
      sess.save(a4);
      scope(exit) sess.remove(a4);
      result = sess.createQuery("FROM Asset WHERE name=''").list!Asset();
      assert(result.length == 1 && result[0].name == "", "assets with an empty name: " ~ to!string(result.length));
      }
  }
}

