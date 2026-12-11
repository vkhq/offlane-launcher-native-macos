#!/usr/bin/env node
// Generates the launcher's wire types from the core's published API schema:
//   reference/offlane-core/dist/core-api.schema.json (the release at CORE_PIN,
//   copied by scripts/update-core-reference.sh)
//   -> Sources/LauncherKit/Contract/ContractTypes.swift
//   -> Sources/LauncherKit/Contract/ContractSchema.swift (the schema itself,
//      for the fake core and the tests to hold every message to)
// Nothing is copied by hand: every method with the `launcher` scope, every
// topic a launcher may follow (and `lagged`), the connection's own messages
// (the challenge, `hello` and its answer, `subscribe`, `cancel`, `event`) and
// every type they name are written from the schema.
// What it writes:
//   - a struct per object, its fields as the schema has them, and any field it
//     doesn't name kept as it came (unknownFields) and written back;
//   - an enum per union told apart by a field holding a constant word (kind,
//     type, op, request), with an `unknown` case for one this launcher doesn't
//     know, noted once with a log line (ContractLog) and otherwise left alone;
//     variants with the same word are one case whose fields are the union of
//     theirs (`open` by url or by path);
//   - a union of shapes not told apart by a word as one struct of every field
//     (each optional unless all have it);
//   - a struct per set of words (ActionId…) that keeps words it doesn't know;
//   - Contract.Methods (name, params, result), Contract.Topic (each topic's
//     payload), Contract.Connection (the connection's own messages).
// Run: npm run gen:contract.
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const schemaFile = join(root, 'reference/offlane-core/dist/core-api.schema.json');
const outFile = join(root, 'Sources/LauncherKit/Contract/ContractTypes.swift');
const schemaOutFile = join(root, 'Sources/LauncherKit/Contract/ContractSchema.swift');
const schema = JSON.parse(readFileSync(schemaFile, 'utf8'));
const defs = schema.$defs;

/** The scope every method and topic written here needs. */
const SCOPE = 'launcher';
/** Names for shapes several unions share, by where they are first met. */
const SHARED_NAMES = { 'FormToolResult.push': 'PushedView' };
/** Numbers that are whole, by field name, where the schema says only number: written as Int. */
const WHOLE = new Set(['number', 'total', 'next', 'from', 'requestId', 'index', 'confirmMs', 'confirmSeconds', 'maxLength', 'count', 'retentionDays', 'id', 'dropped', 'cursorBack', 'protocol']);

const pascal = (s) => s.replace(/(^|[-_ .:/+])([a-zA-Z0-9])/g, (_, __, c) => c.toUpperCase());
const camel = (s) => {
  const p = pascal(s);
  return p[0].toLowerCase() + p.slice(1);
};
const KEYWORDS = new Set(['associatedtype', 'class', 'deinit', 'enum', 'extension', 'fileprivate', 'func', 'import', 'init',
  'inout', 'internal', 'let', 'open', 'operator', 'private', 'protocol', 'public', 'rethrows', 'static', 'struct',
  'subscript', 'typealias', 'var', 'break', 'case', 'continue', 'default', 'defer', 'do', 'else', 'fallthrough', 'for',
  'guard', 'if', 'in', 'repeat', 'return', 'switch', 'where', 'while', 'as', 'catch', 'false', 'is', 'nil', 'super',
  'self', 'Self', 'throw', 'throws', 'true', 'try', 'Type', 'Protocol', 'Any']);
const ident = (s) => (KEYWORDS.has(s) ? `\`${s}\`` : s);
// A field's name in Swift: as on the wire, or in camel case where the wire's
// isn't a Swift name (a scheme's `focus-edge`); the wire's name stays its key.
const bare = (s) => (/^[A-Za-z_][A-Za-z0-9_]*$/.test(s) ? s : camel(s));
const prop = (s) => ident(bare(s));
const warnings = [];

// --- Declarations to write, in the order first met.

