/**
 * HibernateD - Object-Relation Mapping for D programming language, with interface similar to Hibernate.
 *
 * Hibernate documentation can be found here:
 * $(LINK http://hibernate.org/docs)$(BR)
 *
 * Source file hibernated/metadata.d.
 *
 * This module contains implementation of Annotations parsing and ORM model metadata holder classes.
 *
 * Copyright: Copyright 2013
 * License:   $(LINK www.boost.org/LICENSE_1_0.txt, Boost License 1.0).
 * Author:   Vadim Lopatin
 */
module hibernated.metadata;

private import std.ascii;
private import std.conv;
private import std.datetime;
private import std.exception;
//private import std.stdio : writeln;
private import std.string;
private import std.traits;
private import std.typecons;
private import std.typetuple;
private import std.variant;
private import std.uuid;

private import ddbc.core : Connection, DataSetReader, DataSetWriter, ResultSet, SqlType, Statement;

import hibernated.annotations;
import hibernated.core;
import hibernated.type;
import hibernated.session;
import hibernated.dialect : Dialect;
import hibernated.dialects.mysqldialect;

// For backwards compatibily
// 'enforceEx' will be removed with 2.089
static if(__VERSION__ < 2080) {
    alias enforceHelper = enforceEx;
} else {
    alias enforceHelper = enforce;
}

// For backwards compatibily (since D 2.101, logger is no longer in std.experimental)
static if (__traits(compiles, (){ import std.logger; } )) {
    import std.logger : trace, warning;
} else {
    import std.experimental.logger : trace, warning;
}

/// A container for a set of Entity types that have relationships to one-another.
abstract class EntityMetaData {

    @property size_t length();
    const(EntityInfo) opIndex(int index) const;
    const(EntityInfo) opIndex(string entityName) const;
    const(PropertyInfo) opIndex(string entityName, string propertyName) const;

    public string getEntityName(TypeInfo_Class type) const {
        return getClassMap()[type].name;
    }

    public string getEntityNameForClass(T)() const {
        return getClassMap()[T.classinfo].name;
    }

    int opApply(int delegate(ref const EntityInfo) dg) const;


    public const(EntityInfo[]) getEntities() const;
    public const(EntityInfo[string]) getEntityMap() const;
    public const(EntityInfo[TypeInfo_Class]) getClassMap() const;
    public const(EntityInfo) findEntity(string entityName) const;
    public const(EntityInfo) findEntity(TypeInfo_Class entityClass) const;
    public const(EntityInfo) findEntityForObject(Object obj) const;
    public const(EntityInfo) getEntity(int entityIndex) const;
    public int getEntityCount() const;
    /// Entity factory
    public Object createEntity(string entityName) const;

    /**
     * Sets the properties of an entity from the output of a SELECT SQL command.
     */
    public int readAllColumns(Object obj, DataSetReader r, int startColumn) const;

    /**
     * Sets all the parameters of an UPDATE or INSERT SQL command, to be run as a PreparedStatement,
     * matching the properties of an entity.
     */
    public int writeAllColumns(Object obj, DataSetWriter w, int startColumn, bool exceptKey = false) const;

    /// Produces the list of fields in a `SELECT field1, field2, ... FROM <table>` SQL statement.
    public string generateFindAllForEntity(Dialect dialect, string entityName) const;

    public int getFieldCount(const EntityInfo ei, bool exceptKey) const;

    public string getAllFieldList(Dialect dialect, const EntityInfo ei, bool exceptKey = false, string columnPrefix = "") const;
    public string getAllFieldList(Dialect dialect, string entityName, bool exceptKey = false) const;

    /**
     * Create a parameterized SQL SELECT statement matching only the primary-key(s) of the given entity type.
     *
     * For every column of the primary key, the query will contain a "?" parameter.
     */
    public string generateFindByPkForEntity(Dialect dialect, const EntityInfo ei) const;
    public string generateFindByPkForEntity(Dialect dialect, string entityName) const;

    /// Returns an SQL query to insert all columns aside from the key, as is the case when
    /// calling `Session.save(Object)` and the key, the `@Id` column, is set.
    public string generateInsertAllFieldsForEntity(Object obj, Dialect dialect, const EntityInfo ei) const;
    public string generateInsertAllFieldsForEntity(Object obj, Dialect dialect, string entityName) const;

    /// Returns an SQL query to insert all columns aside from the key, as is the case when
    /// calling `Session.save(Object)` and the key, the `@Id` column, is not set.
    public string generateInsertNoKeyForEntity(Object obj, Dialect dialect, const EntityInfo ei) const;

    /// Returns an SQL query to update all columns aside from the key, or `null` if there are none, as for an entity with
    /// only a key and collections.
    public string generateUpdateForEntity(Object obj, Dialect dialect, const EntityInfo ei) const;

    public Variant getPropertyValue(Object obj, string propertyName) const;
    public void setPropertyValue(Object obj, string propertyName, Variant value) const;
}

/// Indicates how, if at all, a property relates to another entity.
enum RelationType {
    None,
    Embedded,
    OneToOne,
    OneToMany,
    ManyToOne,
    ManyToMany,
}

/// Metadata of entity property
class PropertyInfo {
public:
    /// reads simple property value from data set to object
    alias ReaderFunc = void function(Object, DataSetReader, int index);
    /// writes simple property value to data set from object
    alias WriterFunc = void function(Object, DataSetWriter, int index);
    /// reads a simple property's value from a data set, in the type of the property
    alias ValueReaderFunc = Variant function(DataSetReader, int index);
    /// copy property from second passed object to first
    alias CopyFunc = void function(Object, Object);
    /// returns simple property as Variant
    alias GetVariantFunc = Variant function(Object);
    /// sets simple property from Variant
    alias SetVariantFunc = void function(Object, Variant value);
    /// returns true if property value of object is not null
    alias IsNullFunc = bool function(Object);
    /// returns true if key property of object is set (similar to IsNullFunc but returns true if non-nullable number is 0.
    alias IsSetFunc = bool function(Object);
    /// returns OneToOne, ManyToOne or Embedded property as Object
    alias GetObjectFunc = Object function(Object);
    /// sets OneToOne, ManyToOne or Embedded property as Object
    alias SetObjectFunc = void function(Object, Object);
    /// sets lazy loader delegate for OneToOne, or ManyToOne property if it's Lazy! template instance
    alias SetObjectDelegateFunc = void function(Object, Object delegate());
    /// sets lazy loader delegate for OneToMany, or ManyToMany property if it's LazyCollection! template instance
    alias SetCollectionDelegateFunc = void function(Object, Object[] delegate());
    /// returns OneToMany or ManyToMany property value as object array
    alias GetCollectionFunc = Object[] function(Object);
    /// sets OneToMany or ManyToMany property value from object array
    alias SetCollectionFunc = void function(Object, Object[]);
    /// returns true if Lazy! or LazyCollection! property is loaded (no loader delegate set).
    alias IsLoadedFunc = bool function(Object);
    /// returns the object whose method loads the LazyCollection! property, null if it is loaded
    package alias LoaderContextFunc = const(void)* function(Object);
    /// returns new generated value for property
    alias GeneratorFunc = Variant function(Connection conn, const PropertyInfo prop);

    package EntityInfo _entity;
    @property const(EntityInfo) entity() const { return _entity; }
    @property const(EntityMetaData) metadata() const { return _entity._metadata; }

    immutable string propertyName;
    immutable string columnName;
    immutable Type columnType;
    immutable int length;
    immutable bool key;
    immutable bool generated;
    immutable bool nullable;
    /// The name given in `@UniqueKey`, empty if the table chooses it, or null if the property isn't unique.
    immutable string uniqueIndex;
    /// The same for `@Index`.
    @property string index() const { return _index; }
    private string _index;
    immutable RelationType relation;
    immutable bool lazyLoad;
    immutable bool collection;

    immutable string referencedEntityName; // for @Embedded, @OneToOne, @OneToMany, @ManyToOne, @ManyToMany holds name of entity
    package EntityInfo _referencedEntity; // for @Embedded, @OneToOne, @OneToMany, @ManyToOne, @ManyToMany holds entity info reference, filled in runtime
    @property const(EntityInfo) referencedEntity() const { return _referencedEntity; }

    immutable string referencedPropertyName; // for @OneToOne, @OneToMany, @ManyToOne
    package PropertyInfo _referencedProperty;
    @property const(PropertyInfo) referencedProperty() const { return _referencedProperty; }

    package int _columnOffset; // offset from first column of this entity in selects
    @property int columnOffset() const { return _columnOffset; } // offset from first column of this entity in selects

    package JoinTableInfo _joinTable;
    @property const (JoinTableInfo) joinTable() const { return _joinTable; }

    immutable ReaderFunc readFunc;
    immutable WriterFunc writeFunc;
    /// A function that gets the value from an object/entity corresponding with this PropertyInfo.
    immutable GetVariantFunc getFunc;
    /// A function that sets the value from an object/entity corresponding with this PropertyInfo.
    immutable SetVariantFunc setFunc;
    immutable IsSetFunc isSetFunc;
    immutable IsNullFunc isNullFunc;
    immutable GetObjectFunc getObjectFunc;
    immutable SetObjectFunc setObjectFunc;
    immutable CopyFunc copyFieldFunc;
    immutable GetCollectionFunc getCollectionFunc;
    immutable SetCollectionFunc setCollectionFunc;
    immutable SetObjectDelegateFunc setObjectDelegateFunc;
    immutable SetCollectionDelegateFunc setCollectionDelegateFunc;
    immutable IsLoadedFunc isLoadedFunc;
    package immutable LoaderContextFunc loaderContextFunc; // for a lazy @ManyToMany, @ManyToOne or @OneToOne
    immutable GeneratorFunc generatorFunc;

    /// For an embedded property: the column of `part`, a property of the embedded class, with the column prefix.
    package string embeddedColumnName(const PropertyInfo part) const {
        return columnName == "" ? part.columnName : columnName ~ "_" ~ part.columnName;
    }

    @property bool simple() const { return relation == RelationType.None; };
    @property bool embedded() const { return relation == RelationType.Embedded; };
    @property bool oneToOne() const { return relation == RelationType.OneToOne; };
    @property bool oneToMany() const { return relation == RelationType.OneToMany; };
    @property bool manyToOne() const { return relation == RelationType.ManyToOne; };
    @property bool manyToMany() const { return relation == RelationType.ManyToMany; };

    this(string propertyName, string columnName, Type columnType, int length, bool key, bool generated, bool nullable, string uniqueIndex, RelationType relation, string referencedEntityName, string referencedPropertyName, ReaderFunc reader, WriterFunc writer, GetVariantFunc getFunc, SetVariantFunc setFunc, IsSetFunc isSetFunc, IsNullFunc isNullFunc,
            CopyFunc copyFieldFunc,
            GeneratorFunc generatorFunc = null,
            GetObjectFunc getObjectFunc = null,
            SetObjectFunc setObjectFunc = null,
            GetCollectionFunc getCollectionFunc = null,
            SetCollectionFunc setCollectionFunc = null,
            SetObjectDelegateFunc setObjectDelegateFunc = null,
            SetCollectionDelegateFunc setCollectionDelegateFunc = null,
            IsLoadedFunc isLoadedFunc = null,
            bool lazyLoad = false, bool collection = false,
            JoinTableInfo joinTable = null,
            LoaderContextFunc loaderContextFunc = null) {
        this.propertyName = propertyName;
        this.columnName = columnName;
        this.columnType = cast(immutable Type)columnType;
        this.length = length;
        this.key = key;
        this.generated = generated;
        this.nullable = nullable;
        this.relation = relation;
        this.referencedEntityName =referencedEntityName;
        this.referencedPropertyName = referencedPropertyName;
        this.readFunc = reader;
        this.writeFunc = writer;
        this.getFunc = getFunc;
        this.setFunc = setFunc;
        this.isSetFunc = isSetFunc;
        this.isNullFunc = isNullFunc;
        this.getObjectFunc = getObjectFunc;
        this.setObjectFunc = setObjectFunc;
        this.copyFieldFunc = copyFieldFunc;
        this.generatorFunc = generatorFunc;
        this.lazyLoad = lazyLoad;
        this.collection = collection;
        this.setObjectDelegateFunc = setObjectDelegateFunc;
        this.setCollectionDelegateFunc = setCollectionDelegateFunc;
        this.getCollectionFunc = getCollectionFunc;
        this.setCollectionFunc = setCollectionFunc;
        this.isLoadedFunc = isLoadedFunc;
        this.loaderContextFunc = loaderContextFunc;
        this._joinTable = joinTable;
        this.uniqueIndex = uniqueIndex;
    }

    /// Internal: used by the generated code for `@Index`.
    PropertyInfo withIndex(string name) {
        _index = name;
        return this;
    }

    private ValueReaderFunc _valueReader;
    /// Internal: called by the generated code.
    PropertyInfo withValueReader(ValueReaderFunc reader) {
        _valueReader = reader;
        return this;
    }

    /// an enum in a `Variant` as the property's column stores it
    package alias EnumWriterFunc = Variant function(Variant);
    private EnumWriterFunc _enumWriter;
    /// Internal: called by the generated code.
    PropertyInfo withEnumWriter(EnumWriterFunc writer) {
        _enumWriter = writer;
        return this;
    }
    /// The value for the column of this enum property: `value` holds the property's enum.
    package Variant enumColumnValue(Variant value) const {
        return _enumWriter is null ? value : _enumWriter(value);
    }

    /// The value of this property's column `index` in the type of the property, for `Query.listRows` (#235): a
    /// reference gives the key, a `Nullable` its value, and a NULL is an empty `Variant`.
    package Variant readValue(DataSetReader r, int index) const {
        if (r.isNull(index))
            return Variant();
        const PropertyInfo stored = oneToOne || manyToOne ? referencedEntity.keyProperty : this;
        // no reader: a PropertyInfo that wasn't generated, or a reference to an entity with an @EmbeddedId
        return stored._valueReader is null ? r.getVariant(index) : stored._valueReader(r, index);
    }

    package void updateJoinTable() {
        assert(relation == RelationType.ManyToMany);
        assert(_joinTable !is null);
        _joinTable.setEntities(entity, referencedEntity, propertyName);
    }

    hash_t opHash() const {
        return (cast(hash_t)(cast(void*)this)) * 31;
    }

    bool opEquals(ref const PropertyInfo s) const {
        return this is s;
    }

    int opCmp(ref const PropertyInfo s) const {
        return this == s ? 0 : (opHash() > s.opHash() ? 1 : -1);
    }

    Variant[] getCollectionIds(Object obj) const {
        assert(oneToMany || manyToMany);
        Variant[] res;
        Object[] list = getCollectionFunc(obj);
        if (list is null)
            return res;
        foreach(item; list) {
            res ~= referencedEntity.getKey(item);
        }
        return res;
    }
}

/// Metadata of single entity
/// A value of the key `key`, or of a foreign key with it, from a column of a result. Oracle has one type for dates
/// and times, which reads as a `DateTime`: a `Date` or `TimeOfDay` key becomes what the entity has.
package Variant readStoredKey(DataSetReader r, int column, const PropertyInfo key) {
    Variant value = r.getVariant(column);
    if (value.type == typeid(DateTime) && key.columnType !is null) {
        if (key.columnType.getSqlType() == SqlType.DATE)
            return Variant(value.get!DateTime.date);
        if (key.columnType.getSqlType() == SqlType.TIME)
            return Variant(value.get!DateTime.timeOfDay);
    }
    return value;
}

class EntityInfo {

    package EntityMetaData _metadata;
    @property const(EntityMetaData) metadata() const { return _metadata; }

    immutable string name;
    immutable string tableName;
    private PropertyInfo[] _properties;
    @property const(PropertyInfo[]) properties() const { return _properties; }
    package PropertyInfo [string] _propertyMap;
    immutable TypeInfo_Class classInfo;
    private int _keyIndex;
    @property int keyIndex() const { return _keyIndex; }
    private PropertyInfo _keyProperty;
    @property const(PropertyInfo) keyProperty() const { return _keyProperty; }

    immutable bool embeddable;


    /// Permits `foreach` looping over the properties within the entity.
    int opApply(int delegate(ref const PropertyInfo) dg) const {
        int result = 0;
        for (int i = 0; i < _properties.length; i++) {
            result = dg(_properties[i]);
            if (result) break;
        }
        return result;
    }

    public this(string name, string tableName, bool embeddable, PropertyInfo [] properties, TypeInfo_Class classInfo) {
        this.name = name;
        this.tableName = tableName;
        this.embeddable = embeddable;
        this._properties = properties;
        this.classInfo = cast(immutable TypeInfo_Class)classInfo;
        PropertyInfo[string] map;
        foreach(i, p; properties) {
            p._entity = this;
            map[p.propertyName] = p;
            if (p.key) {
                // one key: with two, load, update and remove would use the last one (#111)
                enforceHelper!MappingException(_keyProperty is null, "Entity " ~ name ~ " has more than one key: "
                        ~ _keyProperty.propertyName ~ " and " ~ p.propertyName);
                _keyIndex = cast(int)i;
                _keyProperty = p;
            }
        }
        this._propertyMap = map;
        enforceHelper!MappingException(keyProperty !is null || embeddable, "No key specified for non-embeddable entity " ~ name);
    }
    /// returns key value as Variant from entity instance
    Variant getKey(Object obj) const {
        // A key must be comparable using equality to work for cache lookup.
        return keyProperty.getFunc(obj);
    }
    /// returns key value as Variant from data set
    Variant getKeyFromColumns(DataSetReader r, int startColumn) const {
        if (keyProperty.embedded) {
            auto emei = keyProperty.referencedEntity;
            Object em = emei.createEntity();
            int columnsRead = metadata.readAllColumns(em, r, startColumn);
            //trace("Reading key from columns = ", em, ", columnsRead=", columnsRead);
            return Variant(em);
        }
        return readStoredKey(r, startColumn + keyProperty.columnOffset, keyProperty);
    }
    /// sets key value from Variant
    void setKey(Object obj, Variant value) const { keyProperty.setFunc(obj, value); }
    /// returns property info for key property
    const(PropertyInfo) getKeyProperty() const { return keyProperty; }
    /// checks if primary key is set (for non-nullable member types like int or long, 0 is considered as non-set)
    bool isKeySet(Object obj) const { return keyProperty.isSetFunc(obj); }
    /// checks if primary key is set (for non-nullable member types like int or long, 0 is considered as non-set)
    bool isKeyNull(DataSetReader r, int startColumn) const { return r.isNull(startColumn + keyProperty.columnOffset); }
    /// checks if property value is null
    bool isNull(Object obj) const { return keyProperty.isNullFunc(obj); }
    /// returns property value as Variant
    Variant getPropertyValue(Object obj, string propertyName) const { return findProperty(propertyName).getFunc(obj); }
    /// sets property value from Variant
    void setPropertyValue(Object obj, string propertyName, Variant value) const { return findProperty(propertyName).setFunc(obj, value); }
    /// returns all properties as array
    const (PropertyInfo[]) getProperties() const { return properties; }
    /// returns map of property name to property metadata
    const (PropertyInfo[string]) getPropertyMap() const { return _propertyMap; }
    /// returns number of properties
    ulong getPropertyCount() const { return properties.length; }
    /// returns number of properties
    ulong getPropertyCountExceptKey() const { return properties.length - 1; }

    @property size_t length() const { return properties.length; }

    const(PropertyInfo) opIndex(int index) const {
        return properties[index];
    }

    const(PropertyInfo) opIndex(string propertyName) const {
        return findProperty(propertyName);
    }

    /// returns property by index
    const(PropertyInfo) getProperty(int propertyIndex) const { return properties[propertyIndex]; }
    /// returns property by name, throws exception if not found
    const(PropertyInfo) findProperty(string propertyName) const {
        if (auto p = propertyName in _propertyMap)
            return *p;
        throw new MappingException("No property " ~ propertyName ~ " found in entity " ~ name);
    }
    /// create instance of entity object (using default constructor)
    Object createEntity() const { return Object.factory(classInfo.name); }

    void copyAllProperties(Object to, Object from) const {
        foreach(pi; this)
            pi.copyFieldFunc(to, from);
    }
}

/// Information used to represent a join table, which is used to link entities in a @ManyToMany relationship.
///
/// TODO: Add support for @EmbeddedId via @JoinColumns
class JoinTableInfo {
    package string _tableName;
    @property string tableName() const { return _tableName; }
    package string _column1;
    @property string column1() const { return _column1; }
    package string _column2;
    @property string column2() const { return _column2; }
    package EntityInfo _thisEntity;
    @property const (EntityInfo) thisEntity() const { return _thisEntity; }
    package EntityInfo _otherEntity;
    @property const (EntityInfo) otherEntity() const { return _otherEntity; }
    this(string tableName, string column1, string column2) {
        this._tableName = tableName;
        this._column1 = column1;
        this._column2 = column2;
    }
    /// set entities, and replace missing parameters with default generated values
    package void setEntities(const EntityInfo thisEntity, const EntityInfo otherEntity, string propertyName) {
        assert(thisEntity !is null);
        assert(otherEntity !is null);
        this._thisEntity = cast(EntityInfo)thisEntity;
        this._otherEntity = cast(EntityInfo)otherEntity;
        // table name is constructed from names of two entities delimited with underscore, sorted in alphabetical order, with appended suffix 's': entity1_entity2s
        // (to get same table name on two sides)
        string entity1 = camelCaseToUnderscoreDelimited(thisEntity.name < otherEntity.name ? thisEntity.name : otherEntity.name);
        string entity2 = camelCaseToUnderscoreDelimited(thisEntity.name < otherEntity.name ? otherEntity.name : thisEntity.name);
        _tableName = _tableName !is null ? _tableName : entity1 ~ "_" ~ entity2 ~ "s";
        // columns are entity name (CamelCase to camel_case
        _column1 = _column1 !is null ? _column1 : camelCaseToUnderscoreDelimited(thisEntity.name) ~ "_fk";
        if (_column2 is null) {
            _column2 = camelCaseToUnderscoreDelimited(otherEntity.name) ~ "_fk";
            if (thisEntity is otherEntity && icmp(_column1, _column2) == 0) // named after the property then (#183)
                _column2 = camelCaseToUnderscoreDelimited(propertyName) ~ "_fk";
        }
        enforceHelper!MappingException(icmp(_column1, _column2) != 0, "@ManyToMany " ~ thisEntity.name ~ "." ~ propertyName
            ~ ": both columns of table " ~ _tableName ~ " have the name " ~ _column1
            ~ ". Give two different names: @ManyToMany(joinTableName, joinColumn1, joinColumn2)");
    }
    static string generateJoinTableCode(string table, string column1, string column2) {
        return "new JoinTableInfo(" ~ quoteString(table) ~ ", " ~ quoteString(column1) ~ ", " ~ quoteString(column2) ~ ")";
    }

    string getInsertSQL(const Dialect dialect) const {
        return "INSERT INTO " ~ dialect.quoteIfNeeded(_tableName) ~ "(" ~ dialect.quoteIfNeeded(_column1) ~ ", " ~ dialect.quoteIfNeeded(column2) ~ ") VALUES ";
    }

    /// `SELECT column2 FROM table WHERE column1 = ?`: the keys of the other side, with this side's key as parameter 1.
    string getOtherKeySelectSQL(const Dialect dialect) const {
        return "SELECT " ~ dialect.quoteIfNeeded(column2) ~ " FROM " ~ dialect.quoteIfNeeded(_tableName) ~ " WHERE " ~ dialect.quoteIfNeeded(_column1) ~ "=?";
    }

    /// Selects the pairs of keys of the linked entities for `thisKeys` keys (at least 1) of this side, the parameters.
    /// The keys come from the entities' tables: the ones in the join table may be written differently where the
    /// database ignores case.
    string getLinksSelectSQL(const Dialect dialect, size_t thisKeys) const {
        import std.array : join, replicate;
        assert(thisKeys > 0);
        const t1 = dialect.quoteAlias("_t1"), t2 = dialect.quoteAlias("_t2"), link = dialect.quoteAlias("_t1_t2");
        string thisKey = t1 ~ "." ~ dialect.quoteIfNeeded(thisEntity.keyProperty.columnName);
        string otherKey = t2 ~ "." ~ dialect.quoteIfNeeded(otherEntity.keyProperty.columnName);
        return "SELECT " ~ thisKey ~ ", " ~ otherKey ~ " FROM " ~ dialect.getAliasedTableSQL(dialect.quoteIfNeeded(thisEntity.tableName), t1)
            ~ " INNER JOIN " ~ dialect.getAliasedTableSQL(dialect.quoteIfNeeded(_tableName), link)
            ~ " ON " ~ thisKey ~ "=" ~ link ~ "." ~ dialect.quoteIfNeeded(_column1)
            ~ " INNER JOIN " ~ dialect.getAliasedTableSQL(dialect.quoteIfNeeded(otherEntity.tableName), t2)
            ~ " ON " ~ link ~ "." ~ dialect.quoteIfNeeded(_column2) ~ "=" ~ otherKey
            ~ " WHERE " ~ thisKey ~ " IN (" ~ replicate(["?"], thisKeys).join(", ") ~ ")";
    }

    /// `INSERT INTO table (column1, column2) VALUES (?, ?), ...` with `rows` rows (at least 1). The parameters are
    /// this side's key and the other side's key, for each row.
    string getInsertSQL(const Dialect dialect, size_t rows) const {
        assert(rows > 0);
        return dialect.getInsertRowsSQL(_tableName, [_column1, _column2], rows);
    }

    /// `DELETE FROM table WHERE column1 = ? AND column2 IN (?, ...)` with `otherKeys` keys of the other side (at
    /// least 1): parameter 1 is this side's key, the other keys follow.
    string getDeleteSQL(const Dialect dialect, size_t otherKeys) const {
        import std.array : join, replicate;
        assert(otherKeys > 0);
        return "DELETE FROM " ~ dialect.quoteIfNeeded(_tableName) ~ " WHERE " ~ dialect.quoteIfNeeded(_column1) ~ "=? AND " ~ dialect.quoteIfNeeded(_column2) ~ " IN (" ~ replicate(["?"], otherKeys).join(", ") ~ ")";
    }

    /// `DELETE FROM table WHERE column1 = ?`: all rows of one entity, its key as parameter 1.
    string getDeleteAllSQL(const Dialect dialect) const {
        return "DELETE FROM " ~ dialect.quoteIfNeeded(_tableName) ~ " WHERE " ~ dialect.quoteIfNeeded(_column1) ~ "=?";
    }

    /// The same statements with the keys as SQL text (`createKeySQL`), which quotes string keys only in the SQL
    /// standard form: broken on MySQL and ClickHouse for keys with a backslash. Use the forms above (#122).
    deprecated("Bind the keys as parameters: getOtherKeySelectSQL(dialect) (#122)")
    string getOtherKeySelectSQL(const Dialect dialect, string thisKeySQL) const {
        return "SELECT " ~ dialect.quoteIfNeeded(column2) ~ " FROM " ~ dialect.quoteIfNeeded(_tableName) ~ " WHERE " ~ dialect.quoteIfNeeded(_column1) ~ "=" ~ thisKeySQL;
    }

    /// ditto
    deprecated("Bind the keys as parameters: getInsertSQL(dialect, rows) (#122)")
    string getInsertSQL(const Dialect dialect, string thisKeySQL, string[] otherKeysSQL) const {
        string list;
        foreach(otherKeySQL; otherKeysSQL) {
            if (list.length > 0)
                list ~= ", ";
            list ~= "(" ~ thisKeySQL ~ ", " ~ otherKeySQL ~ ")";
        }
        return getInsertSQL(dialect) ~ list;
    }

    /// ditto
    deprecated("Bind the keys as parameters: getDeleteSQL(dialect, otherKeys) (#122)")
    string getDeleteSQL(const Dialect dialect, string thisKeySQL, string[] otherKeysSQL) const {
        string sql = "DELETE FROM " ~ dialect.quoteIfNeeded(_tableName) ~ " WHERE " ~ dialect.quoteIfNeeded(_column1) ~ "=" ~ thisKeySQL ~ " AND " ~ dialect.quoteIfNeeded(_column2) ~ " IN ";
        string list;
        foreach(otherKeySQL; otherKeysSQL) {
            if (list.length > 0)
                list ~= ", ";
            list ~= otherKeySQL;
        }
        return sql ~ "(" ~ list ~ ")";
    }
}

string quoteString(string s) {
    return s is null ? "null" : "\"" ~ s ~ "\"";
}

string quoteBool(bool b) {
    return b ? "true" : "false";
}

string capitalizeFieldName(immutable string name) {
    if (name[0] == '_')
        return toUpper(name[1..2]) ~ name[2..$];
    else
        return toUpper(name[0..1]) ~ name[1..$];
}

/// lowercases first letter
string classNameToPropertyName(immutable string name) {
    return toLower(name[0..1]) ~ name[1..$];
}

string getterNameToFieldName(immutable string name) {
    if (name[0..3] == "get")
        return toLower(name[3..4]) ~ name[4..$];
    if (name[0..2] == "is")
        return toLower(name[2..3]) ~ name[3..$];
    return "_" ~ name;
}

string getterNameToSetterName(immutable string name) {
    if (name[0..3] == "get")
        return "set" ~ name[3..$]; // e.g. getValue() -> setValue()
    if (name[0..2] == "is")
        return "set" ~ toUpper(name[0..1]) ~ name[1..$]; // e.g.  isDefault()->setIsDefault()
    return "_" ~ name;
}

/// converts camel case MyEntityName to my_entity_name
string camelCaseToUnderscoreDelimited(immutable string s) {
    string res;
    bool lastLower = false;
    foreach(ch; s) {
        if (ch >= 'A' && ch <= 'Z') {
            if (lastLower) {
                lastLower = false;
                res ~= "_";
            }
            res ~= std.ascii.toLower(ch);
        } else if (ch >= 'a' && ch <= 'z') {
            lastLower = true;
            res ~= ch;
        } else {
            res ~= ch;
        }
    }
    return res;
}

