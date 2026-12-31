/**
 * HibernateD - Object-Relation Mapping for D programming language, with interface similar to Hibernate.
 *
 * Hibernate documentation can be found here:
 * $(LINK http://hibernate.org/docs)$(BR)
 *
 * Source file hibernated/session.d.
 *
 * This module contains implementation of Hibernated SessionFactory and Session classes.
 *
 * Copyright: Copyright 2013
 * License:   $(LINK www.boost.org/LICENSE_1_0.txt, Boost License 1.0).
 * Author:   Vadim Lopatin
 */
module hibernated.session;

private import std.algorithm;
private import std.conv;
//private import std.stdio : writeln;
private import std.exception;
private import std.variant;
private import std.traits : isCallable;
//private import std.logger;

private import ddbc.core : Connection, DataSource, DataSetReader, DataSetWriter, PreparedStatement, ResultSet, Statement;

import ddbc.core : Decimal;
import hibernated.type;
import hibernated.dialect : Dialect;
import hibernated.core;
import hibernated.metadata;
import hibernated.query;

// For backwards compatibily
// 'enforceEx' will be removed with 2.089
static if(__VERSION__ < 2080) {
    alias enforceHelper = enforceEx;
} else {
    alias enforceHelper = enforce;
}

// For backwards compatibily (since D 2.101, logger is no longer in std.experimental)
static if (__traits(compiles, (){ import std.logger; } )) {
    pragma(msg, "Hibernated will log using 'std.logger'.");
    import std.logger : trace, warning;
} else {
    pragma(msg, "Hibernated will log using 'std.experimental.logger'.");
    import std.experimental.logger : trace, warning;
}

/**
 * Factory to create HibernateD Sessions - similar to org.hibernate.SessionFactory
 *
 * See_Also: https://docs.jboss.org/hibernate/stable/orm/javadocs/org/hibernate/SessionFactory.html
 */
interface SessionFactory {
    /// close all active sessions
	void close();
    /// check if session factory is closed
	bool isClosed();
    /// creates new session
	Session openSession();
    /// retrieve information about tables and indexes for schema
    DBInfo getDBMetaData();
}

/**
 * Session - main interface to load and persist entities -- similar to org.hibernate.Session
 *
 * See_Also: https://docs.jboss.org/hibernate/stable/orm/javadocs/org/hibernate/Session.html
 */
abstract class Session
{
    /// returns metadata
    EntityMetaData getMetaData();

	/**
	 * Begins a new DB transaction, causing all statements run to complete together or not at all.
	 *
	 * All statements will attempt to be applied when returned Transaction object's `commit()`
	 * method is called, or discarded if the `rollback()` method is called.
	 */
	Transaction beginTransaction();

	/**
	 * Cancels the query the session runs: its execution, or the reading of its rows (ddbc's `Statement.cancel()`).
	 * It's the one method that may be called from another thread or vibe.d task. The cancelled call throws ddbc's
	 * `SQLException` with SQLSTATE `57014`, and the session stays usable. Does nothing when no query runs, or after
	 * `close()`.
	 *
	 * It reaches the statements the session prepares itself, not those of `doWork`, nor ClickHouse's key lookup on
	 * `save()`. A cancel that comes while the statement is still being prepared may miss it: call it again if the
	 * query goes on.
	 *
	 * Throws: ddbc's `SQLFeatureNotSupportedException` with MySQL, whose driver can't cancel, while a statement runs.
	 */
	void cancelQuery();

	/// Evicts all entities from the session's cache: later loads read them from the database again. Rolling a
	/// transaction back does it too.
	void clear();

	/// Closes the session.
	/// All sessions that are not explicitly closed will be closed when the connection is closed.
	Connection close();

    ///Does this session contain any changes which must be synchronized with the database? In other words, would any DML operations be executed if we flushed this session?
    bool isDirty();
    /// Check if the session is still open.
    bool isOpen();
    /// Check if the session is currently connected.
    bool isConnected();
    /// Check if this instance is associated with this Session.
    bool contains(Object object);
    /// Retrieve session factory used to create this session
	SessionFactory getSessionFactory();
    /// Lookup metadata to find entity name for object.
	string getEntityName(Object object);
    /// Lookup metadata to find entity name for class type info.
    string getEntityName(TypeInfo_Class type);

    /// Return the persistent instance of the given named entity with the given identifier, or null if there is no such persistent instance.
    T get(T : Object, ID)(ID id) {
        Variant v = id;
        return cast(T)getObject(getEntityName(T.classinfo), v);
    }

    /// Read the persistent state associated with the given identifier into the given transient instance.
    T load(T : Object, ID)(ID id) {
        Variant v = id;
        return cast(T)loadObject(getEntityName(T.classinfo), v);
    }

    /// Read the persistent state associated with the given identifier into the given transient instance.
    void load(T : Object, ID)(T obj, ID id) {
        Variant v = id;
        loadObject(obj, v);
    }

    /// Return the persistent instance of the given named entity with the given identifier, or null if there is no such persistent instance.
	Object getObject(string entityName, Variant id);

    /// Read the persistent state associated with the given identifier into the given transient instance.
    Object loadObject(string entityName, Variant id);

    /// Read the persistent state associated with the given identifier into the given transient instance
    void loadObject(Object obj, Variant id);

    /**
     * Re-read the state of the given instance from the underlying database, with its relations: changes that aren't
     * saved are discarded, also those to `@ManyToOne`, `@OneToOne`, `@OneToMany` and `@ManyToMany` properties (#191).
     * If that fails, the object stays as it was. (Two exceptions: a lazy property that was assigned the unloaded one of
     * another object is as stored then, and a class without a default constructor keeps the new simple properties.)
     *
     * Related objects that the session already knows keep their simple properties. Those in an eager relation of `obj`
     * get their own relations read again, as by any query: unsaved changes that `update` would save stay, but objects
     * added to their `@OneToMany` collections may be gone. The loaded collections that `obj` belongs to by a
     * `@ManyToOne` property follow it.
     *
     * An object that the session doesn't know becomes the session's object for its row, as with `load`. If the session
     * has another object for that row, only the simple properties are read, and the relations stay as they are.
     */
	void refresh(Object obj);

    /// Persist the given transient instance, first assigning a generated identifier.
	Variant save(Object obj);

	/// Persist the given transient instance.
	void persist(Object obj);

	/// Update the persistent instance with the identifier of the given detached instance.
	/// For `@ManyToMany` collections, the links added to and removed from the collection since this session last read
	/// or wrote it are stored; links added elsewhere meanwhile stay, and a collection that isn't loaded is skipped.
	/// For an object that this session neither loaded nor saved, or when a collection was assigned without loading it,
	/// the stored links are replaced by those of the collection.
	/// A link that was in the collection all the time isn't written again when it was deleted elsewhere, also through
	/// the other side in this session: remove it from the collection, call `update`, then add it and `update` again.
	/// The same goes for links undone behind the session's back, see `doWork`.
	void update(Object object);

    /// remove object from DB (renamed from original Session.delete - it's keyword in D)
    void remove(Object object);

	/// Create a new instance of Query for the given HQL query string
	Query createQuery(string queryString);

    /// Execute a discrete piece of work using the supplied connection.
    /// The session doesn't see what `func` changes. After rolling back there, for example with `ROLLBACK TO SAVEPOINT`,
    /// call `clear` and load the objects again: the session still takes the undone changes for stored ones, and `update`
    /// doesn't write such `@ManyToMany` links again. `Transaction.rollback` clears the session itself.
    void doWork(void delegate(Connection) func);

    // Templates are implicifly final, thus, we need to write the type explicitly.
    //void doWork(F)(F func)
    //if (isCallable!func && is(typeof(func(Connection.__init__)) == void));
}

/**
 * Represents a transaction under the controll of HibernateD. Every transaction is associated with a
 * [Session] and begins with an explicit call to [Session.beginTransaction()], or with
 * `session.getTransaction().begin()`, and ends with a call to [commit()] or [rollback()].
 *
 * A single session may be associated with multiple transactions, however, there is only one
 * uncommitted transaction associated with a given [Session] at a time.
 *
 * If shared, a [Transaction] object is not threadsafe.
 *
 * See_Also:
 *   https://docs.jboss.org/hibernate/stable/orm/javadocs/org/hibernate/Transaction.html
 *   https://jakarta.ee/specifications/platform/9/apidocs/jakarta/persistence/entitytransaction
 */
interface Transaction {
  /**
   * Start a transaction managed by HibernateD.
   *
   * Throws:
   * - IllegalStateException if `isActive()` is true.
   */
  void begin();

  /**
   * Commit the current resource transaction, writing any unflushed changes to the database.
   *
   * If the commit fails, the transaction stays active: call `rollback()` (which ends it also when it fails).
   *
   * Throws:
   * - IllegalStateException if `isActive()` is false
   * - RollbackException if the commit fails
   */
  void commit();

  /**
   * Indicates whether a transaction is currently in progress.
   */
  bool isActive();

  /**
   * Roll back the currently active transaction.
   *
   * Throws:
   * - IllegalStateException if `isActive()` is false
   * - PersistenceException if an unexpected error condition is encountered
   */
  void rollback();
}

class TransactionImpl : Transaction {
    Session session;

    enum Status {
        INACTIVE,
        ACTIVE,
    }
    Status status = Status.INACTIVE;
    /// The connection's auto-commit mode before `begin`, restored by `commit` and `rollback`.
    private bool autoCommitBefore = true;

    this(Session session) {
        this.session = session;
    }

    override
    void begin() {
        if (!session.isOpen()) {
            throw new HibernatedException("Cannot begin Transaction on closed Session.");
        }
        if (isActive()) {
            throw new HibernatedException("Transaction is already active.");
        }
        if (auto impl = cast(SessionImpl) session) {
            if (!impl.dialect.supportsTransactions())
                throw new HibernatedException("Transactions are not supported by this database");
        }
        session.doWork((conn) {
            autoCommitBefore = conn.getAutoCommit();
            conn.setAutoCommit(false);
            status = Status.ACTIVE;
        });
    }

    override
    void commit() {
        if (!session.isOpen()) {
            throw new HibernatedException("Cannot commit Transaction on closed Session.");
        }
        if (!isActive()) {
            throw new HibernatedException("Cannot commit inactive Transaction.");
        }
        session.doWork((conn) {
            conn.commit();
            status = Status.INACTIVE;
            // Later work in this session must not run in an implicit transaction, which
            // the connection pool rolls back when the session closes
            conn.setAutoCommit(autoCommitBefore);
        });
    }

    override
    bool isActive() {
        return status == Status.ACTIVE;
    }

    /++
    Rolls the transaction back. It is over afterwards also when the rollback fails (e.g. the connection is lost,
    and with it the transaction): `isActive` is false and `begin` works again (#135). The session's cache is
    cleared (`Session.clear`): its entities may hold state the rollback undid. Objects saved in the transaction
    keep their generated keys; save new objects (or use a new session) when retrying. If restoring the connection's
    auto-commit mode fails after a successful rollback, the exception says so, and later work in the session would
    run in an implicit transaction: close the session then.
    +/
    override
    void rollback() {
        if (!session.isOpen()) {
            throw new HibernatedException("Cannot roll back Transaction on closed Session.");
        }
        if (!isActive()) {
            throw new HibernatedException("Cannot roll back inactive Transaction.");
        }
        scope (exit) {
            status = Status.INACTIVE;
            // the cache directly: nothing may throw here while a rollback error unwinds (LDC aborts on that)
            if (auto impl = cast(SessionImpl) session)
                impl.clearCache();
        }
        session.doWork((conn) {
            // not in a scope(exit): a second exception thrown while the first unwinds aborted LDC's unwinder
            try
                conn.rollback();
            catch (Exception e) {
                collectException(conn.setAutoCommit(autoCommitBefore)); // the rollback's error matters
                throw e;
            }
            conn.setAutoCommit(autoCommitBefore);
        });
    }
}

/// Interface for usage of HQL queries.
abstract class Query
{
	///Get the query string.
	string 	getQueryString();
	/// Convenience method to return a single instance that matches the query, or null if the query returns no results.
	Object 	uniqueObject();
    /// Convenience method to return a single instance that matches the query, or null if the query returns no results. Reusing existing buffer.
    Object  uniqueObject(Object obj);
    /// Convenience method to return a single instance that matches the query, or null if the query returns no results.
    T uniqueResult(T : Object)() {
        return cast(T)uniqueObject();
    }
    /// Convenience method to return a single instance that matches the query, or null if the query returns no results. Reusing existing buffer.
    T uniqueResult(T : Object)(T obj) {
        return cast(T)uniqueObject(obj);
    }

    /// Convenience method to return a single instance that matches the query, or null if the query returns no results.
	/// The values are the same as in `listRows`.
	Variant[] uniqueRow();
	/// Return the query results as a List of entity objects
	Object[] listObjects();
    /// Return the query results as a List of entity objects
    T[] list(T : Object)() {
        return cast(T[])listObjects();
    }
    /// Return the query results as a List which each row as Variant array.
    /// Each value has the type of its property on every database: a `DateTime` for a `DateTime` property, the enum for an
    /// enum property. A reference gives the key of its object, a `Nullable!T` a `T`, and a NULL is an empty `Variant`.
	Variant[][] listRows();

	/// Bind a value to a named query parameter (all :parameters used in query should be bound before executing query).
	protected Query setParameterVariant(string name, Variant val);