/** name → { kind: 'struct' | 'words' | 'union' | 'alias', ... } */
const decls = new Map();
const refName = (r) => r.replace('#/$defs/', '');
const resolve = (s) => (s && s.$ref ? defs[refName(s.$ref)] : s);
const isNull = (s) => s && (s.type === 'null' || s.const === null);
const isNever = (s) => s && s.not && Object.keys(s.not).length === 0;

function claim(name) {
  let unique = name;
  for (let i = 2; decls.has(unique); i += 1) unique = `${name}${i}`;
  return unique;
}

/** A def by name, written once. */
function named(name) {
  if (!decls.has(name)) {
    const def = defs[name];
    if (!def) throw new Error(`no $defs/${name} in the schema`);
    const placeholder = { kind: 'pending', name };
    decls.set(name, placeholder);
    const swift = type(def, name, { top: name });
    if (decls.get(name) === placeholder) {
      // Not itself a struct, words or union: an alias of what it is.
      decls.set(name, { kind: 'alias', name, swift: swift.nullable ? `${swift.swift}?` : swift.swift, doc: def.description ?? '' });
    }
  }
  return name;
}

/** A schema as a Swift type, and whether it may be null. `hint` names an
 *  inline object; `top` is set when the schema is a def of that name. */
function type(s, hint, { top = null, field = null } = {}) {
  if (s.$ref) return { swift: named(refName(s.$ref)), nullable: false };
  if (s.anyOf) {
    const parts = s.anyOf.filter((p) => !isNull(p));
    const nullable = parts.length !== s.anyOf.length;
    if (parts.length === 0) return { swift: 'Nothing', nullable: true };
    if (parts.length === 1) return { swift: type(parts[0], hint, { top, field }).swift, nullable };
    return { swift: union(parts, hint, top, field), nullable };
  }
  if (s.enum) return { swift: words(s.enum, hint, top, field), nullable: s.enum.includes(null) };
  if ('const' in s) {
    if (typeof s.const === 'string') return { swift: 'String', nullable: false };
    if (typeof s.const === 'boolean') return { swift: 'Bool', nullable: false };
    if (typeof s.const === 'number') return { swift: number(field, [s.const]), nullable: false };
  }
  switch (s.type) {
    case 'string': return { swift: 'String', nullable: false };
    case 'boolean': return { swift: 'Bool', nullable: false };
    case 'integer': return { swift: 'Int', nullable: false };
    case 'number': return { swift: number(field, []), nullable: false };
    case 'null': return { swift: 'Nothing', nullable: true };
    case 'array': {
      if (s.prefixItems) {
        const elements = s.prefixItems.map((p, i) => type(p, `${hint}${i}`, { field }).swift);
        return { swift: alias(top, new Set(elements).size === 1 ? `[${elements[0]}]` : '[JSONValue]', s), nullable: false };
      }
      const items = !s.items || Object.keys(s.items).length === 0 ? { swift: 'JSONValue' } : type(s.items, hint, { field });
      return { swift: alias(top, `[${items.swift}]`, s), nullable: false };
    }
    case 'object': {
      if (!s.properties && s.additionalProperties && typeof s.additionalProperties === 'object') {
        const value = Object.keys(s.additionalProperties).length === 0
          ? { swift: 'JSONValue' } : type(s.additionalProperties, `${hint}Value`, { field });
        return { swift: alias(top, `[String: ${value.nullable ? `${value.swift}?` : value.swift}]`, s), nullable: false };
      }
      if (!s.properties) return { swift: alias(top, 'JSONObject', s), nullable: false };
      if (top) return { swift: struct(s, top), nullable: false };
      // The same shape inline in several places is one type.
      const key = JSON.stringify(s);
      if (!inlineStructs.has(key)) inlineStructs.set(key, struct(s, hint));
      return { swift: inlineStructs.get(key), nullable: false };
    }
    default:
      if (Object.keys(s).length === 0 || (Object.keys(s).length === 1 && s.description)) return { swift: 'JSONValue', nullable: false };
      warnings.push(`${hint}: ${JSON.stringify(s).slice(0, 80)} kept as JSON`);
      return { swift: 'JSONValue', nullable: false };
  }
}

