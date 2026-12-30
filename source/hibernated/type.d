/**
 * HibernateD - Object-Relation Mapping for D programming language, with interface similar to Hibernate. 
 * 
 * Hibernate documentation can be found here:
 * $(LINK http://hibernate.org/docs)$(BR)
 * 
 * Source file hibernated/type.d.
 *
 * This module contains declarations of property type description classes.
 * 
 * Copyright: Copyright 2013
 * License:   $(LINK www.boost.org/LICENSE_1_0.txt, Boost License 1.0).
 * Author:   Vadim Lopatin
 */
module hibernated.type;

import std.datetime;
//import std.stdio : writeln;
import std.traits;
import std.typecons;

import ddbc.core : SqlType;


// convenient aliases for Nullable types

alias Byte = Nullable!byte;
alias Ubyte = Nullable!ubyte;
alias Short = Nullable!short;
alias Ushort = Nullable!ushort;
alias Int = Nullable!int;
alias Uint = Nullable!uint;
alias Long = Nullable!long;
alias Ulong = Nullable!ulong;
alias Float = Nullable!float;
alias Double = Nullable!double;
alias NullableDateTime = Nullable!DateTime;
alias NullableDate = Nullable!Date;
alias NullableTimeOfDay = Nullable!TimeOfDay;

/// Wrapper around string, to distinguish between Null and NotNull fields: string is NotNull, String is Null -- same interface as in Nullable
// Looks ugly, but I tried `typedef string String`, but it is deprecated; `alias string String` cannot be distinguished from just string. How to define String better?
struct String
{
    string _value;

/**
Returns $(D true) if and only if $(D this) is in the null state.
*/
    @property bool isNull() const pure nothrow @safe
    {
        return _value is null;
    }
    
/**
Forces $(D this) to the null state.
*/
    void nullify()
    {
        _value = null;
    }
    
    alias _value this;
}

unittest {
    string a = "abc";
    String b;
    assert(b.isNull);
    assert(b is null);
    b = a;
    assert(b == "abc");
    b.nullify();
    a = b;
    assert(a is null);
    b = "123";
    b = null;
}

//struct String2
//{
//    private string _value;
//    
//    /**
//Returns $(D true) if and only if $(D this) is in the null state.
//*/
//    @property bool isNull() const pure nothrow @safe
//    {
//        return _value is null;
//    }
//    
//    /**
//Forces $(D this) to the null state.
//*/
//    void nullify()
//    {
//        _value = null;
//    }
//    
//    alias _value this;
//}
//
//unittest {
//    string a = "abc";
//    String2 b;
//    assert(b.isNull);
//    assert(b is null);
//    b = a;
//    assert(b == "abc");
//    b.nullify();
//    a = b;
//    assert(a is null);
//    b = "123";
//    b = null;
//
//    class C1 {
//        String2 nullable_string_field;
//    }
//    C1 entity = new C1;
//    String2 nv;
//    entity.nullable_string_field = (true ? String2("abc") : nv); 
//    entity.nullable_string_field = (false ? String2("abc") : nv); 
//}

// Exception classes

/// base class for all HibernateD exceptions
class HibernatedException : Exception {
    this(string msg, string f = __FILE__, size_t l = __LINE__) { super(msg, f, l); }
    /// Keeps the cause's message, and the cause as `next` (#110).
    this(Throwable causedBy, string f = __FILE__, size_t l = __LINE__) { super(causedBy.msg, causedBy, f, l); }
}

// the cause is chained, in subclasses too (#110)
unittest {
    auto cause = new Exception("driver error");
    auto e = new HibernatedException(cause);
    assert(e.msg == "driver error" && e.next is cause);
    auto t = new TransientObjectException(cause);
    assert(t.msg == "driver error" && t.next is cause);
    // two levels: through QueryException and UnresolvableObjectException
    auto q = new QuerySyntaxException(cause);
    assert(q.msg == "driver error" && q.next is cause);
    auto o = new ObjectNotFoundException(cause);
    assert(o.msg == "driver error" && o.next is cause);
}