    /// Bind a value to a named query parameter (all :parameters used in query should be bound before executing query).
    Query setParameter(T)(string name, T val) {
        static if (is(T == Variant)) {
            return setParameterVariant(name, val);
        } else static if (is(T == enum)) {
            // compared as the property is stored: see @Enumerated
            return setParameterVariant(name, Variant(new EnumParameter(val)));
        } else static if (!is(EnumOfType!T == void)) { // Nullable!E
            return setParameterVariant(name, val.isNull ? Variant(null) : Variant(new EnumParameter(val.get)));
        } else {
            return setParameterVariant(name, Variant(val));
        }
    }

    /**
     * Sets the time limit, in seconds, for each SQL statement the query runs, as in Hibernate (#141): ddbc's
     * `Statement.setQueryTimeout` before each execution. It covers the queries that load the result's eager
     * relations within the same call too, each with the full limit, but not lazy loads later. 0, the default, keeps
     * the connection's own setting.
     *
     * When it runs out, the call throws ddbc's `SQLTimeoutException` (SQLSTATE `HYT00`; MySQL keeps the server's
     * error), and the session stays usable. With MySQL, mysql-native drops the session's connection after the
     * timeout's error, so an open transaction is lost. What counts depends on the database: see
     * [ddbc's README](https://github.com/buggins/ddbc#cancel-and-query-timeout).
     *
     * Throws: `QueryException` if `seconds` is negative.
     */
    Query setTimeout(int seconds) {
        enforceHelper!QueryException(seconds >= 0, "Query timeout must not be negative: " ~ to!string(seconds));
        timeout = seconds;
        return this;
    }

    /// The time limit set by `setTimeout`; 0 if none.
    int getTimeout() {
        return timeout;
    }

    /**
     * Skips the first rows of the result, for paging with `setMaxResults`, as in Hibernate (#54). 0, the default, skips
     * none.
     *
     * Both limit the rows that the database returns (`LIMIT` and `OFFSET`), for all methods that run the query. Without an
     * `ORDER BY` that puts every row in a definite place, e.g. one that ends with the key, the database may return the same row
     * on two pages. In a query that joins a collection, an object has one row for each of its members that match.
     *
     * Throws: `QueryException` if `firstResult` is negative.
     */
    Query setFirstResult(int firstResult) {
        enforceHelper!QueryException(firstResult >= 0, "The first result must not be negative: " ~ to!string(firstResult));
        this.firstResult = firstResult;
        return this;
    }

    /// The number of rows to skip, set by `setFirstResult`; 0 if none.
    int getFirstResult() {
        return firstResult;
    }

    /**
     * Limits the number of rows in the result, after those that `setFirstResult` skips. 0 returns none. The objects that
     * the rows refer to are loaded completely, with their collections.
     *
     * A row without an object counts too: in a query that selects the optional side of a `LEFT JOIN`, a page can have
     * fewer objects than `maxResults`, or none, although more rows follow.
     *
     * Throws: `QueryException` if `maxResults` is negative.
     */
    Query setMaxResults(int maxResults) {
        enforceHelper!QueryException(maxResults >= 0, "The number of results must not be negative: " ~ to!string(maxResults));
        this.maxResults = maxResults;
        return this;
    }

    /// The largest number of rows, set by `setMaxResults`; -1 if there is no limit.
    int getMaxResults() {
        return maxResults;
    }

    protected int timeout; // seconds; 0 keeps the connection's setting (#141)
    protected int firstResult;
    protected int maxResults = -1; // no limit
}


/// Allows reaction to basic SessionFactory occurrences
interface SessionFactoryObserver {
    ///Callback to indicate that the given factory has been closed.
    void sessionFactoryClosed(SessionFactory factory);
    ///Callback to indicate that the given factory has been created and is now ready for use.
    void sessionFactoryCreated(SessionFactory factory);
}

interface EventListeners {
    // TODO:
}

interface ConnectionProvider {
}

interface Settings {
    Dialect getDialect();
    ConnectionProvider getConnectionProvider();
    bool isAutoCreateSchema();
}

interface Mapping {
    string getIdentifierPropertyName(string className);
    Type getIdentifierType(string className);
    Type getReferencedPropertyType(string className, string propertyName);
}

class Configuration {
    bool dummy;
}

class EntityCache {
    const string name;
    const EntityInfo entity;
    Object[Variant] items;
    this(const EntityInfo entity) {
        this.entity = entity;
        this.name = entity.name;
    }
    bool hasKey(Variant key) {
        return ((key in items) !is null);
    }
    Object peek(Variant key) {
        if ((key in items) is null)
            return null;
        return items[key];
    }
    Object get(Variant key) {
        enforceHelper!CacheException((key in items) !is null, "entity " ~ name ~ " with key " ~ key.toString() ~ " not found in cache");
        return items[key];
    }
    void put(Variant key, Object obj) {
        items[key] = obj;
    }
    Object[] lookup(Variant[] keys, out Variant[] unknownKeys) {
        Variant[] unknown;
        Object[] res;
        foreach(key; keys) {
            Object obj = peek(normalize(key));
            if (obj !is null) {
                res ~= obj;
            } else {
                unknown ~= normalize(key);
            }
        }
        unknownKeys = unknown;
        return res;
    }
}

/// helper class to disconnect Lazy loaders from closed session.
class SessionAccessor {
    private SessionImpl _session;

    this(SessionImpl session) {
        _session = session;
    }
    /// returns session, with session state check - throws LazyInitializationException if attempting to get unfetched lazy data while session is closed
    SessionImpl get() {
        enforceHelper!LazyInitializationException(_session !is null, "Cannot read from closed session");
        return _session;
    }
    /// nulls session reference
    void onSessionClosed() {
        _session = null;
    }
}

/// Implementation of HibernateD session
class SessionImpl : Session {

    private bool closed;
    SessionFactoryImpl sessionFactory;
    private EntityMetaData metaData;
    Dialect dialect;
    DataSource connectionPool;
    Connection conn;
    Transaction currentTransaction;
    private Statement lastStatement; // the open statement prepared last, which cancelQuery() cancels (under statementLock)
    private Object statementLock;

    EntityCache[string] cache;

    /// The links in the join tables, as this session last read or wrote them, for each object's `@ManyToMany`
    /// properties: `update` writes only the changes since (#190). There are none for objects from elsewhere and for
    /// collections that aren't loaded. Dropped together with `cache`.
    private KnownLinks[void*] knownLinks;

    private static final class KnownLinks {
        Object owner; // keeps the object alive: its address is the key
        Links[string] properties; // by name
        Reference[string] references; // `@ManyToOne` and `@OneToOne` properties by name
    }

    private static struct Links {
        LazyCollectionLoader loader; // set when the session made the collection lazy; the links aren't known then
        string ownerKey; // the keyText of the object's key: the links belong to that row
        Variant[string] keys; // of the other objects, by keyText
        bool pending; // an array that a query is to load; stays set when that fails, the links aren't known then
    }

    /// A `@ManyToOne` or `@OneToOne` property as this session last read or wrote it: queries set it only if it is
    /// still the same, otherwise they'd undo a change that isn't saved yet (#184).
    private static struct Reference {
        Variant id; // the foreign key; no value for null
        string key; // its keyText, null for null
        const(void)* loader; // the LazyObjectLoader the session gave it
    }

    private KnownLinks addKnownLinks(Object obj) {
        if (KnownLinks* known = cast(void*) obj in knownLinks)
            return *known;
        auto added = new KnownLinks();
        added.owner = obj;
        knownLinks[cast(void*) obj] = added;
        return added;
    }

    private void setKnownLinks(const PropertyInfo p, Object obj, Links links) {
        addKnownLinks(obj).properties[p.propertyName] = links;
    }

    /// `obj`, whose key is `ownerId`, has the links to the objects with the keys `otherIds` in its property `p`.
    package void setKnownLinks(const PropertyInfo p, Object obj, Variant ownerId, Variant[] otherIds) {
        setKnownLinks(p, obj, Links(null, keyText(ownerId), keysByText(otherIds)));
    }

    private Links* getKnownLinks(const PropertyInfo p, Object obj) {
        if (KnownLinks* known = cast(void*) obj in knownLinks)
            return p.propertyName in known.properties;
        return null;
    }

    private void forgetKnownLinks(const PropertyInfo p, Object obj) {
        if (KnownLinks* known = cast(void*) obj in knownLinks)
            known.properties.remove(p.propertyName);
    }

    /// Whether the collection `p` of `obj`, whose key is `id`, is as this session last read or wrote it. A query then
    /// reads it again; otherwise it has changes that `update` is to save (#184).
    package bool isUnchanged(const PropertyInfo p, Object obj, Variant id) {
        Links* links = getKnownLinks(p, obj);
        if (links is null || links.ownerKey != keyText(id))
            return false;
        if (links.loader !is null)
            return isUntouched(p, obj, id);
        if (p.isLoadedFunc !is null && !p.isLoadedFunc(obj))
            return false; // the unloaded collection of another object
        foreach (element; p.getCollectionFunc(obj))
            if (element is null)
                return false; // still to be filled in
        return hasLinks(*links, p.getCollectionIds(obj));
    }

    private static bool hasLinks(ref Links links, Variant[] ids) {
        Variant[string] keys = keysByText(ids);
        return keys.length == links.keys.length && missingKeys(keys, links.keys).length == 0;
    }

    /// Whether the session keeps track of the `@ManyToOne` or `@OneToOne` property `p`: not without a column of its
    /// own, which `update` would write.
    private static bool isTracked(const PropertyInfo p) {
        return p.columnName !is null && !SchemaInfo.isEmbeddedKeyColumn(p.entity, p.columnName);
    }

    private Reference* getKnownReference(const PropertyInfo p, Object obj) {
        if (KnownLinks* known = cast(void*) obj in knownLinks)
            return p.propertyName in known.references;
        return null;
    }

    /// `obj` refers to `value` in the database, too.
    private void setKnownReference(const PropertyInfo p, Object obj, Object value) {
        if (!isTracked(p))
            return;
        Reference known;
        if (value !is null) {
            known.id = p.referencedEntity.getKey(value);
            known.key = referenceKey(known.id);
        }
        addKnownLinks(obj).references[p.propertyName] = known;
    }

    /// After `obj` was written: its references are the stored ones.
    private void setKnownReferences(const EntityInfo info, Object obj) {
        foreach (p; info)
            if ((p.oneToOne || p.manyToOne) && isTracked(p))
                setKnownReference(p, obj, p.getObjectFunc(obj)); // loaded: its key was written
    }

    /// Whether the reference `p` of `obj` has a change that `update` is to save.
    package bool isChanged(const PropertyInfo p, Object obj) {
        if (!isTracked(p))
            return false;
        Reference* known = getKnownReference(p, obj);
        if (known is null)
            return false;
        if (p.loaderContextFunc !is null) {
            if (const context = p.loaderContextFunc(obj))
                return context !is known.loader; // the unloaded reference of another object
        }
        Object value = p.getObjectFunc(obj);
        if (value is null || known.key is null)
            return value !is null || known.key !is null; // not by comparing the keys: "" == null
        return keyText(p.referencedEntity.getKey(value)) != known.key;
    }

    /// The objects in the `@OneToMany` array `p` of `owner` that aren't stored as its members yet: new ones, and those
    /// with an unsaved change that makes them refer to `owner`.
    package Object[] unsavedMembers(const PropertyInfo p, Object owner) {
        Object[] res;
        const reference = p.referencedProperty;
        foreach (obj; p.getCollectionFunc(owner)) {
            if (obj is null)
                continue;
            bool isNewMember;
            if (isTracked(reference))
                isNewMember = getKnownReference(reference, obj) is null;
            else // part of the key, so it can't change
                isNewMember = !p.referencedEntity.isKeySet(obj) || peekFromCache(p.referencedEntity.name, p.referencedEntity.getKey(obj)) !is obj;
            if (isNewMember || (isChanged(reference, obj) && reference.getObjectFunc(obj) is owner))
                res ~= obj;
        }
        return res;
    }

    /// A query sets the reference `p` of `obj`.
    package void setReference(const PropertyInfo p, Object obj, Object value) {
        const bool loaded = p.isLoadedFunc is null || p.isLoadedFunc(obj);
        if (!loaded || p.getObjectFunc(obj) !is value) {
            undoOnFailure(p, obj);
            p.setObjectFunc(obj, value);
        }
        setKnownReference(p, obj, value);
    }

    /// A query sets the lazy reference `p` of `obj` to the object with the key `id`, loaded when it's used. Without a
    /// column of its own, `id` is the key of `obj`, and the object is the one that refers to it (#201).
    package void setLazyReference(const PropertyInfo p, Object obj, Variant id) {
        if (Reference* known = getKnownReference(p, obj)) {
            if (known.loader !is null && p.loaderContextFunc(obj) is known.loader && keyText(known.id) == keyText(id))
                return; // the same, and maybe being loaded right now, by the query that came here
        }
        undoOnFailure(p, obj);
        LazyObjectLoader loader = new LazyObjectLoader(accessor, p, id, obj);
        p.setObjectDelegateFunc(obj, &loader.load);
        // also one that isn't tracked: a query that runs while it's being loaded must not replace the loader (#199)
        addKnownLinks(obj).references[p.propertyName] = Reference(id, referenceKey(id), cast(void*) loader);
    }