unittest {
    static assert(camelCaseToUnderscoreDelimited("User") == "user");
    static assert(camelCaseToUnderscoreDelimited("MegaTableName") == "mega_table_name");
}

/// returns true if class member has at least one known property level annotation (@Column, @Id, @Generated)
template hasHibernatedPropertyAnnotation(T, string m) {
    enum bool hasHibernatedPropertyAnnotation = hasOneOfMemberAnnotations!(T, m, Id, Column, Enumerated, OneToOne, ManyToOne, ManyToMany, OneToMany, Generated, Generator);
}

bool hasHibernatedClassOrPropertyAnnotation(T)() {
    static if (hasOneOfAnnotations!(T, Entity, Embeddable, Table)) {
        return true;
    } else {
        auto hasAnnotation = false;
        foreach (m; __traits(allMembers, T)) {
            static if (__traits(compiles, (typeof(__traits(getMember, T, m))))){
                static if (__traits(getProtection, __traits(getMember, T, m)) == "public") {
                    static if (hasHibernatedPropertyAnnotation!(T, m)) {
                        hasAnnotation = true;
                        break;
                    }
                }
            }
        }
        return hasAnnotation;
    }
}

/// Returns true if a property is annotated with `@Id` or `@EmbeddedId`. `@Generated` and `@Generator` don't
/// make a key on their own (non-key columns can be generated too, #96); without `@Id`, the key is the property
/// named `id` (#104).
bool hasAnyKeyPropertyAnnotation(T)() {
    auto hasAny = false;
    foreach (m; __traits(allMembers, T)) {
        static if (__traits(compiles, (typeof(__traits(getMember, T, m))))){
            static if (__traits(getProtection, __traits(getMember, T, m)) == "public") {
                static if (hasOneOfMemberAnnotations!(T, m, Id, EmbeddedId)) {
                    hasAny = true;
                    break;
                }
            }
        }
    }
    return hasAny;
}

/// returns true if class has one of specified anotations
bool hasOneOfAnnotations(T : Object, A...)() {
    auto hasOne = false;
    foreach(a; A) {
        static if (hasAnnotation!(T, a)) {
            hasOne = true;
            break;
        }
    }
    return hasOne;
}

/// returns true if class member has one of specified anotations
bool hasOneOfMemberAnnotations(T : Object, string m, A...)() {
    bool res = false;
    foreach(a; A) {
        static if (hasMemberAnnotation!(T, m, a)) {
            res = true;
            break;
        }
    }
    return res;
}

/// returns true if class has specified anotations
bool hasAnnotation(T, A)() {
    bool res = false;
    foreach(a; __traits(getAttributes, T)) {
        static if (is(typeof(a) == A) || a.stringof == A.stringof) {
            res = true;
            break;
        }
    }
    return res;
}

bool isGetterFunction(alias overload, string methodName)() {
    //pragma(msg, "isGetterFunction " ~ methodName ~ " " ~ typeof(overload).stringof);
    static if (is(typeof(overload) == function)) {
        //pragma(msg, "is function " ~ methodName ~ " " ~ typeof(overload).stringof);
        static if (ParameterTypeTuple!(overload).length == 0) {
            //pragma(msg, "no params " ~ methodName ~ " " ~ typeof(overload).stringof);
            static if (functionAttributes!overload & FunctionAttribute.property) {
                //pragma(msg, "is property");
                //writeln("is property or starts with get or is");
                return true;
            } else if (methodName.startsWith("get") || methodName.startsWith("get")) {
                //pragma(msg, "is getter");
                //writeln("is property or starts with get or is");
                return true;
            } else {
                return false;
            }
        } else {
            return false;
        }
    } else {
        return false;
    }
}

/// returns true if class member has specified anotations
bool hasMemberAnnotation(T, string m, A)() {
    bool res = false;
    static if (is(typeof(__traits(getMember, T, m)) == function)) {
        // function: check overloads
    Louter:
        foreach(overload; MemberFunctionsTuple!(T, m)) {
            static if (isGetterFunction!(overload, m)) {
                foreach(a; __traits(getAttributes, overload)) {
                    static if (is(typeof(a) == A) || a.stringof == A.stringof) {
                        res = true;
                        break Louter;
                    }
                }
            }
        }
    } else {
        foreach(a; __traits(getAttributes, __traits(getMember,T,m))) {
            static if (is(typeof(a) == A) || a.stringof == A.stringof) {
                res = true;
                break;
            }
        }
    }
    return res;
}

/// returns entity name for class type
string getEntityName(T : Object)() {
//  foreach (a; __traits(getAttributes, T)) {
//      static if (is(typeof(a) == Entity)) {
//          return a.name;
//      }
//      static if (a.stringof == Entity.stringof) {
//          return T.stringof;
//      }
//  }
    return T.stringof;
}

/// returns table name for class type
string getTableName(T : Object)() {
    string name = camelCaseToUnderscoreDelimited(T.stringof);
    foreach (a; __traits(getAttributes, T)) {
        static if (is(typeof(a) == Table)) {
            name = a.name;
            break;
        }
    }
    return name;
}

string applyDefault(string s, string defaultValue) {
    return s != null && s.length > 0 ? s : defaultValue;
}

string getColumnName(T, string m)() {
    immutable string defValue = camelCaseToUnderscoreDelimited(getPropertyName!(T,m));
    string name = defValue;
    static if (is(typeof(__traits(getMember, T, m)) == function)) {
        // function: check overloads
     Louter:
        foreach(overload; MemberFunctionsTuple!(T, m)) {
            static if (isGetterFunction!(overload, m)) {
                foreach(a; __traits(getAttributes, overload)) {
                    static if (is(typeof(a) == Column)) {
                        name = applyDefault(a.name, defValue);
                        break Louter;
                    }
                }
            }
        }
    } else {
        foreach(a; __traits(getAttributes, __traits(getMember,T,m))) {
            static if (is(typeof(a) == Column)) {
                name = applyDefault(a.name, defValue);
                break;
            }
        }
    }
    return name;
}

string getGeneratorCode(T, string m)() {
    string code = null;
    foreach (a; __traits(getAttributes, __traits(getMember,T,m))) {
        static if (is(typeof(a) == Generator)) {
            static assert(a.code != null && a.code != "", "@Generator doesn't have code specified");
            code = a.code;
            break;
        }
        static if (a.stringof == Generator.stringof) {
            static assert(false, "@Generator doesn't have code specified");
        }
    }
    return code;
}

string getJoinColumnName(T, string m)() {
    string name = null;
    immutable string defValue = camelCaseToUnderscoreDelimited(getPropertyName!(T,m)()) ~ "_fk";
    static if (is(typeof(__traits(getMember, T, m)) == function)) {
        // function: check overloads
    Louter:
        foreach(overload; MemberFunctionsTuple!(T, m)) {
            static if (isGetterFunction!(overload, m)) {
                foreach(a; __traits(getAttributes, overload)) {
                    static if (is(typeof(a) == JoinColumn)) {
                        name = applyDefault(a.name, defValue);
                        break Louter;
                    } else static if (a.stringof == JoinColumn.stringof) {
                        name = defValue;
                        break Louter;
                    }
                }
            }
        }
    } else {
        foreach(a; __traits(getAttributes, __traits(getMember,T,m))) {
            static if (is(typeof(a) == JoinColumn)) {
                name = applyDefault(a.name, defValue);
                break;
            } else static if (a.stringof == JoinColumn.stringof) {
                name = defValue;
                break;
            }
        }
    }
    return name;
}

/// The index name given in a property's `@UniqueKey` or `@Index` (`A`): empty if there is none, so that the table chooses one, or null
/// without the annotation.
private string getAnnotatedIndexName(T, string m, A)() {
    string name = null;
    static if (is(typeof(__traits(getMember, T, m)) == function)) {
        // function: check overloads
    Louter:
        foreach(overload; MemberFunctionsTuple!(T, m)) {
            static if (isGetterFunction!(overload, m)) {
                foreach(a; __traits(getAttributes, overload)) {
                    static if (is(typeof(a) == A)) {
                        name = applyDefault(a.name, "");
                        break Louter;
                    } else static if (a.stringof == A.stringof) {
                        name = "";
                        break Louter;
                    }
                }
            }
        }
    } else {
        foreach(a; __traits(getAttributes, __traits(getMember,T,m))) {
            static if (is(typeof(a) == A)) {
                name = applyDefault(a.name, "");
                break;
            } else static if (a.stringof == A.stringof) {
                name = "";
                break;
            }
        }
    }
    return name;
}

string getUniqueIndexName(T, string m)() {
    return getAnnotatedIndexName!(T, m, UniqueKey);
}

/// The names in `@ManyToMany(joinTableName, joinColumn1, joinColumn2)`, `null` where none is given.
private string[3] getJoinTableNames(T, string m)() {
    string[3] names;
    static if (is(typeof(__traits(getMember, T, m)) == function)) {
        // function: check overloads
        foreach(overload; MemberFunctionsTuple!(T, m)) {
            static if (isGetterFunction!(overload, m)) {
                foreach(a; __traits(getAttributes, overload)) {
                    static if (is(typeof(a) == ManyToMany))
                        names = [a.joinTableName, a.joinColumn1, a.joinColumn2];
                }
            }
        }
    } else {
        foreach(a; __traits(getAttributes, __traits(getMember,T,m))) {
            static if (is(typeof(a) == ManyToMany))
                names = [a.joinTableName, a.joinColumn1, a.joinColumn2];
        }
    }
    foreach (ref name; names)
        name = emptyStringToNull(name);
    return names;
}

string getJoinTableName(T, string m)() {
    return getJoinTableNames!(T, m)()[0];
}

string getJoinTableColumn1(T, string m)() {
    return getJoinTableNames!(T, m)()[1];
}

string getJoinTableColumn2(T, string m)() {
    return getJoinTableNames!(T, m)()[2];
}

string emptyStringToNull(string s) {
    return (s is null || s.length == 0) ? null : s;
}

string getOneToOneReferencedPropertyName(T, string m)() {
    string propertyName = null;
    foreach (a; __traits(getAttributes, __traits(getMember,T,m))) {
        static if (is(typeof(a) == OneToOne)) {
            propertyName = emptyStringToNull(a.name);
            break;
        }
        static if (a.stringof == OneToOne.stringof) {
            propertyName = null;
            break;
        }
    }
    return propertyName;
}

/**
T is class/entity
m is member of T eg T.m; m is a collection/array. The ElementType of the collection/array has a ref to T.
Try to figure out the field name in the type of m which is of type T.
When m has a attribute of OneToMany with a name, the atribute.name is used.
*/
/// The name in `@OneToMany(name)`, `null` if none is given.
private string getOneToManyAnnotationName(T, string m)() {
    string name = null;
    foreach (a; __traits(getAttributes, __traits(getMember, T, m))) {
        static if (is(typeof(a) == OneToMany))
            name = emptyStringToNull(a.name);
    }
    return name;
}

string getOneToManyReferencedPropertyName(T, string m)() {
    enum string annotationName = getOneToManyAnnotationName!(T, m)();
    static if (annotationName.length > 0) {
        return annotationName;
    } else {
        // No name, try to deduce the field name from the type of T's field m
        alias memberFieldType = typeof(__traits(getMember, T, m));
        static if( is( memberFieldType == LazyCollection!TAL, TAL ))
        {
            alias refererType = TAL;
        }
        else
        {
            import std.range : ElementType;
            alias refererType = ElementType!memberFieldType;
        }
        // test T has single occurance in refererType
        static if (__VERSION__ < 2074) {
            import std.traits : FieldTypeTuple, Filter; // Filter used to be in std.traits
        } else {
            import std.traits : FieldTypeTuple;
            import std.meta : Filter;
        }
        alias refererFields = FieldTypeTuple!refererType;
        enum bool isSameType(U) = is( T == U ) || is ( Lazy!T == U );
        alias refererFieldsofTypeT = Filter!( isSameType, refererFields );
        // assert there is exactly one field with type T in refererFields
        // when there is more than one use explicit attributes for each field eg: OneToMany( "field name first referer" ).. OneToMany( "field name second referer" )..
        static assert( refererFieldsofTypeT.length == 1, "auto deduction of OneToMany referencedPropertyName for " ~ T.stringof ~ "." ~ m ~ " failed: ElementType of " ~ refererType.stringof ~ "[] has " ~ refererFieldsofTypeT.length.stringof ~ " of fields " ~ T.stringof ~ ". (Use explicit OneToMany( fieldname in " ~ refererType.stringof ~ " ) annotations for multiple referers.)" );
        string res = null;
        foreach( mf; __traits( allMembers, refererType ) ) {
            static if( is( typeof(__traits(getMember, refererType, mf)) == T ) ) {
                res = mf;
                break;
            }
        }
        if (res is null) {
            foreach( mf; __traits( allMembers, refererType ) ) {
                static if( is( typeof(__traits(getMember, refererType, mf)) == Lazy!T ) ) {
                    // not the private field behind a property
                    static if( isMainMemberForProperty!(refererType, mf) ) {
                        res = mf;
                        break;
                    }
                }
            }
        }
        return res;
    }
}

/// Returns the field length of a column, e.g. SQL `code VARCHAR(3)` could be represented in D as
/// `@Column("code", 3) string code;`.
int getColumnLength(T, string m)() {
    auto length = 0;
    static if (is(typeof(__traits(getMember, T, m)) == function)) {
        // function: check overloads
    Louter:
        foreach(overload; MemberFunctionsTuple!(T, m)) {
            static if (isGetterFunction!(overload, m)) {
                foreach(a; __traits(getAttributes, overload)) {
                    static if (is(typeof(a) == Column)) {
                        length = a.length;
                        break Louter;
                    }
                }
            }
        }
    } else {
        foreach(a; __traits(getAttributes, __traits(getMember,T,m))) {
            static if (is(typeof(a) == Column)) {
                length = a.length;
                break;
            }
        }
    }
    return length;
}

string getPropertyName(T, string m)() {
    alias ti = typeof(__traits(getMember, T, m));

    static if (is(ti == function)) {
        return getterNameToFieldName(m);
    } else
        return m;
}

enum PropertyMemberKind : int {
    FIELD_MEMBER,      // int field;
    GETTER_MEMBER,     // getField() + setField() or isField() and setField()
    PROPERTY_MEMBER,   // @property T field() { ... } + @property xxx field(T value) { ... }
    LAZY_MEMBER,       // Lazy!Object field;
    UNSUPPORTED_MEMBER,//
}

bool hasPercentSign(immutable string str) {
    foreach(ch; str) {
        if (ch == '%')
            return true;
    }
    return false;
}

int percentSignCount(immutable string str) {
    string res;
    foreach(ch; str) {
        if (ch == '%')
            res ~= "%";
    }
    return cast(int)res.length;
}

string substituteParam(immutable string fmt, immutable string value) {
    if (hasPercentSign(fmt))
        return format(fmt, value);
    else
        return fmt;
}

//string substituteIntParam(immutable string fmt, immutable int value) {
//    int percentPos = -1;
//    for (int i=0; i<fmt.length; i++) {
//        if (fmt[i] == '%') {
//            percentPos = i;
//        }
//
//    }
//    if (percentPos < 0)
//        return fmt;
//    return fmt[0 .. percentPos] ~ "1024" ~ fmt[percentPos + 2 .. $]; //to!string(value)
////    string res;
////    bool skipNext = false;
////
////    foreach(ch; fmt) {
////        if (ch == '%') {
////            res ~= "1024"; //to!string(value);
////            skipNext = true;
////        } else if (!skipNext) {
////            res ~= ch;
////            skipNext = false;
////        }
////    }
////    return res;
//    // following code causes error in DMD
////    if (hasPercentSign(fmt))
////        return format(fmt, value);
////    else
////        return fmt;
//}

string substituteParamTwice(immutable string fmt, immutable string value) {
    immutable int paramCount = cast(int)percentSignCount(fmt);
    if (paramCount == 1)
        return format(fmt, value);
    else if (paramCount == 2)
        return format(fmt, value, value);
    else
        return fmt;
}

static immutable string[] PropertyMemberKind_ReadCode =
    [
        "entity.%s",
        "entity.%s()",
        "entity.%s",
        "entity.%s()",
        "dummy"
    ];

PropertyMemberKind getPropertyMemberKind(T : Object, string m)() {
    auto memberKind = PropertyMemberKind.UNSUPPORTED_MEMBER;
    alias ti = typeof(__traits(getMember, T, m));

    static if (is(ti == function)) {
        // interate through all overloads
        //return checkGetterOverload!(T, m);
        foreach(overload; MemberFunctionsTuple!(T, m)) {
            static if (ParameterTypeTuple!(overload).length == 0) {
                static if (functionAttributes!overload & FunctionAttribute.property) {
                    memberKind = PropertyMemberKind.PROPERTY_MEMBER;
                    break;
                }
                else static if (m.startsWith("get") || m.startsWith("is")) {
                    memberKind = PropertyMemberKind.GETTER_MEMBER;
                    break;
                }
            }
        }
    } else {
        static if (isLazyInstance!(ti)) {
            memberKind = PropertyMemberKind.LAZY_MEMBER;
        } else {
            memberKind = PropertyMemberKind.FIELD_MEMBER;
        }
    }
    return memberKind;
}

/**
 * Given a class `T` and the name `m` of a property inside that class, return the name of the type
 * of `m` if it is `@Embeddable`, otherwise a static assertion will fail.
 */
string getPropertyEmbeddedEntityName(T : Object, string m)() {
    alias ti = typeof(__traits(getMember, T, m));

    static if (is(ti == function)) {
        static if (isImplicitlyConvertible!(ReturnType!(ti), Object)) {
            static assert(hasAnnotation!(ReturnType!(ti), Embeddable), "@Embedded property class should have @Embeddable annotation");
            return getEntityName!(ReturnType!(ti));
        } else
            static assert(false, "@Embedded property can be only class with @Embeddable annotation");
    } else {
        static if (isImplicitlyConvertible!(ti, Object)) {
            static assert(hasAnnotation!(ti, Embeddable), "@Embedded property class should have @Embeddable annotation");
            return getEntityName!ti;
        } else
            static assert(false, "@Embedded property can be only class with @Embeddable annotation");
    }
}

template isLazyInstance(T) {
    static if (is(T x == Lazy!Args, Args...))
        enum bool isLazyInstance = true;
    else
        enum bool isLazyInstance = false;
}

template isLazyCollectionInstance(T) {
    static if (is(T x == LazyCollection!Args, Args...))
        enum bool isLazyCollectionInstance = true;
    else
        enum bool isLazyCollectionInstance = false;
}

template isLazyMember(T : Object, string m) {
    static if (is(typeof(__traits(getMember, T, m)) x == Lazy!Args, Args...))
        enum bool isLazyMember = true;
    else
        enum bool isLazyMember = false;
}

template isLazyCollectionMember(T : Object, string m) {
    static if (is(typeof(__traits(getMember, T, m)) x == LazyCollection!Args, Args...))
        enum bool isLazyCollectionMember = true;
    else
        enum bool isLazyCollectionMember = false;
}

template isObject(T) {
    enum bool isObject = (__traits(compiles, isImplicitlyConvertible!(T, Object)) && isImplicitlyConvertible!(T, Object));
}

/// member is field or function or property with SomeClass type
template isObjectMember(T : Object, string m) {
    alias ti = typeof(__traits(getMember, T, m));

    static if (is(ti == function)) {
        enum bool isObjectMember = isImplicitlyConvertible!(ReturnType!(ti), Object);
    } else {
        enum bool isObjectMember = isImplicitlyConvertible!(ti, Object);
    }
}

template hasPublicMember(T : Object, string m) {
    //pragma(msg, "hasPublicMember "~ T.stringof ~ ", " ~ m);
    static if (__traits(hasMember, T, m)) {
        enum bool hasPublicMember = __traits(compiles, __traits(getMember, T, m));//(__traits(getProtection, __traits(getMember, T, m)) == "public");
    } else {
        enum bool hasPublicMember = false;
    }
}

//unittest {
//    class Foo {
//        int id;
//        void x();
//    }
//    static assert(hasPublicMember!(Foo, "id"));
//    static assert(hasPublicMember!(Foo, "x"));
//    static assert(!hasPublicMember!(Foo, "zzz"));
//
//}

/// returns true if it's object field of Embeddable object type
template isEmbeddedObjectMember(T : Object, string m) {
    static if (isObjectMember!(T, m)) {
        alias typeof(__traits(getMember, T, m)) ti;
        enum bool isEmbeddedObjectMember = hasAnnotation!(getReferencedInstanceType!ti, Embeddable);
    } else {
        enum bool isEmbeddedObjectMember = false;
    }
}

template hasPublicField(T : Object, string m) {
    static if (hasPublicMember!(T, m)) {
        enum bool hasPublicField = !is(typeof(__traits(getMember, T, m)) == function) && !is(typeof(__traits(getMember, T, m)) == delegate);
    } else {
        enum bool hasPublicField = false;
    }
}

template hasPublicFieldWithAnnotation(T : Object, string m) {
    static if (hasPublicField!(T, m)) {
        enum bool hasPublicFieldWithAnnotation = hasHibernatedPropertyAnnotation!(T, m);
    } else {
        enum bool hasPublicFieldWithAnnotation = false;
    }
}

/// returns true if one of overloads of member m of class T is property setter with specified value type
bool hasWritePropretyForType(T: Object, string m, ParamType)() {
    auto hasProperty = false;
    foreach(overload; MemberFunctionsTuple!(T, m)) {
        static if (ParameterTypeTuple!(overload).length == 1) {
            static if (functionAttributes!overload & FunctionAttribute.property) {
                hasProperty = is(ParameterTypeTuple!(overload)[0] == ParamType);
                break;
            }
        }
    }
    return hasProperty;
}

/// returns true if member m of class T has both property getter and setter of the same type
bool isReadWriteProperty(T: Object, string m)() {
    bool res = false;
    foreach(overload; MemberFunctionsTuple!(T, m)) {
        static if (ParameterTypeTuple!(overload).length == 0) {
            static if (functionAttributes!overload & FunctionAttribute.property) {
                res = hasWritePropretyForType!(T, m, ReturnType!overload);
                break;
            }
        }
    }
    return res;
}

/// check that member m exists in class T, and it's function with single parameter of type ti
template isValidSetter(T : Object, string m, ParamType) {
    // it's public member
    static if (hasPublicMember!(T, m)) {
        // it's function with single parameter of proper type
        enum bool isValidSetter = is(typeof(__traits(getMember, T, m)) == function) &&
                ParameterTypeTuple!(typeof(__traits(getMember, T, m))).length == 1 &&
                is(ParameterTypeTuple!(typeof(__traits(getMember, T, m)))[0] == ParamType);
    } else {
        enum bool isValidSetter = false;
    }
}

template isValidGetter(T : Object, string m) {
    // it's public member with get or is prefix
    static if ((m.startsWith("get") || m.startsWith("is")) && hasPublicMember!(T, m)) {
        alias ti = typeof(__traits(getMember, T, m));
        alias rti = ReturnType!ti;

        // it's function
        static if (is(typeof(__traits(getMember, T, m)) == function)) {
            // function has no parameters
            static if (ParameterTypeTuple!(typeof(__traits(getMember, T, m))).length == 0) {
                // has paired setter function of the same type
                static if (isValidSetter!(T, getterNameToSetterName(m), rti)) {
                    enum bool isValidGetter = true;
                } else {
                    enum bool isValidGetter = false;
                }
            }
        } else {
            enum bool isValidGetter = false;
        }
    } else {
        enum bool isValidGetter = false;
    }
}

template isValidGetterWithAnnotation(T : Object, string m) {
    // it's public member with get or is prefix
    static if (isValidGetter!(T, m)) {
        enum bool isValidGetterWithAnnotation = hasHibernatedPropertyAnnotation!(T,m);
    } else {
        enum bool isValidGetterWithAnnotation = false;
    }
}

bool isMainMemberForProperty(T : Object, string m)() {
    // skip non-public members
    static if (hasPublicMember!(T, m)) {
        alias ti = typeof(__traits(getMember, T, m));

        immutable bool thisMemberHasAnnotation = hasHibernatedPropertyAnnotation!(T,m);
        static if (is(ti == function)) {
            // function or property
            static if (functionAttributes!ti & FunctionAttribute.property) {
                // property
                return isReadWriteProprety!(T, m);
            } else {
                // getter function
                // should have corresponding setter
                static if (isValidGetter!(T,m)) {
                    // if any field with matching name is found, only one of them may have annotation
                    immutable bool annotatedField = hasPublicFieldWithAnnotation!(T, getterNameToFieldName(m)) || hasPublicFieldWithAnnotation!(T, "_" ~ getterNameToFieldName(m));
                    static assert(!annotatedField || !thisMemberHasAnnotation, "Both getter and corresponding field have annotations. Annotate only one of them.");
                    return !annotatedField;
                } else {
                    // non-conventional name for getter or no setter
                    return false;
                }
            }
        } else {
            // field
            //capitalizeFieldName
            immutable string gname = capitalizeFieldName(m);
            immutable bool hasAnnotadedGetter = isValidGetterWithAnnotation!(T, "get" ~ gname) || isValidGetterWithAnnotation!(T, "is" ~ gname);
            immutable bool hasGetter = isValidGetter!(T, "get" ~ gname) || isValidGetter!(T, "is" ~ gname);
            static assert (!thisMemberHasAnnotation || !hasAnnotadedGetter, "Both getter and corresponding field have annotations. Annotate only one of them.");
            return !hasAnnotadedGetter && (thisMemberHasAnnotation || !hasGetter);
        }
    } else {
        // member is not public
        return false;
    }
}

/// member is field or function or property returing SomeClass[] or LazyCollection!SomeClass
template isCollectionMember(T : Object, string m) {
    alias ti = typeof(__traits(getMember, T, m));

    static if (is(ti == function)) {
        static if (is(ReturnType!(typeof(__traits(getMember, T, m))) x == LazyCollection!Args, Args...))
            enum bool isCollectionMember = true;
        else {
            //pragma(msg, typeof(__traits(getMember, T, m).init[0]));
            alias rti = ReturnType!ti;
            static if (isArray!rti && isImplicitlyConvertible!(typeof(rti.init[0]), Object))
                enum bool isCollectionMember = true;
            else
                enum bool isCollectionMember = false;
        }
    } else {
        static if (is(typeof(__traits(getMember, T, m)) x == LazyCollection!Args, Args...))
            enum bool isCollectionMember = true;
        else {
            //pragma(msg, typeof(__traits(getMember, T, m).init[0]));
            static if (isArray!(ti) && isImplicitlyConvertible!(typeof(__traits(getMember, T, m).init[0]), Object))
                enum bool isCollectionMember = true;
            else
                enum bool isCollectionMember = false;
        }
    }
}

unittest {
    class Foo {
        bool dummy;
    }
    struct Bar {
        bool dummy;
    }
    class MemberTest {
        bool simple;
        bool getSimple() { return simple; }
        int someInt;
        Long someLong;
        bool[] simples;
        bool[] getSimples() { return simples; }
        @property bool[] simpless() { return simples; }
        Foo foo;
        Foo getFoo() { return foo; }
        @property Foo fooo() { return foo; }
        Foo[] foos;
        Foo[] getFoos() { return foos; }
        @property Foo[] fooos() { return foos; }
        LazyCollection!Foo lfoos;
        ref LazyCollection!Foo lgetFoos() { return lfoos; }
        @property ref LazyCollection!Foo lfooos() { return lfoos; }
    }
    static assert(getColumnName!(MemberTest, "simple") == "simple");
    static assert(getColumnName!(MemberTest, "getSimple") == "simple");
    static assert(isObject!Foo);
    static assert(!isObject!Bar);
    static assert(!isObjectMember!(MemberTest, "simple"));
    static assert(!isObjectMember!(MemberTest, "simples"));
    static assert(!isObjectMember!(MemberTest, "getSimples"));
    static assert(!isObjectMember!(MemberTest, "simpless"));
    static assert(!isCollectionMember!(MemberTest, "simples"));
    static assert(!isCollectionMember!(MemberTest, "getSimples"));
    static assert(!isCollectionMember!(MemberTest, "simpless"));
    static assert(isObjectMember!(MemberTest, "foo"));
    static assert(isObjectMember!(MemberTest, "getFoo"));
    static assert(isObjectMember!(MemberTest, "fooo"));
    static assert(!isCollectionMember!(MemberTest, "simple"));
    static assert(!isCollectionMember!(MemberTest, "foo"));
    static assert(!isCollectionMember!(MemberTest, "getFoo"));
    static assert(!isCollectionMember!(MemberTest, "fooo"));
    static assert(isCollectionMember!(MemberTest, "foos"));
    static assert(isCollectionMember!(MemberTest, "getFoos"));
    static assert(isCollectionMember!(MemberTest, "fooos"));
    static assert(isCollectionMember!(MemberTest, "lfoos"));
    static assert(isCollectionMember!(MemberTest, "lgetFoos"));
    static assert(isCollectionMember!(MemberTest, "lfooos"));
    static assert(isSupportedSimpleType!(MemberTest, "simple"));
    static assert(!isSupportedSimpleType!(MemberTest, "foo"));
    static assert(isSupportedSimpleType!(MemberTest, "someInt"));
    static assert(isSupportedSimpleType!(MemberTest, "someLong"));
}

template getLazyInstanceType(T) {
    static if (is(T x == Lazy!Args, Args...))
        alias getLazyInstanceType = Args[0];
    else {
        static assert(false, "Not a Lazy! instance");
    }
}

template getLazyCollectionInstanceType(T) {
    static if (is(T x == LazyCollection!Args, Args...))
        alias getLazyInstanceType = Args[0];
    else {
        static assert(false, "Not a LazyCollection! instance");
    }
}

