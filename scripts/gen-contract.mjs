#!/usr/bin/env node
// Generates the launcher's contract with the core as Swift Codable types:
//   Sources/LauncherKit/Contract/ContractTypes.swift
// Until the core publishes its launcher contract, it is read from what the
// Electron launcher's page and main process share today, which the core's
// contract mirrors (reference/offlane-app at APP_PIN):
//   - src/preload/launcher.ts: the methods the page calls and the events it
//     listens for (each member below is either in the contract or left out,
//     with why; a member this list doesn't name stops the generator);
//   - src/shared/launcher/types.ts: LauncherSettingsApi, for Settings;
//   - every type they name, through the TypeScript checker.
// What it writes:
//   - a struct per object type, its fields as TypeScript has them, and any
//     field it doesn't name kept as it came (unknownFields) and written back;
//   - an enum per union told apart by a field (kind, type, op), with an
//     `unknown` case for a kind this launcher doesn't know, noted once with a
//     log line (ContractLog) and otherwise left alone;
//   - a struct per set of words (ActionId…) that keeps words it doesn't know;
//   - Contract.Methods (name, params, result), Contract.Notices, Contract.Event.
// Run: npm run gen:contract.
import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

import ts from 'typescript';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const refRoot = join(root, 'reference/offlane-app');
const outFile = join(root, 'Sources/LauncherKit/Contract/ContractTypes.swift');
const preloadFile = join(refRoot, 'src/preload/launcher.ts');
const typesFile = join(refRoot, 'src/shared/launcher/types.ts');

// --- What is in the contract, and what isn't.

/** The page's calls the core answers: preload member → wire method. */
const METHODS = {
  run: 'launcher.run',
  actions: 'launcher.actions',
  search: 'launcher.search',
  undo: 'launcher.undo',
  viewSearch: 'launcher.viewSearch',
  resolveForm: 'launcher.resolveForm',
  formTool: 'launcher.formTool',
  submitForm: 'launcher.submitForm',
  state: 'launcher.state',
};
/** Sent without an answer. */
const NOTICES = { searched: 'launcher.searched' };
/** Events from the core: preload listener → event name. */
const EVENTS = {
  onResults: 'launcher.results',
  onViewPatch: 'launcher.viewPatch',
  onPushView: 'launcher.pushView',
  onContext: 'launcher.context',
};
const LAUNCHERS_OWN = 'the panel itself, which the launcher keeps';
const TOOLS = 'tools, which the native launcher leaves out for now';
/** Preload members that aren't the core's to answer, and why. */
const LEFT_OUT = {
  hide: LAUNCHERS_OWN,
  ready: LAUNCHERS_OWN,
  painted: LAUNCHERS_OWN,
  menuHeight: LAUNCHERS_OWN,
  menuReady: LAUNCHERS_OWN,
  recordHotkey: LAUNCHERS_OWN,
  keepOpen: LAUNCHERS_OWN,
  onKeptOpen: LAUNCHERS_OWN,
  onShown: LAUNCHERS_OWN,
  onWillHide: LAUNCHERS_OWN,
  dragOut: LAUNCHERS_OWN,
  filesHere: LAUNCHERS_OWN,
  icons: 'icons, which the launcher draws from paths',
  cancel: 'cancelling a search, which the wire does for any call',
  typed: TOOLS,
  onJobs: TOOLS,
  onFinished: TOOLS,
  jobAction: TOOLS,
  holdItems: TOOLS,
  holdFiles: TOOLS,
  holdLink: TOOLS,
  paste: TOOLS,
  choose: TOOLS,
  release: TOOLS,
  onHeld: TOOLS,
  onPill: TOOLS,
};
/** Settings › Launcher's calls: LauncherSettingsApi member → wire method. */
const SETTINGS = {
  get: 'launcher.settings.get',
  set: 'launcher.settings.set',
  removeBinding: 'launcher.settings.removeBinding',
  resetLearning: 'launcher.settings.resetLearning',
  resetDatabase: 'launcher.settings.resetDatabase',
  removeExcludedApp: 'launcher.settings.removeExcludedApp',
  requestPermission: 'launcher.settings.requestPermission',
  openScriptsFolder: 'launcher.settings.openScriptsFolder',
  turnOffScripts: 'launcher.settings.turnOffScripts',
  removePin: 'launcher.settings.removePin',
};
const SETTINGS_LEFT_OUT = {
  startRecording: 'the hotkey recorder, which the launcher keeps',
  stopRecording: 'the hotkey recorder, which the launcher keeps',
  openLoginItems: 'Open at Login, which is the launcher’s own',
  addExcludedApp: 'a dialog the launcher shows; the core is to take the chosen app',
  chooseScriptsFolder: 'a dialog the launcher shows; the core is to take the chosen folder',
};
/** Numbers that are whole, by field name: written as Int. */
const WHOLE = new Set(['requestId', 'index', 'confirmMs', 'confirmSeconds', 'maxLength', 'count', 'retentionDays']);