    /// The lazy reference `p` of `obj` was loaded: its key may be written differently than the foreign key where the
    /// database ignores case.
    package void lazyReferenceLoaded(const PropertyInfo p, Object obj, Object value) {
        Reference* known = getKnownReference(p, obj);
        if (known !is null && known.loader is p.loaderContextFunc(obj))
            known.key = referenceKey(p.referencedEntity.getKey(value));
    }

    /// `keyText` that isn't null, which means no reference, for an empty string
    private static string referenceKey(Variant id) {
        const text = keyText(id);
        return text is null ? "" : text;
    }

    /// Sets the lazy collection `p` of `obj`, whose key is `id`, to be loaded when it's used.
    private void setLazyCollection(const PropertyInfo p, Object obj, Variant id) {
        if (isUntouched(p, obj, id))
            return; // and maybe being loaded right now, by the query that came here
        LazyCollectionLoader loader = new LazyCollectionLoader(accessor, p, id, obj);
        p.setCollectionDelegateFunc(obj, &loader.load);
        if (p.manyToMany)
            setKnownLinks(p, obj, Links(loader, keyText(id)));
    }

    /// Whether the collection `p` of `obj` is still to be loaded as this session set it up, for the key `id`. It isn't
    /// when it was assigned the unloaded collection of another object.
    private bool isUntouched(const PropertyInfo p, Object obj, Variant id) {
        if (p.loaderContextFunc is null)
            return false;
        Links* links = getKnownLinks(p, obj);
        return links !is null && links.loader !is null && p.loaderContextFunc(obj) is cast(void*) links.loader
            && links.ownerKey == keyText(id);
    }

    /// After all properties were copied from `from` to `to`, another object for the same row: `to`'s `@ManyToMany`
    /// collections get loaders, arrays and known links of their own.
    private void copyKnownLinks(const EntityInfo info, Object to, Object from) {
        if (to is from)
            return;
        Variant id = info.getKey(from);
        foreach (p; info) {
            if (!p.manyToMany)
                continue;
            Links* links = getKnownLinks(p, from);
            if (isUntouched(p, from, id)) {
                setLazyCollection(p, to, id);
                continue;
            }
            if (p.isLoadedFunc is null || p.isLoadedFunc(from))
                p.setCollectionFunc(to, p.getCollectionFunc(from).dup);
            if (links !is null && links.loader is null)
                setKnownLinks(p, to, Links(null, links.ownerKey, links.keys.dup, links.pending));
            else
                forgetKnownLinks(p, to);
        }
    }

    /// Drops the cached entities and what is known about their collections.
    private void clearCache() nothrow {
        cache = null;
        knownLinks = null;
    }

    // While a query loads objects, with the queries it runs for their relations:
    private int loadDepth; // the number of queries that are loading, one inside the other
    private PropertyLoadMap arraysToLoad; // the `@ManyToMany` arrays of the objects read so far
    private LoadedObject[] loadedObjects; // the ones added to the cache
    private bool[void*] newObjects; // the same, by address
    private bool[void*] returnedObjects; // the ones a query returned so far, new or not
    private Variant[const PropertyInfo][void*] storedReferences; // foreign keys that the property doesn't show (yet)
    private Object[string] resolvedReferences; // the objects that foreign keys led to, see resolveReference
    private void delegate()[] undoSteps; // for what was set in the other objects
    private Object refreshing; // the object that `refresh` reads again, with changes that aren't saved
    private bool refreshRead; // its columns were read
    private Object[][const PropertyInfo] oldOwners; // the objects it referred to before, see moveRefreshedMember

    private static struct LoadedObject {
        string entityName;
        Variant key;
        Object obj;
    }

    /// A query starts to load objects; `endLoading` must follow. Returns whether it's the outermost one, which loads
    /// the arrays.
    package bool startLoading() {
        if (loadDepth++ > 0)
            return false;
        arraysToLoad = new PropertyLoadMap();
        return true;
    }

    package void endLoading() {
        if (--loadDepth == 0) {
            arraysToLoad = null;
            loadedObjects = null;
            newObjects = null;
            returnedObjects = null;
            storedReferences = null;
            resolvedReferences = null;
            undoSteps = null;
        }
    }

    /// The outermost query failed: later queries must not find objects in the cache whose relations are missing, nor
    /// objects that refer to those. `reachable`: the caller has an object that the query was to load, and with it maybe
    /// others; what is known about their links stays, or `update` would delete the links of a collection that wasn't
    /// loaded.
    package void forgetLoadedObjects(bool reachable) {
        auto steps = undoSteps;
        foreach_reverse (step; steps)
            step();
        foreach (loaded; loadedObjects) {
            EntityCache entities = getCache(loaded.entityName);
            if (entities.peek(normalize(loaded.key)) is loaded.obj)
                entities.items.remove(normalize(loaded.key));
            if (!reachable)
                knownLinks.remove(cast(void*) loaded.obj);
        }
    }

    /// Whether the current load read `obj` from the database; the others were in the cache before.
    package bool isNew(Object obj) {
        return (cast(void*) obj in newObjects) !is null;
    }

    /// Whether `refresh` reads `obj` again: the changes to its relations are to be discarded (#191).
    package bool isRefreshing(Object obj) {
        return refreshing !is null && obj is refreshing;
    }

    /// A query returned `obj`, which was in the cache before: whether its columns are to be read again, for `refresh`.
    /// If the load fails, the properties without a relation get their old values back; see undoOnFailure for the others.
    package bool startRefresh(const EntityInfo info, Object obj) {
        if (!isRefreshing(obj) || refreshRead)
            return false;
        refreshRead = true;
        Object old = info.createEntity();
        if (old is null)
            return true; // the class has no default constructor
        void copy(Object to, Object from) {
            foreach (p; info)
                if (p.simple || p.embedded)
                    p.copyFieldFunc(to, from);
        }
        copy(old, obj);
        undoSteps ~= { copy(obj, old); };
        return true;
    }

    /// Whether `refresh` read `obj` before, when a query returns it again: with more than one row for the key, as is possible on
    /// ClickHouse, the first one counts, or the references would come from another row than the columns.
    package bool isRefreshed(Object obj, bool firstReturn) {
        return !firstReturn && isRefreshing(obj);
    }

    /// Before `refresh` reads the `@ManyToMany` collection `p` of `obj` again: its links count as unknown, or an array
    /// whose stored links are the known ones would keep its changes.
    package void discardLinks(const PropertyInfo p, Object obj) {
        undoOnFailure(p, obj);
        forgetKnownLinks(p, obj);
    }

    /// Whether the current load comes across `obj` for the first time, as a query may return an object many times.
    package bool isFirstReturn(Object obj) {
        if (cast(void*) obj in returnedObjects)
            return false;
        returnedObjects[cast(void*) obj] = true;
        return true;
    }

    /// The foreign key `key` of the reference `p` leads to `value`, `null` if there is no such row.
    package void resolveReference(const PropertyInfo p, Variant key, Object value) {
        resolvedReferences[p.referencedEntity.name ~ ":" ~ keyText(key)] = value;
    }

    /// What the current load found for the foreign key `key` of the reference `p`; `null` if it didn't look for it yet.
    /// Without this, a foreign key that is spelled differently than the key, where the database ignores case, would be
    /// loaded again and again: it isn't found in the cache.
    package Object* getResolvedReference(const PropertyInfo p, Variant key) {
        return p.referencedEntity.name ~ ":" ~ keyText(key) in resolvedReferences;
    }

    /// The row of `obj` has the foreign key `id` for the reference `p`, which keeps an unsaved change or is set later.
    package void setStoredReference(const PropertyInfo p, Object obj, Variant id) {
        storedReferences.require(cast(void*) obj)[p] = id;
    }

    /// The key that `obj` refers to in the database by its property `p`, as this load read it; no value for null
    package Variant getStoredReference(const PropertyInfo p, Object obj) {
        if (auto kept = cast(void*) obj in storedReferences)
            if (Variant* id = p in *kept)
                return *id;
        if (p.loaderContextFunc !is null) {
            // not loaded: loading it here would load the collections of its object, which may hold `obj`, and so on
            const context = p.loaderContextFunc(obj);
            Reference* known = getKnownReference(p, obj);
            if (context !is null && known !is null && context is known.loader)
                return known.id;
        }
        Object value = p.getObjectFunc(obj);
        return value is null ? Variant.init : p.referencedEntity.getKey(value);
    }

    /// Before the current load sets the relation `p` of `obj`: if it fails, objects known before get the old value back.
    package void undoOnFailure(const PropertyInfo p, Object obj) {
        if (loadDepth == 0 || isNew(obj))
            return;
        const bool loaded = p.isLoadedFunc is null || p.isLoadedFunc(obj);
        if (p.oneToMany || p.manyToMany) {
            if (!loaded)
                return; // gets a new loader, which is as good
            Object[] old = p.getCollectionFunc(obj);
            Links* links = getKnownLinks(p, obj);
            const bool known = links !is null;
            Links oldLinks = known ? *links : Links.init;
            undoSteps ~= {
                p.setCollectionFunc(obj, old);
                if (known)
                    setKnownLinks(p, obj, oldLinks);
            };
            return;
        }
        Reference* reference = getKnownReference(p, obj);
        const bool known = reference !is null;
        Reference oldReference = known ? *reference : Reference.init;
        if (loaded) {
            Object old = p.getObjectFunc(obj);
            undoSteps ~= {
                p.setObjectFunc(obj, old);
                if (known)
                    addKnownLinks(obj).references[p.propertyName] = oldReference;
            };
        } else if (known && p.loaderContextFunc(obj) is oldReference.loader) {
            undoSteps ~= { setLazyReference(p, obj, oldReference.id); };
        }
    }

    /// A query returned `obj`, which was in the cache before: reads the `@ManyToMany` array `p` again.
    package void addArrayToLoad(const PropertyInfo p, Variant id, Object obj) {
        arraysToLoad.add(p, id, obj);
    }

    /// Sets the `@ManyToMany` array `p` of `owner`, whose links are the ones to `objects`.
    package void setLoadedArray(const PropertyInfo p, Object owner, Object[] objects) {
        Variant[] keys;
        foreach (obj; objects)
            keys ~= p.referencedEntity.getKey(obj);
        if (!isNew(owner)) {
            Links* links = getKnownLinks(p, owner);
            if (links !is null && !links.pending && hasLinks(*links, keys))
                return; // the same: keeps the array
            undoOnFailure(p, owner);
        }
        p.setCollectionFunc(owner, objects);
        setKnownLinks(p, owner, p.entity.getKey(owner), keys);
    }

    /// A query read `obj`, which wasn't in the cache: adds it, and schedules its `@ManyToMany` arrays to be loaded.
    package void addLoadedObject(const EntityInfo info, Variant key, Object obj) {
        putToCache(info.name, key, obj);
        loadedObjects ~= LoadedObject(info.name, key, obj);
        newObjects[cast(void*) obj] = true;
        knownLinks.remove(cast(void*) obj); // of another row, when the caller reuses an object
        foreach (p; info) {
            if (p.manyToMany && !p.lazyLoad) {
                Variant id = info.getKey(obj);
                p.setCollectionFunc(obj, null); // an object that the caller reuses may hold another row's array
                setKnownLinks(p, obj, Links(null, keyText(id), null, true));
                arraysToLoad.add(p, id, obj);
            } else if (p.oneToMany && !p.lazyLoad) {
                p.setCollectionFunc(obj, null); // the same; its members are loaded with the other relations
            }
        }
    }

    /// The arrays scheduled since the last call, `null` if there are none
    package PropertyLoadMap takeArraysToLoad() {
        if (arraysToLoad.length == 0)
            return null;
        PropertyLoadMap res = arraysToLoad;
        arraysToLoad = new PropertyLoadMap();
        return res;
    }

    private SessionAccessor _accessor;
    @property SessionAccessor accessor() {
        return _accessor;
    }

    package EntityCache getCache(string entityName) {
        EntityCache res;
        if ((entityName in cache) is null) {
            res = new EntityCache(metaData[entityName]);
            cache[entityName] = res;
        } else {
            res = cache[entityName];
        }
        return res;
    }

    package bool keyInCache(string entityName, Variant key) {
        return getCache(entityName).hasKey(normalize(key));
    }

    package Object peekFromCache(string entityName, Variant key) {
        return getCache(entityName).peek(normalize(key));
    }

    package Object getFromCache(string entityName, Variant key) {
        return getCache(entityName).get(normalize(key));
    }

    package void putToCache(string entityName, Variant key, Object value) {
        return getCache(entityName).put(normalize(key), value);
    }

    package Object[] lookupCache(string entityName, Variant[] keys, out Variant[] unknownKeys) {
        return getCache(entityName).lookup(keys, unknownKeys);
    }

    override EntityMetaData getMetaData() {
        return metaData;
    }

    private void checkClosed() {
        enforceHelper!SessionException(!closed, "Session is closed");
    }

    this(SessionFactoryImpl sessionFactory, EntityMetaData metaData, Dialect dialect, DataSource connectionPool) {
        trace("Creating session");
        this.sessionFactory = sessionFactory;
        this.metaData = metaData;
        this.dialect = dialect;
        this.connectionPool = connectionPool;
        this.conn = connectionPool.getConnection();
        this._accessor = new SessionAccessor(this);
        this.statementLock = new Object();
    }