/**
 * Given the type of a class attribute, whether it is a function, delegate, collection,
 * etc. determine its basic property type. E.g. `@property int[] myData() {...}` becomes `int`.
 */
template getReferencedInstanceType(T) {
    //pragma(msg, T.stringof);
    static if (is(T == delegate)) {
        //pragma(msg, "is delegate");
        static if (isImplicitlyConvertible!(ReturnType!(T), Object)) {
            alias getReferencedInstanceType = ReturnType!(T);
        } else
            static assert(false, "@OneToOne, @ManyToOne, @OneToMany, @ManyToMany property can be only class or Lazy!class");
    } else static if (is(T == function)) {
        //pragma(msg, "is function");
        static if (isImplicitlyConvertible!(ReturnType!(T), Object)) {
            alias getReferencedInstanceType = ReturnType!(T);
        } else {
            static if (is(ReturnType!(T) x == Lazy!Args, Args...))
                alias getReferencedInstanceType = Args[0];
            else
                static assert(false, "Type cannot be used as relation " ~ T.stringof);
        }
    } else {
        //pragma(msg, "is not function");
        static if (is(T x == LazyCollection!Args, Args...)) {
            alias getReferencedInstanceType = Args[0];
        } else {
            static if (is(T x == Lazy!Args, Args...)) {
                alias getReferencedInstanceType = Args[0];
            } else {
                static if (isArray!(T)) {
                    static if (isImplicitlyConvertible!(typeof(T.init[0]), Object)) {
                        //pragma(msg, "isImplicitlyConvertible!(T, Object)");
                        alias getReferencedInstanceType = typeof(T.init[0]);
                    } else {
                        static assert(false, "Type cannot be used as relation " ~ T.stringof);
                    }
                } else static if (isImplicitlyConvertible!(T, Object)) {
                    //pragma(msg, "isImplicitlyConvertible!(T, Object)");
                    alias getReferencedInstanceType = T;
                } else static if (isImplicitlyConvertible!(T, Object[])) {
                    //pragma(msg, "isImplicitlyConvertible!(T, Object)");
                    alias getReferencedInstanceType = T;
                } else {
                    static assert(false, "Type cannot be used as relation " ~ T.stringof);
                }
            }
        }
    }
}

/**
 * Returns as a string the name of the type of property of an entity.
 *
 * E.g. given `class A { Thing b; }`, `getPropertyReferencedEntityName!(A, "b")` would be `"Thing"`.
 */
string getPropertyReferencedEntityName(T : Object, string m)() {
    alias ti = typeof(__traits(getMember, T, m));
    return getEntityName!(getReferencedInstanceType!ti);
}

string getPropertyEmbeddedClassName(T : Object, string m)() {
    alias ti = typeof(__traits(getMember, T, m));

    static if (is(ti == function)) {
        static if (isImplicitlyConvertible!(ReturnType!(ti), Object)) {
            static assert(hasAnnotation!(ReturnType!(ti), Embeddable), "@Embedded property class should have @Embeddable annotation");
            return fullyQualifiedName!(ReturnType!(ti));
        } else
            static assert(false, "@Embedded property can be only class with @Embeddable annotation");
    } else {
        static if (isImplicitlyConvertible!(ti, Object)) {
            static assert(hasAnnotation!(ti, Embeddable), "@Embedded property class should have @Embeddable annotation");
            return fullyQualifiedName!ti;
        } else
            static assert(false, "@Embedded property can be only class with @Embeddable annotation");
    }
}

string getPropertyReferencedClassName(T : Object, string m)() {
    alias ti = typeof(__traits(getMember, T, m));
    return fullyQualifiedName!(getReferencedInstanceType!ti);
}


/// An enumerated list of types, used as an index in other type-specific constants.
enum PropertyMemberType : int {
    BOOL_TYPE,    // bool
    BYTE_TYPE,    // byte
    SHORT_TYPE,   // short
    INT_TYPE,     // int
    LONG_TYPE,    // long
    UBYTE_TYPE,   // ubyte
    USHORT_TYPE,  // ushort
    UINT_TYPE,    // uint
    ULONG_TYPE,   // ulong
    NULLABLE_BYTE_TYPE,  // Nullable!byte
    NULLABLE_SHORT_TYPE, // Nullable!short
    NULLABLE_INT_TYPE,   // Nullable!int
    NULLABLE_LONG_TYPE,  // Nullable!long
    NULLABLE_UBYTE_TYPE, // Nullable!ubyte
    NULLABLE_USHORT_TYPE,// Nullable!ushort
    NULLABLE_UINT_TYPE,  // Nullable!uint
    NULLABLE_ULONG_TYPE, // Nullable!ulong
    FLOAT_TYPE,   // float
    DOUBLE_TYPE,   // double
    NULLABLE_FLOAT_TYPE, // Nullable!float
    NULLABLE_DOUBLE_TYPE,// Nullable!double
    STRING_TYPE,   // string
    NULLABLE_STRING_TYPE,   // nullable string - String struct
    DATETIME_TYPE, // std.datetime.DateTime
    DATE_TYPE, // std.datetime.Date
    TIME_TYPE, // std.datetime.TimeOfDay
    NULLABLE_DATETIME_TYPE, // Nullable!std.datetime.DateTime
    NULLABLE_DATE_TYPE, // Nullable!std.datetime.Date
    NULLABLE_TIME_TYPE, // Nullable!std.datetime.TimeOfDay
    BYTE_ARRAY_TYPE, // byte[]
    UBYTE_ARRAY_TYPE, // ubyte[]
}

/// Internal: the enum `E` if `P` is `E` or `Nullable!E`, else `void`.
template EnumOfType(P) {
    static if (is(P == Nullable!V, V))
        alias Value = Unqual!V;
    else
        alias Value = Unqual!P;
    static if (is(Value == enum))
        alias EnumOfType = Value;
    else
        alias EnumOfType = void;
}

/// The enum of a property that is mapped with `@Enumerated` or `@Column` (#24), else `void`.
private template MappedEnum(T, string m) {
    alias ti = typeof(__traits(getMember, T, m));
    static if (!hasOneOfMemberAnnotations!(T, m, Enumerated, Column))
        alias MappedEnum = void;
    else static if (is(ti == function))
        alias MappedEnum = EnumOfType!(ReturnType!ti);
    else
        alias MappedEnum = EnumOfType!ti;
}

private enum bool isEnumMember(T, string m) = !is(MappedEnum!(T, m) == void);

/// Whether an enum property is stored by name.
private bool isEnumByName(T, string m)() {
    bool byName = false;
    static if (is(typeof(__traits(getMember, T, m)) == function)) {
        foreach (overload; MemberFunctionsTuple!(T, m))
            static if (isGetterFunction!(overload, m))
                foreach (a; __traits(getAttributes, overload))
                    static if (is(typeof(a) == Enumerated))
                        byName = a.type == EnumType.STRING;
    } else {
        foreach (a; __traits(getAttributes, __traits(getMember, T, m)))
            static if (is(typeof(a) == Enumerated))
                byName = a.type == EnumType.STRING;
    }
    return byName;
}

/// Internal: used by the generated code. The value of an enum property's column.
auto enumToColumn(bool byName, P)(P property) {
    alias E = EnumOfType!P;
    static if (is(Unqual!P == E))
        const E value = property;
    else
        const E value = property.get;
    static if (byName) {
        immutable string name = enumMemberName(value);
        enforceHelper!HibernatedException(name !is null, "Can't save a value of the enum " ~ E.stringof
            ~ " that is none of its members by name");
        return name;
    } else {
        return cast(OriginalType!E) value;
    }
}

/// Internal: the name of an enum member, the first one if several have this value, or null if none has.
string enumMemberName(E)(const E value) if (is(E == enum)) {
    static foreach (name; __traits(allMembers, E))
        if (value == __traits(getMember, E, name))
            return name;
    return null;
}

private P enumProperty(P)(EnumOfType!P value) {
    static if (is(P == Nullable!V, V))
        return P(value);
    else
        return value;
}

/// Internal: used by the generated code. The value for an enum property of type `P` from its column.
P enumFromColumn(P, bool byName, V)(V value) {
    alias E = EnumOfType!P;
    static if (byName) {
        static foreach (name; __traits(allMembers, E))
            if (value == name)
                return enumProperty!P(__traits(getMember, E, name));
        throw new HibernatedException("The enum " ~ E.stringof ~ " has no member '" ~ value ~ "'");
    } else {
        return enumProperty!P(cast(E) value);
    }
}

/// Internal: the same for a value from a query or a `@Generator`, which may be the enum's own.
P enumFromVariant(P, bool byName)(Variant value) {
    alias E = EnumOfType!P;
    if (auto member = value.peek!E)
        return enumProperty!P(*member);
    static if (byName)
        return enumFromColumn!(P, true)(value.get!string);
    else
        return enumFromColumn!(P, false)(variantToInteger!(OriginalType!E)(value));
}

unittest {
    enum Level : ubyte { low = 1, high = 200, top = 200 }
    assert(enumToColumn!false(Level.high) == 200 && enumToColumn!true(Nullable!Level(Level.high)) == "high");
    static assert(is(typeof(enumToColumn!false(Level.high)) == ubyte));
    assertThrown!HibernatedException(enumToColumn!true(cast(Level) 5));
    assert(enumFromColumn!(Level, true)("top") == Level.high);
    assert(enumFromColumn!(Nullable!Level, false)(cast(ubyte) 1).get == Level.low);
    assertThrown!HibernatedException(enumFromColumn!(Level, true)("Low"));
    assert(enumFromVariant!(Level, false)(Variant(200L)) == Level.high);
    assert(enumFromVariant!(Level, true)(Variant(Level.low)) == Level.low);
    assertThrown!ConvOverflowException(enumFromVariant!(Level, false)(Variant(256)));
}

template isSupportedSimpleType(T, string m) {
    alias ti = typeof(__traits(getMember, T, m));

    static if (isEnumMember!(T, m)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == function)) {
        static if (is(ReturnType!(ti) == bool)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == byte)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == short)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == int)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == long)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == ubyte)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == ushort)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == uint)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == ulong)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == float)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == double)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == Nullable!byte)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == Nullable!short)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == Nullable!int)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == Nullable!long)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == Nullable!ubyte)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == Nullable!ushort)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == Nullable!uint)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == Nullable!ulong)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == Nullable!float)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == Nullable!double)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == string)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == hibernated.type.String)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == DateTime)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == Date)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == TimeOfDay)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == Nullable!DateTime)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == Nullable!Date)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == Nullable!TimeOfDay)) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == byte[])) {
            enum bool isSupportedSimpleType = true;
        } else static if (is(ReturnType!(ti) == ubyte[])) {
            enum bool isSupportedSimpleType = true;
        } else {
            enum bool isSupportedSimpleType = false;
        }
    } else static if (is(ti == bool)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == byte)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == short)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == int)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == long)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == ubyte)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == ushort)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == uint)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == ulong)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == float)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == double)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == Nullable!byte)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == Nullable!short)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == Nullable!int)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == Nullable!long)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == Nullable!ubyte)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == Nullable!ushort)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == Nullable!uint)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == Nullable!ulong)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == Nullable!float)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == Nullable!double)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == string)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == hibernated.type.String)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == DateTime)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == Date)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == TimeOfDay)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == Nullable!DateTime)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == Nullable!Date)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == Nullable!TimeOfDay)) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == byte[])) {
        enum bool isSupportedSimpleType = true;
    } else static if (is(ti == ubyte[])) {
        enum bool isSupportedSimpleType = true;
    } else {
        enum bool isSupportedSimpleType = false;
    }
}

/// The type of the column of an enum property.
private PropertyMemberType getEnumColumnType(T, string m)() {
    alias Base = OriginalType!(MappedEnum!(T, m));
    static if (isEnumByName!(T, m)) {
        return PropertyMemberType.STRING_TYPE;
    } else {
        static assert(isIntegral!Base, T.stringof ~ "." ~ m ~ ": the enum " ~ MappedEnum!(T, m).stringof
            ~ " has no integer base type and can only be stored by name, with @Enumerated(EnumType.STRING)");
        static if (is(Base == byte))
            return PropertyMemberType.BYTE_TYPE;
        else static if (is(Base == short))
            return PropertyMemberType.SHORT_TYPE;
        else static if (is(Base == int))
            return PropertyMemberType.INT_TYPE;
        else static if (is(Base == long))
            return PropertyMemberType.LONG_TYPE;
        else static if (is(Base == ubyte))
            return PropertyMemberType.UBYTE_TYPE;
        else static if (is(Base == ushort))
            return PropertyMemberType.USHORT_TYPE;
        else static if (is(Base == uint))
            return PropertyMemberType.UINT_TYPE;
        else
            return PropertyMemberType.ULONG_TYPE;
    }
}

/// Whether an enum property is a `Nullable`.
private bool isNullableEnum(T, string m)() {
    alias ti = typeof(__traits(getMember, T, m));
    static if (is(ti == function))
        return !is(Unqual!(ReturnType!ti) == MappedEnum!(T, m));
    else
        return !is(Unqual!ti == MappedEnum!(T, m));
}

PropertyMemberType getPropertyMemberType(T, string m)() {
    alias ti = typeof(__traits(getMember, T, m));

    static if (isEnumMember!(T, m)) {
        return getEnumColumnType!(T, m)();
    } else static if (is(ti == function)) {
		static if (is(ReturnType!(ti) == bool)) {
			return PropertyMemberType.BOOL_TYPE;
		} else static if (is(ReturnType!(ti) == byte)) {
            return PropertyMemberType.BYTE_TYPE;
        } else if (is(ReturnType!(ti) == short)) {
            return PropertyMemberType.SHORT_TYPE;
        } else if (is(ReturnType!(ti) == int)) {
            return PropertyMemberType.INT_TYPE;
        } else if (is(ReturnType!(ti) == long)) {
            return PropertyMemberType.LONG_TYPE;
        } else if (is(ReturnType!(ti) == ubyte)) {
            return PropertyMemberType.UBYTE_TYPE;
        } else if (is(ReturnType!(ti) == ushort)) {
            return PropertyMemberType.USHORT_TYPE;
        } else if (is(ReturnType!(ti) == uint)) {
            return PropertyMemberType.UINT_TYPE;
        } else if (is(ReturnType!(ti) == ulong)) {
            return PropertyMemberType.ULONG_TYPE;
        } else if (is(ReturnType!(ti) == float)) {
            return PropertyMemberType.FLOAT_TYPE;
        } else if (is(ReturnType!(ti) == double)) {
            return PropertyMemberType.DOUBLE_TYPE;
        } else if (is(ReturnType!(ti) == Nullable!byte)) {
            return PropertyMemberType.NULLABLE_BYTE_TYPE;
        } else if (is(ReturnType!(ti) == Nullable!short)) {
            return PropertyMemberType.NULLABLE_SHORT_TYPE;
        } else if (is(ReturnType!(ti) == Nullable!int)) {
            return PropertyMemberType.NULLABLE_INT_TYPE;
        } else if (is(ReturnType!(ti) == Nullable!long)) {
            return PropertyMemberType.NULLABLE_LONG_TYPE;
        } else if (is(ReturnType!(ti) == Nullable!ubyte)) {
            return PropertyMemberType.NULLABLE_UBYTE_TYPE;
        } else if (is(ReturnType!(ti) == Nullable!ushort)) {
            return PropertyMemberType.NULLABLE_USHORT_TYPE;
        } else if (is(ReturnType!(ti) == Nullable!uint)) {
            return PropertyMemberType.NULLABLE_UINT_TYPE;
        } else if (is(ReturnType!(ti) == Nullable!ulong)) {
            return PropertyMemberType.NULLABLE_ULONG_TYPE;
        } else if (is(ReturnType!(ti) == Nullable!float)) {
            return PropertyMemberType.NULLABLE_FLOAT_TYPE;
        } else if (is(ReturnType!(ti) == Nullable!double)) {
            return PropertyMemberType.NULLABLE_DOUBLE_TYPE;
        } else if (is(ReturnType!(ti) == string)) {
            return PropertyMemberType.STRING_TYPE;
        } else if (is(ReturnType!(ti) == hibernated.type.String)) {
            return PropertyMemberType.NULLABLE_STRING_TYPE;
        } else if (is(ReturnType!(ti) == DateTime)) {
            return PropertyMemberType.DATETIME_TYPE;
        } else if (is(ReturnType!(ti) == Date)) {
            return PropertyMemberType.DATE_TYPE;
        } else if (is(ReturnType!(ti) == TimeOfDay)) {
            return PropertyMemberType.TIME_TYPE;
        } else if (is(ReturnType!(ti) == Nullable!DateTime)) {
            return PropertyMemberType.NULLABLE_DATETIME_TYPE;
        } else if (is(ReturnType!(ti) == Nullable!Date)) {
            return PropertyMemberType.NULLABLE_DATE_TYPE;
        } else if (is(ReturnType!(ti) == Nullable!TimeOfDay)) {
            return PropertyMemberType.NULLABLE_TIME_TYPE;
        } else if (is(ReturnType!(ti) == byte[])) {
            return PropertyMemberType.BYTE_ARRAY_TYPE;
        } else if (is(ReturnType!(ti) == ubyte[])) {
            return PropertyMemberType.UBYTE_ARRAY_TYPE;
        } else {
            assert (false, "Member " ~ m ~ " of class " ~ T.stringof ~ " has unsupported type " ~ ti.stringof);
        }
	} else if (is(ti == bool)) {
		return PropertyMemberType.BOOL_TYPE;
    } else if (is(ti == byte)) {
        return PropertyMemberType.BYTE_TYPE;
    } else if (is(ti == short)) {
        return PropertyMemberType.SHORT_TYPE;
    } else if (is(ti == int)) {
        return PropertyMemberType.INT_TYPE;
    } else if (is(ti == long)) {
        return PropertyMemberType.LONG_TYPE;
    } else if (is(ti == ubyte)) {
        return PropertyMemberType.UBYTE_TYPE;
    } else if (is(ti == ushort)) {
        return PropertyMemberType.USHORT_TYPE;
    } else if (is(ti == uint)) {
        return PropertyMemberType.UINT_TYPE;
    } else if (is(ti == ulong)) {
        return PropertyMemberType.ULONG_TYPE;
    } else if (is(ti == float)) {
        return PropertyMemberType.FLOAT_TYPE;
    } else if (is(ti == double)) {
        return PropertyMemberType.DOUBLE_TYPE;
    } else if (is(ti == Nullable!byte)) {
        return PropertyMemberType.NULLABLE_BYTE_TYPE;
    } else if (is(ti == Nullable!short)) {
        return PropertyMemberType.NULLABLE_SHORT_TYPE;
    } else if (is(ti == Nullable!int)) {
        return PropertyMemberType.NULLABLE_INT_TYPE;
    } else if (is(ti == Nullable!long)) {
        return PropertyMemberType.NULLABLE_LONG_TYPE;
    } else if (is(ti == Nullable!ubyte)) {
        return PropertyMemberType.NULLABLE_UBYTE_TYPE;
    } else if (is(ti == Nullable!ushort)) {
        return PropertyMemberType.NULLABLE_USHORT_TYPE;
    } else if (is(ti == Nullable!uint)) {
        return PropertyMemberType.NULLABLE_UINT_TYPE;
    } else if (is(ti == Nullable!ulong)) {
        return PropertyMemberType.NULLABLE_ULONG_TYPE;
    } else if (is(ti == Nullable!float)) {
        return PropertyMemberType.NULLABLE_FLOAT_TYPE;
    } else if (is(ti == Nullable!double)) {
        return PropertyMemberType.NULLABLE_DOUBLE_TYPE;
    } else if (is(ti == string)) {
        return PropertyMemberType.STRING_TYPE;
    } else if (is(ti == hibernated.type.String)) {
        return PropertyMemberType.NULLABLE_STRING_TYPE;
    } else if (is(ti == DateTime)) {
        return PropertyMemberType.DATETIME_TYPE;
    } else if (is(ti == Date)) {
        return PropertyMemberType.DATE_TYPE;
    } else if (is(ti == TimeOfDay)) {
        return PropertyMemberType.TIME_TYPE;
    } else if (is(ti == Nullable!DateTime)) {
        return PropertyMemberType.NULLABLE_DATETIME_TYPE;
    } else if (is(ti == Nullable!Date)) {
        return PropertyMemberType.NULLABLE_DATE_TYPE;
    } else if (is(ti == Nullable!TimeOfDay)) {
        return PropertyMemberType.NULLABLE_TIME_TYPE;
    } else if (is(ti == byte[])) {
        return PropertyMemberType.BYTE_ARRAY_TYPE;
    } else if (is(ti == ubyte[])) {
        return PropertyMemberType.UBYTE_ARRAY_TYPE;
    } else {
        assert (false, "Member " ~ m ~ " of class " ~ T.stringof ~ " has unsupported type " ~ ti.stringof);
    }
    //static assert (false, "Member " ~ m ~ " of class " ~ T.stringof ~ " has unsupported type " ~ ti.stringof);
}


string getPropertyReadCode(T, string m)() {
    return substituteParam(PropertyMemberKind_ReadCode[getPropertyMemberKind!(T,m)()], m);
}

static immutable bool[] ColumnTypeCanHoldNulls =
    [
     false, //BOOL_TYPE     // bool
     false, //BYTE_TYPE,    // byte
     false, //SHORT_TYPE,   // short
     false, //INT_TYPE,     // int
     false, //LONG_TYPE,    // long
     false, //UBYTE_TYPE,   // ubyte
     false, //USHORT_TYPE,  // ushort
     false, //UINT_TYPE,    // uint
     false, //ULONG_TYPE,   // ulong
     true, //NULLABLE_BYTE_TYPE,  // Nullable!byte
     true, //NULLABLE_SHORT_TYPE, // Nullable!short
     true, //NULLABLE_INT_TYPE,   // Nullable!int
     true, //NULLABLE_LONG_TYPE,  // Nullable!long
     true, //NULLABLE_UBYTE_TYPE, // Nullable!ubyte
     true, //NULLABLE_USHORT_TYPE,// Nullable!ushort
     true, //NULLABLE_UINT_TYPE,  // Nullable!uint
     true, //NULLABLE_ULONG_TYPE, // Nullable!ulong
     false,//FLOAT_TYPE,   // float
     false,//DOUBLE_TYPE,   // double
     true, //NULLABLE_FLOAT_TYPE, // Nullable!float
     true, //NULLABLE_DOUBLE_TYPE,// Nullable!double
     false, //STRING_TYPE   // string  -- treat as @NotNull by default
     true, //NULLABLE_STRING_TYPE   // String
     false, //DATETIME_TYPE, // std.datetime.DateTime
     false, //DATE_TYPE, // std.datetime.Date
     false, //TIME_TYPE, // std.datetime.TimeOfDay
     true, //NULLABLE_DATETIME_TYPE, // Nullable!std.datetime.DateTime
     true, //NULLABLE_DATE_TYPE, // Nullable!std.datetime.Date
     true, //NULLABLE_TIME_TYPE, // Nullable!std.datetime.TimeOfDay
     true, //BYTE_ARRAY_TYPE, // byte[]
     true, //UBYTE_ARRAY_TYPE, // ubyte[]
     ];

bool isColumnTypeNullableByDefault(T, string m)() {
    static if (isEnumMember!(T, m))
        return isNullableEnum!(T, m);
    else
        return ColumnTypeCanHoldNulls[getPropertyMemberType!(T,m)];
}

/// Code snippets that determines if an @Id property has been set or not, indexed by PropertyMemberType.
/// Leaving the @Id property unset is a common practice when it is @Generated.
static immutable string[] ColumnTypeIsSetCode =
    [
     "(%s != 0)", //BOOL_TYPE     // bool
     "(%s != 0)", //BYTE_TYPE,    // byte
     "(%s != 0)", //SHORT_TYPE,   // short
     "(%s != 0)", //INT_TYPE,     // int
     "(%s != 0)", //LONG_TYPE,    // long
     "(%s != 0)", //UBYTE_TYPE,   // ubyte
     "(%s != 0)", //USHORT_TYPE,  // ushort
     "(%s != 0)", //UINT_TYPE,    // uint
     "(%s != 0)", //ULONG_TYPE,   // ulong
     "(!%s.isNull)", //NULLABLE_BYTE_TYPE,  // Nullable!byte
     "(!%s.isNull)", //NULLABLE_SHORT_TYPE, // Nullable!short
     "(!%s.isNull)", //NULLABLE_INT_TYPE,   // Nullable!int
     "(!%s.isNull)", //NULLABLE_LONG_TYPE,  // Nullable!long
     "(!%s.isNull)", //NULLABLE_UBYTE_TYPE, // Nullable!ubyte
     "(!%s.isNull)", //NULLABLE_USHORT_TYPE,// Nullable!ushort
     "(!%s.isNull)", //NULLABLE_UINT_TYPE,  // Nullable!uint
     "(!%s.isNull)", //NULLABLE_ULONG_TYPE, // Nullable!ulong
     "(%s != 0)",//FLOAT_TYPE,   // float
     "(%s != 0)",//DOUBLE_TYPE,   // double
     "(!%s.isNull)", //NULLABLE_FLOAT_TYPE, // Nullable!float
     "(!%s.isNull)", //NULLABLE_DOUBLE_TYPE,// Nullable!double
     "(%s !is null)", //STRING_TYPE   // string
     "(%s !is null)", //NULLABLE_STRING_TYPE   // String
     "(%s != DateTime())", //DATETIME_TYPE, // std.datetime.DateTime
     "(%s != Date())", //DATE_TYPE, // std.datetime.Date
     "(%s != TimeOfDay())", //TIME_TYPE, // std.datetime.TimeOfDay
     "(!%s.isNull)", //NULLABLE_DATETIME_TYPE, // Nullable!std.datetime.DateTime
     "(!%s.isNull)", //NULLABLE_DATE_TYPE, // Nullable!std.datetime.Date
     "(!%s.isNull)", //NULLABLE_TIME_TYPE, // Nullable!std.datetime.TimeOfDay
     "(%s !is null)", //BYTE_ARRAY_TYPE, // byte[]
     "(%s !is null)", //UBYTE_ARRAY_TYPE, // ubyte[]
     ];

string getColumnTypeIsSetCode(T, string m)() {
  static if (isEnumMember!(T, m)) {
    static if (isNullableEnum!(T, m))
        return "(!" ~ getPropertyReadCode!(T,m)() ~ ".isNull)";
    else static if (hasMemberAnnotation!(T, m, Generator)) // the default keeps no @Generator from running, like 0
        return format("(%1$s != typeof(%1$s).init)", getPropertyReadCode!(T,m)());
    else
        return "(true)";
  } else {
    enum memberType = getPropertyMemberType!(T,m)();
    // NaN, the default of a new object's float or double, isn't a value that keeps a @Generator from running (#170).
    // Only with a @Generator: update leaves out unset @Generated columns, and there NaN is a value.
    static if (hasMemberAnnotation!(T, m, Generator)
            && (memberType == PropertyMemberType.FLOAT_TYPE || memberType == PropertyMemberType.DOUBLE_TYPE))
        return format("(%1$s < 0 || %1$s > 0)", getPropertyReadCode!(T,m)());
    else
        return substituteParam(ColumnTypeIsSetCode[memberType], getPropertyReadCode!(T,m)());
  }
}

static immutable string[] ColumnTypeIsNullCode =
    [
     "(false)", //BOOL_TYPE     // bool
     "(false)", //BYTE_TYPE,    // byte
     "(false)", //SHORT_TYPE,   // short
     "(false)", //INT_TYPE,     // int
     "(false)", //LONG_TYPE,    // long
     "(false)", //UBYTE_TYPE,   // ubyte
     "(false)", //USHORT_TYPE,  // ushort
     "(false)", //UINT_TYPE,    // uint
     "(false)", //ULONG_TYPE,   // ulong
     "(%s.isNull)", //NULLABLE_BYTE_TYPE,  // Nullable!byte
     "(%s.isNull)", //NULLABLE_SHORT_TYPE, // Nullable!short
     "(%s.isNull)", //NULLABLE_INT_TYPE,   // Nullable!int
     "(%s.isNull)", //NULLABLE_LONG_TYPE,  // Nullable!long
     "(%s.isNull)", //NULLABLE_UBYTE_TYPE, // Nullable!ubyte
     "(%s.isNull)", //NULLABLE_USHORT_TYPE,// Nullable!ushort
     "(%s.isNull)", //NULLABLE_UINT_TYPE,  // Nullable!uint
     "(%s.isNull)", //NULLABLE_ULONG_TYPE, // Nullable!ulong
     "(false)",//FLOAT_TYPE,   // float
     "(false)",//DOUBLE_TYPE,   // double
     "(%s.isNull)", //NULLABLE_FLOAT_TYPE, // Nullable!float
     "(%s.isNull)", //NULLABLE_DOUBLE_TYPE,// Nullable!double
     "(%s is null)", //STRING_TYPE   // string
     "(%s is null)", //NULLABLE_STRING_TYPE   // String
     "(false)", //DATETIME_TYPE, // std.datetime.DateTime
     "(false)", //DATE_TYPE, // std.datetime.Date
     "(false)", //TIME_TYPE, // std.datetime.TimeOfDay
     "(%s.isNull)", //NULLABLE_DATETIME_TYPE, // Nullable!std.datetime.DateTime
     "(%s.isNull)", //NULLABLE_DATE_TYPE, // Nullable!std.datetime.Date
     "(%s.isNull)", //NULLABLE_TIME_TYPE, // Nullable!std.datetime.TimeOfDay
     "(%s is null)", //BYTE_ARRAY_TYPE, // byte[]
     "(%s is null)", //UBYTE_ARRAY_TYPE, // ubyte[]
     ];