// --- The checker.

const program = ts.createProgram([preloadFile, typesFile], {
  strict: true,
  target: ts.ScriptTarget.ES2022,
  module: ts.ModuleKind.ESNext,
  moduleResolution: ts.ModuleResolutionKind.Bundler,
  noEmit: true,
  skipLibCheck: true,
  types: [],
  lib: ['lib.es2022.d.ts', 'lib.dom.d.ts'],
});
const checker = program.getTypeChecker();
const F = ts.TypeFlags;
const refDir = refRoot + '/';
const isOurs = (symbol) => symbol?.declarations?.some((d) => d.getSourceFile().fileName.startsWith(refDir)) ?? false;
const warnings = [];

const pascal = (s) => s.replace(/(^|[-_ .:])([a-zA-Z0-9])/g, (_, __, c) => c.toUpperCase());
const camel = (s) => {
  const p = pascal(s);
  return p[0].toLowerCase() + p.slice(1);
};
const KEYWORDS = new Set(['associatedtype', 'class', 'deinit', 'enum', 'extension', 'fileprivate', 'func', 'import', 'init',
  'inout', 'internal', 'let', 'open', 'operator', 'private', 'protocol', 'public', 'rethrows', 'static', 'struct',
  'subscript', 'typealias', 'var', 'break', 'case', 'continue', 'default', 'defer', 'do', 'else', 'fallthrough', 'for',
  'guard', 'if', 'in', 'repeat', 'return', 'switch', 'where', 'while', 'as', 'catch', 'false', 'is', 'nil', 'super',
  'self', 'Self', 'throw', 'throws', 'true', 'try', 'Type', 'Protocol']);
const ident = (s) => (KEYWORDS.has(s) ? `\`${s}\`` : s);

const docOf = (symbol) => (symbol ? ts.displayPartsToString(symbol.getDocumentationComment(checker)).trim() : '');

// --- Declarations to write, in the order first met.

/** name → { kind: 'struct' | 'words' | 'union' | 'alias', ... } */
const decls = new Map();
const byType = new Map(); // ts.Type → name
const unionByMembers = new Map(); // sorted member ids → name

function claim(name, owner) {
  let unique = name;
  for (let i = 2; decls.has(unique) && decls.get(unique).owner !== owner; i += 1) unique = `${name}${i}`;
  return unique;
}

function localName(type) {
  if (type.aliasSymbol && isOurs(type.aliasSymbol) && !type.aliasTypeArguments) return type.aliasSymbol.name;
  const symbol = type.getSymbol();
  if (symbol && isOurs(symbol) && (symbol.flags & (ts.SymbolFlags.Interface | ts.SymbolFlags.Class))) return symbol.name;
  return null;
}

const isNullish = (t) => (t.flags & (F.Null | F.Undefined | F.Void)) !== 0;

/** A TypeScript type as a Swift type, and whether it may be null. */
function ref(type, hint) {
  if (type.isUnion()) {
    const parts = type.types.filter((t) => !isNullish(t));
    const nullable = parts.length !== type.types.length;
    if (parts.length === 0) return { swift: 'Nothing', nullable: true };
    if (parts.every((t) => t.flags & F.BooleanLiteral)) return { swift: 'Bool', nullable };
    if (parts.length === 1) return { swift: single(parts[0], hint), nullable };
    return { swift: union(type, parts, hint), nullable };
  }
  if (isNullish(type)) return { swift: 'Nothing', nullable: true };
  return { swift: single(type, hint), nullable: false };
}