/// Thrown when the user passes a transient instance to a Session method that expects a persistent instance. 
class TransientObjectException : HibernatedException {
    this(string msg, string f = __FILE__, size_t l = __LINE__) { super(msg, f, l); }
    this(Throwable causedBy, string f = __FILE__, size_t l = __LINE__) { super(causedBy, f, l); }
}

/// Something went wrong in the cache
class CacheException : HibernatedException {
    this(string msg, string f = __FILE__, size_t l = __LINE__) { super(msg, f, l); }
    this(Throwable causedBy, string f = __FILE__, size_t l = __LINE__) { super(causedBy, f, l); }
}

/// Thrown when the (illegal) value of a property can not be persisted. There are two main causes: a property declared not-null="true" is null or an association references an unsaved transient instance 
class PropertyValueException : HibernatedException {
    this(string msg, string f = __FILE__, size_t l = __LINE__) { super(msg, f, l); }
    this(Throwable causedBy, string f = __FILE__, size_t l = __LINE__) { super(causedBy, f, l); }
}

/// A problem occurred translating a Hibernate query to SQL due to invalid query syntax, etc. 
class QueryException : HibernatedException {
    this(string msg, string f = __FILE__, size_t l = __LINE__) { super(msg, f, l); }
    this(Throwable causedBy, string f = __FILE__, size_t l = __LINE__) { super(causedBy, f, l); }
}

/// Exception thrown when there is a syntax error in the HQL. 
class QuerySyntaxException : QueryException {
    this(string msg, string f = __FILE__, size_t l = __LINE__) { super(msg, f, l); }
    this(Throwable causedBy, string f = __FILE__, size_t l = __LINE__) { super(causedBy, f, l); }
}

/// Parameter invalid or not found in the query
class QueryParameterException : QueryException {
    this(string msg, string f = __FILE__, size_t l = __LINE__) { super(msg, f, l); }
    this(Throwable causedBy, string f = __FILE__, size_t l = __LINE__) { super(causedBy, f, l); }
}

/// Indicates that a transaction could not be begun, committed or rolled back. 
class TransactionException : HibernatedException {
    this(string msg, string f = __FILE__, size_t l = __LINE__) { super(msg, f, l); }
    this(Throwable causedBy, string f = __FILE__, size_t l = __LINE__) { super(causedBy, f, l); }
}

/// Indicates access to unfetched data outside of a session context. For example, when an uninitialized proxy or collection is accessed after the session was closed. 
class LazyInitializationException : HibernatedException {
    this(string msg, string f = __FILE__, size_t l = __LINE__) { super(msg, f, l); }
    this(Throwable causedBy, string f = __FILE__, size_t l = __LINE__) { super(causedBy, f, l); }
}

/// An exception that usually occurs as a result of something screwy in the O-R mappings. 
class MappingException : HibernatedException {
    this(string msg, string f = __FILE__, size_t l = __LINE__) { super(msg, f, l); }
    this(Throwable causedBy, string f = __FILE__, size_t l = __LINE__) { super(causedBy, f, l); }
}

/// Thrown when Hibernate could not resolve an object by id, especially when loading an association.
class UnresolvableObjectException : HibernatedException {
    this(string msg, string f = __FILE__, size_t l = __LINE__) { super(msg, f, l); }
    this(Throwable causedBy, string f = __FILE__, size_t l = __LINE__) { super(causedBy, f, l); }
}

/// An exception occurs when query result is expected but object is not found in DB.
class ObjectNotFoundException : UnresolvableObjectException {
    this(string msg, string f = __FILE__, size_t l = __LINE__) { super(msg, f, l); }
    this(Throwable causedBy, string f = __FILE__, size_t l = __LINE__) { super(causedBy, f, l); }
}

/// Thrown when the user tries to do something illegal with a deleted object. 
class ObjectDeletedException : UnresolvableObjectException {
    this(string msg, string f = __FILE__, size_t l = __LINE__) { super(msg, f, l); }
    this(Throwable causedBy, string f = __FILE__, size_t l = __LINE__) { super(causedBy, f, l); }
}

/// Thrown when the user calls a method of a Session that is in an inappropropriate state for the given call (for example, the the session is closed or disconnected). 
class SessionException : HibernatedException {
    this(string msg, string f = __FILE__, size_t l = __LINE__) { super(msg, f, l); }
    this(Throwable causedBy, string f = __FILE__, size_t l = __LINE__) { super(causedBy, f, l); }
}