string getColumnTypeIsNullCode(T, string m)() {
    static if (isEnumMember!(T, m))
        return isNullableEnum!(T, m) ? "(" ~ getPropertyReadCode!(T,m)() ~ ".isNull)" : "(false)";
    else
        return substituteParam(ColumnTypeIsNullCode[getPropertyMemberType!(T,m)()], getPropertyReadCode!(T,m)());
}

static immutable string[] ColumnTypeSetNullCode =
    [
     "bool nv;", // BOOL_TYPE   // bool
     "byte nv = 0;", //BYTE_TYPE,    // byte
     "short nv = 0;", //SHORT_TYPE,   // short
     "int nv = 0;", //INT_TYPE,     // int
     "long nv = 0;", //LONG_TYPE,    // long
     "ubyte nv = 0;", //UBYTE_TYPE,   // ubyte
     "ushort nv = 0;", //USHORT_TYPE,  // ushort
     "uint nv = 0;", //UINT_TYPE,    // uint
     "ulong nv = 0;", //ULONG_TYPE,   // ulong
     "Nullable!byte nv;", //NULLABLE_BYTE_TYPE,  // Nullable!byte
     "Nullable!short nv;", //NULLABLE_SHORT_TYPE, // Nullable!short
     "Nullable!int nv;", //NULLABLE_INT_TYPE,   // Nullable!int
     "Nullable!long nv;", //NULLABLE_LONG_TYPE,  // Nullable!long
     "Nullable!ubyte nv;", //NULLABLE_UBYTE_TYPE, // Nullable!ubyte
     "Nullable!ushort nv;", //NULLABLE_USHORT_TYPE,// Nullable!ushort
     "Nullable!uint nv;", //NULLABLE_UINT_TYPE,  // Nullable!uint
     "Nullable!ulong nv;", //NULLABLE_ULONG_TYPE, // Nullable!ulong
     "float nv = 0;",//FLOAT_TYPE,   // float
     "double nv = 0;",//DOUBLE_TYPE,   // double
     "Nullable!float nv;", //NULLABLE_FLOAT_TYPE, // Nullable!float
     "Nullable!double nv;", //NULLABLE_DOUBLE_TYPE,// Nullable!double
     "string nv;", //STRING_TYPE   // string
     "string nv;", //NULLABLE_STRING_TYPE   // String
     "DateTime nv;", //DATETIME_TYPE, // std.datetime.DateTime
     "Date nv;", //DATE_TYPE, // std.datetime.Date
     "TimeOfDay nv;", //TIME_TYPE, // std.datetime.TimeOfDay
     "Nullable!DateTime nv;", //NULLABLE_DATETIME_TYPE, // Nullable!std.datetime.DateTime
     "Nullable!Date nv;", //NULLABLE_DATE_TYPE, // Nullable!std.datetime.Date
     "Nullable!TimeOfDay nv;", //NULLABLE_TIME_TYPE, // Nullable!std.datetime.TimeOfDay
     "byte[] nv = null;", //BYTE_ARRAY_TYPE, // byte[]
     "ubyte[] nv = null;", //UBYTE_ARRAY_TYPE, // ubyte[]
     ];

/*
 * Due to to change in dmd [issue #72] "Implicit conversion with alias Nullable.get this will be removed after 2.096", nullable types (except string) have to make call to .get
*/
static immutable string[] ColumnTypePropertyToVariant =
    [
     "Variant(%s)", //BOOL_TYPE     // bool
     "Variant(%s)", //BYTE_TYPE,    // byte
     "Variant(%s)", //SHORT_TYPE,   // short
     "Variant(%s)", //INT_TYPE,     // int
     "Variant(%s)", //LONG_TYPE,    // long
     "Variant(%s)", //UBYTE_TYPE,   // ubyte
     "Variant(%s)", //USHORT_TYPE,  // ushort
     "Variant(%s)", //UINT_TYPE,    // uint
     "Variant(%s)", //ULONG_TYPE,   // ulong
     "(%s.isNull ? Variant(null) : Variant(%s.get))", //NULLABLE_BYTE_TYPE,  // Nullable!byte
     "(%s.isNull ? Variant(null) : Variant(%s.get))", //NULLABLE_SHORT_TYPE, // Nullable!short
     "(%s.isNull ? Variant(null) : Variant(%s.get))", //NULLABLE_INT_TYPE,   // Nullable!int
     "(%s.isNull ? Variant(null) : Variant(%s.get))", //NULLABLE_LONG_TYPE,  // Nullable!long
     "(%s.isNull ? Variant(null) : Variant(%s.get))", //NULLABLE_UBYTE_TYPE, // Nullable!ubyte
     "(%s.isNull ? Variant(null) : Variant(%s.get))", //NULLABLE_USHORT_TYPE,// Nullable!ushort
     "(%s.isNull ? Variant(null) : Variant(%s.get))", //NULLABLE_UINT_TYPE,  // Nullable!uint
     "(%s.isNull ? Variant(null) : Variant(%s.get))", //NULLABLE_ULONG_TYPE, // Nullable!ulong
     "Variant(%s)",//FLOAT_TYPE,   // float
     "Variant(%s)",//DOUBLE_TYPE,   // double
     "(%s.isNull ? Variant(null) : Variant(%s.get))", //NULLABLE_FLOAT_TYPE, // Nullable!float
     "(%s.isNull ? Variant(null) : Variant(%s.get))", //NULLABLE_DOUBLE_TYPE,// Nullable!double
     "Variant(%s)", //STRING_TYPE   // string
     "Variant(%s)", //NULLABLE_STRING_TYPE   // String
     "Variant(%s)", //DATETIME_TYPE, // std.datetime.DateTime
     "Variant(%s)", //DATE_TYPE, // std.datetime.Date
     "Variant(%s)", //TIME_TYPE, // std.datetime.TimeOfDay
     "(%s.isNull ? Variant(null) : Variant(%s.get))", //NULLABLE_DATETIME_TYPE, // Nullable!std.datetime.DateTime
     "(%s.isNull ? Variant(null) : Variant(%s.get))", //NULLABLE_DATE_TYPE, // Nullable!std.datetime.Date
     "(%s.isNull ? Variant(null) : Variant(%s.get))", //NULLABLE_TIME_TYPE, // Nullable!std.datetime.TimeOfDay
     "Variant(%s)", //BYTE_ARRAY_TYPE, // byte[]
     "Variant(%s)", //UBYTE_ARRAY_TYPE, // ubyte[]
     ];

private string getColumnTypeSetNullCode(T, string m)() {
    static if (isEnumMember!(T, m))
        return "typeof(" ~ getPropertyReadCode!(T,m)() ~ ") nv; "; // the first member, or an empty Nullable
    else
        return ColumnTypeSetNullCode[getPropertyMemberType!(T,m)()];
}

/// The template arguments of enumFromColumn and enumFromVariant for an enum property.
private string getEnumArguments(T, string m)() {
    return "!(typeof(" ~ getPropertyReadCode!(T,m)() ~ "), " ~ quoteBool(isEnumByName!(T, m)) ~ ")";
}

/// The value of an enum property's column.
private string getEnumToColumnCode(T, string m)() {
    return "hibernated.metadata.enumToColumn!(" ~ quoteBool(isEnumByName!(T, m)) ~ ")(" ~ getPropertyReadCode!(T,m)() ~ ")";
}

string getPropertyWriteCode(T, string m)() {
    immutable PropertyMemberKind kind = getPropertyMemberKind!(T, m)();
    immutable string nullValueCode = getColumnTypeSetNullCode!(T, m)();
    immutable string datasetReader = "(!r.isNull(index) ? " ~ getColumnTypeDatasetReadCode!(T, m)() ~ " : nv)";

    final switch (kind) {
        case PropertyMemberKind.FIELD_MEMBER:
            return nullValueCode ~ "entity." ~ m ~ " = " ~ datasetReader ~ ";";
        case PropertyMemberKind.LAZY_MEMBER:
            return nullValueCode ~ "entity." ~ m ~ " = " ~ datasetReader ~ ";";
        case PropertyMemberKind.GETTER_MEMBER:
            return nullValueCode ~ "entity." ~ getterNameToSetterName(m) ~ "(" ~ datasetReader ~ ");";
        case PropertyMemberKind.PROPERTY_MEMBER:
            return nullValueCode ~ "entity." ~ m ~ " = " ~ datasetReader ~ ";";
        case PropertyMemberKind.UNSUPPORTED_MEMBER:
            assert(false, "Unsupported member kind " ~ T.stringof ~ "." ~ m ~ " " ~ typeof(__traits(getMember, T, m)).stringof);
    }
}

string getPropertyCopyCode(T, string m)() {
    immutable PropertyMemberKind kind = getPropertyMemberKind!(T, m)();

    final switch (kind) {
        case PropertyMemberKind.FIELD_MEMBER:
            return "toentity." ~ m ~ " = fromentity." ~ m ~ ";";
        case PropertyMemberKind.LAZY_MEMBER:
            return "toentity." ~ m ~ " = fromentity." ~ m ~ "();";
        case PropertyMemberKind.GETTER_MEMBER:
            return "toentity." ~ getterNameToSetterName(m) ~ "(fromentity." ~ m ~ "());";
        case PropertyMemberKind.PROPERTY_MEMBER:
            return "toentity." ~ m ~ " = fromentity." ~ m ~ ";";
        case PropertyMemberKind.UNSUPPORTED_MEMBER:
            assert(false, "Unsupported member kind " ~ T.stringof ~ "." ~ m);
    }
}

string getPropertyVariantWriteCode(T, string m)() {
    immutable string nullValueCode = getColumnTypeSetNullCode!(T, m)();
    static if (isEnumMember!(T, m))
        immutable string variantReadCode = "(hibernated.metadata.isNullVariant(value) ? nv : hibernated.metadata.enumFromVariant"
            ~ getEnumArguments!(T, m)() ~ "(value))";
    else
        immutable string variantReadCode = ColumnTypeVariantReadCode[getPropertyMemberType!(T,m)()];

    static if (getPropertyMemberKind!(T, m)() == PropertyMemberKind.GETTER_MEMBER) {
        return nullValueCode ~ "entity." ~ getterNameToSetterName(m) ~ "(" ~ variantReadCode ~ ");";
    } else {
        return nullValueCode ~ "entity." ~ m ~ " = " ~ variantReadCode ~ ";";
    }
}

string getPropertyVariantReadCode(T, string m)() {
  static if (isEnumMember!(T, m)) {
    return "(" ~ getColumnTypeIsNullCode!(T, m)() ~ " ? Variant(null) : Variant(" ~ getEnumToColumnCode!(T, m)() ~ "))";
  } else {
    immutable memberType = getPropertyMemberType!(T,m)();
    immutable string propertyReadCode = getPropertyReadCode!(T,m)();
    return substituteParamTwice(ColumnTypePropertyToVariant[memberType], propertyReadCode);
  }
}


static immutable string[] ColumnTypeConstructorCode =
    [
     "new BooleanType()", // BOOL_TYPE, bool
     "new NumberType(2, false, SqlType.TINYINT)", //BYTE_TYPE,    // byte
     "new NumberType(4, false, SqlType.SMALLINT)", //SHORT_TYPE,   // short
     "new NumberType(9, false, SqlType.INTEGER)", //INT_TYPE,     // int
     "new NumberType(20, false, SqlType.BIGINT)", //LONG_TYPE,    // long
     "new NumberType(2, true, SqlType.TINYINT)", //UBYTE_TYPE,   // ubyte
     "new NumberType(4, true, SqlType.SMALLINT)", //USHORT_TYPE,  // ushort
     "new NumberType(9, true, SqlType.INTEGER)", //UINT_TYPE,    // uint
     "new NumberType(20, true, SqlType.BIGINT)", //ULONG_TYPE,   // ulong
     "new NumberType(2, false, SqlType.TINYINT)", //NULLABLE_BYTE_TYPE,  // Nullable!byte
     "new NumberType(4, false, SqlType.SMALLINT)", //NULLABLE_SHORT_TYPE, // Nullable!short
     "new NumberType(9, false, SqlType.INTEGER)", //NULLABLE_INT_TYPE,   // Nullable!int
     "new NumberType(20, false, SqlType.BIGINT)", //NULLABLE_LONG_TYPE,  // Nullable!long
     "new NumberType(2, true, SqlType.TINYINT)", //NULLABLE_UBYTE_TYPE, // Nullable!ubyte
     "new NumberType(4, true, SqlType.SMALLINT)", //NULLABLE_USHORT_TYPE,// Nullable!ushort
     "new NumberType(9, true, SqlType.INTEGER)", //NULLABLE_UINT_TYPE,  // Nullable!uint
     "new NumberType(20, true, SqlType.BIGINT)", //NULLABLE_ULONG_TYPE, // Nullable!ulong
     "new NumberType(7, false, SqlType.FLOAT)",//FLOAT_TYPE,   // float
     "new NumberType(14, false, SqlType.DOUBLE)",//DOUBLE_TYPE,   // double
     "new NumberType(7, false, SqlType.FLOAT)", //NULLABLE_FLOAT_TYPE, // Nullable!float
     "new NumberType(14, false, SqlType.DOUBLE)", //NULLABLE_DOUBLE_TYPE,// Nullable!double
     "new StringType()", //STRING_TYPE   // string
     "new StringType()", //NULLABLE_STRING_TYPE   // String
     "new DateTimeType()", //DATETIME_TYPE, // std.datetime.DateTime
     "new DateType()", //DATE_TYPE, // std.datetime.Date
     "new TimeType()", //TIME_TYPE, // std.datetime.TimeOfDay
     "new DateTimeType()", //NULLABLE_DATETIME_TYPE, // Nullable!std.datetime.DateTime
     "new DateType()", //NULLABLE_DATE_TYPE, // Nullable!std.datetime.Date
     "new TimeType()", //NULLABLE_TIME_TYPE, // Nullable!std.datetime.TimeOfDay
     "new ByteArrayBlobType()", //BYTE_ARRAY_TYPE, // byte[]
     "new UbyteArrayBlobType()", //UBYTE_ARRAY_TYPE, // ubyte[]
     ];

string getColumnTypeName(T, string m, int length)() {
    immutable PropertyMemberType mt = getPropertyMemberType!(T,m);
    static if (isEnumMember!(T, m)) {
        // T.init instead of an object: this code isn't in a function that has one
        immutable string enumType = "typeid(hibernated.metadata.EnumOfType!(typeof("
            ~ getPropertyReadCode!(T,m)().replace("entity.", fullyQualifiedName!T ~ ".init.") ~ "))), ";
        static if (isEnumByName!(T, m))
            return "new EnumNameType(" ~ enumType ~ to!string(length) ~ ")";
        else
            return ColumnTypeConstructorCode[mt].replace("new NumberType(", "new EnumValueType(" ~ enumType);
    } else static if (mt == PropertyMemberType.STRING_TYPE || mt == PropertyMemberType.NULLABLE_STRING_TYPE) {
        return "new StringType(" ~ to!string(length) ~ ")";
    } else {
        return ColumnTypeConstructorCode[mt];
    }
}

static immutable string[] ColumnTypeDatasetReaderCode =
    [
     "r.getBoolean(index)", //BOOL_TYPE,    // bool
     "r.getByte(index)", //BYTE_TYPE,    // byte
     "r.getShort(index)", //SHORT_TYPE,   // short
     "r.getInt(index)", //INT_TYPE,     // int
     "r.getLong(index)", //LONG_TYPE,    // long
     "r.getUbyte(index)", //UBYTE_TYPE,   // ubyte
     "r.getUshort(index)", //USHORT_TYPE,  // ushort
     "r.getUint(index)", //UINT_TYPE,    // uint
     "r.getUlong(index)", //ULONG_TYPE,   // ulong
     "Nullable!byte(r.getByte(index))", //NULLABLE_BYTE_TYPE,  // Nullable!byte
     "Nullable!short(r.getShort(index))", //NULLABLE_SHORT_TYPE, // Nullable!short
     "Nullable!int(r.getInt(index))", //NULLABLE_INT_TYPE,   // Nullable!int
     "Nullable!long(r.getLong(index))", //NULLABLE_LONG_TYPE,  // Nullable!long
     "Nullable!ubyte(r.getUbyte(index))", //NULLABLE_UBYTE_TYPE, // Nullable!ubyte
     "Nullable!ushort(r.getUshort(index))", //NULLABLE_USHORT_TYPE,// Nullable!ushort
     "Nullable!uint(r.getUint(index))", //NULLABLE_UINT_TYPE,  // Nullable!uint
     "Nullable!ulong(r.getUlong(index))", //NULLABLE_ULONG_TYPE, // Nullable!ulong
     "r.getFloat(index)",//FLOAT_TYPE,   // float
     "r.getDouble(index)",//DOUBLE_TYPE,   // double
     "Nullable!float(r.getFloat(index))", //NULLABLE_FLOAT_TYPE, // Nullable!float
     "Nullable!double(r.getDouble(index))", //NULLABLE_DOUBLE_TYPE,// Nullable!double
     "r.getString(index)", //STRING_TYPE   // string
     "r.getString(index)", //NULLABLE_STRING_TYPE   // String
     "r.getDateTime(index)", //DATETIME_TYPE, // std.datetime.DateTime
     "r.getDate(index)", //DATE_TYPE, // std.datetime.Date
     "r.getTime(index)", //TIME_TYPE, // std.datetime.TimeOfDay
     "Nullable!DateTime(r.getDateTime(index))", //NULLABLE_DATETIME_TYPE, // Nullable!std.datetime.DateTime
     "Nullable!Date(r.getDate(index))", //NULLABLE_DATE_TYPE, // Nullable!std.datetime.Date
     "Nullable!TimeOfDay(r.getTime(index))", //NULLABLE_TIME_TYPE, // Nullable!std.datetime.TimeOfDay
     "cast(byte[]) r.getUbytes(index)", //BYTE_ARRAY_TYPE, // byte[] (ddbc's MySQL driver has no getBytes for a BLOB)
     "r.getUbytes(index)", //UBYTE_ARRAY_TYPE, // ubyte[]
     ];

string getColumnTypeDatasetReadCode(T, string m)() {
    immutable string code = ColumnTypeDatasetReaderCode[getPropertyMemberType!(T,m)()];
    static if (isEnumMember!(T, m))
        return "hibernated.metadata.enumFromColumn" ~ getEnumArguments!(T, m)() ~ "(" ~ code ~ ")";
    else
        return code;
}

/// Internal: used by the generated property setters. The value of `value` as a `T`, or `nv` if `value` is null
/// (`nv` is evaluated either way). For `TimeOfDay` properties it replaces `(value == null ? nv : value.get!T)`,
/// which crashes DMD in builds without `-O` (seen in CI from 2.097.2 to 2.107.1; a 3-byte struct from
/// `Variant.get` in a conditional expression, #104). The generated code calls it fully qualified, since it's mixed
/// in after imports of the entities' modules.
T variantValueOr(T)(Variant value, T nv) {
    if (isNullVariant(value))
        return nv;
    return value.get!T;
}

unittest {
    assert(variantValueOr(Variant(TimeOfDay(1, 2, 3)), TimeOfDay(4, 5, 6)) == TimeOfDay(1, 2, 3));
    assert(variantValueOr(Variant(null), TimeOfDay(4, 5, 6)) == TimeOfDay(4, 5, 6));
}

/// Internal: used by the generated setters of `Nullable!T` properties. An empty `Nullable!T` if `value` is null,
/// else `converted` (evaluated only then) in a `Nullable!T` (#117: the null case used to call `get` on an empty
/// Nullable). It uses `if`/`return`: a `?:` with `Variant.get` in a branch and a `Nullable!Date` or
/// `Nullable!DateTime` result crashes DMD 2.097 to 2.107 in builds without `-O`, as `TimeOfDay` does (see
/// variantValueOr).
Nullable!T nullableFromVariant(T)(Variant value, lazy T converted) {
    if (isNullVariant(value))
        return Nullable!T.init;
    return Nullable!T(converted);
}

unittest {
    assert(nullableFromVariant(Variant(null), Date(2019, 9, 15)).isNull);
    assert(nullableFromVariant(Variant(5), 5).get == 5);
    assert(nullableFromVariant(Variant(), Date(2019, 9, 15)).isNull);
}

/// Internal: used by the generated property setters. True if `value` stands for NULL: `Variant(null)`, or an empty
/// `Variant` (no value), the form some ddbc drivers return for NULL (#118). Not `value == null`, which is also true
/// for an empty string or array.
bool isNullVariant(Variant value) {
    return !value.hasValue || value.type == typeid(typeof(null));
}

unittest {
    assert(isNullVariant(Variant()));
    assert(isNullVariant(Variant(null)));
    assert(!isNullVariant(Variant(0)));
    assert(!isNullVariant(Variant("")));
    assert(!isNullVariant(Variant(cast(ubyte[]) [])));
}

/// Internal: used by the generated setters of integer properties. The integer, `bool` or character stored in `value`,
/// converted to `T` with a range check: throws `ConvOverflowException` when it doesn't fit (#119: `Variant.convertsTo!long` is true
/// for a stored `ulong` and the reverse, so converting through those reinterpreted the bits). A value of any other
/// type goes through `Variant.get!T`.
T variantToInteger(T)(Variant value) {
    import std.meta : AliasSeq;
    // Compare with the unqualified type: comparing with a const or immutable TypeInfo allocates its name.
    TypeInfo stored = value.type;
    auto qualified = cast(TypeInfo_Const) stored; // const or immutable (a shared value fails in get!(const S))
    if (qualified !is null)
        stored = qualified.base;
    static foreach (S; AliasSeq!(bool, byte, ubyte, short, ushort, int, uint, long, ulong)) {
        if (stored == typeid(S))
            return to!T(qualified is null ? value.get!S : value.get!(const S)); // get!S refuses a stored const(S)
    }
    // characters by their code: to! converts a character to an integer of its size without a range check
    static foreach (C; AliasSeq!(char, wchar, dchar)) {
        if (stored == typeid(C)) {
            const C c = qualified is null ? value.get!C : value.get!(const C);
            static if (is(C == char))
                return to!T(cast(ubyte) c);
            else static if (is(C == wchar))
                return to!T(cast(ushort) c);
            else
                return to!T(cast(uint) c);
        }
    }
    return value.get!T;
}

unittest {
    assert(variantToInteger!long(Variant(-5)) == -5);
    assert(variantToInteger!ulong(Variant(5L)) == 5);
    assert(variantToInteger!ubyte(Variant(cast(ubyte) 200)) == 200);
    assert(variantToInteger!int(Variant(true)) == 1);
    assert(variantToInteger!int(Variant('a')) == 97);
    assertThrown!ConvOverflowException(variantToInteger!byte(Variant(cast(wchar) 300)));
    assertThrown!ConvOverflowException(variantToInteger!byte(Variant(cast(char) 200)));
    assertThrown!ConvOverflowException(variantToInteger!int(Variant(cast(dchar) 0xFFFF_FFFF)));
    assert(variantToInteger!ubyte(Variant(cast(char) 200)) == 200);
    assert(variantToInteger!int(Variant(cast(const dchar) 'z')) == 122);
    assert(variantToInteger!long(Variant(cast(const ulong) 7)) == 7);
    assert(variantToInteger!int(Variant(cast(immutable short) -7)) == -7);
    assert(variantToInteger!long(Variant(long.max)) == long.max);
    assert(variantToInteger!ulong(Variant(ulong.max)) == ulong.max);
    assertThrown!ConvOverflowException(variantToInteger!long(Variant(ulong.max)));
    assertThrown!ConvOverflowException(variantToInteger!ulong(Variant(-1L)));
    assertThrown!ConvOverflowException(variantToInteger!ulong(Variant(-1)));
    assertThrown!ConvOverflowException(variantToInteger!byte(Variant(128)));
    assertThrown!ConvOverflowException(variantToInteger!uint(Variant(-1)));
    assertThrown!VariantException(variantToInteger!int(Variant(1.5)));
}

/// Internal: used by the generated setters of `bool` properties. A stored `bool`, or an integer that is 0 or 1 (also
/// `const` or `immutable`): several ddbc drivers return booleans as integers (SQLite has no boolean type, ClickHouse's
/// `Bool` is a `UInt8`), and `Variant.get!bool` refuses them (#124). Other integers throw `ConvOverflowException`.
/// Characters and values of any other type go to `Variant.get!bool`, which throws `VariantException` for them.
bool variantToBool(Variant value) {
    import std.meta : AliasSeq;
    TypeInfo stored = value.type;
    if (auto qualified = cast(TypeInfo_Const) stored)
        stored = qualified.base;
    static foreach (S; AliasSeq!(bool, byte, ubyte, short, ushort, int, uint, long, ulong)) {
        if (stored == typeid(S)) {
            ubyte b;
            try
                b = variantToInteger!ubyte(value);
            catch (ConvOverflowException)
                b = 2; // the same message for every value out of range
            if (b > 1)
                throw new ConvOverflowException("Conversion to bool: " ~ value.toString() ~ " is neither 0 nor 1");
            return b != 0;
        }
    }
    return value.get!bool;
}

unittest {
    assert(variantToBool(Variant(true)) == true);
    assert(variantToBool(Variant(false)) == false);
    assert(variantToBool(Variant(cast(const bool) true)) == true);
    assert(variantToBool(Variant(0L)) == false);
    assert(variantToBool(Variant(1)) == true);
    assert(variantToBool(Variant(cast(ubyte) 1)) == true);
    assert(variantToBool(Variant(cast(immutable ulong) 1)) == true);
    assertThrown!ConvOverflowException(variantToBool(Variant(2)));
    assertThrown!ConvOverflowException(variantToBool(Variant(-1L)));
    assertThrown!ConvOverflowException(variantToBool(Variant(256)));
    assertThrown!ConvOverflowException(variantToBool(Variant(ulong.max)));
    assert(collectExceptionMsg(variantToBool(Variant(256))) == "Conversion to bool: 256 is neither 0 nor 1");
    assert(collectExceptionMsg(variantToBool(Variant(-1L))) == "Conversion to bool: -1 is neither 0 nor 1");
    assertThrown!VariantException(variantToBool(Variant("true")));
    assertThrown!VariantException(variantToBool(Variant(1.0)));
    assertThrown!VariantException(variantToBool(Variant('1')));
    assertThrown!VariantException(variantToBool(Variant(cast(char) 1)));
    assertThrown!VariantException(variantToBool(Variant(cast(const dchar) 0)));
}

/// Internal: used by the generated code. An integer that doesn't fit in `T` throws `ConvOverflowException`: some drivers'
/// `getInt` and the like cut it off (SQLite).
T readInteger(T)(DataSetReader r, int index) {
    return to!T(r.getLong(index));
}

/// The code that reads a column for `propertyValueToVariant`.
private string getColumnTypeValueReadCode(T, string m)() {
    string code = getColumnTypeDatasetReadCode!(T, m)();
    static foreach (type; ["Byte", "Ubyte", "Short", "Ushort", "Int", "Uint"])
        code = code.replace("r.get" ~ type ~ "(index)", "hibernated.metadata.readInteger!" ~ type.toLower ~ "(r, index)");
    return code;
}

/// Internal: used by the generated code. The value read for a property of type `P`, from a column that isn't NULL.
Variant propertyValueToVariant(P)(P value) {
    static if (is(P == Nullable!V, V))
        return Variant(value.get);
    else static if (!is(P == enum) && is(P : const(E)[], E)) {
        // drivers may return an empty value as null, which reads as no value
        if (value is null) {
            static if (is(P == string))
                return Variant("");
            else
                return Variant((new E[1])[0 .. 0]);
        }
        return Variant(value);
    } else
        return Variant(value);
}

unittest {
    assert(propertyValueToVariant(Nullable!int(5)).get!int == 5);
    assert(propertyValueToVariant(cast(ushort) 7).type == typeid(ushort));
    const text = propertyValueToVariant(cast(string) null);
    assert(text.get!(const string) !is null && text.get!(const string) == "");
    const bytes = propertyValueToVariant(cast(byte[]) null);
    assert(bytes.get!(const(byte[])) !is null && bytes.get!(const(byte[])).length == 0);
}

/// Internal: used by the generated setters of `byte[]` and `ubyte[]` properties. The array in `value`, which may also
/// hold the other signedness (a driver's `getBytes`/`getUbytes`), viewed as `T[]`.
T[] variantToBytes(T)(Variant value) if (is(T == byte) || is(T == ubyte)) {
    static if (is(T == byte))
        alias Other = ubyte;
    else
        alias Other = byte;
    if (auto other = value.peek!(Other[]))
        return cast(T[]) *other;
    return value.get!(T[]);
}

unittest {
    assert(variantToBytes!byte(Variant(cast(ubyte[]) [1, 255])) == [1, -1]);
    assert(variantToBytes!ubyte(Variant(cast(byte[]) [1, -1])) == [1, 255]);
    assert(variantToBytes!ubyte(Variant(cast(ubyte[]) [])).length == 0);
    assertThrown!VariantException(variantToBytes!byte(Variant("x")));
}