const number = (field, values) =>
  (field && WHOLE.has(field)) || (values.length > 0 && values.every((v) => Number.isInteger(v))) ? 'Int' : 'Double';

/** A def that is a list or a table: an alias of that name. */
function alias(top, swift, s) {
  if (!top) return swift;
  decls.set(top, { kind: 'alias', name: top, swift, doc: s.description ?? '' });
  return top;
}

function words(values, hint, top, field) {
  const strings = values.filter((v) => v !== null);
  if (strings.every((v) => typeof v === 'number')) return number(field, strings);
  if (!strings.every((v) => typeof v === 'string')) {
    warnings.push(`${hint}: mixed words kept as JSON`);
    return 'JSONValue';
  }
  // The same words inline in several places are one type, named where
  // first met.
  const key = JSON.stringify(strings);
  if (!top && inlineWords.has(key)) return inlineWords.get(key);
  const name = top ?? claim(hint);
  decls.set(name, { kind: 'words', name, words: strings, doc: '' });
  if (!top) inlineWords.set(key, name);
  return name;
}
const inlineWords = new Map();
const inlineStructs = new Map();

/** An object's fields: `fields` from several variants are merged, a field
 *  required only where every variant requires it. */
function fieldsOf(variants, name) {
  const fields = new Map();
  for (const v of variants) {
    for (const [key, prop] of Object.entries(v.properties ?? {})) {
      if (isNever(prop)) continue; // never sent in JSON (bytes go in binary frames)
      if (!fields.has(key)) fields.set(key, { name: key, schemas: [], required: true, inAll: 0 });
      const f = fields.get(key);
      f.schemas.push(prop);
      f.inAll += 1;
      if (!(v.required ?? []).includes(key)) f.required = false;
    }
  }
  const out = [];
  for (const f of fields.values()) {
    const required = f.required && f.inAll === variants.length;
    const s = f.schemas[0];
    let r;
    // Constants that differ by variant (`held: true` and `held: false`).
    if (f.schemas.every((p) => 'const' in p && typeof p.const === 'boolean')) r = { swift: 'Bool', nullable: false };
    else r = type(s, `${name}${pascal(f.name)}`, { field: f.name });
    const literal = typeof s.const === 'string' && f.schemas.every((p) => p.const === s.const) ? s.const : null;
    const doc = s.description ?? '';
    out.push({ name: f.name, swift: r.swift, optional: !required, nullable: r.nullable && required, literal, doc });
  }
  return out;
}

function struct(s, name, variants = [s]) {
  if (decls.has(name) && decls.get(name).kind !== 'pending') name = claim(name);
  const decl = { kind: 'struct', name, doc: s.description ?? '', fields: [] };
  decls.set(name, decl);
  decl.fields = fieldsOf(variants, name);
  return name;
}

/** The field every variant holds a constant word in, each its own or shared. */
function discriminant(variants) {
  const names = Object.keys(variants[0].properties ?? {});
  const ordered = ['kind', 'type', 'op', 'request', ...names.filter((n) => !['kind', 'type', 'op', 'request'].includes(n))];
  for (const key of ordered) {
    const values = variants.map((v) => v.properties?.[key]?.const);
    if (values.every((v) => typeof v === 'string')) return key;
  }
  return null;
}