    /// Prepares `sql` on the session's connection: until closeStatement(), it's the statement cancelQuery() cancels.
    package PreparedStatement prepareStatement(string sql) {
        PreparedStatement stmt = conn.prepareStatement(sql);
        synchronized (statementLock)
            lastStatement = stmt;
        return stmt;
    }

    /// Closes a statement from prepareStatement(): cancelQuery() no longer reaches it.
    package void closeStatement(Statement stmt) {
        synchronized (statementLock)
            if (lastStatement is stmt)
                lastStatement = null;
        stmt.close();
    }

    override Transaction beginTransaction() {
        // See: hibernate/internal/AbstractSharedSessionContract.accessTransaction()
        checkClosed();
        if (currentTransaction is null) {
            currentTransaction = new TransactionImpl(this);
        }
        currentTransaction.begin();
        return currentTransaction;
    }
    override void cancelQuery() {
        Statement stmt;
        synchronized (statementLock)
            stmt = lastStatement;
        if (stmt !is null)
            stmt.cancel(); // (ddbc: nothing happens unless this statement runs, also once it's closed)
    }
    /// Evicts all entities from the session's cache: later loads read them from the database again.
    override void clear() {
        checkClosed();
        clearCache();
    }
    ///Does this session contain any changes which must be synchronized with the database? In other words, would any DML operations be executed if we flushed this session?
    override bool isDirty() {
        throw new HibernatedException("Method not implemented");
    }
    /// Check if the session is still open.
    override bool isOpen() {
        return !closed;
    }
    /// Check if the session is currently connected.
    override bool isConnected() {
        return !closed;
    }
    /++
    End the session by releasing the JDBC connection and cleaning up. An active transaction is rolled back first:
    closing the connection would commit it on some databases (Oracle's logoff does), #135.
    +/
    override Connection close() {
        checkClosed();
        if (currentTransaction !is null && currentTransaction.isActive()) {
            if (auto e = collectException(currentTransaction.rollback())) // the session closes anyway
                warning("Rolling back the active transaction while closing the session failed: " ~ e.msg);
        }
        _accessor.onSessionClosed();
        closed = true;
        synchronized (statementLock)
            lastStatement = null; // cancelQuery() does nothing from now on
        sessionFactory.sessionClosed(this);
        trace("closing connection");
        assert(conn !is null);
        conn.close();
        return null;
    }
    ///Check if this instance is associated with this Session
    override bool contains(Object object) {
        throw new HibernatedException("Method not implemented");
    }
    override SessionFactory getSessionFactory() {
        checkClosed();
        return sessionFactory;
    }

    override string getEntityName(Object object) {
        checkClosed();
        return metaData.findEntityForObject(object).name;
    }

    override string getEntityName(TypeInfo_Class type) {
        checkClosed();
        return metaData.getEntityName(type);
    }

    override Object getObject(string entityName, Variant id) {
        auto info = metaData.findEntity(entityName);
        return getObject(info, null, id);
    }

    /// Read the persistent state associated with the given identifier into the given transient instance.
    override Object loadObject(string entityName, Variant id) {
        Object obj = getObject(entityName, id);
        enforceHelper!ObjectNotFoundException(obj !is null, "Entity " ~ entityName ~ " with id " ~ to!string(id) ~ " not found");
        return obj;
    }

    /// Read the persistent state associated with the given identifier into the given transient instance
    override void loadObject(Object obj, Variant id) {
        auto info = metaData.findEntityForObject(obj);
        Object found = getObject(info, obj, id);
        enforceHelper!ObjectNotFoundException(found !is null, "Entity " ~ info.name ~ " with id " ~ to!string(id) ~ " not found");
    }

    /// Read the persistent state associated with the given identifier into the given transient instance
    Object getObject(const EntityInfo info, Object obj, Variant id) {
        return createKeyQuery(info, id).uniqueResult(obj);
    }

    /// The query for the object with the key `id`
    private Query createKeyQuery(const EntityInfo info, Variant id) {
        if (info.getKeyProperty().relation == RelationType.Embedded) {
            auto embeddedEntityInfo = info.getKeyProperty().referencedEntity;
            string hql = "FROM " ~ info.name ~ " WHERE ";
            bool isFirst = true;
            foreach (propertyInfo; embeddedEntityInfo) {
                if (isFirst) {
                    isFirst = false;
                } else {
                    hql ~= " AND ";
                }
                hql ~= info.getKeyProperty().propertyName ~ "." ~ propertyInfo.propertyName ~ "=:" ~ propertyInfo.propertyName;
            }
            Query q = createQuery(hql);
            foreach (propertyInfo; embeddedEntityInfo) {
                q = q.setParameter(
                        propertyInfo.propertyName,
                        embeddedEntityInfo.getPropertyValue(id.get!Object, propertyInfo.propertyName));
            }
            return q;
        } else {
            string hql = "FROM " ~ info.name ~ " WHERE " ~ info.getKeyProperty().propertyName ~ "=:Id";
            return createQuery(hql).setParameter("Id", id);
        }
    }

    /// Read entities referenced by property
    Object[] loadReferencedObjects(const EntityInfo info, string referencePropertyName, Variant fk) {
        string hql = "SELECT a2 FROM " ~ info.name ~ " AS a1 JOIN a1." ~ referencePropertyName ~ " AS a2 WHERE a1." ~ info.getKeyProperty().propertyName ~ "=:Fk";
        Query q = createQuery(hql).setParameter("Fk", fk);
        Object[] res = q.listObjects();
        return res;
    }

    /// The object that refers to the one with the key `id` by the other side of the `@OneToOne` property `p`, which has
    /// no column; `null` if there is none
    package Object loadReferringObject(const PropertyInfo p, Variant id) {
        Object[] res = createQuery("FROM " ~ p.referencedEntity.name ~ " WHERE " ~ p.referencedPropertyName ~ "."
                ~ p.entity.keyProperty.propertyName ~ "=:Id").setParameter("Id", id).listObjects();
        return res.length > 0 ? res[0] : null;
    }

    /// Re-read the state of the given instance from the underlying database, with its relations (#191).
    override void refresh(Object obj) {
        checkClosed();
        auto info = metaData.findEntityForObject(obj);
        enforceHelper!TransientObjectException(info.isKeySet(obj), "Cannot refresh entity " ~ info.name ~ ": no Id specified");
        Variant id = info.getKey(obj);
        Object cached = peekFromCache(info.name, id);
        if (cached is null) {
            id = getStoredKey(info, id);
            cached = peekFromCache(info.name, id);
        }
        if (cached !is null && cached !is obj) {
            refreshColumns(info, obj, id); // a query would return the other object, maybe with unsaved changes
            return;
        }
        // An object from elsewhere: the session's from now on, unless this fails
        const bool added = cached is null;
        const bool wasKnown = (cast(void*) obj in knownLinks) !is null;
        void takeBack() {
            if (!added)
                return;
            if (peekFromCache(info.name, id) is obj)
                getCache(info.name).items.remove(normalize(id));
            if (!wasKnown)
                knownLinks.remove(cast(void*) obj);
        }
        if (added)
            putToCache(info.name, id, obj);
        scope(failure) takeBack();
        Object[] found;
        {
            refreshing = obj;
            refreshRead = false;
            scope(exit) {
                refreshing = null;
                oldOwners = null;
            }
            foreach (p; info)
                if (p.manyToOne && isTracked(p) && memberCollections(p).length > 0) // part of the key can't change
                    oldOwners[p] = getKnownOwners(p, obj);
            found = (cast(QueryImpl) createKeyQuery(info, id)).listObjects(obj); // maybe more than one row on ClickHouse
        }
        enforceHelper!ObjectNotFoundException(found.length > 0, "Entity " ~ info.name ~ " with id " ~ to!string(id) ~ " not found");
        if (found[0] !is obj) {
            // the session has another object for the row, with a key that isn't written like the one in obj
            takeBack();
            refreshColumns(info, obj, id);
        }
    }

    /// The `@OneToMany` collections whose members are the objects that refer to their owner by `p`
    private static const(PropertyInfo)[] memberCollections(const PropertyInfo p) {
        const(PropertyInfo)[] res;
        foreach (collection; p.referencedEntity)
            if (collection.oneToMany && collection.referencedProperty is p)
                res ~= collection;
        return res;
    }

    /// The objects in the session that `obj` refers to by the `@ManyToOne` property `p`, in the object and in the
    /// database, without loading them: none, one, or two if there is an unsaved change.
    private Object[] getKnownOwners(const PropertyInfo p, Object obj) {
        Object[] res;
        if (p.isLoadedFunc is null || p.isLoadedFunc(obj)) {
            if (Object value = p.getObjectFunc(obj))
                res ~= value;
        }
        Reference* known = getKnownReference(p, obj);
        if (known !is null && known.id.hasValue) {
            Object value = peekSpelled(p.referencedEntity, known.id);
            if (value !is null && !(res.length > 0 && res[0] is value))
                res ~= value;
        }
        return res;
    }

    /// `peekFromCache` for a foreign key, which may be spelled differently than the key where the database ignores
    /// case: only the database knows which key it is then.
    private Object peekSpelled(const EntityInfo info, Variant foreignKey) {
        Object res = peekFromCache(info.name, foreignKey);
        if (res !is null || foreignKey.type != typeid(string) || getCache(info.name).items.length == 0)
            return res;
        return peekFromCache(info.name, getStoredKey(info, foreignKey));
    }

    /// The key of the row that the database finds for the string `id`: it may be spelled differently where the database
    /// ignores case. Keys of other types are returned as they are, as is `id` if there is no row.
    private Variant getStoredKey(const EntityInfo info, Variant id) {
        if (id.type != typeid(string))
            return id;
        const name = info.keyProperty.propertyName;
        QueryImpl q = cast(QueryImpl) createQuery("SELECT a." ~ name ~ " FROM " ~ info.name ~ " AS a WHERE a." ~ name
                ~ "=:Id").setParameter("Id", id);
        Variant[][] rows = q.listDriverRows();
        return rows.length > 0 ? rows[0][0] : id;
    }

    /// Whether `a` and `b` are objects for the same row. The parts of an `@EmbeddedId` are compared one by one, as its
    /// class may have no `opEquals`.
    private static bool isSameRow(const EntityInfo info, Object a, Object b) {
        if (a is b)
            return true;
        if (a is null || b is null || !info.isKeySet(a) || !info.isKeySet(b))
            return false;
        const key = info.keyProperty;
        if (!key.embedded)
            return keyText(info.getKey(a)) == keyText(info.getKey(b));
        Object keyA = key.getObjectFunc(a);
        Object keyB = key.getObjectFunc(b);
        foreach (part; key.referencedEntity)
            if (keyText(part.getFunc(keyA)) != keyText(part.getFunc(keyB)))
                return false;
        return true;
    }

    /// After the object of `refresh` was read again: it belongs to the loaded `@OneToMany` collections of the objects it
    /// refers to, and no longer to those of the ones it referred to before.
    package void moveRefreshedMember() {
        import std.algorithm : canFind, filter;
        import std.array : array;
        foreach (p, old; oldOwners) {
            // the row counts: without a usable toHash of the key's class, the collection may hold another object for it
            bool isMember(Object o) { return isSameRow(p.entity, o, refreshing); }
            Object[] owners = getKnownOwners(p, refreshing); // the same in the object and in the database now
            foreach (collection; memberCollections(p)) {
                void change(Object owner, bool member) {
                    if (collection.isLoadedFunc !is null && !collection.isLoadedFunc(owner))
                        return;
                    Object[] members = collection.getCollectionFunc(owner);
                    if (members.canFind!(o => isMember(o)) == member)
                        return;
                    undoOnFailure(collection, owner);
                    collection.setCollectionFunc(owner, member ? members ~ refreshing : members.filter!(o => !isMember(o)).array);
                }
                foreach (owner; old)
                    if (!owners.canFind!(o => isSameRow(p.referencedEntity, o, owner))) // maybe from before `clear`
                        change(owner, false);
                foreach (owner; owners)
                    change(owner, true);
            }
        }
    }

    /// Reads the properties of `obj` that aren't relations again.
    private void refreshColumns(const EntityInfo info, Object obj, Variant id) {
        string query = metaData.generateFindByPkForEntity(dialect, info);
        trace("refresh query: " ~ query);
        PreparedStatement stmt = prepareStatement(query);
        scope(exit) closeStatement(stmt);
        if (info.keyProperty.relation == RelationType.Embedded) {
            int pos = 1;
            foreach (pi; info.keyProperty.referencedEntity()) {
                stmt.setVariant(pos++, pi.getFunc(id.get!Object));
            }
        } else {
            stmt.setVariant(1, id);
        }
        ResultSet rs = stmt.executeQuery();
        //trace("returned rows: " ~ to!string(rs.getFetchSize()));
        scope(exit) rs.close();
        if (rs.next()) {
            //trace("reading columns");
            metaData.readAllColumns(obj, rs, 1);
            //trace("value: " ~ obj.toString);
        } else {
            // not found!
            enforceHelper!ObjectNotFoundException(false, "Entity " ~ info.name ~ " with id " ~ to!string(id) ~ " not found");
        }
    }

    private void saveRelations(const EntityInfo ei, Object obj) {
        foreach(p; ei) {
            if (p.manyToMany) {
                saveRelations(p, obj);
            }
        }
    }

    private void saveRelations(const PropertyInfo p, Object obj) {
        Variant thisId = p.entity.getKey(obj);
        Variant[] otherIds = p.getCollectionIds(obj);
        forgetKnownLinks(p, obj); // after reading the collection, which may load it; for an insert that fails
        if (otherIds.length > 0)
            insertRelationRows(p, thisId, otherIds);
        setKnownLinks(p, obj, thisId, otherIds);
    }

    // The keys of join-table rows are bound as parameters, not written into the SQL: the driver then writes them
    // as it writes the entity's own key column (dates in the stored form, strings without any escaping), #122.
    // Statements bind at most about 900 parameters: SQLite before 3.32 allows 999 per statement.
    private enum maxRelationParameters = 900;

    private void insertRelationRows(const PropertyInfo p, Variant thisId, Variant[] otherIds,
            scope void delegate(Variant[]) written = null) {
        import std.range : chunks;
        foreach (chunk; otherIds.chunks(maxRelationParameters / 2)) {
            PreparedStatement stmt = prepareStatement(p.joinTable.getInsertSQL(dialect, chunk.length));
            scope(exit) closeStatement(stmt);
            int index = 1;
            foreach (otherId; chunk) {
                stmt.setVariant(index++, thisId);
                stmt.setVariant(index++, otherId);
            }
            stmt.executeUpdate();
            if (written !is null)
                written(chunk);
        }
    }

    private void deleteRelationRows(const PropertyInfo p, Variant thisId, Variant[] otherIds,
            scope void delegate(Variant[]) written = null) {
        import std.range : chunks;
        foreach (chunk; otherIds.chunks(maxRelationParameters - 1)) {
            PreparedStatement stmt = prepareStatement(p.joinTable.getDeleteSQL(dialect, chunk.length));
            scope(exit) closeStatement(stmt);
            stmt.setVariant(1, thisId);
            int index = 2;
            foreach (otherId; chunk)
                stmt.setVariant(index++, otherId);
            stmt.executeUpdate();
            if (written !is null)
                written(chunk);
        }
    }

    private void updateRelations(const EntityInfo ei, Object obj) {
        foreach(p; ei) {
            if (p.manyToMany) {
                updateRelations(p, obj);
            }
        }
    }

    private void deleteRelations(const EntityInfo ei, Object obj) {
        foreach(p; ei) {
            if (p.manyToMany) {
                deleteRelations(p, obj);
            }
        }
    }

    private Variant[] readRelationIds(const PropertyInfo p, Variant thisId) {
        Variant[] res;
        PreparedStatement stmt = prepareStatement(p.joinTable.getOtherKeySelectSQL(dialect));
        scope(exit) closeStatement(stmt);
        stmt.setVariant(1, thisId);
        ResultSet rs = stmt.executeQuery();
        scope(exit) rs.close();
        while (rs.next()) {
            res ~= readStoredKey(rs, 1, p.referencedEntity.getKeyProperty());
        }
        return res;
    }

    /// Keys are compared by their text: the ones read back from the database may have another type than the entity's
    /// key (an int for a long, a SQLite date as text).
    private static Variant[string] keysByText(Variant[] keys) {
        Variant[string] res;
        foreach (key; keys)
            res[keyText(key)] = key;
        return res;
    }

    /// The keys in `from` that are not in `other`
    private static Variant[] missingKeys(Variant[string] from, Variant[string] other) {
        Variant[] res;
        foreach (text, key; from)
            if (text !in other)
                res ~= key;
        return res;
    }

    private void updateRelations(const PropertyInfo p, Object obj) {
        Variant thisId = p.entity.getKey(obj);
        if (isUntouched(p, obj, thisId))
            return; // not loaded, so not changed
        Variant[string] newKeys = keysByText(p.getCollectionIds(obj)); // may load the collection
        Links* known = getKnownLinks(p, obj);
        const bool sameRow = known !is null && known.ownerKey == keyText(thisId);
        if (sameRow && known.pending && newKeys.length == 0)
            return; // an array that couldn't be loaded: it isn't empty because the links were removed
        if (sameRow && known.loader is null && !known.pending) {
            // Only what changed since the session read or wrote the links: others may have been added meanwhile,
            // through the other side of the relation or by another session, and stay (#190).
            Variant[] keysToDelete = missingKeys(known.keys, newKeys);
            Variant[] keysToAdd = missingKeys(newKeys, known.keys);
            if (keysToAdd.length > 0) { // they may have been added meanwhile, too
                Variant[string] stored = keysByText(readRelationIds(p, thisId));
                keysToAdd = missingKeys(keysByText(keysToAdd), stored);
                // Unknown rows may be the same links with keys that read back in a form keyText doesn't match:
                // delete those, or they'd be inserted twice. Usually there are none, and nothing to delete.
                if (keysToAdd.length > 0 && missingKeys(stored, known.keys).length > 0)
                    deleteRelationRows(p, thisId, keysToAdd);
            }
            // After each statement: when a later one fails, the next update writes what is missing then.
            deleteRelationRows(p, thisId, keysToDelete, (Variant[] keys) {
                foreach (key; keys)
                    known.keys.remove(keyText(key));
            });
            insertRelationRows(p, thisId, keysToAdd, (Variant[] keys) {
                foreach (key; keys)
                    known.keys[keyText(key)] = key;
            });
            known.keys = newKeys;
            return;
        }
        // An object from elsewhere, or a collection assigned without loading it: it replaces all links.
        Variant[string] stored = keysByText(readRelationIds(p, thisId));
        // Delete first: if a key reads back in a form keyText doesn't match, its row is deleted and inserted again;
        // inserting first would insert it twice and then delete both, losing the relation on every update. The cost:
        // without a transaction (always on ClickHouse), a failing insert leaves the removed relations deleted.
        deleteRelationRows(p, thisId, missingKeys(stored, newKeys));
        insertRelationRows(p, thisId, missingKeys(newKeys, stored));
        if (peekFromCache(p.entity.name, thisId) is obj)
            setKnownLinks(p, obj, thisId, newKeys.values);
        else
            forgetKnownLinks(p, obj);
    }

    private void deleteRelations(const PropertyInfo p, Object obj) {
        forgetKnownLinks(p, obj);
        Variant thisId = p.entity.getKey(obj);
        // only when there are rows: a DELETE is a mutation on ClickHouse, much more expensive than the SELECT
        if (readRelationIds(p, thisId).length == 0)
            return;
        PreparedStatement stmt = prepareStatement(p.joinTable.getDeleteAllSQL(dialect));
        scope(exit) closeStatement(stmt);
        stmt.setVariant(1, thisId);
        stmt.executeUpdate();
    }


    /// Runs the `@Generator` of each property other than the key that isn't set, also in embedded objects that
    /// aren't null (#114); `save` and `persist` call it just before the insert, once the key is settled. A
    /// generator that returns no value (an empty `Variant`) leaves its property unset. The key's generator runs
    /// in `save` as before; the parts of an `@EmbeddedId` are the caller's, their generators don't run (#164).
    private void generateNonKeyValues(Object obj, const EntityInfo info) {
        foreach (p; info) {
            if (p.key)
                continue;
            if (p.embedded) {
                Object em = p.getObjectFunc(obj);
                if (em !is null)
                    generateNonKeyValues(em, p.referencedEntity);
            } else if (p.generatorFunc !is null && !p.isSetFunc(obj)) {
                Variant value = p.generatorFunc(conn, p);
                if (!isNullVariant(value))
                    p.setFunc(obj, value);
            }
        }
    }

    /// The insert of an object whose key the caller has set.
    private string insertWithKeySQL(Object obj, const EntityInfo info) {
        string query = metaData.generateInsertAllFieldsForEntity(obj, dialect, info);
        return info.getKeyProperty().generated ? dialect.getInsertWithKeySQL(query, info) : query;
    }

    /// Persist the given transient instance, first assigning a generated identifier if not assigned; returns generated value
    override Variant save(Object obj) {
        auto info = metaData.findEntityForObject(obj);
        enforceEmbeddedKeyComplete(info, obj);
        if (!info.isKeySet(obj)) {
            if (info.getKeyProperty().generated && !dialect.supportsGeneratedKeys()) {
                // the database cannot generate keys: the dialect generates it before the insert
                Variant generatedKey = dialect.generateKey(conn, info);
                enforceKeyGenerated(generatedKey, info, "The dialect generated no key");
                info.setKey(obj, generatedKey);
                generateNonKeyValues(obj, info);
                string query = metaData.generateInsertAllFieldsForEntity(obj, dialect, info);
                PreparedStatement stmt = prepareStatement(query);
                scope(exit) closeStatement(stmt);
                metaData.writeAllColumns(obj, stmt, 1);
                stmt.executeUpdate();
            } else if (info.getKeyProperty().generated) {
                // autogenerated on DB side
                generateNonKeyValues(obj, info);
                string query = dialect.appendInsertToFetchGeneratedKey(metaData.generateInsertNoKeyForEntity(obj, dialect, info), info);
				PreparedStatement stmt = prepareStatement(query);
				scope(exit) closeStatement(stmt);
				metaData.writeAllColumns(obj, stmt, 1, true);
				Variant generatedKey;
				stmt.executeUpdate(generatedKey);
				enforceKeyGenerated(generatedKey, info, "The database returned no generated key (the row was inserted)");
			    info.setKey(obj, generatedKey);
            } else if (info.getKeyProperty().generatorFunc !is null) {
                // has generator function
                Variant generatedKey = info.getKeyProperty().generatorFunc(conn, info.getKeyProperty());
                enforceKeyGenerated(generatedKey, info, "The key generator returned no key");
                info.setKey(obj, generatedKey);
                generateNonKeyValues(obj, info);
                string query = metaData.generateInsertAllFieldsForEntity(obj, dialect, info);
                PreparedStatement stmt = prepareStatement(query);
                scope(exit) closeStatement(stmt);
                metaData.writeAllColumns(obj, stmt, 1);
                stmt.executeUpdate();
            } else {
                throw new PropertyValueException("Key is not set and no generator is specified");
            }
        } else {
            generateNonKeyValues(obj, info);
			string query = insertWithKeySQL(obj, info);
			PreparedStatement stmt = prepareStatement(query);
			scope(exit) closeStatement(stmt);
			metaData.writeAllColumns(obj, stmt, 1);
			stmt.executeUpdate();
        }
        Variant key = info.getKey(obj);
        putToCache(info.name, key, obj);
        setKnownReferences(info, obj);
        saveRelations(info, obj);
        return key;
    }

	/// Persist the given transient instance.
	override void persist(Object obj) {
        auto info = metaData.findEntityForObject(obj);
        enforceHelper!TransientObjectException(info.isKeySet(obj), "Cannot persist entity w/o key assigned");
        enforceEmbeddedKeyComplete(info, obj);
        generateNonKeyValues(obj, info);
		string query = insertWithKeySQL(obj, info);
		PreparedStatement stmt = prepareStatement(query);
		scope(exit) closeStatement(stmt);
		metaData.writeAllColumns(obj, stmt, 1);
		stmt.executeUpdate();
        Variant key = info.getKey(obj);
        putToCache(info.name, key, obj);
        setKnownReferences(info, obj);
        saveRelations(info, obj);
    }

    /// Refuses an `@EmbeddedId` with an unset `@Generated` part: the database would choose its value, which isn't
    /// read back, so the object would no longer match its row (#172).
    private static void enforceEmbeddedKeyComplete(const EntityInfo info, Object obj) {
        const key = info.getKeyProperty();
        if (!key.embedded || !info.isKeySet(obj))
            return;
        Object keyObject = key.getObjectFunc(obj);
        foreach (part; key.referencedEntity)
            enforceHelper!TransientObjectException(!part.generated || part.isSetFunc(keyObject), "Entity " ~ info.name
                    ~ ": the part " ~ part.propertyName ~ " of the key " ~ key.propertyName
                    ~ " is not set; generated values are not supported in an @EmbeddedId");
    }

    override void update(Object obj) {
        auto info = metaData.findEntityForObject(obj);
        enforceHelper!TransientObjectException(info.isKeySet(obj), "Cannot persist entity w/o key assigned");
        enforceEmbeddedKeyComplete(info, obj);
        string query = metaData.generateUpdateForEntity(obj, dialect, info);
        //trace("Query: " ~ query);
        if (query.length > 0) { // else the entity has only a key and collections
            PreparedStatement stmt = prepareStatement(query);
            scope(exit) closeStatement(stmt);
            int columnCount = metaData.writeAllColumns(obj, stmt, 1, true);
            if (info.keyProperty.relation == RelationType.Embedded) {
                metaData.writeAllColumns(info.getKey(obj).get!Object, stmt, columnCount + 1, false);
            } else {
                info.keyProperty.writeFunc(obj, stmt, columnCount + 1);
            }
            stmt.executeUpdate();
        }
        if (peekFromCache(info.name, info.getKey(obj)) is obj)
            setKnownReferences(info, obj);
        updateRelations(info, obj);
    }

    // renamed from Session.delete since delete is D keyword
    override void remove(Object obj) {
        auto info = metaData.findEntityForObject(obj);
        enforceEmbeddedKeyComplete(info, obj);
        deleteRelations(info, obj);
        string query = "DELETE FROM " ~ dialect.quoteIfNeeded(info.tableName) ~ " WHERE ";
        if (info.keyProperty.relation == RelationType.Embedded) {
            auto embeddedEntityInfo = info.getKeyProperty().referencedEntity;
            bool isFirst = true;
            foreach (propertyInfo; embeddedEntityInfo) {
                if (isFirst) {
                    isFirst = false;
                } else {
                    query ~= " AND ";
                }
                query ~= dialect.quoteIfNeeded(info.getKeyProperty().embeddedColumnName(propertyInfo)) ~ "=?";
            }
        } else {
            query ~= dialect.quoteIfNeeded(info.getKeyProperty().columnName) ~ "=?";
        }
		PreparedStatement stmt = prepareStatement(query);
		scope(exit) closeStatement(stmt);
        if (info.keyProperty.relation == RelationType.Embedded) {
            metaData.writeAllColumns(info.getKey(obj).get!Object, stmt, 1, false);
        } else {
            info.getKeyProperty().writeFunc(obj, stmt, 1);
        }
		stmt.executeUpdate();
	}

	/// Create a new instance of Query for the given HQL query string
	override Query createQuery(string queryString) {
		return new QueryImpl(this, queryString);
	}

    /// Execute a discrete piece of work using the supplied connection.
    override void doWork(void delegate(Connection) func) {
        func(conn);
    }
}

/// Implementation of HibernateD SessionFactory
class SessionFactoryImpl : SessionFactory {
//    Configuration cfg;
//    Mapping mapping;
//    Settings settings;
//    EventListeners listeners;
//    SessionFactoryObserver observer;
    private bool closed;
    private EntityMetaData metaData;
    Dialect dialect;
    DataSource connectionPool;