/*
 * Due to to change in dmd [issue #72] "Implicit conversion with alias Nullable.get this will be removed after 2.096",
 * nullable types (except string) go through nullableFromVariant.
*/
static immutable string[] ColumnTypeVariantReadCode =
    [
     "(hibernated.metadata.isNullVariant(value) ? nv : hibernated.metadata.variantToBool(value))", //BOOL_TYPE,    // bool
     "(hibernated.metadata.isNullVariant(value) ? nv : hibernated.metadata.variantToInteger!(byte)(value))", //BYTE_TYPE,    // byte
     "(hibernated.metadata.isNullVariant(value) ? nv : hibernated.metadata.variantToInteger!(short)(value))", //SHORT_TYPE,   // short
     "(hibernated.metadata.isNullVariant(value) ? nv : hibernated.metadata.variantToInteger!(int)(value))", //INT_TYPE,     // int
     "(hibernated.metadata.isNullVariant(value) ? nv : hibernated.metadata.variantToInteger!(long)(value))", //LONG_TYPE,    // long
     "(hibernated.metadata.isNullVariant(value) ? nv : hibernated.metadata.variantToInteger!(ubyte)(value))", //UBYTE_TYPE,   // ubyte
     "(hibernated.metadata.isNullVariant(value) ? nv : hibernated.metadata.variantToInteger!(ushort)(value))", //USHORT_TYPE,  // ushort
     "(hibernated.metadata.isNullVariant(value) ? nv : hibernated.metadata.variantToInteger!(uint)(value))", //UINT_TYPE,    // uint
     "(hibernated.metadata.isNullVariant(value) ? nv : hibernated.metadata.variantToInteger!(ulong)(value))", //ULONG_TYPE,   // ulong
     "hibernated.metadata.nullableFromVariant(value, hibernated.metadata.variantToInteger!(byte)(value))", //NULLABLE_BYTE_TYPE,  // Nullable!byte
     "hibernated.metadata.nullableFromVariant(value, hibernated.metadata.variantToInteger!(short)(value))", //NULLABLE_SHORT_TYPE, // Nullable!short
     "hibernated.metadata.nullableFromVariant(value, hibernated.metadata.variantToInteger!(int)(value))", //NULLABLE_INT_TYPE,   // Nullable!int
     "hibernated.metadata.nullableFromVariant(value, hibernated.metadata.variantToInteger!(long)(value))", //NULLABLE_LONG_TYPE,  // Nullable!long
     "hibernated.metadata.nullableFromVariant(value, hibernated.metadata.variantToInteger!(ubyte)(value))", //NULLABLE_UBYTE_TYPE, // Nullable!ubyte
     "hibernated.metadata.nullableFromVariant(value, hibernated.metadata.variantToInteger!(ushort)(value))", //NULLABLE_USHORT_TYPE,// Nullable!ushort
     "hibernated.metadata.nullableFromVariant(value, hibernated.metadata.variantToInteger!(uint)(value))", //NULLABLE_UINT_TYPE,  // Nullable!uint
     "hibernated.metadata.nullableFromVariant(value, hibernated.metadata.variantToInteger!(ulong)(value))", //NULLABLE_ULONG_TYPE, // Nullable!ulong
     "(hibernated.metadata.isNullVariant(value) ? nv : (value.convertsTo!(float) ? value.get!(float) : to!float(value.get!(double))))",//FLOAT_TYPE,   // float
     "(hibernated.metadata.isNullVariant(value) ? nv : (value.convertsTo!(double) ? value.get!(double) : to!double(value.get!(double))))",//DOUBLE_TYPE,   // double
     "hibernated.metadata.nullableFromVariant(value, (value.convertsTo!(float) ? value.get!(float) : to!float(value.get!(double))))", //NULLABLE_FLOAT_TYPE, // Nullable!float
     "hibernated.metadata.nullableFromVariant(value, (value.convertsTo!(double) ? value.get!(double) : to!double(value.get!(double))))", //NULLABLE_DOUBLE_TYPE,// Nullable!double
     "(hibernated.metadata.isNullVariant(value) ? nv : value.get!(string))", //STRING_TYPE   // string
     "(hibernated.metadata.isNullVariant(value) ? nv : value.get!(string))", //NULLABLE_STRING_TYPE   // String
     "(hibernated.metadata.isNullVariant(value) ? nv : value.get!(DateTime))", //DATETIME_TYPE, // std.datetime.DateTime
     "(hibernated.metadata.isNullVariant(value) ? nv : value.get!(Date))", //DATE_TYPE, // std.datetime.Date
     "hibernated.metadata.variantValueOr(value, nv)", //TIME_TYPE, // std.datetime.TimeOfDay (see variantValueOr)
     "hibernated.metadata.nullableFromVariant(value, value.get!(DateTime))", //NULLABLE_DATETIME_TYPE, // Nullable!std.datetime.DateTime
     "hibernated.metadata.nullableFromVariant(value, value.get!(Date))", //NULLABLE_DATE_TYPE, // Nullable!std.datetime.Date
     "hibernated.metadata.nullableFromVariant(value, value.get!(TimeOfDay))", //NULLABLE_TIME_TYPE, // Nullable!std.datetime.TimeOfDay
     "(hibernated.metadata.isNullVariant(value) ? nv : hibernated.metadata.variantToBytes!(byte)(value))", //BYTE_ARRAY_TYPE, // byte[]
     "(hibernated.metadata.isNullVariant(value) ? nv : hibernated.metadata.variantToBytes!(ubyte)(value))", //UBYTE_ARRAY_TYPE, // ubyte[]
     ];

/*
 * Due to to change in dmd [issue #72] "Implicit conversion with alias Nullable.get this will be removed after 2.096", nullable types (except string) have to make call to .get
*/
static immutable string[] DatasetWriteCode =
    [
     "r.setBoolean(index, %s);", //BOOL_TYPE,    // bool
     "r.setByte(index, %s);", //BYTE_TYPE,    // byte
     "r.setShort(index, %s);", //SHORT_TYPE,   // short
     "r.setInt(index, %s);", //INT_TYPE,     // int
     "r.setLong(index, %s);", //LONG_TYPE,    // long
     "r.setUbyte(index, %s);", //UBYTE_TYPE,   // ubyte
     "r.setUshort(index, %s);", //USHORT_TYPE,  // ushort
     "r.setUint(index, %s);", //UINT_TYPE,    // uint
     "r.setUlong(index, %s);", //ULONG_TYPE,   // ulong
     "r.setByte(index, %s.get);", //NULLABLE_BYTE_TYPE,  // Nullable!byte
     "r.setShort(index, %s.get);", //NULLABLE_SHORT_TYPE, // Nullable!short
     "r.setInt(index, %s.get);", //NULLABLE_INT_TYPE,   // Nullable!int
     "r.setLong(index, %s.get);", //NULLABLE_LONG_TYPE,  // Nullable!long
     "r.setUbyte(index, %s.get);", //NULLABLE_UBYTE_TYPE, // Nullable!ubyte
     "r.setUshort(index, %s.get);", //NULLABLE_USHORT_TYPE,// Nullable!ushort
     "r.setUint(index, %s.get);", //NULLABLE_UINT_TYPE,  // Nullable!uint
     "r.setUlong(index, %s.get);", //NULLABLE_ULONG_TYPE, // Nullable!ulong
     "r.setFloat(index, %s);",//FLOAT_TYPE,   // float
     "r.setDouble(index, %s);",//DOUBLE_TYPE,   // double
     "r.setFloat(index, %s.get);", //NULLABLE_FLOAT_TYPE, // Nullable!float
     "r.setDouble(index, %s.get);", //NULLABLE_DOUBLE_TYPE,// Nullable!double
     "r.setString(index, %s);", //STRING_TYPE   // string
     "r.setString(index, %s);", //NULLABLE_STRING_TYPE   // String (don't need to call .get on this one as string is already nullable)
     "r.setDateTime(index, %s);", //DATETIME_TYPE, // std.datetime.DateTime
     "r.setDate(index, %s);", //DATE_TYPE, // std.datetime.Date
     "r.setTime(index, %s);", //TIME_TYPE, // std.datetime.TimeOfDay
     "r.setDateTime(index, %s.get);", //NULLABLE_DATETIME_TYPE, // Nullable!std.datetime.DateTime
     "r.setDate(index, %s.get);", //NULLABLE_DATE_TYPE, // Nullable!std.datetime.Date
     "r.setTime(index, %s.get);", //NULLABLE_TIME_TYPE, // Nullable!std.datetime.TimeOfDay
     "r.setBytes(index, %s);", //BYTE_ARRAY_TYPE, // byte[]
     "r.setUbytes(index, %s);", //UBYTE_ARRAY_TYPE, // ubyte[]
     ];

string getColumnTypeDatasetWriteCode(T, string m)() {
    alias ti = typeof(__traits(getMember, T, m));

    immutable string isNullCode = getColumnTypeIsNullCode!(T,m)();
    static if (isEnumMember!(T, m))
        immutable string readCode = getEnumToColumnCode!(T, m)();
    else
        immutable string readCode = getPropertyReadCode!(T,m)();
    immutable string setDataCode = DatasetWriteCode[getPropertyMemberType!(T,m)()];
    // SQL Server converts a NULL without a type to any column type but a binary one
    enum type = getPropertyMemberType!(T,m)();
    immutable string setNullCode = type == PropertyMemberType.BYTE_ARRAY_TYPE || type == PropertyMemberType.UBYTE_ARRAY_TYPE
        ? "r.setNull(index, SqlType.BLOB);" : "r.setNull(index);";
    return "if (" ~ isNullCode ~ ") " ~ setNullCode ~ " else " ~ substituteParam(setDataCode, readCode);
}

string getEmbeddedPropertyVariantWriteCode(T, string m, string className)() {
    immutable PropertyMemberKind kind = getPropertyMemberKind!(T, m)();
    final switch (kind) {
        case PropertyMemberKind.FIELD_MEMBER:
            return "entity." ~ m ~ " = (hibernated.metadata.isNullVariant(value) ? null : value.get!(" ~ className ~ "));";
        case PropertyMemberKind.GETTER_MEMBER:
            return "entity." ~ getterNameToSetterName(m) ~ "(hibernated.metadata.isNullVariant(value) ? null : value.get!(" ~ className ~ "));";
        case PropertyMemberKind.LAZY_MEMBER:
            return "entity." ~ m ~ " = (hibernated.metadata.isNullVariant(value) ? null : value.get!(" ~ className ~ "));";
        case PropertyMemberKind.PROPERTY_MEMBER:
            return "entity." ~ m ~ " = (hibernated.metadata.isNullVariant(value) ? null : value.get!(" ~ className ~ "));";
        case PropertyMemberKind.UNSUPPORTED_MEMBER:
            assert(false, "Unsupported member kind " ~ T.stringof ~ "." ~ m);
    }
}

string getCollectionPropertyVariantWriteCode(T, string m, string className)() {
    immutable PropertyMemberKind kind = getPropertyMemberKind!(T, m)();
    final switch (kind) {
        case PropertyMemberKind.FIELD_MEMBER:
            return "entity." ~ m ~ " = (hibernated.metadata.isNullVariant(value) ? null : value.get!(" ~ className ~ "[]));";
        case PropertyMemberKind.GETTER_MEMBER:
            return "entity." ~ getterNameToSetterName(m) ~ "(hibernated.metadata.isNullVariant(value) ? null : value.get!(" ~ className ~ "[]));";
        case PropertyMemberKind.LAZY_MEMBER:
            return "entity." ~ m ~ " = (hibernated.metadata.isNullVariant(value) ? null : value.get!(" ~ className ~ "[]));";
        case PropertyMemberKind.PROPERTY_MEMBER:
            return "entity." ~ m ~ " = (hibernated.metadata.isNullVariant(value) ? null : value.get!(" ~ className ~ "[]));";
        case PropertyMemberKind.UNSUPPORTED_MEMBER:
            assert(false, "Unsupported member kind " ~ T.stringof ~ "." ~ m);
    }
}

string getPropertyObjectWriteCode(T, string m, string className)() {
    immutable PropertyMemberKind kind = getPropertyMemberKind!(T, m)();
    final switch (kind) {
        case PropertyMemberKind.FIELD_MEMBER:
            return "entity." ~ m ~ " = cast(" ~ className ~ ")value;";
        case PropertyMemberKind.GETTER_MEMBER:
            return "entity." ~ getterNameToSetterName(m) ~ "(cast(" ~ className ~ ")value);";
        case PropertyMemberKind.PROPERTY_MEMBER:
            return "entity." ~ m ~ " = cast(" ~ className ~ ")value;";
        case PropertyMemberKind.LAZY_MEMBER:
            return "entity." ~ m ~ " = cast(" ~ className ~ ")value;";
        case PropertyMemberKind.UNSUPPORTED_MEMBER:
            assert(false, "Unsupported member kind " ~ T.stringof ~ "." ~ m);
    }
}

string getPropertyCollectionWriteCode(T, string m, string className)() {
    immutable PropertyMemberKind kind = getPropertyMemberKind!(T, m)();
    final switch (kind) {
        case PropertyMemberKind.FIELD_MEMBER:
            return "entity." ~ m ~ " = cast(" ~ className ~ "[])value;";
        case PropertyMemberKind.GETTER_MEMBER:
            return "entity." ~ getterNameToSetterName(m) ~ "(cast(" ~ className ~ "[])value);";
        case PropertyMemberKind.PROPERTY_MEMBER:
            return "entity." ~ m ~ " = cast(" ~ className ~ "[])value;";
        case PropertyMemberKind.LAZY_MEMBER:
            return "entity." ~ m ~ " = cast(" ~ className ~ "[])value;";
        case PropertyMemberKind.UNSUPPORTED_MEMBER:
            assert(false, "Unsupported member kind " ~ T.stringof ~ "." ~ m);
    }
}

string getLazyPropertyObjectWriteCode(T, string m)() {
    immutable PropertyMemberKind kind = getPropertyMemberKind!(T, m)();
    final switch (kind) {
        case PropertyMemberKind.FIELD_MEMBER:
            return "entity." ~ m ~ " = loader;";
        case PropertyMemberKind.GETTER_MEMBER:
            return "entity." ~ getterNameToSetterName(m) ~ "(loader);";
        case PropertyMemberKind.PROPERTY_MEMBER:
            return "entity." ~ m ~ " = loader;";
        case PropertyMemberKind.LAZY_MEMBER:
            return "entity." ~ m ~ " = loader;";
        case PropertyMemberKind.UNSUPPORTED_MEMBER:
            assert(false, "Unsupported member kind " ~ T.stringof ~ "." ~ m);
    }
}

string getLazyPropertyLoadedCode(T, string m, string loaded = "loaded")() {
    immutable PropertyMemberKind kind = getPropertyMemberKind!(T, m)();
    final switch (kind) {
        case PropertyMemberKind.FIELD_MEMBER:
            return "entity." ~ m ~ "." ~ loaded;
        case PropertyMemberKind.GETTER_MEMBER:
            return "entity." ~ m ~ "()." ~ loaded;
        case PropertyMemberKind.PROPERTY_MEMBER:
            return "entity." ~ m ~ "." ~ loaded;
        case PropertyMemberKind.LAZY_MEMBER:
            return "entity." ~ m ~ "." ~ loaded;
        case PropertyMemberKind.UNSUPPORTED_MEMBER:
            assert(false, "Unsupported member kind " ~ T.stringof ~ "." ~ m);
    }
}


// TODO: minimize duplication of code in getXXXtoXXXPropertyDef

/// generate source code for creation of OneToOne definition
string getOneToOnePropertyDef(T, immutable string m)() {
    immutable string referencedEntityName = getPropertyReferencedEntityName!(T,m);
    immutable string referencedClassName = getPropertyReferencedClassName!(T,m);
    immutable string referencedPropertyName = getOneToOneReferencedPropertyName!(T,m);
    immutable string entityClassName = fullyQualifiedName!T;
    immutable string propertyName = getPropertyName!(T,m);
    static assert (propertyName != null, "Cannot determine property name for member " ~ m ~ " of type " ~ T.stringof);
    static assert (!hasOneOfMemberAnnotations!(T, m, Column, Id, Generated, Generator, ManyToOne, ManyToMany), entityClassName ~ "." ~ propertyName ~ ": OneToOne property cannot have Column, Id, Generated, Generator, ManyToOne, ManyToMany annotation");
    immutable bool isLazy = isLazyMember!(T,m);
    immutable string columnName = getJoinColumnName!(T, m);
    immutable length = getColumnLength!(T, m)();
    immutable bool hasNull = hasMemberAnnotation!(T,m, Null);
    immutable bool hasNotNull = hasMemberAnnotation!(T,m, NotNull);
    immutable bool nullable = hasNull ? true : (hasNotNull ? false : true); //canColumnTypeHoldNulls!(T.m)
    immutable string unique = quoteString(getUniqueIndexName!(T, m));
    immutable string typeName = "new EntityType(cast(immutable TypeInfo_Class)" ~ entityClassName ~ ".classinfo, \"" ~ entityClassName ~ "\")"; //getColumnTypeName!(T, m)();
    immutable string propertyReadCode = getPropertyReadCode!(T,m);
    immutable string datasetReadCode = null; //getColumnTypeDatasetReadCode!(T,m)();
    immutable string propertyWriteCode = null; //getPropertyWriteCode!(T,m)();
    immutable string datasetWriteCode = null; //getColumnTypeDatasetWriteCode!(T,m)();
    immutable string propertyVariantSetCode = getEmbeddedPropertyVariantWriteCode!(T, m, referencedClassName); // getPropertyVariantWriteCode!(T,m)();
    immutable string propertyVariantGetCode = "Variant(" ~ propertyReadCode ~ " is null ? null : " ~ propertyReadCode ~ ")"; //getPropertyVariantReadCode!(T,m)();
    immutable string propertyObjectSetCode = getPropertyObjectWriteCode!(T,m, referencedClassName); // getPropertyVariantWriteCode!(T,m)();
    immutable string propertyObjectGetCode = propertyReadCode; //getPropertyVariantReadCode!(T,m)();
    immutable string isSetCode = null; //getColumnTypeIsSetCode!(T,m)();
    immutable string isNullCode = propertyReadCode ~ " is null";
    immutable string copyFieldCode = getPropertyCopyCode!(T,m);
    //  pragma(msg, "property read: " ~ propertyReadCode);
    //  pragma(msg, "property write: " ~ propertyWriteCode);
    //  pragma(msg, "variant get: " ~ propertyVariantGetCode);
    immutable string readerFuncDef = "null";
    immutable string writerFuncDef = "null";
    immutable string getVariantFuncDef =
        "\n" ~
            "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    return " ~ propertyVariantGetCode ~ "; \n" ~
            " }\n";
    immutable string setVariantFuncDef =
        "\n" ~
            "function(Object obj, Variant value) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    " ~ propertyVariantSetCode ~ "\n" ~
            " }\n";
    immutable string isSetFuncDef = "\n" ~
        "function(Object obj) { \n" ~
            "    return false;\n" ~
            " }\n";
    immutable string isNullFuncDef = "\n" ~
        "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    return " ~ isNullCode ~ ";\n" ~
            " }\n";
    immutable string getObjectFuncDef =
        "\n" ~
            "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    assert(entity !is null);\n" ~
            "    return " ~ propertyObjectGetCode ~ "; \n" ~
            " }\n";
    immutable string setObjectFuncDef =
        "\n" ~
            "function(Object obj, Object value) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    " ~ propertyObjectSetCode ~ "\n" ~
            " }\n";
    immutable string copyFuncDef =
        "\n" ~
            "function(Object to, Object from) { \n" ~
            "    " ~ entityClassName ~ " toentity = cast(" ~ entityClassName ~ ")to; \n" ~
            "    " ~ entityClassName ~ " fromentity = cast(" ~ entityClassName ~ ")from; \n" ~
            "    " ~ copyFieldCode ~ "\n" ~
            " }\n";
    immutable string getCollectionFuncDef = "null";
    immutable string setCollectionFuncDef = "null";
    immutable string setObjectDelegateFuncDef = !isLazy ? "null" :
            "\n" ~
            "function(Object obj, Object delegate() loader) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    " ~ getLazyPropertyObjectWriteCode!(T,m) ~ "\n" ~
            " }\n";
    immutable string setCollectionDelegateFuncDef = "null";
    immutable string isLoadedFuncDef = !isLazy ? "null" :
            "\n" ~
            "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    return " ~ getLazyPropertyLoadedCode!(T,m) ~ ";\n" ~
            " }\n";
    immutable string loaderContextFuncDef = !isLazy ? "null" :
    "\n" ~
        "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    return " ~ getLazyPropertyLoadedCode!(T, m, "loaderContext") ~ ";\n" ~
            " }\n";

    return "    new PropertyInfo(" ~
            quoteString(propertyName) ~ ", " ~
            quoteString(columnName) ~ ", " ~
            typeName ~ ", " ~
            format("%s",length) ~ ", " ~
            "false, " ~ // id
            "false, " ~ // generated
            quoteBool(nullable) ~ ", " ~
            unique ~ ", " ~
            "RelationType.OneToOne, " ~
            quoteString(referencedEntityName)  ~ ", " ~
            quoteString(referencedPropertyName)  ~ ", " ~
            readerFuncDef ~ ", " ~
            writerFuncDef ~ ", " ~
            getVariantFuncDef ~ ", " ~
            setVariantFuncDef ~ ", " ~
            isSetFuncDef ~ ", " ~
            isNullFuncDef ~ ", " ~
            copyFuncDef ~ ", " ~
            "null, " ~ // generatorFunc
            getObjectFuncDef ~ ", " ~
            setObjectFuncDef ~ ", " ~
            getCollectionFuncDef ~ ", " ~
            setCollectionFuncDef ~ ", " ~
            setObjectDelegateFuncDef ~ ", " ~
            setCollectionDelegateFuncDef ~ ", " ~
            isLoadedFuncDef ~ ", " ~
            quoteBool(isLazy) ~ ", " ~ // lazy
            "false, " ~ // collection
            "null, " ~ // joinTable
            loaderContextFuncDef ~
            ")";
}

/// generate source code for creation of ManyToOne definition
string getManyToOnePropertyDef(T, immutable string m)() {
    immutable string referencedEntityName = getPropertyReferencedEntityName!(T,m);
    immutable string referencedClassName = getPropertyReferencedClassName!(T,m);
    immutable string referencedPropertyName = getOneToOneReferencedPropertyName!(T,m);
    immutable string entityClassName = fullyQualifiedName!T;
    immutable string propertyName = getPropertyName!(T,m);
    static assert (propertyName != null, "Cannot determine property name for member " ~ m ~ " of type " ~ T.stringof);
    static assert (!hasOneOfMemberAnnotations!(T, m, Column, Id, Generated, Generator, OneToOne, ManyToMany), entityClassName ~ "." ~ propertyName ~ ": ManyToOne property cannot have Column, Id, Generated, Generator, OneToOne, ManyToMany annotation");
    immutable string columnName = applyDefault(getJoinColumnName!(T, m),camelCaseToUnderscoreDelimited(referencedEntityName) ~ "_fk");
    static assert (columnName != null, "ManyToOne property " ~ m ~ " has no JoinColumn name");
    immutable bool isLazy = isLazyMember!(T,m);
    immutable length = getColumnLength!(T, m);
    immutable bool hasNull = hasMemberAnnotation!(T,m, Null);
    immutable bool hasNotNull = hasMemberAnnotation!(T,m, NotNull);
    immutable bool nullable = hasNull ? true : (hasNotNull ? false : true); //canColumnTypeHoldNulls!(T.m)
    immutable string unique = quoteString(getUniqueIndexName!(T, m));
    immutable string typeName = "new EntityType(cast(immutable TypeInfo_Class)" ~ entityClassName ~ ".classinfo, \"" ~ entityClassName ~ "\")"; //getColumnTypeName!(T, m)();
    immutable string propertyReadCode = getPropertyReadCode!(T,m)();
    immutable string datasetReadCode = null; //getColumnTypeDatasetReadCode!(T,m)();
    immutable string propertyWriteCode = null; //getPropertyWriteCode!(T,m)();
    immutable string datasetWriteCode = null; //getColumnTypeDatasetWriteCode!(T,m)();
    immutable string propertyVariantSetCode = getEmbeddedPropertyVariantWriteCode!(T, m, referencedClassName); // getPropertyVariantWriteCode!(T,m)();
    immutable string propertyVariantGetCode = "Variant(" ~ propertyReadCode ~ " is null ? null : " ~ propertyReadCode ~ ")"; //getPropertyVariantReadCode!(T,m)();
    immutable string propertyObjectSetCode = getPropertyObjectWriteCode!(T,m, referencedClassName); // getPropertyVariantWriteCode!(T,m)();
    immutable string propertyObjectGetCode = propertyReadCode; //getPropertyVariantReadCode!(T,m)();
    immutable string isSetCode = null; //getColumnTypeIsSetCode!(T,m)();
    immutable string isNullCode = propertyReadCode ~ " is null";
    immutable string copyFieldCode = getPropertyCopyCode!(T,m);
    //  pragma(msg, "property read: " ~ propertyReadCode);
    //  pragma(msg, "property write: " ~ propertyWriteCode);
    //  pragma(msg, "variant get: " ~ propertyVariantGetCode);
    immutable string readerFuncDef = "null";
    immutable string writerFuncDef = "null";
    immutable string getVariantFuncDef =
        "\n" ~
            "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    return " ~ propertyVariantGetCode ~ "; \n" ~
            " }\n";
    immutable string setVariantFuncDef =
        "\n" ~
            "function(Object obj, Variant value) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    " ~ propertyVariantSetCode ~ "\n" ~
            " }\n";
    immutable string isSetFuncDef = "\n" ~
        "function(Object obj) { \n" ~
            "    return false;\n" ~
            " }\n";
    immutable string isNullFuncDef = "\n" ~
        "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    return " ~ isNullCode ~ ";\n" ~
            " }\n";
    immutable string getObjectFuncDef =
        "\n" ~
            "function(Object obj) { \n" ~
            "    //writeln(\"Inside getObjectFunc\"); \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    assert(entity !is null);\n" ~
            "    Object res = " ~ propertyObjectGetCode ~ "; \n" ~
            "    //writeln(res is null ? \"obj is null\" : \"obj is not null\"); \n" ~
            "    return res; \n" ~
            " }\n";
    immutable string setObjectFuncDef =
        "\n" ~
            "function(Object obj, Object value) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    " ~ propertyObjectSetCode ~ "\n" ~
            " }\n";
    immutable string copyFuncDef =
        "\n" ~
            "function(Object to, Object from) { \n" ~
            "    " ~ entityClassName ~ " toentity = cast(" ~ entityClassName ~ ")to; \n" ~
            "    " ~ entityClassName ~ " fromentity = cast(" ~ entityClassName ~ ")from; \n" ~
            "    " ~ copyFieldCode ~ "\n" ~
            " }\n";
    immutable string getCollectionFuncDef = "null";
    immutable string setCollectionFuncDef = "null";
    immutable string setObjectDelegateFuncDef = !isLazy ? "null" :
        "\n" ~
        "function(Object obj, Object delegate() loader) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    " ~ getLazyPropertyObjectWriteCode!(T,m) ~ "\n" ~
            " }\n";
    immutable string setCollectionDelegateFuncDef = "null";
    immutable string isLoadedFuncDef = !isLazy ? "null" :
    "\n" ~
        "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    return " ~ getLazyPropertyLoadedCode!(T,m) ~ ";\n" ~
            " }\n";
    immutable string loaderContextFuncDef = !isLazy ? "null" :
    "\n" ~
        "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    return " ~ getLazyPropertyLoadedCode!(T, m, "loaderContext") ~ ";\n" ~
            " }\n";

    return "    new PropertyInfo(" ~
            quoteString(propertyName) ~ ", " ~
            quoteString(columnName) ~ ", " ~
            typeName ~ ", " ~
            format("%s",length) ~ ", " ~
            "false, " ~ // id
            "false, " ~ // generated
            quoteBool(nullable) ~ ", " ~
            unique ~ ", " ~
            "RelationType.ManyToOne, " ~
            quoteString(referencedEntityName)  ~ ", " ~
            quoteString(referencedPropertyName)  ~ ", " ~
            readerFuncDef ~ ", " ~
            writerFuncDef ~ ", " ~
            getVariantFuncDef ~ ", " ~
            setVariantFuncDef ~ ", " ~
            isSetFuncDef ~ ", " ~
            isNullFuncDef ~ ", " ~
            copyFuncDef ~ ", " ~
            "null, " ~ // generatorFunc
            getObjectFuncDef ~ ", " ~
            setObjectFuncDef ~ ", " ~
            getCollectionFuncDef ~ ", " ~
            setCollectionFuncDef ~ ", " ~
            setObjectDelegateFuncDef ~ ", " ~
            setCollectionDelegateFuncDef ~ ", " ~
            isLoadedFuncDef ~ ", " ~
            quoteBool(isLazy) ~ ", " ~ // lazy
            "false, " ~ // collection
            "null, " ~ // joinTable
            loaderContextFuncDef ~
            ")";
}