/// Thrown when the application calls Query.uniqueResult() and the query returned more than one result. Unlike all other Hibernate exceptions, this one is recoverable! 
class NonUniqueResultException : HibernatedException {
    this(string msg, string f = __FILE__, size_t l = __LINE__) { super(msg, f, l); }
    this(Throwable causedBy, string f = __FILE__, size_t l = __LINE__) { super(causedBy, f, l); }
}


/// Base class for HibernateD property types
class Type {
public:
    immutable SqlType getSqlType() { return SqlType.OTHER; }
    immutable string getName() { return ""; }
    //immutable TypeInfo getReturnedClass() { return null; }
}

class BooleanType : Type {
public:
    override immutable string getName() { return "Boolean"; }
    override immutable SqlType getSqlType() { return SqlType.BOOLEAN; }
}


class StringType : Type {
private:
    int _length;
public:
    this(int len = 0) { _length = len; }
    @property int length() { return _length; }
    override immutable SqlType getSqlType() { return SqlType.VARCHAR; }
    override immutable string getName() { return "String"; }
    //override immutable TypeInfo getReturnedClass() { return typeid(string); }

}

class NumberType : Type {
protected:
    int _length;
    bool _unsigned;
    SqlType _type;
public:
    this(int len, bool unsigned, SqlType type) {
        _length = len;
        _unsigned = unsigned;
        _type = type;
    }
    @property int length() { return _length; }
    @property bool unsigned() { return _unsigned; }
    override immutable SqlType getSqlType() { return _type; }
    override immutable string getName() { return "Integer"; }
}

/// The column type of an enum property stored by value (`EnumType.ORDINAL`).
class EnumValueType : NumberType {
    private TypeInfo _enumType;
    this(TypeInfo enumType, int len, bool unsigned, SqlType type) {
        super(len, unsigned, type);
        _enumType = enumType;
    }
    /// The enum.
    @property TypeInfo enumType() { return _enumType; }
}

/// The column type of an enum property stored by name (`EnumType.STRING`).
class EnumNameType : StringType {
    private TypeInfo _enumType;
    this(TypeInfo enumType, int len) {
        super(len);
        _enumType = enumType;
    }
    /// The enum.
    @property TypeInfo enumType() { return _enumType; }
}

class DateTimeType : Type {
public:
    override immutable string getName() { return "DateTime"; }
    //override immutable TypeInfo getReturnedClass() { return typeid(DateTime); }
    override immutable SqlType getSqlType() { return SqlType.DATETIME; }
}

class DateType : Type {
public:
    override immutable string getName() { return "Date"; }
    //override immutable TypeInfo getReturnedClass() { return typeid(Date); }
    override immutable SqlType getSqlType() { return SqlType.DATE; }
}

class TimeType : Type {
public:
    override immutable string getName() { return "Time"; }
    //override immutable TypeInfo getReturnedClass() { return typeid(TimeOfDay); }
    override immutable SqlType getSqlType() { return SqlType.TIME; }
}

class ByteArrayBlobType : Type {
public:
    override immutable string getName() { return "ByteArray"; }
    //override immutable TypeInfo getReturnedClass() { return typeid(byte[]); }
    override immutable SqlType getSqlType() { return SqlType.BLOB; }
}

class UbyteArrayBlobType : Type {
public:
    override immutable string getName() { return "UbyteArray"; }
    //override immutable TypeInfo getReturnedClass() { return typeid(ubyte[]); }
    override immutable SqlType getSqlType() { return SqlType.BLOB; }
}

// TODO
class EntityType : Type {
    private string name;
    private immutable TypeInfo_Class classType;
public:
    this(immutable TypeInfo_Class classType, string className) {
        this.classType = classType;
        this.name = className;
    }
    override immutable string getName() { return name; }
    //override immutable TypeInfo getReturnedClass() { return null; }
}

/**
 * Lazy entity loader. 
 * 
 * 
 */
struct Lazy(T) {
    alias delegate_t = Object delegate();
    private T _value;
    private delegate_t _delegate;

    T opCall() {
        return get();
    }