    SessionImpl[] activeSessions;


    DBInfo _dbInfo;
    override public DBInfo getDBMetaData() {
        if (_dbInfo is null)
            _dbInfo = new DBInfo(dialect, metaData);
        return _dbInfo;
    }


    void sessionClosed(SessionImpl session) {
        foreach(i, item; activeSessions) {
            if (item == session) {
                activeSessions = remove(activeSessions, i);
            }
        }
    }

    this(EntityMetaData metaData, Dialect dialect, DataSource connectionPool) {
        trace("Creating session factory");
        this.metaData = metaData;
        this.dialect = dialect;
        this.connectionPool = connectionPool;
    }

//    this(Configuration cfg, Mapping mapping, Settings settings, EventListeners listeners, SessionFactoryObserver observer) {
//        this.cfg = cfg;
//        this.mapping = mapping;
//        this.settings = settings;
//        this.listeners = listeners;
//        this.observer = observer;
//        if (observer !is null)
//            observer.sessionFactoryCreated(this);
//    }
    private void checkClosed() {
        enforceHelper!SessionException(!closed, "Session factory is closed");
    }

	override void close() {
        trace("Closing session factory");
        checkClosed();
        closed = true;
//        if (observer !is null)
//            observer.sessionFactoryClosed(this);
        // TODO:
    }