function single(type, hint) {
  if (type.flags & (F.Any | F.Unknown)) return 'JSONValue';
  if (type.flags & (F.String | F.StringLiteral | F.TemplateLiteral)) return 'String';
  if (type.flags & (F.Number | F.NumberLiteral)) return 'Double';
  if (type.flags & (F.Boolean | F.BooleanLiteral)) return 'Bool';
  if (checker.isArrayType(type)) {
    return alias(type, `[${ref(checker.getTypeArguments(type)[0], hint).swift}]`);
  }
  if (checker.isTupleType(type)) {
    const elements = checker.getTypeArguments(type).map((t, i) => ref(t, `${hint}${i}`).swift);
    return alias(type, new Set(elements).size === 1 ? `[${elements[0]}]` : '[JSONValue]');
  }
  if (type.flags & (F.Object | F.Intersection)) {
    if (type.getCallSignatures().length > 0) {
      warnings.push(`${hint}: a function, kept as JSON`);
      return 'JSONValue';
    }
    const props = checker.getPropertiesOfType(type);
    const index = checker.getIndexInfoOfType(type, ts.IndexKind.String);
    if (props.length === 0 && index) return alias(type, `[String: ${ref(index.type, `${hint}Value`).swift}]`);
    return struct(type, hint);
  }
  warnings.push(`${hint}: ${checker.typeToString(type)} kept as JSON`);
  return 'JSONValue';
}

/** A Swift type for a type alias of ours that is a list or a table. */
function alias(type, swift) {
  const name = type.aliasSymbol && isOurs(type.aliasSymbol) ? type.aliasSymbol.name : null;
  if (!name) return swift;
  const n = claim(name, type);
  if (!decls.has(n)) decls.set(n, { kind: 'alias', owner: type, name: n, swift, doc: docOf(type.aliasSymbol) });
  return n;
}

function propType(prop) {
  const decl = prop.valueDeclaration;
  if (decl && decl.type) {
    const declared = checker.getTypeFromTypeNode(decl.type);
    if (!(declared.flags & F.TypeParameter)) return declared;
  }
  return checker.getTypeOfSymbol(prop);
}

/** The name a field's declared type goes by, where it names an alias or
 *  interface of ours (`name: Permission`, `openAtLogin: OpenAtLogin | null`):
 *  the checker can lose it on a union it builds again. */
function nodeName(node) {
  if (!node) return null;
  if (ts.isTypeReferenceNode(node)) {
    const symbol = checker.getSymbolAtLocation(node.typeName);
    return symbol && isOurs(symbol) && !node.typeArguments ? symbol.name : null;
  }
  if (ts.isUnionTypeNode(node)) {
    const rest = node.types.filter(
      (t) => !(ts.isLiteralTypeNode(t) && t.literal.kind === ts.SyntaxKind.NullKeyword) && t.kind !== ts.SyntaxKind.UndefinedKeyword,
    );
    return rest.length === 1 ? nodeName(rest[0]) : null;
  }
  if (ts.isParenthesizedTypeNode(node)) return nodeName(node.type);
  return null;
}

function struct(type, hint, extra = {}) {
  if (byType.has(type)) return byType.get(type);
  const name = claim(localName(type) ?? hint, type);
  byType.set(type, name);
  const doc = docOf(type.aliasSymbol && isOurs(type.aliasSymbol) ? type.aliasSymbol : type.getSymbol()) || extra.doc || '';
  const decl = { kind: 'struct', owner: type, name, doc, fields: [] };
  decls.set(name, decl);
  for (const prop of checker.getPropertiesOfType(type)) {
    const pt = propType(prop);
    if (pt.getCallSignatures?.().length > 0) continue;
    const optional = (prop.flags & ts.SymbolFlags.Optional) !== 0;
    const r = ref(pt, nodeName(prop.valueDeclaration?.type) ?? name + pascal(prop.name));
    let swift = r.swift;
    if (WHOLE.has(prop.name) && swift === 'Double') swift = 'Int';
    const nonNull = pt.isUnion() ? pt.types.filter((t) => !isNullish(t)) : [pt];
    const literal = nonNull.length === 1 && nonNull[0].flags & F.StringLiteral ? nonNull[0].value : null;
    decl.fields.push({ name: prop.name, swift, optional, nullable: r.nullable && !optional, literal, doc: docOf(prop) });
  }
  return name;
}