    /// The object whose method loads the value, `null` when it is loaded: tells the session whose loader this is.
    package(hibernated) const(void)* loaderContext() const {
        return _delegate is null ? null : _delegate.ptr;
    }

    @property bool loaded() {
        return _delegate is null;
    }

    T get() {
        //writeln("Lazy! opCall()");
        //writeln("Lazy! opCall() delegate " ~ (_delegate !is null ? "is not null" : "is null"));
        // The query that loads the value may return the object with this reference, too, with another foreign key than
        // before. The session then replaces the loader or sets the value: that one is current.
        while (_delegate !is null) {
            delegate_t loader = _delegate;
            T value = cast(T) loader();
            if (_delegate is loader)
                opAssign(value);
        }
        return _value;
    }

    T opCast(TT)() if (is(TT == T)) {
        return get();
    }

    T opAssign(T v) {
        //writeln("Lazy! opAssign(value)");
        _value = v;
        _delegate = null;
        return _value;
    }

    ref Lazy!T opAssign(ref Lazy!T v) {
        //writeln("Lazy! opAssign(value)");
        _value = v._value;
        _delegate = v._delegate;
        return this;
    }
    
    void opAssign(delegate_t lazyLoader) {
        //writeln("Lazy! opAssign(delegate)");
        _delegate = lazyLoader;
        _value = null;
    }

    alias get this;
}

/**
 * Lazy entity collection loader. 
 */
struct LazyCollection(T) {
    alias delegate_t = Object[] delegate();
    private T[] _value;
    private delegate_t _delegate;

    /// The object whose method loads the collection, `null` when it is loaded: tells the session whose loader this is.
    package(hibernated) const(void)* loaderContext() const {
        return _delegate is null ? null : _delegate.ptr;
    }
    
    T[] opCall() {
        return get();
    }
    
    @property bool loaded() {
        return _delegate is null;
    }
    
    ref T[] get() {
        //writeln("Lazy! opCall()");
        //writeln("Lazy! opCall() delegate " ~ (_delegate !is null ? "is not null" : "is null"));
        if (_delegate !is null) {
            //writeln("Lazy! opCall() Delegate is set! Calling it to get value");
            T[] value = cast(T[])_delegate();
            //writeln("Lazy! opCall() delegate returned value " ~ value.classinfo.toString);
            opAssign(value);
        } else {
            //writeln("Lazy! opCall() Returning value instantly");
        }
        return _value;
    }
    
    TT opCast(TT)() if (isArray!TT && isImplicitlyConvertible!(typeof(TT.init[0]), Object)) {
        return cast(TT)get();
    }
    
    T[] opAssign(T[] v) {
        //writeln("Lazy! opAssign(value)");
        _value = v;
        _delegate = null;
        return _value;
    }
    
    ref LazyCollection!T opAssign(ref LazyCollection!T v) {
        //writeln("Lazy! opAssign(value)");
        _value = v._value;
        _delegate = v._delegate;
        return this;
    }
    
    void opAssign(delegate_t lazyLoader) {
        //writeln("Lazy! opAssign(delegate)");
        _delegate = lazyLoader;
        _value = null;
    }
    
    alias get this;
}

unittest {

    class Foo {
        string name;
        this(string v) {
            name = v;
        }
    }
    struct LazyVar(T) {
        T a;
        int b;
        T opCall() {
            b++;
            return a;
        }
        alias opCall this;
    }
    class TestLazy {
        LazyVar!Foo l;
    }

    auto loader = delegate() {
        return new Foo("lazy loaded");
    };

    Foo res;
    Lazy!Foo field;
    res = field();
    assert(res is null);
    field = loader;
    res = field();
    assert(res.name == "lazy loaded");
    field = new Foo("another string");
    res = cast(Foo)field;
    assert(res.name == "another string");

    static class Bar {
        @property Lazy!Foo field;
    }
    Bar bar = new Bar();
    bar.field = new Foo("name1");
    res = bar.field();

    LazyVar!string s;
    s.a = "10";
    assert(s() == "10");
    assert(s.b == 1);
    s.a = "15";
    assert(s == "15");
    assert(s.b == 2);

    import hibernated.metadata;
    TestLazy tl = new TestLazy();
}