	bool isClosed() {
        return closed;
    }

	Session openSession() {
        checkClosed();
        SessionImpl session = new SessionImpl(this, metaData, dialect, connectionPool);
        activeSessions ~= session;
        return session;
    }
}

struct ObjectList {
    Object[] list;
    void add(Object obj) {
        foreach(v; list) {
            if (v == obj) {
                return; // avoid duplicates
            }
        }
        list ~= obj;
    }
    @property int length() { return cast(int)list.length; }
    ref Object opIndex(size_t index) {
        return list[index];
    }
}

Variant normalize(Variant v) {
    // variants of different type are not equal, normalize to make sure that keys Variant(1) and Variant(1L) are the same
    if (v.type == typeid(ulong) && v.get!ulong > long.max)
        return v; // convertsTo!long is true for a ulong too, and get!long would make it negative (#119)
    if (v.type == typeid(Decimal)) {
        // a key in a DECIMAL column, as SQL Server stores a ulong and Oracle every long
        import std.bigint : BigInt;
        Decimal d = v.get!Decimal;
        if (d.scale < 0)
            d = d.rescaled(0); // Oracle's 10 is read as 1 with the scale -1
        const whole = d.unscaled.toBigInt();
        if (d.scale == 0 && whole >= 0 && whole <= BigInt(ulong.max))
            return normalize(Variant(d.toString().to!ulong));
        if (d.scale == 0 && whole < 0 && whole >= BigInt(long.min))
            return Variant(d.toLong());
        return Variant(keyText(v));
    }
    if (v.convertsTo!long)
        return Variant(v.get!long);
    else if (v.convertsTo!ulong)
        return Variant(v.get!ulong);
    else if (v.convertsTo!Object) {
        // Warning: Objects need to define `bool opEquals(...)` to make this reliable.
        return Variant(v.get!Object);
    }
    return Variant(keyText(v)); // dates as the text SQLite returns for them (#122)
}

/// task to load reference entity
class PropertyLoadItem {
    const PropertyInfo property;
    private ObjectList[Variant] _map; // ID to object list
    this(const PropertyInfo property) {
        this.property = property;
    }
    @property ref ObjectList[Variant] map() { return _map; }
    @property Variant[] keys() { return _map.keys; }
    @property int length() { return cast(int)_map.length; }
    ObjectList * opIndex(Variant key) {
        Variant id = normalize(key);
        if ((id in _map) is null) {
            _map[id] = ObjectList();
        }
        //assert(length > 0);
        return &_map[id];
    }
    void add(ref Variant id, Object obj) {
        auto item = opIndex(id);
        item.add(obj);
        //assert(item.length == opIndex(id).length);
    }
    string createCommaSeparatedKeyList() {
        assert(map.length > 0);
        return .createCommaSeparatedKeyList(map.keys);
    }
}

/// Throws `HibernatedException` (`what` ~ " for " ~ the entity's name) if `key` is null or empty: setting it would
/// make the key 0 or its type's default.
private void enforceKeyGenerated(Variant key, const EntityInfo info, string what) {
    if (isNullVariant(key))
        throw new HibernatedException(what ~ " for " ~ info.name);
}

/// The text of a key value: integers as digits, `Date`, `DateTime` and `TimeOfDay` in the ISO form that ddbc stores
/// and that every supported database reads (`YYYY-MM-DD`, `YYYY-MM-DD HH:MM:SS`, `HH:MM:SS`), anything else as
/// `toString`; `const` and `immutable` values too. A `SysTime` gives the `DateTime` text of its time in its own
/// timezone: ddbc's ClickHouse driver reads a `DateTime64(0)` column, which stores `DateTime` properties, as a
/// `SysTime` in the column timezone. On Windows clickhoused can't resolve that timezone and uses UTC, so with a
/// server in another timezone the text differs from the key's (a reference to an entity keyed by a `DateTime` isn't
/// found then). Before #122 dates used `toString` (`2019-Sep-15`), which matches no stored value.
package string keyText(Variant id) {
    import core.time : days, Duration;
    import std.datetime : Date, DateTime, SysTime, TimeOfDay;
    import std.meta : AliasSeq;
    TypeInfo stored = id.type;
    auto qualified = cast(TypeInfo_Const) stored;
    if (qualified !is null)
        stored = qualified.base;
    static foreach (T; AliasSeq!(Date, DateTime, SysTime, TimeOfDay)) {
        if (stored == typeid(T)) {
            const T value = qualified is null ? id.get!T : id.get!(const T); // get!T refuses a stored const(T)
            static if (is(T == Date) || is(T == TimeOfDay))
                return value.toISOExtString();
            else {
                static if (is(T == SysTime))
                    const DateTime dt = cast(DateTime) value;
                else
                    alias dt = value;
                return dt.date.toISOExtString() ~ " " ~ dt.timeOfDay.toISOExtString();
            }
        }
    }
    if (stored == typeid(Duration)) { // SQL Server's TIME
        const Duration value = qualified is null ? id.get!Duration : id.get!(const Duration);
        if (value >= Duration.zero && value < 1.days)
            return (TimeOfDay(0, 0, 0) + value).toISOExtString();
    }
    return id.toString();
}

/// The key as an HQL literal: integers as digits, anything else as `keyText` in quotes, with `'` doubled (the SQL
/// standard form, which the HQL lexer reads; the dialect then quotes the value for its database). Not for SQL:
/// join-table statements bind the keys as parameters (#122).
string createKeySQL(Variant id) {
    import std.string : translate;
    if (id.convertsTo!long || id.convertsTo!ulong) {
        return id.toString();
    } else {
        // Quote (') in strings as ('') according to the SQL standard.
        return "'" ~ keyText(id).translate(['\'': "''"]) ~ "'";
    }
}

deprecated("Join-table keys are bound as parameters now (#122); a string key written by this breaks on MySQL and ClickHouse")
string createKeyPairSQL(Variant id1, Variant id2) {
    return "(" ~ createKeySQL(id1) ~ ", " ~ createKeySQL(id2) ~ ")";
}

string createCommaSeparatedKeyList(Variant[] list) {
    assert(list.length > 0);
    string res;
    foreach(v; list) {
        if (res.length > 0)
            res ~= ", ";
        res ~= createKeySQL(v);
    }
    return res;
}

/// task to load reference entity
class EntityCollections {
    private ObjectList[Variant] _map; // ID to object list
    @property ref ObjectList[Variant] map() { return _map; }
    @property Variant[] keys() { return _map.keys; }
    @property int length() { return cast(int)_map.length; }
    ref Object[] opIndex(Variant key) {
        //trace("searching for key " ~ key.toString);
        Variant id = normalize(key);
        if ((id in _map) is null) {
            //trace("creating new item");
            _map[id] = ObjectList();
        }
        //assert(length > 0);
        //trace("returning item");
        return _map[id].list;
    }
    void add(ref Variant id, Object obj) {
        auto item = opIndex(id);
        //trace("item count = " ~ to!string(item.length));
        item ~= obj;
    }
}

class PropertyLoadMap {
    private PropertyLoadItem[const PropertyInfo] _map;
    PropertyLoadItem opIndex(const PropertyInfo prop) {
        if ((prop in _map) is null) {
            //trace("creating new PropertyLoadItem for " ~ prop.propertyName);
            _map[prop] = new PropertyLoadItem(prop);
        }
        assert(_map.length > 0);
        return _map[prop];
    }

    this() {}

    this(PropertyLoadMap plm) {
        foreach(k; plm.keys) {
            auto pli = plm[k];
            foreach(plik; pli.map.keys) {
                foreach(obj; pli.map[plik].list.dup) {
                    add(k, plik, obj);
                }
            }
        }
    }

    PropertyLoadItem remove(const PropertyInfo pi) {
        PropertyLoadItem item = _map[pi];
        _map.remove(pi);
        return item;
    }
    @property ref PropertyLoadItem[const PropertyInfo] map() { return _map; }
    @property int length() { return cast(int)_map.length; }
    @property const (PropertyInfo)[] keys() { return _map.keys; }
    void add(const PropertyInfo property, Variant id, Object obj) {
        auto item = opIndex(property);
        item.add(id, obj);
        //assert(item.length > 0);
    }
}

/// Implementation of HibernateD Query
class QueryImpl : Query
{
	SessionImpl sess;
	ParsedQuery query;
	ParameterValues params;
	this(SessionImpl sess, string queryString) {
		this.sess = sess;
		//trace("QueryImpl(): HQL: " ~ queryString);
		QueryParser parser = new QueryParser(sess.metaData, queryString);
		//trace("parsing");
		this.query = parser.makeSQL(sess.dialect);
		//trace("SQL: " ~ this.query.sql);
		params = query.createParams();
		//trace("exiting QueryImpl()");
	}

	///Get the query string.
	override string getQueryString() {
		return query.hql;
	}

	/// Prepares the query's SQL, with the query timeout, as the statement `Session.cancelQuery()` cancels.
	private PreparedStatement prepare() {
		return prepare(query.limitedSql(sess.dialect, firstResult, maxResults));
	}

	/// ditto, for another statement that belongs to the query
	private PreparedStatement prepare(string sql) {
		PreparedStatement stmt = sess.prepareStatement(sql);
		if (timeout > 0) {
			scope(failure) sess.closeStatement(stmt);
			stmt.setQueryTimeout(timeout);
		}
		return stmt;
	}

	/// Convenience method to return a single instance that matches the query, or null if the query returns no results.
	override Object uniqueObject() {
        return uniqueResult(cast(Object)null);
	}

    /// Convenience method to return a single instance that matches the query, or null if the query returns no results. Reusing existing buffer.
    override Object uniqueObject(Object obj) {
        Object[] rows = listObjects(obj);
        if (rows == null)
            return null;
        enforceHelper!NonUniqueResultException(rows.length == 1, "Query returned more than one object: " ~ getQueryString());
        return rows[0];
    }

	/// Convenience method to return a single instance that matches the query, or null if the query returns no results.
	override Variant[] uniqueRow() {
		Variant[][] rows = listRows();
		if (rows == null)
			return null;
        enforceHelper!NonUniqueResultException(rows.length == 1, "Query returned more than one row: " ~ getQueryString());
		return rows[0];
	}

    private FromClauseItem findRelation(FromClauseItem from, const PropertyInfo prop) {
        for (int i=0; i<query.from.length; i++) {
            FromClauseItem f = query.from[i];
            if (f.base == from && f.baseProperty == prop)
                return f;
            if (from.base == f && QueryParser.isBackReferenceProperty(from, prop))
                return f;
        }
        return null;
    }

