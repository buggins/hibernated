module htestmain;

import std.typecons;
import std.algorithm;
import std.stdio;
import std.string;
import std.conv;
import std.getopt;
import hibernated.core;

import testrunner : runTests;
import hibernatetest : ConnectionParams;
import generaltest : GeneralTest;
import embeddedtest : EmbeddedTest;
import embeddedidtest : EmbeddedIdTest;
import transactiontest : TransactionTest;
import generatedtest : GeneratedTest;
import relationnamestest : RelationNamesTest;
import temporaltest : TemporalTest;
import relationkeytest : RelationKeyTest;
import relationcycletest : RelationCycleTest;
import cancelquerytest : CancelQueryTest;
import tableexiststest : TableExistsTest;
import uniquekeytest : UniqueKeyTest;
import enumtest : EnumTest;
import pagingtest : PagingTest;
import rowtypestest : RowTypesTest;
version (USE_MSSQL) import sqlservertest : SQLServerTest;
version (USE_ORACLE) import oracletest : OracleTest;

void enableTraceLogging() {
    static if (__traits(compiles, (){ import std.logger; })) {
        import std.logger : sharedLog, LogLevel, globalLogLevel;
    } else {
        import std.experimental.logger : sharedLog, LogLevel, globalLogLevel; // Phobos before 2.101
    }
    (cast() sharedLog).logLevel = LogLevel.trace;
    globalLogLevel = LogLevel.trace;
}

version (USE_CLICKHOUSE) void runNoTransactionsTest(TransactionTest test) {
  import std.exception : assertThrown;
  test.setup();
  scope(exit) test.teardown();
  Session sess = test.sessionFactory.openSession();
  scope(exit) sess.close();
  assertThrown!HibernatedException(sess.beginTransaction());
  writeln("transaction.unsupported: ok");
}

int main(string[] args) {

  // Use this to enable trace() logs, useful to inspect generated SQL.
  enableTraceLogging();

  ConnectionParams par;

  try {
		getopt(args, "host",&par.host, "port",&par.port, "database",&par.database, "user",&par.user, "password",&par.pass);
	} catch (GetOptException) {
		stderr.writefln("Could not parse args");
		return 1;
	}

  GeneralTest test1 = new GeneralTest();
  test1.setConnectionParams(par);
  runTests(test1);

  EmbeddedTest test2 = new EmbeddedTest();
  test2.setConnectionParams(par);
  runTests(test2);

  EmbeddedIdTest test3 = new EmbeddedIdTest();
  test3.setConnectionParams(par);
  runTests(test3);

  GeneratedTest test4 = new GeneratedTest();
  test4.setConnectionParams(par);
  runTests(test4);

  // Relations with names in the annotations (#194, #195), and entities without columns to update (#182)
  RelationNamesTest test11 = new RelationNamesTest();
  test11.setConnectionParams(par);
  runTests(test11);

  // Dates outside 1970 to 2106 (ClickHouse's DateTime range) and TimeOfDay values
  TemporalTest test6 = new TemporalTest();
  test6.setConnectionParams(par);
  runTests(test6);

  // Many-to-many relations between entities keyed by strings with ' and \, and by dates (#122)
  RelationKeyTest test7 = new RelationKeyTest();
  test7.setConnectionParams(par);
  runTests(test7);

  // Relations that lead back to the same object (#196, #197)
  RelationCycleTest test10 = new RelationCycleTest();
  test10.setConnectionParams(par);
  runTests(test10);

  // Session.cancelQuery() from another thread (#139)
  CancelQueryTest test8 = new CancelQueryTest();
  test8.setConnectionParams(par);
  runTests(test8);

  // The table-exists check doesn't treat _ in table names as a wildcard (#134)
  TableExistsTest test9 = new TableExistsTest();
  test9.setConnectionParams(par);
  runTests(test9);

  // @UniqueKey creates unique indexes (#37)
  UniqueKeyTest test12 = new UniqueKeyTest();
  test12.setConnectionParams(par);
  runTests(test12);

  // Enum properties (#24)
  EnumTest test13 = new EnumTest();
  test13.setConnectionParams(par);
  runTests(test13);

  // Query.setFirstResult and setMaxResults (#54)
  PagingTest test14 = new PagingTest();
  test14.setConnectionParams(par);
  runTests(test14);

  // The types of the values in rows (#235)
  RowTypesTest test17 = new RowTypesTest();
  test17.setConnectionParams(par);
  runTests(test17);

  // Types, IDENTITY keys, literals and paging on SQL Server
  version (USE_MSSQL) {
    SQLServerTest test15 = new SQLServerTest();
    test15.setConnectionParams(par);
    runTests(test15);
  }

  // Types, empty strings, keys, literals and indexes on Oracle
  version (USE_ORACLE) {
    OracleTest test16 = new OracleTest();
    test16.setConnectionParams(par);
    runTests(test16);
  }

  // TODO: Some tests that run after this have errors, find out why.
  TransactionTest test5 = new TransactionTest();
  test5.setConnectionParams(par);
  version (USE_CLICKHOUSE) {
    // ClickHouse has no transactions: beginTransaction() must refuse instead of silently not rolling back
    runNoTransactionsTest(test5);
  } else {
    runTests(test5);
  }

  writeln("All scenarios worked successfully");
  return 0;
}