/// generate source code for creation of OneToMany definition
string getOneToManyPropertyDef(T, immutable string m)() {
    immutable string referencedEntityName = getPropertyReferencedEntityName!(T,m);
    immutable string referencedClassName = getPropertyReferencedClassName!(T,m);
    immutable string referencedPropertyName = getOneToManyReferencedPropertyName!(T,m);
    static assert (referencedPropertyName != null, "OneToMany should have referenced property name parameter");
    immutable string entityClassName = fullyQualifiedName!T;
    immutable string propertyName = getPropertyName!(T,m)();
    static assert (propertyName != null, "Cannot determine property name for member " ~ m ~ " of type " ~ T.stringof);
    static assert (!hasOneOfMemberAnnotations!(T, m, Column, Id, Generated, Generator, OneToOne, ManyToMany), entityClassName ~ "." ~ propertyName ~ ": OneToMany property cannot have Column, Id, Generated, Generator, OneToOne, ManyToMany or Embedded annotation");
    immutable string columnName = getJoinColumnName!(T, m)();
    immutable bool isCollection = isCollectionMember!(T,m);
    static assert (isCollection, "OneToMany property " ~ m ~ " should be array of objects or LazyCollection");
    static assert (columnName == null, "OneToMany property " ~ m ~ " should not have JoinColumn name");
    immutable bool isLazy = isLazyMember!(T,m) || isLazyCollectionMember!(T,m);
    immutable length = getColumnLength!(T, m);
    immutable bool hasNull = hasMemberAnnotation!(T,m, Null);
    immutable bool hasNotNull = hasMemberAnnotation!(T,m, NotNull);
    immutable bool nullable = hasNull ? true : (hasNotNull ? false : true); //canColumnTypeHoldNulls!(T.m)
    immutable string unique = quoteString(getUniqueIndexName!(T, m));
    immutable string typeName = "new EntityType(cast(immutable TypeInfo_Class)" ~ entityClassName ~ ".classinfo, \"" ~ entityClassName ~ "\")"; //getColumnTypeName!(T, m)();
    immutable string propertyReadCode = getPropertyReadCode!(T,m)();
    immutable string datasetReadCode = null; //getColumnTypeDatasetReadCode!(T,m)();
    immutable string propertyWriteCode = null; //getPropertyWriteCode!(T,m)();
    immutable string datasetWriteCode = null; //getColumnTypeDatasetWriteCode!(T,m)();
    immutable string propertyVariantSetCode = getCollectionPropertyVariantWriteCode!(T, m, referencedClassName); // getPropertyVariantWriteCode!(T,m)();
    immutable string propertyVariantGetCode = "Variant(" ~ propertyReadCode ~ " is null ? null : " ~ propertyReadCode ~ ")"; //getPropertyVariantReadCode!(T,m)();
    //pragma(msg, "propertyVariantGetCode: " ~ propertyVariantGetCode);
    //pragma(msg, "propertyVariantSetCode: " ~ propertyVariantSetCode);
    immutable string propertyObjectSetCode = getPropertyCollectionWriteCode!(T,m, referencedClassName); // getPropertyVariantWriteCode!(T,m)();
    immutable string propertyObjectGetCode = propertyReadCode; //getPropertyVariantReadCode!(T,m)();
    immutable string isSetCode = null; //getColumnTypeIsSetCode!(T,m)();
    immutable string isNullCode = propertyReadCode ~ " is null";
    immutable string copyFieldCode = getPropertyCopyCode!(T,m);
    //  pragma(msg, "property read: " ~ propertyReadCode);
    //  pragma(msg, "property write: " ~ propertyWriteCode);
    //  pragma(msg, "variant get: " ~ propertyVariantGetCode);
    immutable string readerFuncDef = "null";
    immutable string writerFuncDef = "null";
    immutable string getVariantFuncDef =
        "\n" ~
            "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    return " ~ propertyVariantGetCode ~ "; \n" ~
            " }\n";
    immutable string setVariantFuncDef =
        "\n" ~
            "function(Object obj, Variant value) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    " ~ propertyVariantSetCode ~ "\n" ~
            " }\n";
    immutable string isSetFuncDef = "\n" ~
        "function(Object obj) { \n" ~
            "    return false;\n" ~
            " }\n";
    immutable string isNullFuncDef = "\n" ~
        "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    return " ~ isNullCode ~ ";\n" ~
            " }\n";
    immutable string getObjectFuncDef = "null";
    immutable string setObjectFuncDef = "null";
    immutable string copyFuncDef =
        "\n" ~
            "function(Object to, Object from) { \n" ~
            "    " ~ entityClassName ~ " toentity = cast(" ~ entityClassName ~ ")to; \n" ~
            "    " ~ entityClassName ~ " fromentity = cast(" ~ entityClassName ~ ")from; \n" ~
            "    " ~ copyFieldCode ~ "\n" ~
            " }\n";
    immutable string getCollectionFuncDef =
        "\n" ~
        "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    assert(entity !is null);\n" ~
            "    return cast(Object[])" ~ propertyObjectGetCode ~ "; \n" ~
            " }\n";
    immutable string setCollectionFuncDef =
        "\n" ~
        "function(Object obj, Object[] value) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    " ~ propertyObjectSetCode ~ "\n" ~
            " }\n";
    immutable string setObjectDelegateFuncDef = "null";
    immutable string setCollectionDelegateFuncDef = !isLazy ? "null" :
    "\n" ~
        "function(Object obj, Object[] delegate() loader) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    " ~ getLazyPropertyObjectWriteCode!(T,m) ~ "\n" ~
            " }\n";
    immutable string isLoadedFuncDef = !isLazy ? "null" :
    "\n" ~
        "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    return " ~ getLazyPropertyLoadedCode!(T,m) ~ ";\n" ~
            " }\n";

    return "    new PropertyInfo(" ~
            quoteString(propertyName) ~ ", " ~
            quoteString(columnName) ~ ", " ~
            typeName ~ ", " ~
            format("%s",length) ~ ", " ~
            "false"  ~ ", " ~ // id
            "false"  ~ ", " ~ // generated
            quoteBool(nullable) ~ ", " ~
            unique ~ ", " ~
            "RelationType.OneToMany, " ~
            quoteString(referencedEntityName)  ~ ", " ~
            quoteString(referencedPropertyName)  ~ ", " ~
            readerFuncDef ~ ", " ~
            writerFuncDef ~ ", " ~
            getVariantFuncDef ~ ", " ~
            setVariantFuncDef ~ ", " ~
            isSetFuncDef ~ ", " ~
            isNullFuncDef ~ ", " ~
            copyFuncDef ~ ", " ~
            "null, " ~ // generatorFunc
            getObjectFuncDef ~ ", " ~
            setObjectFuncDef ~ ", " ~
            getCollectionFuncDef ~ ", " ~
            setCollectionFuncDef ~ ", " ~
            setObjectDelegateFuncDef ~ ", " ~
            setCollectionDelegateFuncDef ~ ", " ~
            isLoadedFuncDef ~ ", " ~
            quoteBool(isLazy) ~ ", " ~ // lazy
            "true" ~ // is collection
            ")";
}

/// generate source code for creation of ManyToMany definition
string getManyToManyPropertyDef(T, immutable string m)() {
    immutable string referencedEntityName = getPropertyReferencedEntityName!(T,m);
    immutable string referencedClassName = getPropertyReferencedClassName!(T,m);
    immutable string entityClassName = fullyQualifiedName!T;
    immutable string propertyName = getPropertyName!(T,m);
    static assert (propertyName != null, "Cannot determine property name for member " ~ m ~ " of type " ~ T.stringof);
    static assert (!hasOneOfMemberAnnotations!(T, m, Column, Id, Generated, Generator, OneToOne, OneToMany), entityClassName ~ "." ~ propertyName ~ ": ManyToMany property cannot have Column, Id, Generated, Generator, OneToOne, OneToMany annotation");
    immutable string columnName = getJoinColumnName!(T, m);
    immutable string joinTableName = getJoinTableName!(T, m);
    immutable string joinColumn1 = getJoinTableColumn1!(T, m);
    immutable string joinColumn2 = getJoinTableColumn2!(T, m);
    immutable string joinTableCode = JoinTableInfo.generateJoinTableCode(joinTableName, joinColumn1, joinColumn2);
    immutable bool isCollection = isCollectionMember!(T,m);
    static assert (isCollection, "ManyToMany property " ~ m ~ " should be array of objects or LazyCollection");
    static assert (columnName == null, "ManyToMany property " ~ m ~ " should not have JoinColumn name");
    immutable bool isLazy = isLazyMember!(T,m) || isLazyCollectionMember!(T,m);
    immutable length = getColumnLength!(T, m);
    immutable bool hasNull = hasMemberAnnotation!(T,m, Null);
    immutable bool hasNotNull = hasMemberAnnotation!(T,m, NotNull);
    immutable bool nullable = hasNull ? true : (hasNotNull ? false : true); //canColumnTypeHoldNulls!(T.m)
    immutable string unique = quoteString(getUniqueIndexName!(T, m));
    immutable string typeName = "new EntityType(cast(immutable TypeInfo_Class)" ~ entityClassName ~ ".classinfo, \"" ~ entityClassName ~ "\")"; //getColumnTypeName!(T, m)();
    immutable string propertyReadCode = getPropertyReadCode!(T,m);
    immutable string datasetReadCode = null; //getColumnTypeDatasetReadCode!(T,m)();
    immutable string propertyWriteCode = null; //getPropertyWriteCode!(T,m)();
    immutable string datasetWriteCode = null; //getColumnTypeDatasetWriteCode!(T,m)();
    immutable string propertyVariantSetCode = getCollectionPropertyVariantWriteCode!(T, m, referencedClassName); // getPropertyVariantWriteCode!(T,m)();
    immutable string propertyVariantGetCode = "Variant(" ~ propertyReadCode ~ " is null ? null : " ~ propertyReadCode ~ ")"; //getPropertyVariantReadCode!(T,m)();
    //pragma(msg, "propertyVariantGetCode: " ~ propertyVariantGetCode);
    //pragma(msg, "propertyVariantSetCode: " ~ propertyVariantSetCode);
    immutable string propertyObjectSetCode = getPropertyCollectionWriteCode!(T,m, referencedClassName); // getPropertyVariantWriteCode!(T,m)();
    immutable string propertyObjectGetCode = propertyReadCode; //getPropertyVariantReadCode!(T,m)();
    immutable string isSetCode = null; //getColumnTypeIsSetCode!(T,m)();
    immutable string isNullCode = propertyReadCode ~ " is null";
    immutable string copyFieldCode = getPropertyCopyCode!(T,m);
    immutable string readerFuncDef = "null";
    immutable string writerFuncDef = "null";
    immutable string getVariantFuncDef =
        "\n" ~
            "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    return " ~ propertyVariantGetCode ~ "; \n" ~
            " }\n";
    immutable string setVariantFuncDef =
        "\n" ~
            "function(Object obj, Variant value) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    " ~ propertyVariantSetCode ~ "\n" ~
            " }\n";
    immutable string isSetFuncDef = "\n" ~
        "function(Object obj) { \n" ~
            "    return false;\n" ~
            " }\n";
    immutable string isNullFuncDef = "\n" ~
        "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    return " ~ isNullCode ~ ";\n" ~
            " }\n";
    immutable string getObjectFuncDef = "null";
    immutable string setObjectFuncDef = "null";
    immutable string copyFuncDef =
        "\n" ~
            "function(Object to, Object from) { \n" ~
            "    " ~ entityClassName ~ " toentity = cast(" ~ entityClassName ~ ")to; \n" ~
            "    " ~ entityClassName ~ " fromentity = cast(" ~ entityClassName ~ ")from; \n" ~
            "    " ~ copyFieldCode ~ "\n" ~
            " }\n";
    immutable string getCollectionFuncDef =
        "\n" ~
            "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    assert(entity !is null);\n" ~
            "    return cast(Object[])" ~ propertyObjectGetCode ~ "; \n" ~
            " }\n";
    immutable string setCollectionFuncDef =
        "\n" ~
            "function(Object obj, Object[] value) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    " ~ propertyObjectSetCode ~ "\n" ~
            " }\n";
    immutable string setObjectDelegateFuncDef = "null";
    immutable string setCollectionDelegateFuncDef = !isLazy ? "null" :
    "\n" ~
        "function(Object obj, Object[] delegate() loader) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    " ~ getLazyPropertyObjectWriteCode!(T,m) ~ "\n" ~
            " }\n";
    immutable string isLoadedFuncDef = !isLazy ? "null" :
    "\n" ~
        "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    return " ~ getLazyPropertyLoadedCode!(T,m) ~ ";\n" ~
            " }\n";
    immutable string loaderContextFuncDef = !isLazy ? "null" :
    "\n" ~
        "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    return " ~ getLazyPropertyLoadedCode!(T, m, "loaderContext") ~ ";\n" ~
            " }\n";

    return "    new PropertyInfo(" ~
            quoteString(propertyName) ~ ", " ~
            quoteString(columnName) ~ ", " ~
            typeName ~ ", " ~
            format("%s",length) ~ ", " ~
            "false"  ~ ", " ~ // id
            "false"  ~ ", " ~ // generated
            quoteBool(nullable) ~ ", " ~
            unique ~ ", " ~
            "RelationType.ManyToMany, " ~
            quoteString(referencedEntityName)  ~ ", " ~
            "null, " ~ //referencedPropertyName
            readerFuncDef ~ ", " ~
            writerFuncDef ~ ", " ~
            getVariantFuncDef ~ ", " ~
            setVariantFuncDef ~ ", " ~
            isSetFuncDef ~ ", " ~
            isNullFuncDef ~ ", " ~
            copyFuncDef ~ ", " ~
            "null, " ~ // generatorFunc
            getObjectFuncDef ~ ", " ~
            setObjectFuncDef ~ ", " ~
            getCollectionFuncDef ~ ", " ~
            setCollectionFuncDef ~ ", " ~
            setObjectDelegateFuncDef ~ ", " ~
            setCollectionDelegateFuncDef ~ ", " ~
            isLoadedFuncDef ~ ", " ~
            quoteBool(isLazy) ~ ", " ~ // lazy
            "true" ~ ", " ~ // is collection
            joinTableCode ~ ", " ~
            loaderContextFuncDef ~
            ")";
}

/**
 * For a given class type `T` and property name `m`, determine the column prefix to add for an
 * embedded property. This is either the value from `Embedded.columnPrefix` or "". A bare
 * `@Embedded` (without parentheses, as in JPA) has no prefix.
 */
string getEmbeddedPropertyColumnPrefix(T : Object, string m)() {
  alias embeddedUDAs = getUDAs!(__traits(getMember, T, m), Embedded);
  static if (embeddedUDAs.length == 0) {
    return "";
  } else static if (embeddedUDAs.length == 1) {
    static if (is(embeddedUDAs[0] == Embedded)) {
      return ""; // the type itself, not an instance
    } else {
      return embeddedUDAs[0].columnPrefix;
    }
  } else {
    assert(false, "Only one `@Embedded` annotation is permitted per property.");
  }
}


/// generate source code for creation of Embedded definition
string getEmbeddedPropertyDef(T, immutable string m)() {
    immutable string referencedEntityName = getPropertyEmbeddedEntityName!(T,m);
    immutable string referencedClassName = getPropertyEmbeddedClassName!(T,m);
    immutable string entityClassName = fullyQualifiedName!T;
    immutable string propertyName = getPropertyName!(T,m);
    static assert (propertyName != null, "Cannot determine property name for member " ~ m ~ " of type " ~ T.stringof);
    static assert (!hasOneOfMemberAnnotations!(T, m, Column, Id, Generated, Generator, ManyToOne, ManyToMany, OneToOne), entityClassName ~ "." ~ propertyName ~ ": Embedded property cannot have Column, Id, Generated, OneToOne, ManyToOne, ManyToMany annotation");
    // Naming the property "id" implies that it is `@EmbeddedId`, unless the class has an `@Id` or `@EmbeddedId`
    // property or is itself `@Embeddable` (an embeddable has no key): the rule of simple properties (#111).
    immutable bool isIdPropertyName = propertyName == "id";
    immutable bool hasKeyAnnotation = hasMemberAnnotation!(T, m, EmbeddedId);
    immutable bool isId = !hasAnnotation!(T, Embeddable)
        && (hasKeyAnnotation || (isIdPropertyName && !hasAnyKeyPropertyAnnotation!T));
    // While embedded properties have no column themselves, they can have a prefix for embedded properties.
    immutable string columnName = getEmbeddedPropertyColumnPrefix!(T, m);  // getColumnName!(T, m);
    immutable length = getColumnLength!(T, m);
    immutable bool hasNull = hasMemberAnnotation!(T, m, Null);
    immutable bool hasNotNull = hasMemberAnnotation!(T, m, NotNull);
    immutable bool nullable = hasNull ? true : (hasNotNull ? false : true); //canColumnTypeHoldNulls!(T.m)
    immutable string unique = quoteString(getUniqueIndexName!(T, m));
    immutable string typeName = "new EntityType(cast(immutable TypeInfo_Class)" ~ entityClassName ~ ".classinfo, \"" ~ entityClassName ~ "\")"; //getColumnTypeName!(T, m)();
    immutable string propertyReadCode = getPropertyReadCode!(T,m);
    immutable string datasetReadCode = null; //getColumnTypeDatasetReadCode!(T,m)();
    immutable string propertyWriteCode = null; //getPropertyWriteCode!(T,m)();
    immutable string datasetWriteCode = null; //getColumnTypeDatasetWriteCode!(T,m)();
    immutable string propertyVariantSetCode = getEmbeddedPropertyVariantWriteCode!(T, m, referencedClassName); // getPropertyVariantWriteCode!(T,m)();
    immutable string propertyVariantGetCode = "Variant(" ~ propertyReadCode ~ " is null ? null : " ~ propertyReadCode ~ ")"; //getPropertyVariantReadCode!(T,m)();
    immutable string propertyObjectSetCode = getPropertyObjectWriteCode!(T,m, referencedClassName); // getPropertyVariantWriteCode!(T,m)();
    immutable string propertyObjectGetCode = propertyReadCode; //getPropertyVariantReadCode!(T,m)();
    // As a class, checking if not null is enough to determine if a key is set.
    immutable string isSetCode = "(" ~ propertyReadCode ~ " !is null)";// null; //getColumnTypeIsSetCode!(T,m)();
    immutable string isNullCode = propertyReadCode ~ " is null";
    immutable string copyFieldCode = getPropertyCopyCode!(T,m);
    //  pragma(msg, "property read: " ~ propertyReadCode);
    //  pragma(msg, "property write: " ~ propertyWriteCode);
    //  pragma(msg, "variant get: " ~ propertyVariantGetCode);
    immutable string readerFuncDef = "null";
    immutable string writerFuncDef = "null";
    immutable string getVariantFuncDef =
        "\n" ~
        "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    return " ~ propertyVariantGetCode ~ "; \n" ~
            " }\n";
    immutable string setVariantFuncDef =
        "\n" ~
        "function(Object obj, Variant value) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    " ~ propertyVariantSetCode ~ "\n" ~
            " }\n";
    immutable string isSetFuncDef = "\n" ~
        "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    return " ~ isSetCode ~ ";\n" ~
            " }\n";
    immutable string isNullFuncDef = "\n" ~
        "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    return " ~ isNullCode ~ ";\n" ~
            " }\n";
    immutable string getObjectFuncDef =
        "\n" ~
            "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    assert(entity !is null);\n" ~
            "    return " ~ propertyObjectGetCode ~ "; \n" ~
            " }\n";
    immutable string setObjectFuncDef =
        "\n" ~
            "function(Object obj, Object value) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    " ~ propertyObjectSetCode ~ "\n" ~
            " }\n";
    immutable string copyFuncDef =
        "\n" ~
            "function(Object to, Object from) { \n" ~
            "    " ~ entityClassName ~ " toentity = cast(" ~ entityClassName ~ ")to; \n" ~
            "    " ~ entityClassName ~ " fromentity = cast(" ~ entityClassName ~ ")from; \n" ~
            "    " ~ copyFieldCode ~ "\n" ~
            " }\n";

    return "    new PropertyInfo(" ~
            quoteString(propertyName) ~ ", " ~
            quoteString(columnName) ~ ", " ~
            typeName ~ ", " ~
            format("%s",length) ~ ", " ~
            quoteBool(isId) ~ ", " ~ // id
            "false, " ~ // generated
            quoteBool(nullable) ~ ", " ~
            unique ~ ", " ~
            "RelationType.Embedded, " ~
            quoteString(referencedEntityName)  ~ ", " ~
            "null, \n" ~
            readerFuncDef ~ ", " ~
            writerFuncDef ~ ", " ~
            getVariantFuncDef ~ ", " ~
            setVariantFuncDef ~ ", " ~
            isSetFuncDef ~ ", " ~
            isNullFuncDef ~ ", " ~
            copyFuncDef ~ ", " ~
            "null, " ~ // generatorFunc
            getObjectFuncDef ~ ", " ~
            setObjectFuncDef ~
            ")";
}

/// generate source code for creation of simple property definition
string getSimplePropertyDef(T, immutable string m)() {
    //getPropertyReferencedEntityName(
    immutable string entityClassName = fullyQualifiedName!T;
    immutable string propertyName = getPropertyName!(T,m);
    static assert (propertyName != null, "Cannot determine property name for member " ~ m ~ " of type " ~ T.stringof);
    static assert (!hasOneOfMemberAnnotations!(T, m, ManyToOne, OneToOne, ManyToMany), entityClassName ~ "." ~ propertyName ~ ": simple property cannot have OneToOne, ManyToOne, or ManyToMany annotation");
    immutable bool isIdPropertyName = propertyName == "id";
    immutable bool isEmbeddableClass = hasAnnotation!(T, Embeddable);
    immutable bool classHasKeyField = hasAnyKeyPropertyAnnotation!T;
    immutable string generatorCode = getGeneratorCode!(T, m);
    immutable bool hasKeyAnnotation = hasMemberAnnotation!(T, m, Id);
    // An embeddable has no key of its own, so @Id on its fields, as in a composite key class, has no effect (#169).
    immutable bool isId = !isEmbeddableClass && (hasKeyAnnotation || (isIdPropertyName && !classHasKeyField));
    // A key found by its name is generated by the database, unless its values come from a `@Generator` (#104).
    immutable bool isGenerated = hasMemberAnnotation!(T, m, Generated) || (!hasKeyAnnotation && isId && generatorCode == null);
    immutable string columnName = getColumnName!(T, m);
    static assert(!isEnumMember!(T, m) || !(isId || isGenerated),
        T.stringof ~ "." ~ m ~ ": an enum property can't be the @Id of an entity, or @Generated");
    static assert(!isGenerated || generatorCode == null, T.stringof ~ "." ~ m ~ ": You cannot mix @Generated and @Generator for the same property");
    immutable length = getColumnLength!(T, m)();
    immutable bool hasNull = hasMemberAnnotation!(T,m,Null);
    immutable bool hasNotNull = hasMemberAnnotation!(T,m,NotNull);
    immutable bool nullable = hasNull ? true : (hasNotNull ? false : isColumnTypeNullableByDefault!(T, m)); //canColumnTypeHoldNulls!(T.m)
    immutable string unique = quoteString(getUniqueIndexName!(T, m));
    immutable string typeName = getColumnTypeName!(T, m, length);
    immutable string propertyReadCode = getPropertyReadCode!(T,m);
    immutable string datasetReadCode = getColumnTypeDatasetReadCode!(T,m);
    immutable string propertyWriteCode = getPropertyWriteCode!(T,m);
    immutable string datasetWriteCode = getColumnTypeDatasetWriteCode!(T,m);
    immutable string propertyVariantSetCode = getPropertyVariantWriteCode!(T,m);
    immutable string propertyVariantGetCode = getPropertyVariantReadCode!(T,m);
    immutable string isSetCode = getColumnTypeIsSetCode!(T,m);
    immutable string isNullCode = getColumnTypeIsNullCode!(T,m);
    immutable string copyFieldCode = getPropertyCopyCode!(T,m);
    immutable string readerFuncDef = "\n" ~
        "function(Object obj, DataSetReader r, int index) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    " ~ propertyWriteCode ~ " \n" ~
            " }\n";
    // `entity` is only there for the typeof(entity.property) of an enum
    immutable string valueReaderFuncDef = "\n" ~
        "function Variant(DataSetReader r, int index) { \n" ~
            "    " ~ entityClassName ~ " entity; \n" ~
            "    return hibernated.metadata.propertyValueToVariant(" ~ getColumnTypeValueReadCode!(T, m)() ~ "); \n" ~
            " }\n";
    static if (isEnumMember!(T, m))
        immutable string enumWriterDef = ".withEnumWriter(function Variant(Variant value) { \n" ~
            "    " ~ entityClassName ~ " entity; \n" ~
            "    return Variant(hibernated.metadata.enumToColumn!(" ~ quoteBool(isEnumByName!(T, m)) ~
            ")(value.get!(hibernated.metadata.EnumOfType!(typeof(" ~ propertyReadCode ~ "))))); \n" ~
            " })";
    else
        immutable string enumWriterDef = "";
    immutable string writerFuncDef = "\n" ~
        "function(Object obj, DataSetWriter r, int index) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    " ~ datasetWriteCode ~ " \n" ~
            " }\n";
    immutable string getVariantFuncDef = "\n" ~
        "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    return " ~ propertyVariantGetCode ~ "; \n" ~
            " }\n";
    immutable string setVariantFuncDef = "\n" ~
        "function(Object obj, Variant value) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    " ~ propertyVariantSetCode ~ "\n" ~
            " }\n";
    immutable string isSetFuncDef = "\n" ~
            "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    return " ~ isSetCode ~ ";\n" ~
            " }\n";
    immutable string isNullFuncDef = "\n" ~
            "function(Object obj) { \n" ~
            "    " ~ entityClassName ~ " entity = cast(" ~ entityClassName ~ ")obj; \n" ~
            "    return " ~ isNullCode ~ ";\n" ~
            " }\n";
    immutable string copyFuncDef =
            "\n" ~
            "function(Object to, Object from) { \n" ~
            "    " ~ entityClassName ~ " toentity = cast(" ~ entityClassName ~ ")to; \n" ~
            "    " ~ entityClassName ~ " fromentity = cast(" ~ entityClassName ~ ")from; \n" ~
            "    " ~ copyFieldCode ~ "\n" ~
            " }\n";
    immutable string generatorFuncDef = generatorCode is null ? "null" :
            "\n" ~
            "function(Connection conn, const PropertyInfo property) { \n" ~
            "    return Variant(" ~ generatorCode ~ ");\n" ~
            "}\n";

    static assert (typeName != null, "Cannot determine column type for member " ~ m ~ " of type " ~ T.stringof);
    return "    (new PropertyInfo(" ~
            quoteString(propertyName) ~ ", " ~
            quoteString(columnName) ~ ", " ~
            typeName ~ ", " ~
            format("%s",length) ~ ", " ~
            quoteBool(isId)  ~ ", " ~
            quoteBool(isGenerated)  ~ ", " ~
            quoteBool(nullable) ~ ", " ~
            unique ~ ", " ~
            "RelationType.None, " ~
            "null, " ~
            "null, \n" ~
            readerFuncDef ~ ", " ~
            writerFuncDef ~ ", " ~
            getVariantFuncDef ~ ", " ~
            setVariantFuncDef ~ ", " ~
            isSetFuncDef ~ ", " ~
            isNullFuncDef ~ ", " ~
            copyFuncDef ~ ", " ~
            generatorFuncDef ~
            ")).withValueReader(" ~ valueReaderFuncDef ~ ")" ~ enumWriterDef;
}

/// creates "new PropertyInfo(...)" code to create property metadata for member m of class T
string getPropertyDef(T, string m)() {
    static if (hasMemberAnnotation!(T, m, Index)) {
        static assert(!isCollectionMember!(T, m) && !isEmbeddedObjectMember!(T, m),
            T.stringof ~ "." ~ m ~ ": @Index needs a property with a column; index the properties of an @Embedded object in its class");
        static assert(!hasMemberAnnotation!(T, m, OneToOne) || hasMemberAnnotation!(T, m, JoinColumn),
            T.stringof ~ "." ~ m ~ ": @Index needs a property with a column, but this @OneToOne has no @JoinColumn");
        return "(" ~ getUnindexedPropertyDef!(T, m)() ~ ").withIndex("
            ~ quoteString(getAnnotatedIndexName!(T, m, Index)) ~ ")";
    } else {
        return getUnindexedPropertyDef!(T, m)();
    }
}

private string getUnindexedPropertyDef(T, string m)() {
    immutable bool isObject = isObjectMember!(T, m);
    immutable bool isCollection = isCollectionMember!(T, m);
    immutable bool isEmbedded = isEmbeddedObjectMember!(T, m);
    // without this check such a property was silently mapped as @ManyToOne or as a plain column (#160)
    static assert(isEmbedded || isCollection || !hasOneOfMemberAnnotations!(T, m, Embedded, EmbeddedId),
            T.stringof ~ "." ~ m ~ ": @Embedded or @EmbeddedId property can be only class with @Embeddable annotation");
    immutable bool isOneToOne = hasMemberAnnotation!(T, m, OneToOne);
    immutable bool isManyToOne = hasMemberAnnotation!(T, m, ManyToOne);
    immutable bool isManyToMany = hasMemberAnnotation!(T, m, ManyToMany);
    immutable bool isOneToMany = hasMemberAnnotation!(T, m, OneToMany);
    immutable bool isSimple = isSupportedSimpleType!(T, m);
    static if (isSimple) {
        return getSimplePropertyDef!(T, m);
    } else static if (isObject) {
        static if (isOneToOne) {
            return getOneToOnePropertyDef!(T, m);
        } else static if (isEmbedded) {
            return getEmbeddedPropertyDef!(T, m);
        } else {
            // if no annotations on Object field, assume it is ManyToOne
            return getManyToOnePropertyDef!(T, m);
        }

    } else static if (isCollection) {
        static assert(!hasOneOfMemberAnnotations!(T, m, Embedded, EmbeddedId) && !isOneToOne && !isManyToOne, "Collection object array or LazyCollection! cannot be marked as @Embedded, @EmbeddedId, @OneToOne, or @ManyToOne");
        static if (isManyToMany) {
            return getManyToManyPropertyDef!(T, m);
        } else {
            // if no annotations on collection field, assume it is OneToMany
            return getOneToManyPropertyDef!(T, m);
        }
    }
}

/**
 * Given a class T, generate D code as a string that defines an `EntityInfo` object that describes
 * the class.
 */