    private Object readRelations(Object objectContainer, DataSetReader r, PropertyLoadMap loadMap) {
        Object[] relations = new Object[query.select.length];
        //trace("select clause len = " ~ to!string(query.select.length));
        // read all related objects from DB row
        for (int i = 0; i < query.select.length; i++) {
            FromClauseItem from = query.select[i].from;
            //trace("reading " ~ from.entityName);
            Object row;
            if (!from.entity.isKeyNull(r, from.startColumn)) {
                //trace("key is not null");
                Variant key = from.entity.getKeyFromColumns(r, from.startColumn);
                //trace("key is " ~ key.toString);
                row = sess.peekFromCache(from.entity.name, key);
                if (row is null && i == 0 && objectContainer !is null && sess.isRefreshing(objectContainer))
                    row = objectContainer; // in the cache, but not found with this key
                if (row is null) {
                    //trace("row not found in cache");
                    row = (objectContainer !is null && i == 0) ? objectContainer : from.entity.createEntity();
                    //trace("reading all columns");
                    sess.metaData.readAllColumns(row, r, from.startColumn);
                    sess.addLoadedObject(from.entity, key, row);
                } else if (sess.startRefresh(from.entity, row)) {
                    sess.metaData.readAllColumns(row, r, from.startColumn);
                }
            }
            relations[i] = row;
        }
        //trace("fill relations...");
        // fill relations
        for (int i = 0; i < query.select.length; i++) {
            if (relations[i] is null)
                continue;
            FromClauseItem from = query.select[i].from;
            auto ei = from.entity;
            const bool firstReturn = sess.isFirstReturn(relations[i]);
            if (sess.isRefreshed(relations[i], firstReturn))
                continue;
            const bool discardChanges = firstReturn && sess.isRefreshing(relations[i]);
            for (int j=0; j<ei.length; j++) {
                auto pi = ei[j];
                if (pi.oneToOne || pi.manyToOne) {
                    if (!discardChanges && sess.isChanged(pi, relations[i])) {
                        const int column = from.startColumn + pi.columnOffset;
                        sess.setStoredReference(pi, relations[i], r.isNull(column) ? Variant.init
                            : readStoredKey(r, column, pi.referencedEntity.getKeyProperty()));
                        continue; // keep the change, `update` is to save it (#184)
                    }
                    trace("updating relations for " ~ from.pathString ~ "." ~ pi.propertyName);
                    FromClauseItem rfrom = findRelation(from, pi);
                    if (rfrom !is null && rfrom.selectIndex >= 0) {
                        Object rel = relations[rfrom.selectIndex];
                        sess.setReference(pi, relations[i], rel);
                    } else {
                        if (pi.columnName !is null) {
                            trace("relation " ~ pi.propertyName ~ " has column name");
                            if (r.isNull(from.startColumn + pi.columnOffset)) {
                                // FK is null, set NULL to field
                                sess.setReference(pi, relations[i], null);
                                trace("relation " ~ pi.propertyName ~ " has null FK");
                            } else {
                                Variant id = readStoredKey(r, from.startColumn + pi.columnOffset, pi.referencedEntity.getKeyProperty());
                                Object existing = sess.peekFromCache(pi.referencedEntity.name, id);
                                if (existing !is null) {
                                    trace("existing relation found in cache");
                                    sess.setReference(pi, relations[i], existing);
                                } else {
                                    // FK is not null
                                    if (pi.lazyLoad) {
                                        // lazy load
                                        trace("scheduling lazy load for " ~ from.pathString ~ "." ~ pi.propertyName ~ " with FK " ~ id.toString);
                                        sess.setLazyReference(pi, relations[i], id);
                                    } else {
                                        // delayed load
                                        trace("relation " ~ pi.propertyName ~ " with FK " ~ id.toString() ~ " will be loaded later");
                                        sess.setStoredReference(pi, relations[i], id);
                                        loadMap.add(pi, id, relations[i]); // to load later
                                    }
                                }
                            }
                        } else if (firstReturn) {
                            // the other side has the column
                            Variant id = ei.getKey(relations[i]);
                            if (pi.lazyLoad) {
                                sess.setLazyReference(pi, relations[i], id);
                            } else {
                                trace("relation " ~ pi.propertyName ~ " will be loaded later by the reference back");
                                loadMap.add(pi, id, relations[i]);
                            }
                        }
                    }
                } else if (pi.oneToMany || pi.manyToMany) {
                    if (pi.oneToMany && !firstReturn)
                        continue; // already scheduled: its members may lead back to this object, again and again
                    Variant id = ei.getKey(relations[i]);
                    if (pi.manyToMany) {
                        const bool isNew = sess.isNew(relations[i]);
                        if (!firstReturn || (!isNew && !discardChanges && !sess.isUnchanged(pi, relations[i], id)))
                            continue; // done, or keep the changes, `update` is to save them (#184)
                        if (discardChanges && !isNew)
                            sess.discardLinks(pi, relations[i]);
                        if (!pi.lazyLoad) {
                            if (!isNew) // new ones are scheduled, see addLoadedObject
                                sess.addArrayToLoad(pi, id, relations[i]);
                            continue;
                        }
                    }
                    if (pi.lazyLoad) {
                        // lazy load
                        trace("creating lazy loader for " ~ from.pathString ~ "." ~ pi.propertyName ~ " by FK " ~ id.toString);
                        if (discardChanges && pi.oneToMany)
                            sess.undoOnFailure(pi, relations[i]); // it may have members that aren't saved
                        sess.setLazyCollection(pi, relations[i], id);
                    } else {
                        // delayed load
                        trace("Relation " ~ from.pathString ~ "." ~ pi.propertyName ~ " will be loaded later by FK " ~ id.toString);
                        loadMap.add(pi, id, relations[i]); // to load later
                    }
                }
            }
        }
        return relations[0];
    }

	/// Return the query results as a List of entity objects
	override Object[] listObjects() {
        return listObjects(null);
	}

    /// Loads the relations in `loadMap`, those of the objects that this reads, and so on: one after another, not
    /// recursively, as relations can form long chains (#200). With `arrays`, for the outermost query, also the
    /// `@ManyToMany` arrays of all these objects.
    private void loadRelations(PropertyLoadMap loadMap, bool arrays) {
        while (true) {
            while (loadMap.length > 0)
                delayedLoadRelations(loadMap);
            PropertyLoadMap toLoad = arrays ? sess.takeArraysToLoad() : null;
            if (toLoad is null)
                return;
            foreach (pi; toLoad.keys)
                loadArrays(pi, toLoad[pi], loadMap);
        }
    }

    /// Loads the `@ManyToMany` array `pi` of the objects in `map` through the join table (#97). The property may exist
    /// on one side only, so the other entity can't be queried by it. The relations of the objects in the arrays are added
    /// to `loadMap`.
    private void loadArrays(const PropertyInfo pi, PropertyLoadItem map, PropertyLoadMap loadMap) {
        import std.range : chunks;
        enum maxKeys = 500; // in one statement: databases limit the number of parameters and the length

        // Keys are compared by their text: the ones read back may have another type than the entity's key.
        Object[][string] owners;
        Variant[] ownerKeys;
        foreach (ref item; map.map) {
            Variant key = pi.entity.getKey(item.list[0]); // the map's own keys are normalized: dates are text there
            owners[keyText(key)] ~= item.list;
            ownerKeys ~= key;
        }
        string[][string] links; // the keys of the other side by the owner's key
        bool[string][string] found; // the same: ClickHouse may hold a link twice
        Variant[string] otherKeys;
        foreach (keys; ownerKeys.chunks(maxKeys)) {
            PreparedStatement stmt = prepare(pi.joinTable.getLinksSelectSQL(sess.dialect, keys.length));
            scope(exit) sess.closeStatement(stmt);
            foreach (i, key; keys)
                stmt.setVariant(cast(int) i + 1, key);
            ResultSet rs = stmt.executeQuery();
            scope(exit) rs.close();
            while (rs.next()) {
                string ownerText = keyText(readStoredKey(rs, 1, pi.entity.getKeyProperty()));
                Variant otherKey = readStoredKey(rs, 2, pi.referencedEntity.getKeyProperty());
                string otherText = keyText(otherKey);
                if (ownerText in found && otherText in found[ownerText])
                    continue;
                found[ownerText][otherText] = true;
                links[ownerText] ~= otherText;
                otherKeys[otherText] = otherKey;
            }
        }

        const other = pi.referencedEntity;
        Variant[] unknownKeys;
        Object[] list = sess.lookupCache(other.name, otherKeys.values, unknownKeys);
        foreach (keys; unknownKeys.chunks(maxKeys)) {
            QueryImpl q = cast(QueryImpl) sess.createQuery("FROM " ~ other.name ~ " WHERE "
                    ~ other.keyProperty.propertyName ~ " IN (" ~ createCommaSeparatedKeyList(keys) ~ ")");
            q.timeout = timeout;
            list ~= q.readObjects(null, loadMap);
        }
        Object[string] others;
        foreach (obj; list)
            others[keyText(other.getKey(obj))] = obj;
        foreach (ownerText, ownerList; owners) {
            foreach (owner; ownerList) {
                Object[] objects; // each owner gets its own array and may change it
                foreach (otherText; links.get(ownerText, null)) {
                    if (auto obj = otherText in others)
                        objects ~= *obj;
                }
                sess.setLoadedArray(pi, owner, objects);
            }
        }
    }

    /// Adds to `own` the keys of the `info` entities that the foreign keys `keys` refer to, both as their text. These
    /// are spelled differently where the database ignores case or accents: it's asked which ones it takes for the same,
    /// as only it knows. Most often there are none, as the rows don't exist, and one query tells so.
    private void findSpellings(const EntityInfo info, Variant[] keys, ref string[string] own) {
        import std.algorithm : canFind;
        import std.range : chunks;
        import std.uni : toLower;
        if (keys.length == 0)
            return;
        const name = "a." ~ info.keyProperty.propertyName;
        string[] texts = findKeys(info, name ~ " IN (" ~ createCommaSeparatedKeyList(keys) ~ ")");
        if (texts.length == 0)
            return;
        if (keys.length == 1) {
            own[keyText(keys[0])] = texts[0];
            return;
        }
        // Most of them differ only in case: the database confirms these many at a time (#199).
        string[][string] found; // by the text in lower case
        foreach (text; texts) {
            const lower = text.toLower;
            if (!found.get(lower, null).canFind(text)) // ClickHouse may have two rows for a key
                found[lower] ~= text;
        }
        Variant[][string] pairs; // the keys that may be the same as an own one
        Variant[] others;
        foreach (key; keys) {
            auto match = found.get(keyText(key).toLower, null);
            if (match.length == 1)
                pairs[match[0]] ~= key;
            else
                others ~= key;
        }
        enum maxPairs = 100; // in one query: databases limit the depth of a condition
        bool[string] confirmed;
        foreach (chunk; pairs.keys.chunks(maxPairs)) {
            string condition;
            foreach (text; chunk) {
                condition ~= condition.length > 0 ? " OR (" : "(";
                foreach (i, key; [Variant(text)] ~ pairs[text])
                    condition ~= (i > 0 ? " AND " : "") ~ name ~ "=" ~ createKeySQL(key);
                condition ~= ")";
            }
            foreach (text; findKeys(info, condition))
                confirmed[text] = true;
        }
        foreach (text, same; pairs) {
            if (text !in confirmed) {
                others ~= same;
                continue;
            }
            foreach (key; same)
                own[keyText(key)] = text;
        }
        splitSpellings(info, others, own);
    }

    /// `findSpellings` for keys that differ by more than case: halves the list until the key of a row that is found is
    /// known.
    private void splitSpellings(const EntityInfo info, Variant[] keys, ref string[string] own) {
        if (keys.length == 0)
            return;
        string[] texts = findKeys(info, "a." ~ info.keyProperty.propertyName ~ " IN (" ~ createCommaSeparatedKeyList(keys) ~ ")");
        if (texts.length == 0)
            return;
        if (keys.length == 1) {
            own[keyText(keys[0])] = texts[0];
            return;
        }
        splitSpellings(info, keys[0 .. $ / 2], own);
        splitSpellings(info, keys[$ / 2 .. $], own);
    }

    /// The text of the keys of the `info` entities, `a` in the HQL `condition`
    private string[] findKeys(const EntityInfo info, string condition) {
        QueryImpl q = cast(QueryImpl) sess.createQuery("SELECT a." ~ info.keyProperty.propertyName ~ " FROM " ~ info.name
                ~ " AS a WHERE " ~ condition);
        q.timeout = timeout;
        string[] res;
        foreach (row; q.listDriverRows())
            res ~= keyText(row[0]);
        return res;
    }