function union(parts, hint, top, field) {
  const resolved = parts.map(resolve);
  if (resolved.every((p) => 'const' in p && typeof p.const === 'string')) return words(resolved.map((p) => p.const), hint, top, field);
  const kinds = new Set(resolved.map((p) => p.type ?? (p.properties ? 'object' : 'other')));
  if (kinds.size === 2 && kinds.has('string') && kinds.has('boolean')) return 'StringOrBool';
  if (!resolved.every((p) => p.type === 'object')) {
    warnings.push(`${hint}: a union of ${[...kinds].join(', ')} kept as JSON`);
    return 'JSONValue';
  }
  const name = top ?? claim(hint);
  const tag = discriminant(resolved);
  if (!tag) {
    // Told apart by which fields they have: one struct of them all.
    struct({ description: '' }, name, resolved);
    decls.get(name).doc = 'One of several shapes, told apart by which fields are set.';
    return name;
  }
  const decl = { kind: 'union', name, tag, cases: [], doc: '' };
  decls.set(name, decl);
  const groups = new Map();
  parts.forEach((p, i) => {
    const value = resolved[i].properties[tag].const;
    if (!groups.has(value)) groups.set(value, []);
    groups.get(value).push({ part: p, schema: resolved[i] });
  });
  for (const [value, members] of groups) {
    let swift;
    if (members.length === 1 && members[0].part.$ref) swift = named(refName(members[0].part.$ref));
    else {
      // The same shape in several unions (a pushed view) is one type.
      const key = JSON.stringify(members.map((m) => m.schema));
      const own = SHARED_NAMES[`${name}.${value}`] ?? `${name}${pascal(value)}`;
      if (!inlineStructs.has(key)) inlineStructs.set(key, struct({ description: '' }, own, members.map((m) => m.schema)));
      swift = inlineStructs.get(key);
    }
    decl.cases.push({ value, swift });
  }
  return name;
}

// --- The surface: methods, topics, the connection.

const methods = [];
for (const [wire, m] of Object.entries(schema.methods)) {
  if (m.scope !== SCOPE) continue;
  const swiftName = pascal(wire.replace(/^launcher\./, ''));
  const params = m.params ? paramsType(m.params, `${swiftName}Params`) : 'Nothing';
  // A method's own answer type is named after it, unless the schema names
  // a type so already (launcher.fileAccess answers a FileAccessAnswer and
  // its effects): then it is the method's Reply.
  const answerName = schema.$defs?.[`${swiftName}Answer`] ? `${swiftName}Reply` : `${swiftName}Answer`;
  const r = type(m.result, answerName, { top: m.result.$ref || m.result.anyOf || m.result.type !== 'object' || !m.result.properties ? null : answerName });
  const result = r.swift === 'Nothing' ? 'Nothing' : r.nullable ? `${r.swift}?` : r.swift;
  methods.push({ swift: swiftName, wire, params, result, doc: m.description ?? '' });
}

function paramsType(s, name) {
  if (s.$ref) return named(refName(s.$ref));
  if (s.type === 'object' && s.properties) return struct(s, name);
  const r = type(s, name);
  return r.nullable ? `${r.swift}?` : r.swift;
}

const topics = [];
for (const [wire, t] of Object.entries(schema.topics)) {
  if (t.scope !== SCOPE && wire !== 'lagged') continue;
  const caseName = camel(wire.replace(/^launcher:/, ''));
  const r = type(t.data, `${pascal(caseName)}Data`, { top: t.data.type === 'object' && t.data.properties ? `${pascal(caseName)}Data` : null });
  topics.push({ swift: caseName, wire, kind: t.kind, payload: r.swift === 'Nothing' ? null : r.nullable ? `${r.swift}?` : r.swift });
}

const connection = schema.connection;
const challenge = named(refName(connection.challenge.$ref));
const hello = named(refName(connection.hello.params.$ref));
const welcome = named(refName(connection.hello.result.$ref));

// --- Swift.

const lines = [];
const out = (s = '') => lines.push(s);
const docLines = (doc, indent) => {
  if (!doc) return;
  for (const line of doc.split('\n')) out(`${indent}///${line ? ' ' + line : ''}`);
};

out(`// Generated by scripts/gen-contract.mjs from reference/offlane-core/dist/core-api.schema.json`);
out(`// (${schema.title}, version ${schema.version}). Do not edit: change the generator or CORE_PIN`);
out('// (scripts/update-core-reference.sh) and run `npm run gen:contract`.');
out('');
out('import Foundation');
out('');
out('extension Contract {');
out(`    /// The core release these types are made from.`);
out(`    public static let coreVersion = ${JSON.stringify(schema.version)}`);
out(`    /// The wire versions that release speaks, lowest and highest.`);
out(`    public static let protocolRange: ClosedRange<Int> = ${schema.protocol.lowest}...${schema.protocol.highest}`);