function union(type, parts, hint) {
  const key = parts.map((t) => t.id).sort((a, b) => a - b).join(',');
  if (unionByMembers.has(key)) return unionByMembers.get(key);
  const own = localName(type);
  if (parts.every((t) => t.flags & F.StringLiteral)) {
    const name = claim(own ?? hint, type);
    unionByMembers.set(key, name);
    decls.set(name, { kind: 'words', owner: type, name, words: parts.map((t) => t.value), doc: own ? docOf(type.aliasSymbol) : '' });
    return name;
  }
  if (parts.every((t) => t.flags & F.NumberLiteral)) return 'Double';
  if (parts.every((t) => t.flags & (F.Object | F.Intersection))) {
    const tag = discriminant(parts);
    if (tag) {
      const name = claim(own ?? hint, type);
      unionByMembers.set(key, name);
      const decl = { kind: 'union', owner: type, name, tag, cases: [], doc: own ? docOf(type.aliasSymbol) : '' };
      decls.set(name, decl);
      for (const part of parts) {
        const value = checker.getTypeOfSymbol(checker.getPropertyOfType(part, tag)).value;
        decl.cases.push({ value, swift: struct(part, name + pascal(value)) });
      }
      return name;
    }
  }
  const kinds = new Set(parts.map((t) => (t.flags & (F.String | F.StringLiteral) ? 'String' : t.flags & F.BooleanLike ? 'Bool' : 'other')));
  if (kinds.size === 2 && kinds.has('String') && kinds.has('Bool')) return 'StringOrBool';
  warnings.push(`${hint}: ${checker.typeToString(type)} kept as JSON`);
  return 'JSONValue';
}

function discriminant(parts) {
  const literalTag = (part, name) => {
    const p = checker.getPropertyOfType(part, name);
    return p && checker.getTypeOfSymbol(p).flags & F.StringLiteral ? checker.getTypeOfSymbol(p).value : null;
  };
  const names = checker.getPropertiesOfType(parts[0]).map((p) => p.name);
  const ordered = ['kind', 'type', 'op', ...names.filter((n) => !['kind', 'type', 'op'].includes(n))];
  for (const name of ordered) {
    const values = parts.map((p) => literalTag(p, name));
    if (values.every((v) => v !== null) && new Set(values).size === values.length) return name;
  }
  return null;
}

// --- The surface: methods, notices, events.

function findDecl(file, test) {
  let found = null;
  const visit = (node) => {
    if (!found && test(node)) found = node;
    else ts.forEachChild(node, visit);
  };
  visit(program.getSourceFile(file));
  if (!found) throw new Error(`not found in ${file}`);
  return found;
}

const unwrapPromise = (t) => {
  const symbol = t.getSymbol();
  return symbol?.name === 'Promise' ? checker.getTypeArguments(t)[0] ?? checker.getAwaitedType(t) : t;
};

/** A call's params: one object as it is, otherwise a struct of the named
 *  arguments, or Nothing. */
function paramsOf(signature, hint) {
  const params = signature.getParameters();
  if (params.length === 0) return 'Nothing';
  const types = params.map((p) => checker.getTypeOfSymbol(p));
  const first = ref(types[0], nodeName(params[0].valueDeclaration?.type) ?? `${hint}Params`);
  if (params.length === 1 && !first.nullable && decls.get(first.swift)?.kind === 'struct') return first.swift;
  const name = claim(`${hint}Params`, hint);
  decls.set(name, {
    kind: 'struct',
    owner: hint,
    name,
    doc: 'What the call takes, by name.',
    fields: params.map((p, i) => {
      const decl = p.valueDeclaration;
      const optional = !!(decl && (decl.questionToken || decl.initializer));
      const r = ref(types[i], `${name}${pascal(p.name)}`);
      return { name: p.name, swift: WHOLE.has(p.name) && r.swift === 'Double' ? 'Int' : r.swift, optional: optional || r.nullable, nullable: false, literal: null, doc: '' };
    }),
  });
  return name;
}