    /// Loads the relations in `loadMap`, which then holds those of the objects that were read.
    private void delayedLoadRelations(PropertyLoadMap loadMap) {
        auto types = loadMap.keys;
        trace("delayedLoadRelations " ~ to!string(loadMap.length));

        foreach(pi; types) {
            trace("delayedLoadRelations " ~ pi.entity.name ~ "." ~ pi.propertyName);
            assert(pi.referencedEntity !is null);
            auto map = loadMap.remove(pi);
            if (map.length == 0)
                continue;
            //trace("delayedLoadRelations " ~ pi.entity.name ~ "." ~ pi.propertyName);
            string keys = map.createCommaSeparatedKeyList();
            const bool inverse = pi.oneToOne && pi.columnName is null; // the other side has the column
            if ((pi.oneToOne || pi.manyToOne) && !inverse) {
                if (pi.columnName !is null) {
                    Variant[] unknownKeys;
                    Object[] list = sess.lookupCache(pi.referencedEntity.name, map.keys, unknownKeys);
                    Variant[] keysToLoad;
                    foreach (key; unknownKeys)
                        if (sess.getResolvedReference(pi, key) is null)
                            keysToLoad ~= key;
                    if (keysToLoad.length > 0) {
                        string hql = "FROM " ~ pi.referencedEntity.name ~ " WHERE " ~ pi.referencedEntity.keyProperty.propertyName ~ " IN (" ~ createCommaSeparatedKeyList(keysToLoad) ~ ")";
                        trace("delayedLoadRelations: loading " ~ pi.propertyName ~ " HQL: " ~ hql);
                        QueryImpl q = cast(QueryImpl)sess.createQuery(hql);
                        q.timeout = timeout;
                        Object[] fromDB = q.readObjects(null, loadMap);
                        list ~= fromDB;
                        trace("delayedLoadRelations: objects loaded " ~ to!string(fromDB.length));
                    } else {
                        trace("all objects found in cache");
                    }
                    trace("delayedLoadRelations: updating");
                    // By the text of the foreign key: it may have another type than the key, as an integer that
                    // refers to a text key on SQLite (#199).
                    Object[string] found;
                    foreach (rel; list)
                        found[keyText(pi.referencedEntity.getKey(rel))] = rel;
                    if (list.length > 0) {
                        Variant[] missing;
                        foreach (key; keysToLoad)
                            if (keyText(key) !in found && key.type == typeid(string))
                                missing ~= key;
                        string[string] own;
                        findSpellings(pi.referencedEntity, missing, own);
                        foreach (key, ownKey; own)
                            if (Object* rel = ownKey in found)
                                found[key] = *rel;
                    }
                    foreach (key; keysToLoad)
                        sess.resolveReference(pi, key, found.get(keyText(key), null)); // null: the row doesn't exist
                    foreach (key, ref item; map.map) {
                        Object* rel = keyText(key) in found;
                        if (rel is null)
                            rel = sess.getResolvedReference(pi, key); // none for a known object whose key was changed
                        foreach (obj; item.list)
                            sess.setReference(pi, obj, rel is null ? null : *rel);
                    }
                } else {
                    assert(false, "Delayed loader for non-join column is not yet implemented for OneToOne and ManyToOne");
                }
            } else if (pi.oneToMany || inverse) {
                // The referenced property has a column referring back to this entity.
                string hql = "FROM " ~ pi.referencedEntity.name ~ " WHERE " ~ pi.referencedPropertyName ~ "." ~ pi.entity.keyProperty.propertyName ~ " IN (" ~ keys ~ ")";
                trace("delayedLoadRelations: loading " ~ pi.propertyName ~ " HQL: " ~ hql);
                QueryImpl q = cast(QueryImpl)sess.createQuery(hql);
                assert(q !is null);
                q.timeout = timeout;
                Object[] list = q.readObjects(null, loadMap);
                trace("delayedLoadRelations oneToMany/manyToMany: objects loaded " ~ to!string(list.length));
                EntityCollections collections = new EntityCollections();
                Variant[string] ownKeys; // by their text, as the foreign keys may have another type (#199)
                foreach (key; map.keys)
                    ownKeys[keyText(key)] = key;
                Object[][Variant] others; // by foreign keys that no object in map has as its key
                // group by referenced PK
                foreach(rel; list) {
                    trace("delayedLoadRelations oneToMany/manyToMany: reading reference from " ~ pi.referencedEntity.name ~ "." ~ pi.referencedProperty.propertyName ~ " joinColumn=" ~ pi.referencedProperty.columnName);
                    assert(inverse || pi.referencedProperty.manyToOne, "property referenced from OneToMany should be ManyToOne");
                    assert(pi.referencedProperty.getObjectFunc !is null);
                    assert(rel !is null);
                    //trace("delayedLoadRelations oneToMany: reading object " ~ rel.classinfo.toString);
                    Variant key = sess.getStoredReference(pi.referencedProperty, rel);
                    //trace("delayedLoadRelations oneToMany: object is read");
                    if (key.hasValue) {
                        //trace("delayedLoadRelations oneToMany: object is not null");
                        //trace("pi.entity.name=" ~ pi.entity.name ~ ", obj is " ~ obj.classinfo.toString);
                        //trace("obj = " ~ obj.toString);
                        //trace("pi.entity.keyProperty=" ~ pi.entity.keyProperty.propertyName);
                        //assert(pi.entity.keyProperty.getFunc !is null);
                        //Variant k = pi.entity.keyProperty.getFunc(obj);
                        //trace("key=" ~ k.toString);
                        key = normalize(key);
                        if (Variant* ownKey = keyText(key) in ownKeys)
                            collections[*ownKey] ~= rel;
                        else if (map.length == 1)
                            collections[map.keys[0]] ~= rel; // the only one that the query asked for
                        else
                            others[key] ~= rel;
                        //collections.add(k, rel);
                    }
                }
                Variant[] spelled;
                foreach (key; others.byKey)
                    if (key.type == typeid(string))
                        spelled ~= key;
                string[string] own;
                findSpellings(pi.entity, spelled, own);
                foreach (key; spelled)
                    if (string* text = keyText(key) in own)
                        if (Variant* ownKey = *text in ownKeys)
                            collections[*ownKey] ~= others[key];
                // update objects
                foreach(key; map.keys) {
                    auto objectsToUpdate = map[key].list;
                    foreach(obj; objectsToUpdate) {
                        Object[] members = collections[key];
                        if (inverse) {
                            sess.setReference(pi, obj, members.length > 0 ? members[0] : null);
                            continue;
                        }
                        if (members.length == 0 && !sess.isRefreshing(obj)) // nothing is stored
                            members = sess.unsavedMembers(pi, obj);
                        sess.undoOnFailure(pi, obj);
                        pi.setCollectionFunc(obj, members);
                    }
                }
            }
        }
    }

    /// Reads the rows of the query as objects. Their relations are added to `loadMap`, for `loadRelations`: the statement
    /// is closed by then.
    private Object[] readObjects(Object placeFirstObjectHere, PropertyLoadMap loadMap) {
        trace("SQL: " ~ query.limitedSql(sess.dialect, firstResult, maxResults));
        assert(query.select !is null && query.select.length > 0);
        PreparedStatement stmt = prepare();
        scope(exit) sess.closeStatement(stmt);
        params.applyParams(stmt);
        ResultSet rs = stmt.executeQuery();
        scope(exit) rs.close();
        Object[] res;
        while (rs.next()) {
            Object row = readRelations(res.length > 0 ? null : placeFirstObjectHere, rs, loadMap);
            if (row !is null)
                res ~= row;
        }
        return res;
    }

    /// Return the query results as a List of entity objects
    Object[] listObjects(Object placeFirstObjectHere) {
        trace("Entering listObjects " ~ query.hql);
        auto ei = query.entity;
        enforceHelper!SessionException(ei !is null, "No entity expected in result of query " ~ getQueryString());
        params.checkAllParametersSet();
        sess.checkClosed();

        const bool outermost = sess.startLoading();
        scope(exit) sess.endLoading();
        scope(failure) if (outermost) sess.forgetLoadedObjects(placeFirstObjectHere !is null);

        PropertyLoadMap loadMap = new PropertyLoadMap();
        Object[] res = readObjects(placeFirstObjectHere, loadMap);
        loadRelations(loadMap, outermost);
        if (placeFirstObjectHere !is null && sess.isRefreshing(placeFirstObjectHere)) {
            if (res.length > 0 && res[0] is placeFirstObjectHere)
                sess.moveRefreshedMember();
        } else if (placeFirstObjectHere !is null && res.length > 0 && res[0] !is placeFirstObjectHere) {
            // the session knew the object: after its relations were read again, the caller's object becomes a copy
            const entity = query.select[0].from.entity;
            entity.copyAllProperties(placeFirstObjectHere, res[0]);
            sess.copyKnownLinks(entity, placeFirstObjectHere, res[0]);
            loadRelations(loadMap, outermost); // copying loads lazy references: the arrays of these objects
        }
        trace("Exiting listObjects " ~ query.hql);
        return res.length > 0 ? res : null;
    }

    /// Return the query results as a List which each row as Variant array
	override Variant[][] listRows() {
		const columns = query.columns;
		assert(columns.length == query.colCount);
		return readRows((ResultSet rs, int i) => columns[i - 1].readValue(rs, i));
	}

	/// The same with the values as the driver gives them, for keys that are compared with foreign keys read that way.
	package Variant[][] listDriverRows() {
		return readRows((ResultSet rs, int i) => rs.getVariant(i));
	}

	private Variant[][] readRows(scope Variant delegate(ResultSet, int) readValue) {
		params.checkAllParametersSet();
		sess.checkClosed();

		Variant[][] res;

		//trace("SQL: " ~ query.sql);
		PreparedStatement stmt = prepare();
		scope(exit) sess.closeStatement(stmt);
		params.applyParams(stmt);
		ResultSet rs = stmt.executeQuery();
		scope(exit) rs.close();
		while(rs.next()) {
			Variant[] row = new Variant[query.colCount];
			for (int i = 1; i<=query.colCount; i++)
				row[i - 1] = readValue(rs, i);
			res ~= row;
		}
		return res.length > 0 ? res : null;
	}

	/// Bind a value to a named query parameter.
	override protected Query setParameterVariant(string name, Variant val) {
		params.setParameter(name, val);
		return this;
	}
}

class LazyObjectLoader {
    const PropertyInfo pi;
    Variant id;
    SessionAccessor sess;
    private Object owner;
    /// `owner` is the object with the reference.
    this(SessionAccessor sess, const PropertyInfo pi, Variant id, Object owner = null) {
        trace("Created lazy loader for " ~ pi.referencedEntityName ~ " with id " ~ id.toString);
        this.pi = pi;
        this.id = id;
        this.sess = sess;
        this.owner = owner;
    }
    Object load() {
        trace("LazyObjectLoader.load()");
        trace("lazy loading of " ~ pi.referencedEntityName ~ " with id " ~ id.toString);
        SessionImpl session = sess.get();
        if (pi.columnName is null)
            return session.loadReferringObject(pi, id);
        Object res = session.loadObject(pi.referencedEntityName, id);
        if (owner !is null && pi.loaderContextFunc !is null && pi.loaderContextFunc(owner) is cast(void*) this)
            session.lazyReferenceLoaded(pi, owner, res);
        return res;
    }
}

class LazyCollectionLoader {
    const PropertyInfo pi;
    Variant fk;
    SessionAccessor sess;
    private Object owner;
    /// `owner` is the object with the collection: the session remembers which links it loads for it.
    this(SessionAccessor sess, const PropertyInfo pi, Variant fk, Object owner = null) {
        assert(!pi.oneToMany || (pi.referencedEntity !is null && pi.referencedProperty !is null), "LazyCollectionLoader: No referenced property specified for OneToMany foreign key column");
        trace("Created lazy loader for collection for references " ~ pi.entity.name ~ "." ~ pi.propertyName ~ " by id " ~ fk.toString);
        this.pi = pi;
        this.fk = fk;
        this.sess = sess;
        this.owner = owner;
    }
    Object[] load() {
        trace("LazyObjectLoader.load()");
        trace("lazy loading of references " ~ pi.entity.name ~ "." ~ pi.propertyName ~ " by id " ~ fk.toString);
        SessionImpl session = sess.get();
        Object[] res = session.loadReferencedObjects(pi.entity, pi.propertyName, fk);
        // a copy of the collection in another object runs this loader too: by then the owner may know other links
        if (pi.manyToMany && owner !is null && pi.loaderContextFunc(owner) is cast(void*) this) {
            Variant[] keys;
            foreach (obj; res)
                keys ~= pi.referencedEntity.getKey(obj);
            session.setKnownLinks(pi, owner, fk, keys);
        }
        return res;
    }
}

unittest {
    import core.time : hours, minutes, seconds;
    import std.datetime : TimeOfDay;
    assert(keyText(Variant(12.hours + 5.minutes + 7.seconds)) == keyText(Variant(TimeOfDay(12, 5, 7))));
}

unittest {
    import std.conv : to;
    // whole Decimals are the integers that generated and assigned keys are
    foreach (text; ["0", "5", "-5", "18446744073709551615", "-9223372036854775808"]) {
        const n = normalize(Variant(Decimal.fromString(text)));
        assert(n == (text[0] == '-' ? Variant(text.to!long) : normalize(Variant(text.to!ulong))), text);
    }
    import std.bigint : BigInt;
    assert(normalize(Variant(Decimal.fromBigInt(BigInt(1), -1))) == Variant(10L));
    assert(normalize(Variant(Decimal.fromBigInt(BigInt(-5), -3))) == Variant(-5000L));
    assert(normalize(Variant(Decimal.fromBigInt(BigInt(1), -19))) == Variant(10_000_000_000_000_000_000UL));
    assert(normalize(Variant(Decimal.fromString("1.50"))) == Variant(keyText(Variant(Decimal.fromString("1.50")))));
    assert(normalize(Variant(Decimal.fromString("18446744073709551616"))) == Variant("18446744073709551616"));
}