for (const decl of decls.values()) {
  out();
  docLines(decl.doc, '    ');
  if (decl.kind === 'alias') {
    out(`    public typealias ${decl.name} = ${decl.swift}`);
    continue;
  }
  if (decl.kind === 'words') {
    out(`    public struct ${decl.name}: RawRepresentable, Codable, Sendable, Hashable, ExpressibleByStringLiteral {`);
    out('        public let rawValue: String');
    out('        public init(rawValue: String) { self.rawValue = rawValue }');
    out('        public init(stringLiteral value: String) { rawValue = value }');
    out();
    for (const word of decl.words) out(`        public static let ${ident(camel(word))} = ${decl.name}(rawValue: ${JSON.stringify(word)})`);
    out();
    out('        /// The words this launcher knows; another is kept as it came.');
    out(`        public static let known: [${decl.name}] = [${decl.words.map((w) => ident(camel(w))).map((w) => `.${w}`).join(', ')}]`);
    out('        public var isKnown: Bool { Self.known.contains(self) }');
    out('    }');
    continue;
  }
  if (decl.kind === 'union') {
    out(`    public enum ${decl.name}: Codable, Sendable, Hashable {`);
    for (const c of decl.cases) out(`        case ${ident(camel(c.value))}(${c.swift})`);
    out(`        /// A ${decl.tag} this launcher doesn't know, kept as it came and left alone.`);
    out('        case unknown(JSONValue)');
    out();
    out(`        /// Its ${decl.tag}.`);
    out(`        public var ${ident(decl.tag)}: String {`);
    out('            switch self {');
    for (const c of decl.cases) out(`            case .${ident(camel(c.value))}: ${JSON.stringify(c.value)}`);
    out(`            case .unknown(let value): value.objectValue?[${JSON.stringify(decl.tag)}]?.stringValue ?? ""`);
    out('            }');
    out('        }');
    out();
    out('        public init(from decoder: Decoder) throws {');
    out('            let container = try decoder.container(keyedBy: AnyCodingKey.self)');
    out(`            let tag = try container.decodeIfPresent(String.self, forKey: AnyCodingKey(${JSON.stringify(decl.tag)}))`);
    out('            switch tag {');
    for (const c of decl.cases) out(`            case ${JSON.stringify(c.value)}: self = .${ident(camel(c.value))}(try ${c.swift}(from: decoder))`);
    out('            default:');
    out(`                ContractLog.unknown(${JSON.stringify(decl.name)}, ${JSON.stringify(decl.tag)}, tag ?? "(none)")`);
    out('                self = .unknown(try JSONValue(from: decoder))');
    out('            }');
    out('        }');
    out();
    out('        public func encode(to encoder: Encoder) throws {');
    out('            switch self {');
    for (const c of decl.cases) out(`            case .${ident(camel(c.value))}(let value): try value.encode(to: encoder)`);
    out('            case .unknown(let value): try value.encode(to: encoder)');
    out('            }');
    out('        }');
    out('    }');
    continue;
  }
  // struct
  const fields = decl.fields;
  const typeOf = (f) => (f.optional || f.nullable ? `${f.swift}?` : f.swift);
  out(`    public struct ${decl.name}: Codable, Sendable, Hashable {`);
  for (const f of fields) {
    docLines(f.doc, '        ');
    out(`        public var ${prop(f.name)}: ${typeOf(f)}`);
  }
  out('        /// Fields this launcher doesn’t know, kept as they came and written back.');
  out('        public var unknownFields: JSONObject = [:]');
  out();
  const args = fields.map((f) => {
    const def = f.literal !== null && !f.optional ? ` = ${JSON.stringify(f.literal)}` : f.optional || f.nullable ? ' = nil' : '';
    return `${prop(f.name)}: ${typeOf(f)}${def}`;
  });
  // Fields that must be given come first, so the defaults can be left out.
  const required = args.filter((a) => !a.includes(' = '));
  const defaulted = args.filter((a) => a.includes(' = '));
  out(`        public init(${[...required, ...defaulted].join(', ')}) {`);
  for (const f of fields) out(`            self.${bare(f.name)} = ${prop(f.name)}`);
  out('        }');
  out();
  out(`        static let knownFields: Set<String> = [${fields.map((f) => JSON.stringify(f.name)).join(', ')}]`);
  out();
  out('        public init(from decoder: Decoder) throws {');
  out('            let container = try decoder.container(keyedBy: AnyCodingKey.self)');
  for (const f of fields) {
    const how = f.optional || f.nullable ? 'decodeIfPresent' : 'decode';
    out(`            ${prop(f.name)} = try container.${how}(${f.swift}.self, forKey: AnyCodingKey(${JSON.stringify(f.name)}))`);
  }
  out('            unknownFields = try container.unknownFields(known: Self.knownFields)');
  out('        }');
  out();
  out('        public func encode(to encoder: Encoder) throws {');
  out('            var container = encoder.container(keyedBy: AnyCodingKey.self)');
  for (const f of fields) {
    const how = f.optional ? 'encodeIfPresent' : f.nullable ? 'encodeNullable' : 'encode';
    out(`            try container.${how}(${prop(f.name)}, forKey: AnyCodingKey(${JSON.stringify(f.name)}))`);
  }
  out('            try container.encode(unknownFields: unknownFields)');
  out('        }');
  out('    }');
}