string getEntityDef(T)() {
    string res;
    string generatedGettersSetters;

    string generatedEntityInfo;
    string generatedPropertyInfo;

    immutable string typeName = fullyQualifiedName!T;
    immutable bool isEntity = hasAnnotation!(T, Entity);

    //Don't require class level annotation. If no @Embeddable annotation, will treat as if there is @Entity annotation
    //static assert (hasOneOfAnnotations!(T, Entity, Embeddable), "Type " ~ typeName ~ " has neither @Entity nor @Embeddable annotation");
    static assert (!hasAnnotation!(T, Entity) || !hasAnnotation!(T, Embeddable), "Type " ~ typeName ~ " may not have both @Entity and @Embeddable at the same time");
    //pragma(msg, "Entity type name: " ~ typeName);

    immutable string entityName = getEntityName!T();
    immutable string tableName = getTableName!T();

    //pragma(msg, "preparing entity : " ~ entityName);

    static assert (entityName != null, "Type " ~ typeName ~ " has no Entity name specified");
    static assert (tableName != null, "Type " ~ typeName ~ " has no Table name specified");

    generatedEntityInfo ~= "new EntityInfo(";
    generatedEntityInfo ~= "\"" ~ entityName ~ "\", ";
    generatedEntityInfo ~= "\"" ~ tableName ~ "\", ";
    generatedEntityInfo ~= hasAnnotation!(T, Embeddable) ? "true," : "false,";
    generatedEntityInfo ~= "[\n";

    //pragma(msg, entityName ~ " : " ~ ((hasHibernatedEmbeddableAnnotation!T) ? "true," : "false,"));

    foreach (m; __traits(allMembers, T)) {
        //pragma(msg, m);

        static if (__traits(compiles, (typeof(__traits(getMember, T, m))))){

            // skip non-public members
            static if (__traits(getProtection, __traits(getMember, T, m)) == "public") {

                alias ti = typeof(__traits(getMember, T, m));

                // hasHibernatedPropertyAnnotation!(T, m) &&
                // automatically treat all public members of supported types as persistent
                immutable bool typeSupported = (isSupportedSimpleType!(T, m) || isObjectMember!(T, m) || isCollectionMember!(T, m));
                immutable bool isMainProp = isMainMemberForProperty!(T,m) && !hasMemberAnnotation!(T, m, Transient);
                //pragma( msg, entityName ~ ":" ~ tableName ~ "." ~ m ~ ": typeSupported: " ~ (typeSupported ? "true" : "false") ~ " isMainProp: " ~ (isMainProp ? "true" : "false") )
                // a member of another type (a struct, ...) isn't mapped: it mustn't claim to be embedded (#160)
                static assert(typeSupported || !isMainProp || !hasOneOfMemberAnnotations!(T, m, Embedded, EmbeddedId),
                        T.stringof ~ "." ~ m ~ ": @Embedded or @EmbeddedId property can be only class with @Embeddable annotation");
                static assert(!isMainProp || !hasMemberAnnotation!(T, m, Enumerated) || isEnumMember!(T, m),
                        T.stringof ~ "." ~ m ~ ": @Enumerated property must be an enum or a Nullable enum");
                static if (typeSupported && isMainProp) {

                    immutable string propertyDef = getPropertyDef!(T, m)();
                    //pragma(msg, propertyDef);

                    if (generatedPropertyInfo != null)
                        generatedPropertyInfo ~= ",\n";
                    generatedPropertyInfo ~= propertyDef;
                }
            }
        }
    }
    //pragma(msg, t);
    //pragma(msg, typeof(t));

    generatedEntityInfo ~= generatedPropertyInfo;
    generatedEntityInfo ~= "],";
    generatedEntityInfo ~= "" ~ typeName ~ ".classinfo";
    generatedEntityInfo ~= ")";

    //pragma(msg, "built entity : " ~ entityName);

    return generatedEntityInfo ~ "\n" ~ generatedGettersSetters;
}

template myPackageNamePrefix(alias T)
{
    static if (is(typeof(__traits(parent, T))))
        enum parent = myPackageNamePrefix!(__traits(parent, T));
    else
        enum string parent = null;

    static if (T.stringof.startsWith("package "))
        enum myPackageNamePrefix = (parent ? parent ~ '.' : "") ~ T.stringof[8 .. $] ~ ".";
    else static if (parent)
        enum myPackageNamePrefix = parent;
    else
        enum myPackageNamePrefix = "";
}

string generateImportFor(T)() {
    static if (T.stringof.startsWith("module ")) {
        return "import " ~ fullyQualifiedName!T ~ ";\n";
    } else {
        return "import " ~ myPackageNamePrefix!T ~ moduleName!T ~ ";\n";
    }
}

string entityListDef(T ...)() {
    string res;
    string imp;
    foreach(t; T) {
        string impcode = "";
        static if (t.stringof.startsWith("module ")) {
            impcode = "import " ~ fullyQualifiedName!t ~ ";\n";
        } else {
            impcode = generateImportFor!(t);
        }
        if (indexOf(imp, impcode) < 0)
            imp ~= impcode;
    }
    foreach(t; T) {
        //pragma(msg, t);
        static if (t.stringof.startsWith("module ")) {
            //pragma(msg, "is module");
            //pragma(msg, "Module passed as schema parameter: " ~ t.stringof);
            //pragma(msg, __traits(allMembers, t));
            foreach(tt; __traits(allMembers, t)) {
                //alias  ti;
                //pragma(msg, "Module member: " ~ (__traits(getMember, t, tt)).stringof);
                static if (__traits(compiles, isImplicitlyConvertible!((__traits(getMember, t, tt)), Object)) && isImplicitlyConvertible!((__traits(getMember, t, tt)), Object)) {
                    //pragma(msg, "checking member" ~ (__traits(getMember, t, tt)).stringof);
                    // import class metadata if class or any of its members has hibenrated annotation
                    static if (hasHibernatedClassOrPropertyAnnotation!(__traits(getMember, t, tt))) {
                        // class should not be marked as @Transient
                        static if (!hasAnnotation!(__traits(getMember, t, tt), Transient)) {
                            immutable string def = getEntityDef!(__traits(getMember, t, tt));
                            if (res.length > 0)
                                res ~= ",\n";
                            res ~= def;
                        }
                    }
                }
            }
        } else {
            //pragma(msg, "not module");
            static if (__traits(compiles, isImplicitlyConvertible!(t, Object)) && isImplicitlyConvertible!(t, Object)) {

                static assert(!hasAnnotation!(t, Transient), "Class " ~ t.stringof ~ " has @Transient annotation and cannot be used in metadata");

                // will be considered as @Entity if doesn't have @Embeddable annotation
                immutable string def = getEntityDef!t;

                //pragma(msg, def);

                if (res.length > 0)
                    res ~= ",\n";
                res ~= def;
            } else {
                    static assert(t.stringof ~ " cannot be passed as schema item");
            }
        }
    }
    string code =
        "shared static this() {\n" ~
        imp ~ // imports
        "    //writeln(\"starting static initializer\");\n" ~
        "    entities = [\n" ~ res ~ "];\n" ~
        "    EntityInfo [string] map;\n" ~
        "    EntityInfo [TypeInfo_Class] typemap;\n" ~
        "    foreach(e; entities) {\n" ~
        "        map[e.name] = e;\n" ~
        "        typemap[cast(TypeInfo_Class)e.classInfo] = e;\n" ~
        "    }\n" ~
        "    entityMap = map;\n" ~
        "    classMap = typemap;\n" ~
        "    //writeln(\"updating referenced entities\");\n" ~
        "    foreach(e; entities) {\n" ~
		"        //writefln( \"Entity:%s table:%s type:%s\", e.name, e.tableName, e.classInfo.name );\n" ~
        "        foreach(p; e._properties) {\n" ~
		"            //writefln( \"\tproperty:%s column:%s ref-entityname:%s ref-propertyname:%s \", p.propertyName, p.columnName, p.referencedEntityName, p.referencedPropertyName );\n" ~
        "            if (p.referencedEntityName !is null) {\n" ~
        "                //writeln(\"embedded entity \" ~ p.referencedEntityName);\n" ~
        "                enforceHelper!MappingException((p.referencedEntityName in map) !is null, \"referenced entity not found in schema: \" ~ p.referencedEntityName);\n" ~
        "                p._referencedEntity = map[p.referencedEntityName];\n" ~
        "                if (p.referencedPropertyName !is null) {\n" ~
        "                    //writeln(\"\t\tembedded entity property name \" ~ p.referencedPropertyName );\n" ~
        "                    //writefln(\"\t\tembedded entity._propertyMap: %s \", p._referencedEntity._propertyMap );\n" ~
        "                    enforceHelper!MappingException((p.referencedPropertyName in p._referencedEntity._propertyMap) !is null, \"embedded entity property not found in schema: \" ~ p.referencedEntityName);\n" ~
        "                    p._referencedProperty = p._referencedEntity._propertyMap[p.referencedPropertyName];\n" ~
        "                }\n" ~
        "            }\n" ~
        "        }\n" ~
        "    }\n" ~
        "    //writeln(\"finished static initializer\");\n" ~
        "}";
    //pragma(msg, "built entity list");
    return code;
}

abstract class SchemaInfo : EntityMetaData {

    override @property size_t length() const {
        return getEntityCount();
    }
    override const(EntityInfo) opIndex(int index) const {
        return getEntity(index);
    }
    override const(EntityInfo) opIndex(string entityName) const {
        return findEntity(entityName);
    }

    override const(PropertyInfo) opIndex(string entityName, string propertyName) const {
        return findEntity(entityName).findProperty(propertyName);
    }

    override public Variant getPropertyValue(Object obj, string propertyName) const {
        return findEntityForObject(obj).getPropertyValue(obj, propertyName);
    }

    override public void setPropertyValue(Object obj, string propertyName, Variant value) const {
        findEntityForObject(obj).setPropertyValue(obj, propertyName, value);
    }

    private void appendCommaDelimitedList(ref string buf, string data) const {
        if (data.length == 0)
            return; // an embedded object whose only fields are unset @Generated ones (#172)
        if (buf.length != 0)
            buf ~= ", ";
        buf ~= data;
    }

    /// The embedded object of property `pi` in `obj`, or a new one when it is null: which columns are written
    /// depends on its values (unset `@Generated` ones are left out), so column lists need it, too (#172).
    private static Object embeddedObject(const PropertyInfo pi, Object obj) {
        Object em = pi.getObjectFunc(obj);
        return em is null ? pi.referencedEntity.createEntity() : em;
    }

    /**
     * Whether `columnName` is a column of the `@EmbeddedId` of `ei`. A `@ManyToOne` or `@OneToOne` that
     * shares such a column as its join column doesn't write it: inserts write it with the key (listing it
     * twice is an error on some databases), and updates leave the key alone (the WHERE clause matches it;
     * the relation would overwrite it with its own value or NULL, and ClickHouse refuses to update
     * sorting-key columns). The key's value wins: a related entity whose key differs from it is not
     * stored, and loading the entity again gives the one the key column refers to.
     */
    package static bool isEmbeddedKeyColumn(const EntityInfo ei, string columnName) {
        auto key = ei.getKeyProperty();
        if (key is null || !key.embedded)
            return false;
        foreach (kpi; key.referencedEntity)
            if (key.embeddedColumnName(kpi) == columnName)
                return true;
        return false;
    }

    /**
     * For an `UPDATE <table> SET field1=?, field2=?, ...` parameterized query, list the updatable fields.
     * Each field is set to `?`, which must be set as a positional query parameter.
     *
     * TODO: Replace this with a generic function that writes columns to a query given a column
     * filter and a column outputter.
     */
    public string getAllFieldListForUpdate(
            Object obj, Dialect dialect, const EntityInfo ei, bool exceptKey = false,
            string columnPrefix="") const {
        string query;
        foreach(pi; ei) {
            // TODO: Exclude non-updatable columns like @Column(updatable=false)
            if ((pi.key && exceptKey) || (pi.generated && !pi.isSetFunc(obj)))
                continue;
            if (pi.embedded) {
                auto emei = pi.referencedEntity;
                appendCommaDelimitedList(query, getAllFieldListForUpdate(embeddedObject(pi, obj), dialect, emei, exceptKey, pi.columnName == "" ? "" : pi.columnName ~ "_"));
            } else if (pi.oneToOne || pi.manyToOne) {
                if (pi.columnName != null && !isEmbeddedKeyColumn(ei, pi.columnName)) {
                    // read FK column
                    appendCommaDelimitedList(query, dialect.quoteIfNeeded(pi.columnName) ~ "=?");
                }
            } else if (pi.oneToMany || pi.manyToMany) {
                // skip
            } else {
                appendCommaDelimitedList(query, dialect.quoteIfNeeded(columnPrefix ~ pi.columnName) ~ "=?");
            }
        }
        return query;
    }

    // For an `INSERT INTO <table> (field1, field2, ...) VALUES (...), (...), ...` query, list the
    // fields to be inserted.
    public string getAllFieldListForInsert(
            Object obj, Dialect dialect, const EntityInfo ei, bool exceptKey = false,
            string columnPrefix="") const {
        string query;
        foreach(pi; ei) {
            // TODO: Exclude non-insertable columns like @Column(insertable=false).
            if ((pi.key && exceptKey) || (pi.generated && !pi.isSetFunc(obj)))
                continue;
            if (pi.embedded) {
                auto emei = pi.referencedEntity;
                appendCommaDelimitedList(query, getAllFieldListForInsert(embeddedObject(pi, obj), dialect, emei, exceptKey, pi.columnName == "" ? "" : pi.columnName ~ "_"));
            } else if (pi.oneToOne || pi.manyToOne) {
                if (pi.columnName != null && !isEmbeddedKeyColumn(ei, pi.columnName)) {
                    // read FK column
                    appendCommaDelimitedList(query, dialect.quoteIfNeeded(pi.columnName));
                }
            } else if (pi.oneToMany || pi.manyToMany) {
                // skip
            } else {
                appendCommaDelimitedList(query, dialect.quoteIfNeeded(columnPrefix ~ pi.columnName));
            }
        }
        return query;
    }

    override public string getAllFieldList(Dialect dialect, const EntityInfo ei, bool exceptKey = false, string columnPrefix="") const {
        string query;
        foreach(pi; ei) {
            if (pi.key && exceptKey)
                continue;
            if (pi.embedded) {
                auto emei = pi.referencedEntity;
                appendCommaDelimitedList(query, getAllFieldList(dialect, emei, exceptKey, pi.columnName == "" ? "" : pi.columnName ~ "_"));
            } else if (pi.oneToOne || pi.manyToOne) {
                if (pi.columnName != null) {
                    // read FK column
                    appendCommaDelimitedList(query, dialect.quoteIfNeeded(pi.columnName));
                }
            } else if (pi.oneToMany || pi.manyToMany) {
                // skip
            } else {
                appendCommaDelimitedList(query, dialect.quoteIfNeeded(columnPrefix ~ pi.columnName));
            }
        }
        return query;
    }

    override public int getFieldCount(const EntityInfo ei, bool exceptKey) const {
        int count = 0;
        foreach(pi; ei) {
            if (pi.key && exceptKey)
                continue;
            if (pi.embedded) {
                auto emei = pi.referencedEntity;
                count += getFieldCount(emei, exceptKey);
            } else if (pi.oneToOne || pi.manyToOne) {
                if (pi.columnName != null) {
                    // read FK column
                    count++;
                }
            } else if (pi.oneToMany || pi.manyToMany) {
                // skip
            } else {
                count++;
            }
        }
        return count;
    }

    /**
     * For an SQL query of the form `INSERT INTO <table> (col1, col2, ...) VALUES (val1, val2, ...)`,
     * creates a list of values that match the inserted columns.
     *
     * TODO: Replace this with a generic function that writes columns to a query given a property
     * filter and a column outputter.
     */
    public string getAllFieldPlaceholderList(Object obj, const EntityInfo ei, bool exceptKey = false) const {
        string query;
        foreach(pi; ei) {
            // TODO: Exclude non-updatable columns like @Column(insertable=false)
            if ((pi.key && exceptKey) || (pi.generated && !pi.isSetFunc(obj)))
                continue;
            if (pi.embedded) {
                auto emei = pi.referencedEntity;
                appendCommaDelimitedList(query, getAllFieldPlaceholderList(embeddedObject(pi, obj), emei));
            } else if (pi.oneToOne || pi.manyToOne) {
                if (pi.columnName != null && !isEmbeddedKeyColumn(ei, pi.columnName)) {
                    // read FK column
                    appendCommaDelimitedList(query, "?");
                }
            } else if (pi.oneToMany || pi.manyToMany) {
                // skip
            } else {
                appendCommaDelimitedList(query, "?");
            }
        }
        return query;
    }

    override public string getAllFieldList(Dialect dialect, string entityName, bool exceptKey) const {
        return getAllFieldList(dialect, findEntity(entityName), exceptKey);
    }

    override public int readAllColumns(Object obj, DataSetReader r, int startColumn) const {
        auto ei = findEntityForObject(obj);
        int columnCount = 0;
        foreach(pi; ei) {
            if (pi.embedded) {
                auto emei = pi.referencedEntity;
                Object em = emei.createEntity();
                int columnsRead = readAllColumns(em, r, startColumn + columnCount);
                pi.setObjectFunc(obj, em);
                columnCount += columnsRead;
            } else if (pi.oneToOne || pi.manyToOne) {
                if (pi.columnName !is null) {
                    Variant fk = r.getVariant(startColumn + columnCount);
                    // TODO: use FK
                    columnCount++;
                } else {
                    // TODO: plan reading
                }
            } else if (pi.oneToMany || pi.manyToMany) {
                // skip
            } else {
                pi.readFunc(obj, r, startColumn + columnCount);
                columnCount++;
            }
        }
        return columnCount;
    }

    // TODO: Replace this with a generic function that writes values to a PreparedStatement given a
    // property filter and a property outputter.
    override public int writeAllColumns(Object obj, DataSetWriter w, int startColumn, bool exceptKey = false) const {
        auto ei = findEntityForObject(obj);
        //writeln(ei.name ~ ".writeAllColumns");
        int columnCount = 0;
        foreach(pi; ei) {
            // TODO: Exclude non-updatable or non-insertable columns.
            if ((pi.key && exceptKey) || (pi.generated && !pi.isSetFunc(obj)))
                continue;
            if (pi.embedded) {
                auto emei = pi.referencedEntity;
                //writeln("getting embedded entity " ~ emei.name);
                assert(pi.getObjectFunc !is null, "No getObjectFunc defined for embedded entity " ~ emei.name);
                Object em = embeddedObject(pi, obj);
                assert(em !is null, "embedded object is null");
                //writeln("writing embedded entity " ~ emei.name);
                int columnsWritten = writeAllColumns(em, w, startColumn + columnCount);
                //writeln("written");
                columnCount += columnsWritten;
            } else if (pi.oneToOne || pi.manyToOne) {
                if (pi.columnName !is null && !isEmbeddedKeyColumn(ei, pi.columnName)) {
                    Object objFunc = pi.getObjectFunc(obj);
                    if (objFunc is null) {
                        w.setNull(startColumn + columnCount);
                    } else {
                        //writeln("setting ID column for property " ~ pi.entity.name ~ "." ~ pi.propertyName);
                        //if (pi.lazyLoad)
                        //    writeln("property has lazy loader");
                        //writeln("reading ID variant " ~ pi.propertyName ~ " from object");
                        Variant id = pi.referencedEntity.getKey(objFunc);
                        //writeln("setting parameter " ~ to!string(startColumn + columnCount));
                        w.setVariant(startColumn + columnCount, id);
                    }
                    columnCount++;
                }
                // skip
            } else if (pi.oneToMany || pi.manyToMany) {
                // skip
            } else {
                pi.writeFunc(obj, w, startColumn + columnCount);
                columnCount++;
            }
        }
        return columnCount;
    }

    override public string generateFindAllForEntity(Dialect dialect, string entityName) const {
        auto ei = findEntity(entityName);
        return "SELECT " ~ getAllFieldList(dialect, ei) ~ " FROM " ~ dialect.quoteIfNeeded(ei.tableName);
    }

    /// Create a parameterized SQL SELECT statement matching only the primary-key(s) of the given entity type.
    override public string generateFindByPkForEntity(Dialect dialect, const EntityInfo ei) const {
        string query = "SELECT " ~ getAllFieldList(dialect, ei) ~ " FROM " ~ dialect.quoteIfNeeded(ei.tableName) ~ " WHERE ";
        // If there is a compound primary key, match all columns of the primary key.
        if (ei.getKeyProperty().relation == RelationType.Embedded) {
            auto embeddedEntityInfo = ei.getKeyProperty().referencedEntity;
            bool isFirst = true;
            foreach (propertyInfo; embeddedEntityInfo) {
                if (isFirst) {
                    isFirst = false;
                } else {
                    query ~= " AND ";
                }
                query ~= dialect.quoteIfNeeded(ei.getKeyProperty().embeddedColumnName(propertyInfo)) ~ "= ?";
            }
        }
        // Otherwise, match the single column of the primary key.
        else {
            query ~= dialect.quoteIfNeeded(ei.keyProperty.columnName) ~ " = ?";
        }
        return query;
    }

    /// Returns an SQL query to insert all columns aside from the key, as is the case when
    /// calling `Session.save(Object)` and the key, the `@Id` column, is set.
    override public string generateInsertAllFieldsForEntity(Object obj, Dialect dialect, const EntityInfo ei) const {
        return "INSERT INTO " ~ dialect.quoteIfNeeded(ei.tableName) ~ "(" ~ getAllFieldListForInsert(obj, dialect, ei)
                ~ ") VALUES (" ~ getAllFieldPlaceholderList(obj, ei) ~ ")";
    }

    /// Returns an SQL query to insert all columns aside from the key, as is the case when
    /// calling `Session.save(Object)` and the key, the `@Id` column, is not set.
    override public string generateInsertNoKeyForEntity(Object obj, Dialect dialect, const EntityInfo ei) const {
        return "INSERT INTO " ~ dialect.quoteIfNeeded(ei.tableName) ~ "(" ~ getAllFieldListForInsert(obj, dialect, ei, true)
                ~ ") VALUES (" ~ getAllFieldPlaceholderList(obj, ei, true) ~ ")";
    }

    /// Generates an update query for a dialect-specific PreparedStatement.
    override public string generateUpdateForEntity(Object obj, Dialect dialect, const EntityInfo ei) const {
        const string columns = getAllFieldListForUpdate(obj, dialect, ei, true);
        if (columns.length == 0)
            return null;
        string query = dialect.getUpdatePrefix(dialect.quoteIfNeeded(ei.tableName)) ~ columns ~ " WHERE ";
        if (ei.getKeyProperty().relation == RelationType.Embedded) {
            auto embeddedEntityInfo = ei.getKeyProperty().referencedEntity;
            bool isFirst = true;
            foreach (propertyInfo; embeddedEntityInfo) {
                if (isFirst) {
                    isFirst = false;
                } else {
                    query ~= " AND ";
                }
                query ~= dialect.quoteIfNeeded(ei.getKeyProperty().embeddedColumnName(propertyInfo)) ~ "=?";
            }
        } else {
            query ~= dialect.quoteIfNeeded(ei.getKeyProperty().columnName) ~ "=?";
        }
        return query ~ dialect.getUpdateSuffix();
    }

    override public string generateFindByPkForEntity(Dialect dialect, string entityName) const {
        return generateFindByPkForEntity(dialect, findEntity(entityName));
    }

    override public string generateInsertAllFieldsForEntity(Object obj, Dialect dialect, string entityName) const {
        return generateInsertAllFieldsForEntity(obj, dialect, findEntity(entityName));
    }
}

class SchemaInfoImpl(T...) : SchemaInfo {
    __gshared EntityInfo [string] entityMap;
    __gshared EntityInfo [] entities;
    __gshared EntityInfo [TypeInfo_Class] classMap;

    //import htestmain;
    //pragma(msg, entityListDef!(T)());
    mixin(entityListDef!(T)());

    override public int getEntityCount() const { return cast(int)entities.length; }

    override public const(EntityInfo[]) getEntities() const  { return entities; }
    override public const(EntityInfo[string]) getEntityMap() const  { return entityMap; }
    override public const(EntityInfo [TypeInfo_Class]) getClassMap() const  { return classMap; }

    override int opApply(int delegate(ref const EntityInfo) dg) const {
        int result = 0;
        for (int i = 0; i < entities.length; i++) {
            result = dg(entities[i]);
            if (result) break;
        }
        return result;
    }

    override public const(EntityInfo) findEntity(string entityName) const  {
        enforceHelper!MappingException((entityName in entityMap) !is null, "Cannot find entity by name " ~ entityName);
        return entityMap[entityName];
    }

    override public const(EntityInfo) findEntity(TypeInfo_Class entityClass) const {
        enforceHelper!MappingException((entityClass in classMap) !is null, "Cannot find entity by class " ~ entityClass.toString());
        return classMap[entityClass];
    }

    override public const(EntityInfo) getEntity(int entityIndex) const {
        enforceHelper!MappingException(entityIndex >= 0 && entityIndex < entities.length, "Invalid entity index " ~ to!string(entityIndex));
        return entities[entityIndex];
    }

    override public Object createEntity(string entityName) const {
        enforceHelper!MappingException((entityName in entityMap) !is null, "Cannot find entity by name " ~ entityName);
        return entityMap[entityName].createEntity();
    }

    override public const(EntityInfo) findEntityForObject(Object obj) const {
        enforceHelper!MappingException((obj.classinfo in classMap) !is null, "Cannot find entity by class " ~ obj.classinfo.toString());
        return classMap[obj.classinfo];
    }
    /// Checks that a column which both sides of a `@ManyToMany` name refers to the same table for both.
    private static void checkJoinTable(const PropertyInfo p, const JoinTableInfo other) {
        const t = p.joinTable;
        if (t.thisEntity is t.otherEntity && other.thisEntity is t.thisEntity && other.otherEntity is t.thisEntity) {
            // a second relation of a class to itself, unless it's the other direction of the same one (#183)
            static bool same(string a, string b) { return icmp(a, b) == 0; } // for the database, too
            enforceHelper!MappingException(!same(t.column1, other.column1) || !same(t.column2, other.column2),
                "@ManyToMany " ~ p.entity.name ~ "." ~ p.propertyName ~ ": another property has the same columns of table "
                ~ t.tableName ~ ". The first column refers to the object with the property: swap the columns for the other direction.");
            enforceHelper!MappingException(same(t.column1, other.column2) && same(t.column2, other.column1),
                "@ManyToMany " ~ p.entity.name ~ "." ~ p.propertyName ~ ": table " ~ t.tableName
                ~ " already belongs to another relation, with the columns " ~ other.column1 ~ " and " ~ other.column2
                ~ ". Give the names: @ManyToMany(joinTableName, joinColumn1, joinColumn2)");
        }
        void check(string column, const EntityInfo entity, string otherColumn, const EntityInfo otherEntity) {
            enforceHelper!MappingException(column != otherColumn || entity.tableName == otherEntity.tableName,
                "@ManyToMany " ~ p.entity.name ~ "." ~ p.propertyName ~ ": column " ~ column ~ " of table " ~ t.tableName
                ~ " refers to " ~ entity.name ~ " here, but to " ~ otherEntity.name
                ~ " on the other side. The first column refers to the class with the property: swap the columns on one side.");
        }
        check(t.column1, t.thisEntity, other.column1, other.thisEntity);
        check(t.column1, t.thisEntity, other.column2, other.otherEntity);
        check(t.column2, t.otherEntity, other.column1, other.thisEntity);
        check(t.column2, t.otherEntity, other.column2, other.otherEntity);
    }
    /// Checks that no two references of `e` have the same column: INSERT would name it twice, which MySQL refuses,
    /// while SQLite silently keeps only one value (#216). They may share a column of the `@EmbeddedId`, which only
    /// the key writes. Names are compared exactly: they are case-sensitive on ClickHouse.
    private static void checkJoinColumns(const EntityInfo e) {
        string[string] references; // property names by column
        foreach (p; e) {
            if (!(p.manyToOne || p.oneToOne) || p.columnName is null || isEmbeddedKeyColumn(e, p.columnName))
                continue;
            if (auto other = p.columnName in references)
                throw new MappingException(e.name ~ "." ~ *other ~ " and " ~ e.name ~ "." ~ p.propertyName
                    ~ " have the same column " ~ p.columnName ~ ". Give each a column of its own: @JoinColumn(\"name\"),"
                    ~ " or @JoinColumn alone for a name made from the property's");
            references[p.columnName] = p.propertyName;
        }
    }
    this() {
        JoinTableInfo[string] joinTables;
        // update entity._metadata reference
        foreach(e; entities) {
            e._metadata = this;
            checkJoinColumns(e);
            int columnOffset = 0;
            foreach(p; e._properties) {
                if (p.manyToMany) {
                    p.updateJoinTable();
                    if (auto other = p.joinTable.tableName in joinTables)
                        checkJoinTable(p, *other);
                    else
                        joinTables[p.joinTable.tableName] = p._joinTable;
                } else if (p.oneToMany) {
                    enforceHelper!MappingException(p.referencedProperty.manyToOne && p.referencedProperty.referencedEntity is e,
                        "@OneToMany " ~ e.name ~ "." ~ p.propertyName ~ ": " ~ p.referencedEntityName ~ "."
                        ~ p.referencedPropertyName ~ " isn't a @ManyToOne reference to " ~ e.name);
                }
                p._columnOffset = columnOffset;
                if (p.embedded) {
                    auto emei = p.referencedEntity;
                    columnOffset += e.metadata.getFieldCount(emei, false);
                } else if (p.oneToOne || p.manyToOne) {
                    if (p.columnName != null) {
                        // read FK column
                        columnOffset++;
                    }
                } else if( p.manyToMany || p.oneToMany ) {
                    //manyToMany and oneToMany do NOT have a column in the table.
                } else {
                    columnOffset++;
                }
            }
        }
    }
}

/// information about DB structure generated from HibernateD entity metadata
class DBInfo {
    Dialect dialect;
    EntityMetaData metaData;
    bool hasCircularRefs;

    this(Dialect dialect, EntityMetaData metaData) {
        this.dialect = dialect;
        this.metaData = metaData;

        foreach(entity; metaData) {
            if (!entity.embeddable)
                add(new TableInfo(this, entity));
        }
        sortTables();
        resolveIndexNames();
    }