function resultOf(signature, hint) {
  const r = ref(unwrapPromise(signature.getReturnType()), `${hint}Result`);
  if (r.swift === 'Nothing') return 'Nothing';
  return r.nullable ? `${r.swift}?` : r.swift;
}

const methods = [];
const notices = [];
const events = [];

const launcherDecl = findDecl(preloadFile, (n) => ts.isVariableDeclaration(n) && n.name.getText() === 'launcher');
const launcherType = checker.getTypeAtLocation(launcherDecl);
const seen = new Set();
for (const member of checker.getPropertiesOfType(launcherType)) {
  const name = member.name;
  seen.add(name);
  const signature = checker.getTypeOfSymbol(member).getCallSignatures()[0];
  const doc = docOf(member);
  if (METHODS[name]) {
    const hint = pascal(name);
    methods.push({ swift: hint, wire: METHODS[name], params: paramsOf(signature, hint), result: resultOf(signature, hint), doc });
  } else if (NOTICES[name]) {
    const hint = pascal(name);
    notices.push({ swift: hint, wire: NOTICES[name], params: paramsOf(signature, hint), doc });
  } else if (EVENTS[name]) {
    const callback = checker.getTypeOfSymbol(signature.getParameters()[0]).getCallSignatures()[0];
    const caseName = camel(name.replace(/^on/, ''));
    const payload = callback.getParameters()[0];
    const r = payload ? ref(checker.getTypeOfSymbol(payload), pascal(caseName)) : { swift: 'Nothing', nullable: false };
    events.push({ swift: caseName, wire: EVENTS[name], payload: r.nullable ? `${r.swift}?` : r.swift, doc });
  } else if (!LEFT_OUT[name]) {
    throw new Error(`preload member "${name}" is neither in the contract nor left out: decide in gen-contract.mjs`);
  }
}
for (const name of [...Object.keys(METHODS), ...Object.keys(NOTICES), ...Object.keys(EVENTS), ...Object.keys(LEFT_OUT)]) {
  if (!seen.has(name)) throw new Error(`preload member "${name}" is gone: update gen-contract.mjs`);
}

const settingsDecl = findDecl(typesFile, (n) => ts.isInterfaceDeclaration(n) && n.name.text === 'LauncherSettingsApi');
const settingsType = checker.getTypeAtLocation(settingsDecl);
for (const member of checker.getPropertiesOfType(settingsType)) {
  const name = member.name;
  const signature = checker.getTypeOfSymbol(member).getCallSignatures()[0];
  if (SETTINGS[name]) {
    const hint = `Settings${pascal(name)}`;
    methods.push({ swift: hint, wire: SETTINGS[name], params: paramsOf(signature, hint), result: resultOf(signature, hint), doc: docOf(member) });
  } else if (!SETTINGS_LEFT_OUT[name]) {
    throw new Error(`LauncherSettingsApi member "${name}" is neither in the contract nor left out`);
  }
}

// --- Swift.

const lines = [];
const out = (s = '') => lines.push(s);
const docLines = (doc, indent) => {
  if (!doc) return;
  for (const line of doc.split('\n')) out(`${indent}///${line ? ' ' + line : ''}`);
};

out('// Generated by scripts/gen-contract.mjs from reference/offlane-app (src/preload/launcher.ts,');
out('// src/shared/launcher). Do not edit: change the generator or the reference and run');
out('// `npm run gen:contract`.');
out('//');
out('// Left out of the contract:');
for (const [name, why] of Object.entries(LEFT_OUT)) out(`//   ${name}: ${why}`);
for (const [name, why] of Object.entries(SETTINGS_LEFT_OUT)) out(`//   settings ${name}: ${why}`);
out('');
out('import Foundation');
out('');
out('extension Contract {');