/** Names of generated types written as Contract.Name, where a method's own
 *  name (Methods.WindowActions) would hide the type of that name. */
const qualify = (swift) => swift.replace(/\b[A-Z][A-Za-z0-9]*\b/g, (w) => (decls.has(w) || w === 'Nothing' ? `Contract.${w}` : w));
out();
out('    /// The core’s methods a launcher may call (scope `launcher`).');
out('    public enum Methods {');
for (const m of methods) {
  docLines(m.doc, '        ');
  out(`        public enum ${m.swift}: ContractMethod {`);
  out(`            public typealias Params = ${qualify(m.params)}`);
  out(`            public typealias Result = ${qualify(m.result)}`);
  out(`            public static let name = ${JSON.stringify(m.wire)}`);
  out('        }');
}
out(`        public static let names: [String] = [${methods.map((m) => JSON.stringify(m.wire)).join(', ')}]`);
out('    }');
out();
out('    /// What the core tells a launcher without being asked, by topic, as');
out('    /// `event { topic, data }`.');
out('    public enum Topic: Sendable, Hashable {');
for (const t of topics) {
  out(`        /// \`${t.wire}\` (${t.kind}).`);
  out(`        case ${t.swift}${t.payload ? `(${t.payload})` : ''}`);
}
out('        /// A topic this launcher doesn’t know, left alone.');
out('        case unknown(topic: String, data: JSONValue)');
out();
out('        /// Every topic a launcher may follow (`lagged` comes unasked).');
out(`        public static let names: [String] = [${topics.filter((t) => t.wire !== 'lagged').map((t) => JSON.stringify(t.wire)).join(', ')}]`);
out();
out('        /// Its topic, as the core names it.');
out('        public var name: String {');
out('            switch self {');
for (const t of topics) out(`            case .${t.swift}: ${JSON.stringify(t.wire)}`);
out('            case .unknown(let topic, _): topic');
out('            }');
out('        }');
out();
out('        /// An event by its topic and data; one this launcher doesn’t know is noted and kept.');
out('        public init(topic: String, data: JSONValue) throws {');
out('            switch topic {');
for (const t of topics) {
  out(`            case ${JSON.stringify(t.wire)}: self = .${t.swift}${t.payload ? '(try data.decode())' : ''}`);
}
out('            default:');
out('                ContractLog.unknown("event", "topic", topic)');
out('                self = .unknown(topic: topic, data: data)');
out('            }');
out('        }');
out();
out('        /// Its data, as the core writes it.');
out('        public var data: JSONValue {');
out('            get throws {');
out('                switch self {');
for (const t of topics) {
  out(t.payload ? `                case .${t.swift}(let data): try JSONValue(encoding: data)` : `                case .${t.swift}: .null`);
}
out('                case .unknown(_, let data): data');
out('                }');
out('            }');
out('        }');
out('    }');
out();
out('    /// The connection’s own messages, before and around the methods.');
out('    public enum Connection {');
out('        /// The core’s first message on a connection, a notification.');
out('        public static let challengeMethod = "challenge"');
out(`        public typealias Challenge = Contract.${challenge}`);
out('        /// The client’s first call, answered with `Welcome` or refused.');
out('        public static let helloMethod = "hello"');
out(`        public typealias Hello = Contract.${hello}`);
out(`        public typealias Welcome = Contract.${welcome}`);
out('        public static let subscribeMethod = "subscribe"');
out('        public static let unsubscribeMethod = "unsubscribe"');
out('        /// `{ topics }`, answered with the topics now followed.');
out('        public struct Topics: Codable, Sendable, Hashable {');
out('            public var topics: [String]');
out('            public init(topics: [String]) { self.topics = topics }');
out('        }');
out('        /// A notification: stop the call of this id.');
out('        public static let cancelMethod = "cancel"');
out('        /// A notification from the core: `{ topic, data }`.');
out('        public static let eventMethod = "event"');
if (connection.development) {
  out('        /// The environment variable a development client takes the development');
  out('        /// secret from (64 hex digits, sent as `hello.dev`).');
  out(`        public static let developmentSecretVariable = ${JSON.stringify(connection.development.variable)}`);
}
if (connection.launcherSecret) {
  const secret = connection.launcherSecret;
  out('        /// Where a packaged launcher reads its own secret: a generic-password');
  out(`        /// item of the person's ${secret.keychain} keychain, by service and account.`);
  out('        public enum LauncherSecret {');
  out(`            public static let service = ${JSON.stringify(secret.service)}`);
  out(`            public static let account = ${JSON.stringify(secret.account)}`);
  out(`            public static let keychain = ${JSON.stringify(secret.keychain)}`);
  out('            /// Where the launcher must be inside Offlane.app for the item to trust it.');
  out(`            public static let launcherInApp = ${JSON.stringify(secret.launcher)}`);
  out('        }');
}
out(`        /// The error codes, by name.`);
out('        public enum Errors {');
for (const [name, code] of Object.entries(schema.errors)) out(`            public static let ${ident(name)} = ${code}`);
out('        }');
out('    }');
out('}');

mkdirSync(dirname(outFile), { recursive: true });
writeFileSync(outFile, lines.join('\n') + '\n');
// The schema as it came, for SchemaCheck.
const text = JSON.stringify(schema);
let hashes = '#';
while (text.includes(`"${hashes}`)) hashes += '#';
writeFileSync(
  schemaOutFile,
  [
    '// Generated by scripts/gen-contract.mjs from reference/offlane-core/dist/core-api.schema.json.',
    '// Do not edit: change CORE_PIN and run `npm run gen:contract`.',
    '',
    'extension Contract {',
    `    /// The core's API schema (version ${schema.version}), as JSON text, for \`SchemaCheck\`.`,
    `    public static let schemaJSON = ${hashes}"${text}"${hashes}`,
    '}',
    '',
  ].join('\n'),
);
const count = (k) => [...decls.values()].filter((d) => d.kind === k).length;
console.log(
  `contract (core ${schema.version}): ${count('struct')} structs, ${count('union')} unions, ${count('words')} word sets, ` +
    `${count('alias')} aliases, ${methods.length} methods, ${topics.length} topics -> ${outFile}`,
);
for (const w of warnings) console.log(`  note: ${w}`);