    /// PostgreSQL and SQLite want index names that no other index or table uses. A name given to several indexes (a base
    /// class shares its annotations with every entity) becomes `<table>_<name>`; where a chosen name is still taken, it
    /// gets a hash of its table and column. The result doesn't depend on the order of the tables.
    private void resolveIndexNames() {
        static string key(string name, const Dialect dialect) {
            return plainIdentifier(name, dialect).toLower;
        }
        int[string] countUses() {
            int[string] uses;
            foreach(table; tables) {
                uses[key(table.tableName, dialect)]++;
                foreach(index; table.indexes)
                    if (index.hasOwnIndex)
                        uses[key(index.ownName, dialect)]++;
            }
            return uses;
        }
        auto uses = countUses();
        foreach(table; tables)
            foreach(index; table.indexes)
                if (index.hasOwnIndex && !index.chosenName && uses[key(index.ownName, dialect)] > 1)
                    table.chooseIndexName(index, index.ownName, index.columnNames[0]);
        uses = countUses();
        foreach(table; tables)
            foreach(index; table.indexes)
                if (index.hasOwnIndex && index.chosenName && uses[key(index.ownName, dialect)] > 1)
                    index.ownName = limitIndexName(index.ownName, table.tableName, index.columnNames[0], true);
    }

    TableInfo[] tables;
    TableInfo[string] tableNameMap;
    TableInfo get(string tableName) {
        TableInfo res = find(tableName);
        enforceHelper!HibernatedException(res !is null, "table " ~ tableName ~ " is not found in schema");
        return res;
    }
    TableInfo find(string tableName) {
        if ((tableName in tableNameMap) is null)
            return null;
        return tableNameMap[tableName];
    }
    void add(TableInfo table) {
        enforceHelper!HibernatedException((table.tableName in tableNameMap) is null, "duplicate table " ~ table.tableName ~ " in schema");
        tables ~= table;
        tableNameMap[table.tableName] = table;
    }
    private static bool[string] arrayToMap(string[] keys) {
        bool[string] res;
        if (keys !is null) {
            foreach(key; keys)
                res[key] = true;
        }
        return res;
    }

    /// drop and/or create tables and indexes in DB using specified connection
    ///
    /// A created table gets the indexes of its `@UniqueKey` and `@Index` properties (#37, #28); if one can't be created, the new table is
    /// dropped again, so that the next call doesn't take it for complete. A table that exists already is left as it is,
    /// without them. Foreign keys are not created: see `getCreateForeignKeySQL`.
    ///
    /// Dropping isn't atomic: when a statement fails, e.g. because a table outside the schema refers to one of these,
    /// tables dropped before it stay dropped, and on MySQL tables that refer to each other have lost the foreign keys
    /// between them.
    void updateDBSchema(Connection conn, bool dropTables, bool createTables) {
        assert(dropTables || createTables);
        string[] existingTables = getExistingTables(conn);
        string[] batch;
        if (dropTables)
            batch ~= getDropTableSQL(existingTables);
        try {
            Statement stmt = conn.createStatement();
            scope(exit) stmt.close();
            if (dropTables && hasCircularRefs)
                batch = getDropExistingForeignKeysSQL(stmt, existingTables) ~ batch;
            foreach(sql; batch) {
                stmt.executeUpdate(sql);
            }
            if (createTables) {
                const kept = arrayToMap(dropTables ? null : existingTables);
                foreach(table; tables)
                    if ((table.tableName in kept) is null)
                        createTable(stmt, table);
            }
        } catch (Exception e) {
            throw new HibernatedException(e);
        }
    }

    private static void createTable(Statement stmt, TableInfo table) {
        immutable createTableSQL = table.getCreateTableSQL();
        trace("Generating table SQL: ", createTableSQL);
        stmt.executeUpdate(createTableSQL);
        try {
            foreach(index; table.indexes)
                foreach(sql; index.getCreateOwnIndexSQL())
                    stmt.executeUpdate(sql);
        } catch (Exception e) {
            if (collectException(stmt.executeUpdate(table.getDropTableSQL())) !is null) {
                // the error of the index is the one to report, but the next call would take this table for complete
                auto incomplete = new HibernatedException(e);
                incomplete.msg = "Table " ~ table.tableName ~ " was created without all of its indexes, and dropping"
                    ~ " it again failed. Drop it before the next updateDBSchema, which would keep it as it is: " ~ e.msg;
                throw incomplete;
            }
            throw e;
        }
    }

    /// Statements that drop the foreign keys that exist between these tables, where the dialect needs that before
    /// it can drop tables that refer to each other (#174). Which ones exist must be looked up: `updateDBSchema`
    /// doesn't create them.
    private string[] getDropExistingForeignKeysSQL(Statement stmt, string[] existingTables) {
        string query = existingTables.length > 0 ? dialect.getDropForeignKeysQuery(existingTables) : null;
        if (query is null)
            return null;
        string[] res;
        ResultSet rs = stmt.executeQuery(query);
        scope(exit) rs.close();
        while (rs.next())
            res ~= rs.getString(1);
        return res;
    }

    string[] getExistingTables(Connection conn) {
        string[] res;
        try {
            Statement stmt = conn.createStatement();
            scope(exit) stmt.close();
            foreach(table; tables) {
                string sql = dialect.getCheckTableExistsSQL(table.tableName);
                ResultSet rs = stmt.executeQuery(sql);
                scope(exit)rs.close();
                if (rs.next())
                    res ~= table.tableName;
            }
        } catch (Exception e) {
            throw new HibernatedException(e);
        }
        return res;
    }
    string[] getCreateTableSQL(string[] existingTables = null) {
        auto map = arrayToMap(existingTables);
        string[] res;
        foreach(table; tables) {
            if (existingTables is null || (table.tableName in map) is null) {
                string createTableSQL = table.getCreateTableSQL();
                trace("Generating table SQL: ", createTableSQL);
                res ~= createTableSQL;
            }
        }
        return res;
    }
    /// Statements for all indexes and foreign keys. `updateDBSchema` creates the indexes itself: to add only the
    /// foreign keys after it, use `getCreateForeignKeySQL`.
    string[] getCreateIndexSQL(string[] existingTables = null) {
        auto map = arrayToMap(existingTables);
        string[] res;
        foreach(table; tables) {
            if (existingTables is null || (table.tableName in map) is null)
                res ~= table.getCreateIndexSQL();
        }
        return res;
    }
    /// Like `getCreateIndexSQL`, but only the indexes of `@UniqueKey` and `@Index`, or only the foreign keys.
    string[] getCreateColumnIndexSQL(string[] existingTables = null) {
        return getIndexSQL(existingTables, index => index.getCreateOwnIndexSQL());
    }
    /// ditto
    string[] getCreateForeignKeySQL(string[] existingTables = null) {
        return getIndexSQL(existingTables, index => index.getCreateForeignKeySQL());
    }
    private string[] getIndexSQL(string[] existingTables, string[] delegate(IndexInfo) statements) {
        auto map = arrayToMap(existingTables);
        string[] res;
        foreach(table; tables)
            if (existingTables is null || (table.tableName in map) is null)
                foreach(index; table.indexes)
                    res ~= statements(index);
        return res;
    }
    /// Statements that drop these tables, or those of them in `existingTables`. On MySQL they fail for tables that refer
    /// to each other through foreign keys: those keys must be dropped first, which `updateDBSchema` does.
    string[] getDropTableSQL(string[] existingTables = null) {
        auto map = arrayToMap(existingTables);
        string[] res;
        string[] names;
        foreach(table; tables) {
            if (existingTables is null || (table.tableName in map) !is null) {
                res ~= table.getDropTableSQL();
                names ~= table.tableName;
            }
        }
        // no order of single drops works for tables that refer to each other (#174)
        return hasCircularRefs && names.length > 0 ? dialect.getDropCircularTablesSQL(names) : res;
    }
    TableInfo opIndex(string tableName) {
        TableInfo ti = find(tableName);
        enforceHelper!HibernatedException(ti !is null, "Table " ~ tableName ~ " is not found in schema");
        return ti;
    }
    private static TableInfo[] addTableSorted(TableInfo[] list, TableInfo table) {
        TableInfo[] head;
        TableInfo[] tail;
        if (list.length == 0) {
            // trivial
            return [table];
        } else {
            foreach(ti; list) {
                if (ti.references(table))
                    tail ~= ti;
                else
                    head ~= ti;
            }
            return head ~ [table] ~ tail;
        }
    }
    private void sortTables() {
        TableInfo[] list;
        foreach(table; tables) {
            list = addTableSorted(list, table);
        }
        tables = list;
        hasCircularRefs = hasCircularReferences();
        if (hasCircularRefs) {
            warning("has circular references");
        }
    }
    private bool hasCircularReferences() {
        for (int i=0; i<tables.length; i++)
            for (int j=i + 1; j<tables.length; j++)
                if (tables[i].references(tables[j]))
                    return true;
        return false;
    }
}

/// An identifier for an index chosen from the names of a table and a column: at most 63 bytes (PostgreSQL cuts longer
/// names, MySQL refuses more than 64 characters), with a hash of both names when it is cut or `withHash` is set.
private string limitIndexName(string name, string tableName, string columnName, bool withHash = false) {
    import std.digest : LetterCase, toHexString;
    import std.digest.md : md5Of;

    enum maxLength = 63;
    if (name.length <= maxLength && !withHash)
        return name;
    immutable hash = md5Of(tableName ~ "\0" ~ columnName);
    immutable string suffix = "_" ~ toHexString!(LetterCase.lower)(hash)[0 .. 8].idup;
    size_t end = name.length;
    if (end > maxLength - suffix.length) {
        end = maxLength - suffix.length;
        while (end > 0 && (name[end] & 0xC0) == 0x80) // not inside a UTF-8 sequence
            end--;
    }
    return name[0 .. end] ~ suffix;
}

/// `name` as a part of an identifier that needs no quotes: `"user-data"` gives `user_data`.
private string plainIdentifier(string name, const Dialect dialect) {
    if (name.length > 2 && name[0] == dialect.openQuote)
        name = name[1 .. $ - 1];
    char[] res;
    foreach (char c; name)
        res ~= c >= 0x80 || std.ascii.isAlphaNum(c) || c == '_' ? c : '_';
    return res.idup;
}

/// information about table in DB
class TableInfo {
    DBInfo schema;
    string tableName;
    const EntityInfo entity;
    const EntityInfo entity2;
    ColumnInfo[] columns;
    ColumnInfo[string] columnNameMap;
    IndexInfo[] indexes;
    const string pkDef;

    this(DBInfo schema, const EntityInfo entity, const EntityInfo entity2, const JoinTableInfo joinTable) {
        this.schema = schema;
        this.tableName = joinTable.tableName;
        this.entity = entity;
        this.entity2 = entity;
        ColumnInfo c1;
        ColumnInfo c2;
        assert(joinTable.column1 !is null);
        assert(joinTable.column2 !is null);
        assert(entity !is null);
        assert(entity2 !is null);
        assert(joinTable.thisEntity !is null);
        assert(joinTable.otherEntity !is null);
        if (joinTable.column1 < joinTable.column2) {
            c1 = new ColumnInfo(this, joinTable.column1, entity);
            c2 = new ColumnInfo(this, joinTable.column2, entity2);
        } else {
            c2 = new ColumnInfo(this, joinTable.column1, entity);
            c1 = new ColumnInfo(this, joinTable.column2, entity2);
        }
        addColumn(c1);
        addColumn(c2);
        string reverseIndex = schema.dialect.getUniqueIndexItemSQL(tableName ~ "_reverse_index", [c2.columnName, c1.columnName]);
        const e1 = c1.columnName == joinTable.column1 ? entity : entity2;
        const e2 = c1.columnName == joinTable.column1 ? entity2 : entity;
        pkDef = schema.dialect.getPrimaryKeySQL([c1.columnName, c2.columnName], [e1.getKeyProperty(), e2.getKeyProperty()]) ~
            (reverseIndex.length ? ", " ~ reverseIndex : "");
        addForeignKey(tableName, entity, joinTable.column1, null);
        addForeignKey(tableName, entity2, joinTable.column2, null);
    }

    ColumnInfo opIndex(string columnName) {
        ColumnInfo ti = find(columnName);
        enforceHelper!HibernatedException(ti !is null, "Column " ~ columnName ~ " is not found in table " ~ tableName);
        return ti;
    }

    ColumnInfo find(string columnName) {
        if ((columnName in columnNameMap) is null)
            return null;
        return columnNameMap[columnName];
    }

    /// Columns of an `@EmbeddedId`, in declaration order.
    string[] embeddedKeyColumns;
    private void appendColumns(const EntityInfo entity, string columnPrefix="", bool inKey=false) {
        foreach(pi; entity) {
            if (pi.embedded) {
                appendColumns(pi.referencedEntity, pi.columnName, inKey || pi.key);
            } else if (pi.simple || (pi.columnName !is null)) {
                ColumnInfo col = new ColumnInfo(this, pi, columnPrefix);
                addColumn(col);
                if (inKey) {
                    embeddedKeyColumns ~= col.columnName;
                    // A relation declared before the key may have defined the column. The key's value is what gets
                    // stored, so the key decides whether it is nullable (#175).
                    columnNameMap[col.columnName].setNullability(pi);
                }
                if (pi.simple && pi.uniqueIndex !is null) //pi.unique)
                    addUniqueColumnIndex(pi, col.columnName);
                if (pi.index !is null)
                    addColumnIndex(pi, col.columnName);
            } else if (pi.manyToMany) {
                addJoinTable(pi);
            }
        }
    }
    this(DBInfo schema, const EntityInfo entity) {
        this.schema = schema;
        this.entity = entity;
        this.entity2 = null;
        this.tableName = entity.tableName;
        this.pkDef = null;
        appendColumns(entity);
    }
    void addJoinTable(const PropertyInfo pi) {
        assert(pi.referencedEntity !is null);
        assert(pi.joinTable !is null);
        TableInfo t = new TableInfo(schema, entity, pi.referencedEntity, pi.joinTable);
        TableInfo existing = schema.find(t.tableName);
        if (existing !is null) {
            enforceHelper!HibernatedException(t.getCreateTableSQL() == existing.getCreateTableSQL(), "JoinTable structure in " ~ entity.name ~ " and " ~ pi.referencedEntityName ~ " do not match");
        } else {
            schema.add(t);
        }
    }
    /// The name of the index of a `@UniqueKey` or `@Index` property: the given one, or `<table>_<column>_index`. An embeddable
    /// class can be used several times, in one table or in several, so a name given there is used as `<table>_<name>`.
    private void setIndexName(IndexInfo index, const PropertyInfo property, string given, string columnName) {
        if (given.length > 0 && property.entity is entity)
            index.ownName = given;
        else
            chooseIndexName(index, given, columnName);
    }
    private void chooseIndexName(IndexInfo index, string given, string columnName) {
        string name = plainIdentifier(tableName, schema.dialect) ~ "_"
            ~ (given.length > 0 ? plainIdentifier(given, schema.dialect) : plainIdentifier(columnName, schema.dialect) ~ "_index");
        if (std.ascii.isDigit(name[0]))
            name = "_" ~ name;
        index.ownName = limitIndexName(name, tableName, columnName);
        index.chosenName = true;
    }
    /// The unique index of a column, or its other index, null if it has none.
    private IndexInfo findColumnIndex(string columnName, bool unique) {
        foreach(index; indexes)
            if (index.hasOwnIndex && (index.type != IndexType.Index) == unique && index.columnNames == [columnName])
                return index;
        return null;
    }
    private void addUniqueColumnIndex(const PropertyInfo property, string columnName) {
        if (findColumnIndex(columnName, true) !is null)
            return; // a relation and a key property that share the column
        if (IndexInfo plain = findColumnIndex(columnName, false)) { // of the other one: the unique index replaces it
            import std.algorithm.mutation : remove;
            indexes = indexes.remove!(index => index is plain);
        }
        IndexInfo index = new IndexInfo(this, IndexType.Unique);
        setIndexName(index, property, property.uniqueIndex, columnName);
        index.columnNames ~= columnName;
        addIndex(index);
    }
    private void addColumnIndex(const PropertyInfo property, string columnName) {
        if (findColumnIndex(columnName, true) !is null || findColumnIndex(columnName, false) !is null)
            return;
        IndexInfo index = new IndexInfo(this, IndexType.Index);
        setIndexName(index, property, property.index, columnName);
        index.columnNames ~= columnName;
        addIndex(index);
    }
    void addForeignKey(string thisTable, const EntityInfo otherEntity, string columnName, const PropertyInfo uniqueProperty) {
        IndexInfo index = new IndexInfo(this, uniqueProperty is null ? IndexType.ForeignKey : IndexType.UniqueForeignKey);
        if (uniqueProperty !is null)
            setIndexName(index, uniqueProperty, uniqueProperty.uniqueIndex, columnName);
        index.indexName = thisTable ~ "_" ~ columnName ~ "_index";
        index.columnNames ~= columnName;
        index.referencedTable = otherEntity.tableName;
        index.referencedColumnNames ~= otherEntity.getKeyProperty().columnName;
        addIndex(index);
    }
    private void addIndex(IndexInfo index) {
        // TODO: check duplicates
        indexes ~= index;
    }
    void addColumn(ColumnInfo column) {
        // Perform no logic if the column already exists, e.g. a @ManyToOne relationship using a key which is part of an @EmbeddedId.
        if (column.columnName in columnNameMap) {
            if (column.property !is null && !column.property.simple && column.property.uniqueIndex !is null)
                addUniqueColumnIndex(column.property, column.columnName);
            return;
        }

        columns ~= column;
        columnNameMap[column.columnName] = column;
        if (column.property !is null && (column.property.manyToOne || column.property.oneToOne)) {
            // the names of this table: a relation of an embedded object has a column prefix here
            addForeignKey(tableName, column.property.referencedEntity, column.columnName,
                column.property.uniqueIndex is null ? null : column.property);
        }
    }
    /// Whether the table gets a PRIMARY KEY clause with the columns of its `@EmbeddedId`. Not when one is nullable:
    /// MySQL and PostgreSQL refuse it.
    private bool hasEmbeddedPrimaryKey() {
        if (embeddedKeyColumns.length == 0)
            return false;
        foreach (name; embeddedKeyColumns)
            if (columnNameMap[name].nullable)
                return false;
        return schema.dialect.embeddedIdPrimaryKey(embeddedKeyProperties());
    }

    /// For each column of the `@EmbeddedId`, the property its type comes from.
    private const(PropertyInfo)[] embeddedKeyProperties() {
        const(PropertyInfo)[] res;
        foreach (name; embeddedKeyColumns) {
            const property = columnNameMap[name].property;
            // a relation's column has the type of the related entity's key
            res ~= property.manyToOne || property.oneToOne ? property.referencedEntity.getKeyProperty() : property;
        }
        return res;
    }

    string getCreateTableSQL() {
        string res;
        foreach(col; columns) {
            if (res.length > 0)
                res ~= ", ";
            res ~= col.columnDefinition;
        }
        if (pkDef !is null)
            res ~= ", " ~ pkDef;
        if (hasEmbeddedPrimaryKey())
            res ~= ", " ~ schema.dialect.getPrimaryKeySQL(embeddedKeyColumns, embeddedKeyProperties());
        return "CREATE TABLE " ~ schema.dialect.quoteIfNeeded(tableName) ~ " (" ~ res ~ ")"
            ~ schema.dialect.getCreateTableSuffix(embeddedKeyColumns);
    }
    string getDropTableSQL() {
        return schema.dialect.getDropTableSQL(tableName);
    }
    /// Statements that drop the foreign keys with the indexes of their columns, but not the indexes of other columns.
    string[] getDropIndexSQL() {
        string[] res;
        foreach(index; indexes) {
            if (index.type == IndexType.ForeignKey || index.type == IndexType.UniqueForeignKey) {
                res ~= index.getDropIndexSQL();
            }
        }
        return res;
    }
    string[] getCreateIndexSQL() {
        string[] res;
        foreach(index; indexes) {
            res ~= index.getCreateIndexSQL();
        }
        return res;
    }
    bool references(ref bool[string] visitedTables, TableInfo other) {
        visitedTables[tableName] = true;
        foreach(index; indexes) {
            if (index.type == IndexType.ForeignKey || index.type == IndexType.UniqueForeignKey) {
                if (index.referencedTable == other.tableName)
                    return true;
                if ((index.referencedTable in visitedTables) is null) {
                    // not yet visited
                    TableInfo t = schema.find(index.referencedTable);
                    enforceHelper!HibernatedException(t !is null, "Table " ~ index.referencedTable ~ " referenced in index " ~ index.indexName ~ " is not found in schema");
                    if (t.references(visitedTables, other))
                        return true;
                }
            }
        }
        return false;
    }
    bool references(TableInfo other) {
        bool[string] visitedTables;
        return references(visitedTables, other);
    }
}

class ColumnInfo {
    TableInfo table;
    const PropertyInfo property;
    string columnName;
    string columnDefinition;
    bool nullable;
    this(TableInfo table, string columnName, const EntityInfo referencedEntity) {
        this.table = table;
        this.property = null;
        this.columnName = columnName;
        this.columnDefinition = table.schema.dialect.quoteIfNeeded(columnName) ~ " " ~
                table.schema.dialect.getColumnTypeDefinition(null, referencedEntity.getKeyProperty());
    }
    this(TableInfo table, const PropertyInfo property, string columnPrefix="") {
        this.table = table;
        this.property = property;
        this.columnName = columnPrefix == "" ? property.columnName : columnPrefix ~ "_" ~ property.columnName;
        assert(columnName !is null);
        this.nullable = property.nullable;
        if (property.manyToOne || property.oneToOne) {
            assert(property.columnName !is null);
            assert(property.referencedEntity !is null);
            this.columnDefinition = table.schema.dialect.quoteIfNeeded(this.columnName) ~ " " ~ table.schema.dialect.getColumnTypeDefinition(property, property.referencedEntity.getKeyProperty());
        } else {
            this.columnDefinition = table.schema.dialect.quoteIfNeeded(this.columnName) ~ " " ~ table.schema.dialect.getColumnTypeDefinition(property);
        }
    }

    /// Makes a relation's column nullable or not like `keyPart`, the key property that shares it; the type stays
    /// that of the related entity's key.
    private void setNullability(const PropertyInfo keyPart) {
        if (!(property.manyToOne || property.oneToOne) || nullable == keyPart.nullable)
            return;
        nullable = keyPart.nullable;
        columnDefinition = table.schema.dialect.quoteIfNeeded(columnName) ~ " "
                ~ table.schema.dialect.getColumnTypeDefinition(keyPart, property.referencedEntity.getKeyProperty());
    }
}

enum IndexType {
    Index,
    Unique,
    ForeignKey,
    UniqueForeignKey
}

class IndexInfo {
    TableInfo table;
    IndexType type;
    string indexName; /// for a foreign key, the name of its constraint
    string uniqueIndexName; /// for `UniqueForeignKey`, the name of the unique index
    private bool chosenName; // the name of the index isn't just the one in the annotation
    string[] columnNames;
    string referencedTable;
    string[] referencedColumnNames;
    this(TableInfo table, IndexType type) {
        this.table = table;
        this.type = type;
    }
    /// Whether there is an index for `@UniqueKey` or `@Index`, and its name.
    private bool hasOwnIndex() const {
        return type != IndexType.ForeignKey;
    }
    /// ditto
    private ref string ownName() {
        return type == IndexType.UniqueForeignKey ? uniqueIndexName : indexName;
    }
    // Statements the dialect returns as null are not supported by the database and are left out.
    string[] getDropIndexSQL() {
        final switch(type) {
            case IndexType.Unique:
            case IndexType.Index:
                return withoutNulls([table.schema.dialect.getDropIndexSQL(table.tableName, indexName)]);
            case IndexType.ForeignKey:
            case IndexType.UniqueForeignKey:
                string dropForeignKey = table.schema.dialect.getDropForeignKeySQL(table.tableName, indexName);
                if (dropForeignKey is null)
                    return null; // no foreign keys, so no index created for one either
                IndexInfo plain = table.findColumnIndex(columnNames[0], false); // the foreign key uses this one
                // MySQL creates no index for a foreign key whose column is the first of the primary key (#169)
                if (plain is null && type == IndexType.ForeignKey && table.hasEmbeddedPrimaryKey()
                        && columnNames[0] == table.embeddedKeyColumns[0])
                    return [dropForeignKey];
                string name = type == IndexType.UniqueForeignKey ? uniqueIndexName : indexName;
                if (plain !is null)
                    name = plain.indexName;
                return withoutNulls([dropForeignKey, table.schema.dialect.getDropIndexSQL(table.tableName, name)]);
        }
    }
    string[] getCreateIndexSQL() {
        final switch(type) {
            case IndexType.Unique:
                return withoutNulls([getUniqueIndexSQL()]);
            case IndexType.Index:
                return withoutNulls([table.schema.dialect.getIndexSQL(table.tableName, indexName, columnNames)]);
            case IndexType.ForeignKey:
                return withoutNulls([table.schema.dialect.getForeignKeySQL(table.tableName, indexName, columnNames, referencedTable, referencedColumnNames)]);
            case IndexType.UniqueForeignKey:
                return withoutNulls([getUniqueIndexSQL(),
                        table.schema.dialect.getForeignKeySQL(table.tableName, indexName, columnNames, referencedTable, referencedColumnNames)]);
        }
    }
    /// The statement for the index of `@UniqueKey` or `@Index`, or for the foreign key, if this is or has one.
    private string[] getCreateOwnIndexSQL() {
        if (type == IndexType.Index)
            return getCreateIndexSQL();
        return hasOwnIndex ? withoutNulls([getUniqueIndexSQL()]) : null;
    }
    private string getUniqueIndexSQL() {
        string[] nullable;
        foreach (name; columnNames)
            if (table[name].nullable)
                nullable ~= name;
        return nullable.length > 0
            ? table.schema.dialect.getNullableUniqueIndexSQL(table.tableName, ownName, columnNames, nullable)
            : table.schema.dialect.getUniqueIndexSQL(table.tableName, ownName, columnNames);
    }
    /// ditto
    private string[] getCreateForeignKeySQL() {
        return referencedTable is null ? null : withoutNulls([table.schema.dialect.getForeignKeySQL(table.tableName,
                indexName, columnNames, referencedTable, referencedColumnNames)]);
    }
    private static string[] withoutNulls(string[] statements) {
        string[] res;
        foreach (s; statements)
            if (s !is null)
                res ~= s;
        return res;
    }
}

unittest {

    @Entity
    @Table("users")
    static class User {

        //@Id @Generated
        @Column("id_column")
        int id;

        @Column("name_column")
        string name;

        // no column name
        //@Column
        string flags;

        // annotated getter
        private string login;
        //@Column
        public string getLogin() { return login; }
        public void setLogin(string login) { this.login = login; }

        // no (), no column name
        //@Column
        int testColumn;
    }


    @Entity
    @Table("customer")
    static class Customer {
        //@Id @Generated
        //@Column
        int id;
        //@Column
        string name;
    }


    EntityInfo entity = new EntityInfo("user", "users",  false, [
                                                                 new PropertyInfo("id", "id", new NumberType(10,false,SqlType.INTEGER), 0, true, true, false, null, RelationType.None, null, null, null, null, null, null, null, null, null)
                                                         ], null);

    assert(entity.properties.length == 1);


//  immutable string info = getEntityDef!User();
//  immutable string infos = entityListDef!(User, Customer)();

    EntityInfo ei = new EntityInfo("User", "users", false, [
                                                            new PropertyInfo("id", "id_column", new NumberType(10,false,SqlType.INTEGER), 0, true, true, false, null, RelationType.None, null, null, null, null, null, null, null, null, null),
                                                            new PropertyInfo("name", "name_column", new StringType(), 0, false, false, false, null, RelationType.None, null, null, null, null, null, null, null, null, null),
                                                            new PropertyInfo("flags", "flags", new StringType(), 0, false, false, true, null, RelationType.None, null, null, null, null, null, null, null, null, null),
                                                            new PropertyInfo("login", "login", new StringType(), 0, false, false, true, null, RelationType.None, null, null, null, null, null, null, null, null, null),
                                                            new PropertyInfo("testColumn", "testcolumn", new NumberType(10,false,SqlType.INTEGER), 0, false, false, true, null, RelationType.None, null, null, null, null, null, null, null, null, null)], null);

    //void function(User, DataSetReader, int) readFunc = function(User entity, DataSetReader reader, int index) { };

    assert(ei.findProperty("name").columnName == "name_column");
    assert(ei.getProperties()[0].columnName == "id_column");
    assert(ei.getProperty(2).propertyName == "flags");
    assert(ei.getPropertyCount == 5);

    EntityInfo[] entities3 =  [
                               new EntityInfo("User", "users", false, [
                                            new PropertyInfo("id", "id_column", new NumberType(10,false,SqlType.INTEGER), 0, true, true, false, null, RelationType.None, null, null, null, null, null, null, null, null, null),
                                            new PropertyInfo("name", "name_column", new StringType(), 0, false, false, false, null, RelationType.None, null, null, null, null, null, null, null, null, null),
                                            new PropertyInfo("flags", "flags", new StringType(), 0, false, false, true, null, RelationType.None, null, null, null, null, null, null, null, null, null),
                                            new PropertyInfo("login", "login", new StringType(), 0, false, false, true, null, RelationType.None, null, null, null, null, null, null, null, null, null),
                                            new PropertyInfo("testColumn", "testcolumn", new NumberType(10,false,SqlType.INTEGER), 0, false, false, true, null, RelationType.None, null, null, null, null, null, null, null, null, null)], null)
                                                                     ,
                               new EntityInfo("Customer", "customer", false, [
                                                   new PropertyInfo("id", "id", new NumberType(10,false,SqlType.INTEGER), 0, true, true, true, null, RelationType.None, null, null, null, null, null, null, null, null, null),
                                                   new PropertyInfo("name", "name", new StringType(), 0, false, false, true, null, RelationType.None, null, null, null, null, null, null, null, null, null)], null)
                                                                     ];


}