const sorted = [...decls.values()];
for (const decl of sorted) {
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
    out(`        public var ${ident(f.name)}: ${typeOf(f)}`);
  }
  out('        /// Fields this launcher doesn’t know, kept as they came and written back.');
  out('        public var unknownFields: JSONObject = [:]');
  out();
  const args = fields.map((f) => {
    const def = f.literal !== null && !f.optional ? ` = ${JSON.stringify(f.literal)}` : f.optional || f.nullable ? ' = nil' : '';
    return `${ident(f.name)}: ${typeOf(f)}${def}`;
  });
  // Fields that must be given come first, so the defaults can be left out.
  const required = args.filter((a) => !a.includes(' = '));
  const defaulted = args.filter((a) => a.includes(' = '));
  out(`        public init(${[...required, ...defaulted].join(', ')}) {`);
  for (const f of fields) out(`            self.${f.name.replace(/^`|`$/g, '')} = ${ident(f.name)}`);
  out('        }');
  out();
  out(`        static let knownFields: Set<String> = [${fields.map((f) => JSON.stringify(f.name)).join(', ')}]`);
  out();
  out('        public init(from decoder: Decoder) throws {');
  out('            let container = try decoder.container(keyedBy: AnyCodingKey.self)');
  for (const f of fields) {
    const how = f.optional || f.nullable ? 'decodeIfPresent' : 'decode';
    out(`            ${ident(f.name)} = try container.${how}(${f.swift}.self, forKey: AnyCodingKey(${JSON.stringify(f.name)}))`);
  }
  out('            unknownFields = try container.unknownFields(known: Self.knownFields)');
  out('        }');
  out();
  out('        public func encode(to encoder: Encoder) throws {');
  out('            var container = encoder.container(keyedBy: AnyCodingKey.self)');
  for (const f of fields) {
    const how = f.optional ? 'encodeIfPresent' : f.nullable ? 'encodeNullable' : 'encode';
    out(`            try container.${how}(${ident(f.name)}, forKey: AnyCodingKey(${JSON.stringify(f.name)}))`);
  }
  out('            try container.encode(unknownFields: unknownFields)');
  out('        }');
  out('    }');
}

out();
out('    /// The core’s launcher methods.');
out('    public enum Methods {');
for (const m of methods) {
  docLines(m.doc, '        ');
  out(`        public enum ${m.swift}: ContractMethod {`);
  out(`            public typealias Params = ${m.params}`);
  out(`            public typealias Result = ${m.result}`);
  out(`            public static let name = ${JSON.stringify(m.wire)}`);
  out('        }');
}
out(`        public static let names: [String] = [${methods.map((m) => JSON.stringify(m.wire)).join(', ')}]`);
out('    }');
out();
out('    /// What the launcher tells the core without waiting for an answer.');
out('    public enum Notices {');
for (const n of notices) {
  docLines(n.doc, '        ');
  out(`        public enum ${n.swift}: ContractNotice {`);
  out(`            public typealias Params = ${n.params}`);
  out(`            public static let name = ${JSON.stringify(n.wire)}`);
  out('        }');
}
out('    }');
out();
out('    /// Events from the core.');
out('    public enum Event: Sendable, Hashable {');
for (const e of events) {
  docLines(e.doc, '        ');
  out(`        case ${e.swift}(${e.payload})`);
}
out('        /// An event this launcher doesn’t know, left alone.');
out('        case unknown(name: String, payload: JSONValue)');
out();
out(`        public static let names: [String] = [${events.map((e) => JSON.stringify(e.wire)).join(', ')}]`);
out();
out('        /// An event by its name and payload; one this launcher doesn’t know is noted and kept.');
out('        public init(name: String, payload: JSONValue) throws {');
out('            switch name {');
for (const e of events) out(`            case ${JSON.stringify(e.wire)}: self = .${e.swift}(try payload.decode())`);
out('            default:');
out('                ContractLog.unknown("event", "name", name)');
out('                self = .unknown(name: name, payload: payload)');
out('            }');
out('        }');
out('    }');
out('}');

mkdirSync(dirname(outFile), { recursive: true });
writeFileSync(outFile, lines.join('\n') + '\n');
const count = (k) => [...decls.values()].filter((d) => d.kind === k).length;
console.log(
  `contract: ${count('struct')} structs, ${count('union')} unions, ${count('words')} word sets, ${count('alias')} aliases, ` +
    `${methods.length} methods, ${notices.length} notices, ${events.length} events -> ${outFile}`,
);
for (const w of warnings) console.log(`  note: ${w}`);
