# Den — Agent Reference

Condensed reference for **Den** (https://den.denful.dev), a context-aware, aspect-oriented
framework/library for NixOS, nix-Darwin and home-manager.

- Source: https://den.denful.dev
- Repo: https://github.com/denful/den
- Docs pages are indexed at the end of this file.
- Snapshot date: 2026-11-16, targeting release **v0.20.0**: `github:vic/den` (upstream
  `denful/den`) @ `9bdfbc2` (2026-11-13). This repo's `flake.lock` is on that rev, so the v0.20.0
  mechanisms below — `receiver` / `admits` / `include.at`, origin-matched excludes,
  class-module-only descendant fan-out, and the #694 transition defaults — are **live here**.
  `github:vic/import-tree` is unchanged at `eb1b52e` (2026-09-03). Den is pre-1.0 ("HeadsUp" /
  bleeding-edge) — verify API details against the versioned docs before relying on internals.
- ⚠️ **The #694 transition default is active and noisy.** Any `nixos` / `darwin` / `os` written on
  a *user* aspect (in this repo: `oxce5`'s user-role aspects, e.g. `chimera/wayland/niri`,
  `chimera/tailscale`, `chimera/flatpak`) still reaches `overlord`/`machina-mori`, but den prints
  one `evaluation warning` per host and class listing every entry that arrives only that way,
  until that content is granted explicitly (`user-aspects` on the host, `provides.to-hosts` via
  `mutual-provider`, `receiver = host`, `include.at host`) or
  `den.migrations.user-host-content.acknowledged = true` turns the defaults off and leaves the
  content with the user (§3, §5, §7).
- ⚠️ **Fork note.** Upstream is `denful/den`, but every Den template (and this repo) pins
  **`vic/den` + `vic/import-tree`**. `denful/import-tree` is stale — the npins section of the
  upstream `from-zero-to-den` guide still prints it while the template's `npins/sources.json`
  uses `vic`. Use `vic/import-tree`; don't "fix" it back.

---

## 1. Mental model (read this first)

Den is a **data-transformation pipeline over infrastructure entities**. Functions are applied at
pipeline points; the function's *argument shape* is the condition.

```
flake
└── flake-system { system }              den.systems
    ├── host { host }                    den.hosts.<system>.<name>
    │   └── user { host, user }          den.hosts.<sys>.<name>.users.<name>
    └── home { home }                    den.homes.<system>.<name>
```

Four concerns, orthogonal:

| Concept | Meaning | Option |
|---|---|---|
| **Entity** | typed data record: host, user, home | `den.hosts`, `den.homes`, `den.schema` |
| **Aspect** | composable unit of config spanning Nix classes | `den.aspects` |
| **Policy** | function from context → effects; defines topology/routing | `den.policies` |
| **Quirk** | named structured data emitted by aspects, aggregated via pipes | `den.quirks` |

Entities declare *what exists*; aspects declare *what it does*; policies decide *how things
relate*; quirks let aspects share data without coupling.

**Class** vs **entity kind** is the distinction people trip on first: a *class* (`nixos`, `darwin`,
`homeManager`, `user`, `os`, `wsl`) is a Nix module-evaluation domain and decides which module
system evaluates the content; an *entity kind* (`host`, `user`, `home`, plus custom ones) is a Den
data type and decides how policies dispatch.

### Context vs NixOS module args — the key distinction

- **Den context** (`{ host }`, `{ host, user }`, `{ home }`) is a pipeline value passed as a
  single attrset argument to a **real Nix function**. It is *not* `specialArgs`, not
  `_module.args`. It is evaluated **before** module evaluation, so it cannot cause infinite
  recursion.
- **NixOS module args** (`{ config, pkgs, lib, ... }`) live inside the module system.

The two can be mixed in one function (see "flat-form class module" below) — Den splits the args
for you via `builtins.functionArgs`.

### Aspect-oriented, not host-first

```nix
# One aspect configures every platform/host.
den.aspects.bluetooth = {
  nixos.hardware.bluetooth.enable = true;
  homeManager.services.blueman-applet.enable = true;
  darwin.homebrew.casks = [ "blueutil" ];
};

den.aspects.laptop.includes  = [ den.aspects.bluetooth ];
den.aspects.desktop.includes = [ den.aspects.bluetooth ];
```

### Context-driven dispatch

```nix
# Runs in every context (host, user, home).
{ nixos.networking.firewall.enable = true; }

# Runs only in a { host } scope. Silently skipped elsewhere.
({ host }: { nixos.networking.hostName = host.hostName; })

# Runs only in a { host, user } scope.
({ host, user }: {
  nixos.users.users.${user.userName}.extraGroups = [ "wheel" ];
})
```

The context shape *is* the condition — no `mkIf`, no `enable` flag.

### Content stays with its entity (v0.20.0)

Every entity resolves in its own **scope**, and class content belongs to the scope that wrote it.
A user's `nixos` / `darwin` / `os` does **not** reach its host by nesting: it crosses only through
a delivery that names a receiver (`receiver = host`), because the host accepts it
(`den.batteries.user-aspects`), or — during the #694 transition, until 2027-01-01 — through two
default batteries that keep the old merge and warn about what they carry. Host→user content
(`provides.to-users`, `provides.<user>`) is still built in, and `host-aspects` still works when a
user opts in. See §4, §5 and §7.

---

## 2. Quickstart (flake, flake-parts)

### `flake.nix`

```nix
{
  inputs.nixpkgs.url = "https://channels.nixos.org/nixos-unstable/nixexprs.tar.xz";
  inputs.import-tree.url = "github:vic/import-tree";
  inputs.den.url = "github:denful/den";
  # optional
  inputs.home-manager.url = "github:nix-community/home-manager";
  inputs.home-manager.inputs.nixpkgs.follows = "nixpkgs";
  inputs.flake-parts.url = "github:hercules-ci/flake-parts";

  outputs = inputs:
    (inputs.nixpkgs.lib.evalModules {
      modules = [ (inputs.import-tree ./modules) ];
      specialArgs.inputs = inputs;
    }).config.flake;
}
```

The first three input lines are verbatim `templates/minimal/flake.nix`; the optional ones are added
here. Note you do **not** need `flake-parts` in the inputs at all —
`inputs.den.flakeModule` works with plain `evalModules`. The `imports = [ (inputs.den.flakeModule) ]`
belongs in a module under `modules/`, not here.

### `modules/den.nix`

```nix
{ inputs, den, lib, ... }: {
  imports = [ inputs.den.flakeModule ];           # provides `den` module arg + den.* options

  den.schema.user.classes = lib.mkDefault [ "homeManager" ];
  den.default.homeManager.home.stateVersion = "25.11";

  den.hosts.x86_64-linux.igloo.users.tux = { };
  den.hosts.aarch64-darwin.mac.users.alice = { };

  den.aspects.igloo = {
    includes = [ den.batteries.hostname ];
    nixos = { pkgs, ... }: { environment.systemPackages = [ pkgs.hello ]; };
  };

  den.aspects.tux = {
    includes = [ den.batteries.define-user den.batteries.primary-user ];
    homeManager = { pkgs, ... }: { home.packages = [ pkgs.vim ]; };
  };
}
```

Build: `nix build .#nixosConfigurations.igloo` / `nixos-rebuild build --flake .#igloo`.

### No-flake variant (`npins` + `with-inputs`)

`templates/noflake/default.nix` returns the whole config, not `.config.flake`:

```nix
# default.nix
let
  sources = import ./npins;
  with-inputs = import sources.with-inputs sources { };
  outputs = inputs:
    (inputs.nixpkgs.lib.evalModules {
      modules = [ (inputs.import-tree ./modules) ];
      specialArgs = {
        inherit inputs;
        inherit (inputs) self;      # template only; `with-inputs` supplies it
      };
    }).config;          # template: `.config`  ·  the from-zero-to-den guide: `.config.flake`
in
with-inputs outputs
```

Because the template returns `.config`, its outputs live one level deeper:

```console
nixos-rebuild build --file . -A flake.nixosConfigurations.igloo   # .config
nixos-rebuild build --file . -A nixosConfigurations.igloo         # .config.flake
```

```console
npins init                                            # adds the nixpkgs channel
npins add github vic   import-tree -b main
npins add github denful den         -b main
npins add github vic   with-inputs  -b main
npins add github nix-community home-manager --branch master   # OPTIONAL
```

`with-inputs` is also `vic/with-inputs`, not `denful/with-inputs`, in the template's pins.

### Layout rules

- `import-tree` auto-imports every `.nix` under `./modules` recursively.
- Files/dirs starting with `_` are **ignored** by `import-tree` (use `_nixos/` for plain
  NixOS modules you `imports` yourself).
- `inputs.den.flakeModule` → the `den` module arg. `inputs.den.flakeOutputs.flake` → the
  flake-parts-compatible `flake` output option (needed when there is no flake-parts and you
  contribute `packages`/`checks`/etc.).
- `inputs.den.namespace <name> <export|false|sources>` → aspect namespace (§9).
- `inputs.den.flakeModules.*` (full list, from `nix/default.nix`):

| Module | Purpose |
|---|---|
| `flakeModule` (= `flakeModules.default`) | the `den` module arg + all `den.*` options |
| `flakeModules.dendritic` | dendritic mode: `flake-file.inputs.den.url` mkDefault + `inputs.den.flakeModule` |
| `flakeModules.denTest` | exports `_module.args.denTest` — isolated eval of a single module with `expected` assertions |
| `flakeModules.strict` | strict typing for `den.schema.{host,user,home,aspect,flake}` (undeclared attrs become errors) |

- `inputs.den.templates.<name>.path` → scaffoldable template dirs; `nix flake init -t
  github:denful/den#<name>`. Demos that are *not* `flake init` templates (they use
  `path:../..`): `fleet-demo`, `terranix-demo`, `diagram-demo`, `scoped-import-tree`.

---

## 3. Reference: entities & schema

### `den.schema`

Schema entries are **metadata modules, not aspects**. They provide shared options to every
entity of a kind. Freeform type ⇒ adding a key registers a new **entity kind**.

`den.schema` is built on [gen-schema](https://github.com/sini/gen-schema). Alongside your own
kinds it carries introspection attrs (`_kindNames`, `_topology`, `_edges`, `_roots`, `_leaves`,
`_refEdges`, `_declarationKeys`, `_collectionKeys`, `_reservedCollectionKeys`) that the pipeline
consumes. Ignore them; they are not settable.

| Path | Type | Purpose |
|---|---|---|
| `den.schema.conf` | deferredModule | applied to host, user **and** home |
| `den.schema.host` | deferredModule | applied to all hosts (inherits `conf`) |
| `den.schema.user` | deferredModule | applied to all users (inherits `conf`) |
| `den.schema.home` | deferredModule | applied to all homes (inherits `conf`) |
| `den.schema.aspect` | deferredModule | applied to all aspects; set `isStrict` here for strict aspects |

Per-schema-entry attributes:

| Attr | Type | Default | Meaning |
|---|---|---|---|
| `includes` | listOf raw | `[]` | aspects/policies activated for every entity of the kind |
| `excludes` | listOf raw | `[]` | suppressed for every entity of the kind |
| `admits` | attrset | `{ default = null; allow = [ ]; deny = [ ]; }` | what entities of this kind accept as a delivery receiver; `default` is `null`/`"allow"`/`"deny"`, lists join across layers (§5) |
| `policyEnforcement` | nullOr enum | `null` | who may exclude the policies entities of this kind register: `"strict"` / `"per-policy"` / `"lenient"` (§5) |
| `isEntity` | bool | computed | real entity (fan-out/policy target); set explicitly for content-free kinds |
| `isolated` | bool | `false` | **deprecated, warns** (v0.20.0): entity scopes are already bounded. Still keeps a non-entity scope's content out of its ancestors, and withholds its users from a host's `user-aspects` |
| `isStrict` | bool | `false` | build this kind's instances closed (undeclared attrs throw); `den.lib.strict` is the entry `{ isStrict = true; }` |
| `inherits` | listOf kind | `[]` | kinds whose declarations this kind includes, e.g. `den.schema.host.inherits = [ den.schema.conf ]` |
| `parent` | nullOr str | `null` | enclosing entity kind (e.g. `user.parent = "host"`) |
| `collisionPolicy` | nullOr enum | `null` | see collision policy below |

Kind inheritance uses `inherits`, not `imports`: importing a kind value
(`den.schema.host.imports = [ den.schema.conf ]`) still evaluates but is deprecated and warns.
`imports` remains the normal spelling for ordinary modules on a schema entry (home's `system`
option is declared that way).

Element check: a bare **string** in `includes`/`excludes` throws at eval. String policies no
longer work — use the attrset. A function (parametric aspect reference) is allowed.

Entities also accept their own `includes`/`excludes` (`den.hosts.<sys>.<name>.includes`,
`den.homes.<sys>.<name>.excludes`, …). They are declared on `den.schema.conf`, so they work even
on a strict kind, and they are the most specific activation site: an instance's `includes` are
appended after its kind's schema includes, and instance `excludes` apply to its subtree.

### Migration flags (v0.20.0)

`den.migrations.user-host-content.acknowledged = true` adopts the #694 end state now: a user's
`nixos` / `darwin` / `os` stays with the user, and only explicitly included
`den.batteries.user-aspects` / `den.batteries.mutual-provider` apply. Until 2027-01-01 both
batteries ride along as **transition defaults** on every host, and den warns once per host and
class about content that arrives only through them. Nothing reads the clock — the release planned
for that date removes the shims; until then, updating `den` is what changes behaviour.

### Strict mode

Strictness is a property of a kind, not a global module switch:

```nix
{ den, ... }: {
  den.schema.host = den.lib.strict;        # = { isStrict = true; }
  # equivalently: den.schema.host.isStrict = true;
}
```

A strict kind's instances replace the open freeform type with a closed one, so an undeclared
attribute is refused instead of stored. Den reads `isStrict` for `host`, `user`, `home`, `aspect`
and `flake`; `inputs.den.flakeModules.strict` sets all five. Custom registries follow the kind
when they pass `strict = den.schema.<kind>.isStrict` to `den.lib.schema.mkInstanceType`.

The older spelling `den.schema.<kind>.imports = [ den.lib.strict ]` still works but is deprecated
and warns; only a direct `den.lib.strict` in the entry's `imports` is recognised.

Built-in entity topology is pre-wired in `modules/options.nix`:
`den.schema.user.parent = "host"` and `den.schema.home.parent = "host"`. That DAG is what the
pipeline uses for descendant fan-out (§4) and class-module arg promotion.

Pre-registered kinds:

| Kind | Registered by |
|---|---|
| `conf`, `fleet` | `modules/options.nix` (`conf = {}`, `fleet = {}`) |
| `host`, `user`, `home` | `modules/options.nix` |
| `flake`, `flake-system`, `flake-parts`, `default` | `modules/context/flake-schema.nix` |
| `wsl-host` | the `wsl` battery's `host-to-wsl-host` policy (`resolve.to "wsl-host"`), per host with `wsl.enable` |
| `hm-host` | **not** pre-registered: the `homeManager` battery only *reads* `den.schema.hm-host.includes`; declare that kind yourself to use the hook |

Anything else is added by a battery or by you — writing `den.schema.my-kind = { … }` registers it.
`den.schema.hm-host.includes = [ … ]` is therefore the way to add aspects to every host that
enables home-manager, and declaring it is what creates the kind.
`default` is the `den.default` routing kind; the old `*-to-default` policies are gone and
`den.default` is injected as a schema include for `host`/`user`/`home` instead
(`modules/aspects/defaults.nix`).

### `den.hosts` — `attrsOf systemType`

Keyed `<system>.<name>`; the flat form `den.hosts.<name> = { system = …; }` is normalised to
the same thing.

| Option | Type | Default |
|---|---|---|
| `name` | str | attr name |
| `hostName` | str | `name` |
| `system` | str | parent key (`x86_64-linux`, `aarch64-darwin`, …) |
| `class` | str | `nixos` for `*-linux`, `darwin` for `*-darwin` |
| `aspect` | raw | `den.aspects.<name>` |
| `users` | attrsOf userType | `{}` |
| `description` | str | `<class>.<hostName>@<system>` |
| `resolved` | raw | resolved aspect from the pipeline |
| `instantiate` | raw | `nixosSystem` / `darwinSystem` / `system-manager` per class |
| `intoAttr` | listOf str | `[ "nixosConfigurations" name ]` / `darwinConfigurations` / `systemConfigs` |
| `collisionPolicy` | null \| `error`\|`den-wins`\|`class-wins` | `null` |
| `includes` / `excludes` | listOf raw | `[]` — aspects/policies for this instance only (`den.schema.conf` option) |
| `home-manager.enable` / `.module` | bool / deferredModule | some user lists `homeManager`; `inputs.home-manager.<class>Modules.home-manager` |
| `hjem.enable` / `.module` | same | same, for `hjem` |
| `nix-maid.enable` / `.module` | same (NixOS only) | same, for `maid` |
| `wsl.enable` / `.module` | bool (default `false`) / deferredModule | `inputs.nixos-wsl.nixosModules.default` |
| `*` | from `den.schema.host` + freeform | |

`intoAttr = [ ]` omits placement entirely (the microvm tutorial uses it for a guest that is
built but not exposed as a top-level flake output).

### `den.hosts.<sys>.<name>.users.<user>` — `attrsOf userType`

| Option | Type | Default |
|---|---|---|
| `name` | str | attr name |
| `userName` | str | `name` |
| `classes` | listOf str | `[ "user" ]` — Nix classes this user participates in |
| `aspect` | raw | `den.aspects."<user>@<host>"` **and** `den.aspects.<user>` (both apply) |
| `host` | raw | parent host |
| `resolved`, `collisionPolicy` | | as host |
| `includes` / `excludes` | listOf raw | `[]` — instance-only activation |
| `*` | `den.schema.user` + freeform | |

### `den.homes` — `attrsOf homeSystemType`

Key `user@host` binds a home to a host user; a bare key is a standalone home.

| Option | Type | Default |
|---|---|---|
| `name` | str | registry key (`tux@igloo`) — this is what `home.name` sees |
| `userName` | str | part before `@` |
| `hostName` | nullOr str | part after `@`, `null` when standalone |
| `host` / `user` | raw | bound entities or `null` |
| `system` | str | parent key (identity key — declared in `den.schema.home`'s own `imports`) |
| `class` | str | `homeManager` |
| `description` | str | `home.<userName>@<system>` |
| `aspect` | raw | `den.aspects."<user>@<host>"` + `den.aspects.<user>` |
| `pkgs` | raw | `inputs.nixpkgs.legacyPackages.<system>` |
| `instantiate` | raw | `inputs.home-manager.lib.homeManagerConfiguration` |
| `intoAttr` | listOf str | `[ "homeConfigurations" name ]` |
| `resolved`, `collisionPolicy` | | as host |
| `includes` / `excludes` | listOf raw | `[]` — instance-only activation |
| `*` | `den.schema.home` + freeform | |

Every entity also gets `id_hash` (safe comparison; `==` is fragile across module boundaries).

Entity module merge order: **entity itself → `den.schema.<kind>` → `den.schema.conf` → the
kind's built-in type**.

### Entity merge order for home-manager

```nix
den.homes.x86_64-linux."tux@igloo" = { };
den.aspects.tux.homeManager.programs.git.enable = true;               # every tux
den.aspects."tux@igloo".homeManager.programs.git.userEmail = "tux@igloo.example";  # this home only
```

### Freeform metadata

```nix
den.hosts.x86_64-linux.laptop = { users.alice = {}; gpu = "nvidia"; };

den.aspects.laptop.includes = [
  ({ host, ... }: lib.optionalAttrs (host ? gpu) { nixos.hardware.nvidia.enable = true; })
];
```

Prefer `den.schema.host` when an attribute must exist on **every** entity of a kind (gives type
checking + docs):

```nix
den.schema.host = { host, lib, ... }: {
  options.hardened = lib.mkEnableOption "Is it secure";
  config.hardened = lib.mkDefault true;
};
den.schema.user = { user, lib, ... }: { config.classes = lib.mkDefault [ "homeManager" ]; };
```

---

## 4. Reference: aspects

An aspect is an attrset bundling modules for one or more Nix classes, plus `includes`,
`provides`, `excludes`, `meta`, `classes`.

```nix
den.aspects.gaming = {
  nixos = { pkgs, ... }: { programs.steam.enable = true; };
  homeManager = { pkgs, ... }: { programs.mangohud.enable = true; };
  includes = [ den.aspects.performance ];
  provides.emulation = { nixos.virtualisation.libvirtd.enable = true; };
};
```

Den **auto-creates** an empty aspect per entity (`den.aspects.<host>`, `den.aspects.<user>`,
`den.aspects.<home>`, plus `den.aspects."<user>@<host>"` when a `user@host` home is declared).
Declare `den.aspects.*` manually only for shared aspects, or to *extend* the auto-created ones
(any file may).

An auto-created aspect is a plain attrset with one empty bucket per class the entity enables
(`nixos` for a host, `homeManager` for a home, the user's `classes` list for a user) — the
entity's `aspect` field is resolved through a parametric self-provide, so the value itself need
not be a function. Every aspect is callable through its built-in `__functor`.

### `den.ful` — namespaced aspect collections

`den.ful.<ns>` is an `attrsOf namespaceType` holding a namespace container whose freeform keys
are aspects (plus `schema`, `classes`, `_`). Populated by `inputs.den.namespace` or by merging
upstream `flake.denful.<ns>` output. `inputs.den.namespace "eg" true` also creates a module arg
alias `eg`. See §9.

### Keys of an aspect

| Key | Type | Meaning |
|---|---|---|
| `<class>` | module / function-module | config merged into entities of that class |
| `includes` | listOf provider | providers (aspects, sub-aspects, functions) pulled in |
| `excludes` | listOf provider | aspects/policies excluded from this subtree; on a host's own aspect, from the host's users too (§5) |
| `admits` | attrset | what this entity accepts as a receiver; `{ default = null; allow = [ ]; deny = [ ]; }` (v0.20.0, §5) |
| `policyEnforcement` | nullOr enum | who may exclude the policies this aspect registers (§5) |
| `provides` (alias `_`) | submodule | legacy sub-aspect namespace; `<aspect>.provides.<name>` is also reachable as `<aspect>.<name>`. Direct nesting is current, but `provides` is still required for the cross-entity keys `to-users`, `to-hosts` and `<host>` on a user aspect. `<aspect>._` includes every depth-1 child |
| `policies` | policy registry | named policy functions, activated by placing in `includes` |
| `meta` | freeform submodule | `handleWith`, `aspect-chain`, `collisionPolicy`; `guard`/`aspects` for conditional aspects; plus auto `name`/`loc`/`file`/`self` |
| `classes` | lazyAttrsOf raw | class schemas declared by this aspect, merged into `den.classes` |
| `name`, `description` | str | |
| `__functor` | function | makes the aspect callable; built-in default dispatches on context |
| `__args` | internal | parametric aspect args — not an authoring surface |

`den.lib.parametric` is **deprecated**: every aspect already has a `__functor`.

### Key classification (what is a class, a quirk, or a child aspect)

`classifyKeys` (`nix/lib/aspects/fx/key-classification.nix`) sorts each aspect key into one of
four buckets, in this order:

| Key matches | Category | What happens |
|---|---|---|
| `den.quirks` | pipe key | collected as quirk/pipe data |
| `den.classes` | class key | emitted as a class module |
| a nested aspect (value carries a class/pipe/structural key) | nested key | walked as a sub-aspect |
| none of the above | unregistered class key | falls through to class (backwards compat) |

Pipe keys are checked first, so a quirk name always beats a same-named class key — but the
registries **assert** they never collide (`den.classes`/`den.quirks` share a key ⇒ eval error).
`isStructuralKey` (exported as `den.lib.aspects.fx.keyClassification.isStructuralKey`) is what
marks `includes`/`excludes`/`provides`/`meta`/`policies`/`classes` as non-content.

### Reserved keys

Keys that match no registry would be dispatched as an unregistered class. To carry your own
metadata on an aspect, reserve it globally:

```nix
den.reservedKeys = [ "settings" "tags" ];
```

Reserved keys are structural: the pipeline ignores them entirely, so the value you wrote is left
as-is for whatever reads it (the aspect-settings generator, §4). They are **not merged** across
modules — last definition wins silently.

### Static vs parametric includes

- Plain attrset / module-signature function (`{ ... }:` / `{ config, ... }:`) → **static**,
  emitted once.
- Any function requesting context (`{ host }`, `{ user }`, `{ home }`, `{ host, user }`) →
  **parametric**, deferred and re-resolved per matching scope.
- Function accepting `{ class, aspect-chain }` → static leaf receiving the class being resolved
  and the `meta.aspect-chain` of the current aspect (most recent last).

### Parametric binding rules (3 cases)

At scope `S`, destructuring an entity-kind arg:

1. **In context at `S`** → bound once, emit at `S`.
2. **Descendant in the schema DAG** (`user` under `host`) → fan out once per descendant, each
   emitting **class-locally at `S`**.
3. **Neither** (misplaced arg, or any entity kind at root/flake scope) → **silently inert**, no
   warning. (Deliberate: legit fan-out and misplacement are indistinguishable without whole-fleet
   context, so a warning would fire on correct code.)

A **static** aspect's class module that names a *descendant* kind fans out once per instance of
that kind, with the instance bound in that module's context — the rest of the aspect stays at the
including scope:

```nix
# included at HOST scope — `user` is a descendant of `host` → this nixos module emits per user
den.aspects.desktop = {
  nixos = { user, ... }: { users.users.${user.userName}.extraGroups = [ "video" "input" ]; };
};
```

For a static aspect, only the class module that needs the descendant fans out (v0.20.0, #761).
The aspect's `includes`, `policies`, `provides`, static class content and pipe keys apply
**once** at the including scope, a host with no users still keeps them, and an optional arg
(`user ? null`) is not fanned. A class key defined more than once where one definition needs the
descendant is emitted per definition — at the fanning scope and again at the kind's own scope.
(Before v0.20.0 the whole aspect was promoted, so includes/provides fanned and a userless host
lost everything.) An aspect-level parametric function still fans as a whole.

Consequence: a host-scope `{ user, ... }` aspect fans out over users but emits on the *host*
class. It does **not** deliver `homeManager` content to users. To target another entity, use
`provides.to-users` / `provides.<name>`, an explicit policy, or the `host-aspects` battery.

Cross-entity delivery (host configuring a sibling host) is **not** expressible via parametric
args.

### Where class content actually lands

Every entity resolves in its own **scope**, and each scope only delivers *some* classes:

| Scope | Delivers |
|---|---|
| host (`den.aspects.igloo` + its `includes` + `den.schema.host.includes`) | `nixos`, `darwin`, `os` |
| user (`den.aspects.tux` + its `includes` + `den.schema.user.includes` + `den.default`) | `homeManager`, `user` |
| `den.default` | walked in both: owned configs land **once**, parametric includes per matching scope (`{ host }` = host + each user) |

A `homeManager` key the host scope walks is **dropped, silently** — there is no route from host
scope into a user's home. Same for `user` at host scope.

| Written on | Class | Lands in |
|---|---|---|
| `den.aspects.igloo` | `nixos` / `os` | igloo's OS config |
| `den.aspects.igloo` | `homeManager`, `user` | **nowhere** |
| `den.schema.host.includes` | `nixos` | igloo's OS config |
| `den.schema.host.includes` | `homeManager` | **nowhere** |
| `den.aspects.igloo.<child>` (not a user name) | any | **nowhere** — children are not walked unless `includes`d |
| `den.aspects.tux` | `homeManager` | tux's home only |
| `den.aspects.tux` | `user` | `users.users.tux` on igloo |
| `den.aspects.tux` | `nixos` / `os` / `darwin` | stays in tux's scope; during the #694 transition it also reaches tux's hosts (warned, ends 2027-01-01), and permanently only where the host includes `user-aspects` |
| `igloo.provides.to-users` | `homeManager` | every user on igloo |
| `igloo.provides.to-users` | `nixos` | igloo's OS config, once |
| `igloo.provides.tux` | `homeManager` / `user` | tux only |
| `tux.provides.igloo` | `homeManager` | tux's home, only on igloo |
| `tux.provides.igloo` / `to-hosts` | `nixos` | igloo's OS config, through `mutual-provider` (transition default now, opt-in after) |
| `igloo.includes = [ den.batteries.host-aspects ]` + user opts in | `homeManager` | that user's home |
| `den.schema.user.includes = [ den.batteries.host-aspects ]` | `homeManager` | every user's home |
| `igloo.includes = [ den.batteries.user-aspects ]` (or on the schema) | users' `nixos` / `os` / `darwin` | igloo's OS config |
| `policy.include.at host aspect` from a user policy | `nixos` | igloo's OS config (§5) |
| `policy.provide { receiver = host; … }` from a user policy | `nixos` | igloo's OS config (§5) |
| `policy.include aspect` from a user policy | `nixos` | **lands in tux's scope**; reaches igloo only through `user-aspects` (transition default now, warned) — with the flag set it stays with tux |

⚠️ [#694](https://github.com/denful/den/issues/694), changed in v0.20.0: an untargeted
`nixos` / `darwin` / `os` on a **user** aspect no longer reaches the user's hosts by nesting, and
the end state keeps it in the user scope. During the transition (until 2027-01-01, or until
`den.migrations.user-host-content.acknowledged = true`) the `user-aspects` and `mutual-provider`
transition defaults still carry it, and the host logs one warning per class (`nixos`, `darwin`,
`os`) listing each entry that arrives only that way. To keep the content deliberately: include
`den.batteries.user-aspects` on the host (optionally
`(den.batteries.user-aspects { users = [ "tux" ]; })`), or send it through
`provides.to-hosts` with `den.batteries.mutual-provider`. To keep it with the user: the `user`
class, a `receiver = host` delivery, or the acknowledgement flag.

Use `to-users` when the *host* decides; use the `host-aspects` battery when each *user* decides
whether to take the host's home config.

### Three kinds of aspect attributes

1. Owned configs — `den.aspects.laptop.nixos.networking.hostName = "laptop";` (attrset or function)
2. Includes — `includes = [ … ];`
3. Provides — named sub-aspects:
   ```nix
   den.aspects.igloo.gpu = { host, ... }: lib.optionalAttrs (host ? gpu) { … };
   den.aspects.igloo.provides.alice.homeManager.programs.vim.enable = true;
   ```
   Cross-entity special keys (permanent API, they become cross-entity policy effects during the
   tree walk — no battery needed):
   ```nix
   den.aspects.igloo = {
     provides.to-users = { user, ... }: { homeManager.programs.helix.enable = user.name == "alice"; };
     provides.to-hosts = { host, ... }: { nixos.programs.nh.enable = host.name == "igloo"; };
     provides.igloo.nixos.programs.emacs.enable = true;
   };
   ```
   `provides.to-users` works on a feature aspect the host includes too, so one aspect can carry
   both its system and user parts. Note: `provides` is composition, not override — to make one
   depend on the other, include it explicitly.

### Class modules (two-layer vs flat)

```nix
# Two-layer: context outside, module args inside
den.aspects.a = { host }: { nixos = { config, pkgs, ... }: { networking.hostName = host.name; }; };

# Flat: mixed — Den splits args by shape
den.aspects.a = { nixos = { host, config, pkgs, ... }: { networking.hostName = host.name; }; };

# Full application: every arg is a context arg → called directly
den.aspects.a = { nixos = { host }: { config, ... }: { networking.hostName = host.name; }; };
```

Rules:

- Flat-form class modules **must** include `...` (the module system passes extra args).
- Full application (all args are context args) needs no `...`.
- Aspect-level context wrappers should **omit** `...`.
- Missing **entity** arg ⇒ module is **skipped** with `lib.warn` (no error). Non-entity args are
  left to the module system.
- Den injecting an arg that the module system also supplies (`specialArgs`/`_module.args`) →
  **error by default**.

Mechanism: `builtins.functionArgs` → args found in the pipeline context are pre-applied; the rest
are advertised via `lib.setFunctionArgs`; at call time the wrapper merges both.

### Getting non-entity data into class modules

In preference order:

1. **Close over `inputs` in the defining file.** `{ inputs, ... }: { den.aspects.x.nixos.imports = [ inputs.disko.nixosModules.disko ]; }`
2. **`flake-scope` battery** exposes `lib`, `inputs`, `den` to pipeline functions *and* class
   modules (`inputs'`, `den`).
   ```nix
   den.default.includes = [ den.batteries.flake-scope ];
   den.aspects.tux.homeManager = { inputs, pkgs, ... }: { … };
   ```
3. **home-manager `extraSpecialArgs`** on the host:
   ```nix
   den.aspects.igloo.nixos.home-manager.extraSpecialArgs.site = "example.com";
   den.aspects.tux.homeManager = { site, ... }: { … };
   ```
4. A real `specialArgs` (only if the arg must be visible during `imports` resolution).

Entity data (`host`, `user`, `home`) never needs any of this.

### Collision policy

Resolved from four levels, first non-null wins: aspect `meta.collisionPolicy` → entity
`collisionPolicy` → `den.schema.<kind>.collisionPolicy` → `den.config.classModuleCollisionPolicy`
(global default `"error"`).

Values: `"error"` (throw), `"den-wins"`, `"class-wins"` (warn + win).

### `den.default`

Applied to **all** hosts, users and homes (injected as a schema include). Right place for
`stateVersion` and global policy.

```nix
den.default = {
  nixos.system.stateVersion = "25.11";
  homeManager.home.stateVersion = "25.11";
  includes = [ den.batteries.define-user den.batteries.inputs' ];
};
```

Owned/static configs are deduplicated across pipeline stages, so they land **once**. Parametric
functions in `den.default.includes` are not deduplicated: every scope whose context has the
function's arguments calls it, so `{ host }` runs at the host **and** at each user on that host,
while `{ host, user }` runs only at users. During the #694 transition a user-scope
`nixos`/`darwin`/`os` emission still reaches the host, so a `{ host }` function that sets host
options defines them once per user as well — list/`lines` options duplicate their content, and
unique or read-only options throw; after `den.migrations.user-host-content.acknowledged = true`
the user-scope copy stays with the user. A `{ host, user }` function still lands on the host at
most once in either mode: at the host scope it fans out over the users and emits on the host
(§4 descendant fan-out). To land host options exactly once, put host-only parametric aspects in
`den.schema.host.includes`, or keep the aspect static and take `host` in the class module
(`nixos = { host, ... }: { … };`).
Write includes as bare functions — `den.lib.perHost`/`perUser`/`perHome` still exist but warn;
`den.lib.take.exactly` is deprecated.

### Aspect settings (typed per-host tunables)

Pattern, not a battery. Lets an aspect declare a typed slot and read it as `host.settings.<path>`.

```nix
den.reservedKeys = [ "settings" ];        # 1. reserve the key (not dispatched as class/nested aspect)

den.aspects.kernel = {
  settings.variant = lib.mkOption {        # 2. declare on the STATIC aspect attrset
    type = lib.types.enum [ "lts" "latest" ];
    default = "latest";
  };
  nixos = { host, pkgs, ... }:
    let cfg = host.settings.kernel; in {
      boot.kernelPackages = if cfg.variant == "lts" then pkgs.linuxPackages else pkgs.linuxPackages_latest;
    };
};

den.hosts.x86_64-linux.igloo = {          # 3. set per host
  users.tux = { };
  settings.kernel.variant = "lts";
};
```

Plus a generator module (`_settings-type.nix`, user code) attached to `den.schema.host.imports`
that walks `den.aspects` and emits one typed `settings` submodule per aspect-tree node,
skipping `isStructuralKey k || den.classes ? k || den.quirks ? k`. See
https://den.denful.dev/guides/aspect-settings/ for the full generator source.

Rules: settings paths mirror the aspect tree; only branches with a `settings` block get an
option; `settings` holds **declarations** (use `mkOption { default = … }` or module-shaped
`config`/`imports`), never bare values; reserved keys are **not merged** (last definition wins
silently); `settings` on a fully-functional aspect is invisible to the generator; `settings` are
inputs to one entity — use **quirks** to publish data for collection; priority order is
`default` < `mkDefault` < plain value < `mkForce`.

### Manual resolution (library use)

```nix
aspect = den.lib.aspects.resolve "nixos" (den.aspects.my-aspect { host = den.hosts.x86_64-linux.laptop; });
nixosConfigurations.my-laptop = lib.nixosSystem { modules = [ aspect ]; };
```

`den.lib.aspects.resolve` is **internal** — upstream explicitly marks it "not a public API". Call
it only when building custom pipeline stages. The supported entry points are:

```nix
den.hosts.<sys>.<name>.mainModule          # fully-resolved module for a host (also the escape
                                           # hatch when migrating from a non-Den flake)
den.hosts.<sys>.<name>.resolved             # the resolved aspect record
den.lib.resolveEntity "flake" { }          # public entity resolver used by the pipeline itself
```

---

## 5. Reference: policies

A policy is a **function from context to a list of effects**. Declaring it in `den.policies` only
*registers* it; it fires when placed in an `includes` list and its argument shape is satisfied.

```nix
den.policies.host-to-peers = { host, ... }:
  let inherit (den.lib.policy) resolve; in
  [ (resolve { myFlag = true; }) ];
```

### Activation

```nix
den.default.includes    = [ den.policies.p ];   # everywhere
den.schema.host.includes = [ den.policies.p ];   # every host
den.aspects.igloo.includes = [ den.policies.p ]; # this aspect subtree
```

`excludes` prevents firing in a subtree. From v0.20.0 matching is by **origin**: an exclude
removes exactly the record it names — and an aspect exclude also removes the policies originating
from it. A host's own aspect excludes reach its users too. See *Excludes* below. Aspects and
policies mix freely in `includes`. Use `den.lib.policy.mkPolicy name fn` for inline policies that
don't need the registry — it returns `{ __isPolicy = true; name; fn; }`, which is how the pipeline
tells a policy from an aspect.

### Effect constructors (`den.lib.policy.*`)

| Effect | Meaning |
|---|---|
| `resolve bindings` | new scope with bindings merged into context |
| `resolve.shared bindings` | shared (non-isolated) fan-out |
| `resolve.to kind bindings` | resolve a specific entity kind |
| `resolve.shared.to kind bindings` | shared fan-out + explicit kind |
| `resolve.withIncludes includes bindings` | attach includes to the new scope |
| `resolve.shared.withIncludes includes bindings` | shared fan-out + attached includes |
| `resolve.to.withIncludes kind includes bindings` | explicit kind + attached includes |
| `include aspect` | inject an aspect into the firing scope — emitted for the firing **entity**, not moved to an ancestor. A host-registered policy firing at a user scope additionally sends the include's host-class part to the host, while the user keeps its full copy (v0.20.0) |
| `include.at entity aspect` | include and name the entity the content attaches to; must be a relatum of the instance, and the receiver's `admits` applies |
| `include.atClass class entity aspect` | same, resolved for `class` instead of the entity's own class (entities with no class, or another class's part) |
| `exclude aspect` | remove an aspect (and the policies originating from it) |
| `deliver spec` | user-facing delivery primitive (below); `receiver` is **not** a `deliver` field |
| `route spec` | sugar over `deliver`: `fromClass`→`from`, `intoClass`→`to`, `path`→`at`, `reinstantiate`→`mode = "verbatim"`; accepts `receiver` |
| `provide spec` | sugar over `deliver`: `class`→`to`, `module`→`from.module`; accepts `receiver` |
| `instantiate spec` | request post-pipeline instantiation (entity, or `{ name, class, instantiate, intoAttr }`) |
| `spawn { classes ? null }` | deferred node spawn, resolved post-walk over the parent's full scope tree (host + siblings) so projected content sees fleet-wide pipe values |
| `pipe` | pipe builder |
| `pipelineOnly value` | tag a value `collisionPolicy = "class-wins"` |
| `mkPolicy name fn` | build `{ __isPolicy = true; name; fn; }` |
| `strict policy` | mark a policy so only its registrant may exclude it under `policyEnforcement = "per-policy"` |
| `for entity policy` / `when predicate policy` | conditional wrappers (preserve identity, so an exclude of the wrapped record still matches) |

### `policy.resolve` — enrichment vs entity resolution

Bindings whose keys match `den.schema` kinds ⇒ **new child scope**. Non-entity keys ⇒ **enrich**
the current scope (no new scope; deferred aspects needing the bindings are drained).

```nix
policy.resolve { myFlag = true; }                 # enrichment
policy.resolve.to "user" { inherit host user; }   # entity resolution
```

### `policy.deliver`

```nix
policy.deliver {
  from = "myClass";                  # source class name (class source)
  to = "nixos";                      # target class
  at = [ "services" "myService" ];   # attrpath; [] = merge at class root
  mode = "merge";                    # "merge" (default) | "nest" | "verbatim"
  guard = args: args.options ? myService;      # optional
  adaptArgs = args: { osConfig = args.config; }; # optional
}
```

- `merge` — union into the target class bucket (use `at = []`).
- `nest` — evaluate and place at `at`.
- `verbatim` — place collected module wrappers **by reference** (for targets whose `merge`
  re-instantiates, e.g. microvm guest config). `deliver` has no `reinstantiate` flag — use
  `mode`; `policy.route` still accepts `reinstantiate = true` as sugar for it. Class sources only.
- `guard` failing ⇒ contributes nothing. `adaptArgs` adapts module args (with non-empty `at`,
  source modules eval in a submodule whose `specialArgs` = `adaptArgs` applied to target args).
- `policy.deliver` deliberately has **no** `appendToParent` — use a class source whose `to` already
  names the target. Route-internal mechanism fields (`collectSubtree`, `appendToParent`,
  `instantiate`, `adapterKey`, `adapterModule`, …) ride through `deliver`'s private `__extra`; they
  are not part of the `deliver` surface.
- Passing both `path` and `intoPath` to `policy.route` is an error. `intoPath` is the public
  alias that pairs with `fromClass`/`intoClass` (the `forward` battery's naming).
- `policy.route` also accepts `collectSubtree = true` — also collect the source class's content
  from descendant scopes, not just this scope. That is what the built-in `packages-to-flake-parts`
  uses so per-system `packages` gather host/user contributions.

### `receiver` — where a delivery lands

`policy.provide`, `policy.route` and `den.batteries.forward` accept `receiver = <entity record>`
(v0.20.0). Without it a delivery stays in its **source scope** — with one exception: a
`provide`/`route` emitted by a policy that fires **below its registrant** (a host-registered
`{ host, user, … }` policy firing at a user scope) is aimed at the registrant when its target
class is the registrant's own class (or `os`); a route into a user-side class stays where it
fired. With `receiver` the delivery lands in the first scope, walking up from the source
(inclusive), whose own entity is that record:

```nix
den.policies.user-motd = { host, user, ... }: [
  (den.lib.policy.provide {
    class = host.class;
    module.environment.etc."motd.d/${user.userName}".text = "Hello, ${user.userName}";
    receiver = host;
  })
];
den.schema.user.includes = [ den.policies.user-motd ];
```

- Matching is by **identity**, not name/kind: a record copied with `//` keeps the original's
  identity, so it still delivers to the original's scope.
- The receiver must be on the source scope's ancestor chain — a user on igloo cannot deliver to
  iceberg. A non-entity value (no `id_hash`) is an error.
- A standalone home binds a `host` it does not sit under: guard user-side routes with
  `host ? class && home == null`, as den's own batteries do.
- Scopes without their own entity (a microvm guest scope that binds the real `host`) are passed
  over, so `receiver = host` there lands on the real host.
- Den's own channels — `homeManager`, `hjem`, `maid`, `user`, user shells — already deliver with
  `receiver = host`, and `makeHomeEnv` builds its `userForward` that way; a delivery you write by
  hand stays in its source scope until you add `receiver`.

### Receiving: `admits` and `policyEnforcement`

A receiver decides which deliveries land on it. Both options sit on an entity's **aspect** and on
its **kind's schema**:

```nix
den.aspects.igloo.admits = {
  default = "deny";                          # null/"allow" (default) or "deny"
  allow = [ den.policies.trusted ];
  deny  = [ den.aspects.tux.policies.to-host ];
};
den.schema.host.policyEnforcement = "strict"; # "strict" | "per-policy" | "lenient"
```

- `deny` withholds deliveries **from the listed origins**; `default = "deny"` refuses every
  delivery that isn't allowed, naming the source and policy. `deny` wins over `allow`.
- Entries match by **value** — a policy record or an aspect, including its origin chain — not by
  name. Two policies called `deliver` are two entries.
- Layers join: the kind's schema and the entity's aspect both apply, and a `"deny"` default in
  any layer cannot be loosened by another.
- **Den's own channels land unconditionally** (`user-to-host`, the home-env forwards). The
  `user-aspects` acceptance is not a channel and is gated as a whole battery: under
  `default = "deny"` it must appear in `admits.allow`, or den throws.
- `policyEnforcement` decides who may **exclude** the policies this entity registers: `"strict"`
  (registrant only), `"per-policy"` (default — each policy decides, via `policy.strict`), or
  `"lenient"`. The strictest value in any layer wins; a policy registered on both sides
  (`den.default`) stays excludable from either side.
- Not checked: a `forward` written as aspect content (outside a policy include), and a forward
  built by a function at walk time.

### Excludes (origin-matched, v0.20.0)

- An **aspect** exclude removes the aspect and the **policies that originate from it** (a
  sub-aspect counts; the match stops at a path boundary, so `tools` does not reach `toolsx`).
- A **policy** exclude removes exactly that record, by value: `excludes = [ den.policies.p ]` and
  `policy.exclude den.policies.p` both match it, but never another record that shares its name.
- `policy.when` / `policy.for` / `policy.strict` wrappers stay reachable while the wrapper is
  exactly what den built: excluding the inner record removes the wrapper. Any `//` applied
  afterwards makes it a different record.
- A constructor (`args: den.lib.policy.mkPolicy …`) builds a new record on every call, so an
  exclude written as a second call names nothing. Bind the record once, or register it in
  `den.policies`. Den warns when an exclude names a policy that never registered, and hints when
  one with the same name did.
- A host's own aspect (`den.aspects.<host>.excludes`) covers the host **and its users**, like
  `den.hosts.<sys>.<host>.excludes` and `den.schema.host.excludes`.
- `excludes` inside a host's `provides.<user>` or `provides.to-users` is **refused with an error**
  — it is delivered too late to apply.

### `policy.include` vs `policy.provide`

| | `include` | `provide` |
|---|---|---|
| path | walks the aspect tree | bypasses the tree |
| lands in | the scope where the policy fires (both the user's full copy and, for a host-registered policy firing below the host, the include's host-class part on the host) | the source scope, or `receiver = <entity>` |
| dedup | include dedup | deduped by policy/class/path |
| use for | aspects participating in full resolution (constraints, nested includes, parametric dispatch) | delivering raw modules straight to a class |

### Built-in policies

The only hardcoded entity traversal edge lives in `modules/policies/core.nix`; everything else is
registered by a battery or by `modules/policies/{flake,flake-parts}.nix`.

| Policy | From → To | Behaviour |
|---|---|---|
| `host-to-users` | `host` → `user` | one shared `{ host, user }` scope per `host.users` entry. A host aspect child keyed by a user's name (`den.aspects.igloo.tux`) is included as well — but it currently reaches **every** user; prefer `provides.tux` |
| `os-to-host` | `os` class | route `os` content to the host's own OS class, in every scope binding a host |
| `user-to-host` | `user` class | route to `users.users.<userName>` with `receiver = host`, injecting `osConfig` |
| `host-to-hm-users` / `hm-user-detect` | `homeManager` | import HM OS module; forward each HM user into `home-manager.users.<name>` with `receiver = host` |
| `host-to-hjem-users` / `hjem-user-detect` | `hjem` | → `hjem.users.<name>` |
| `host-to-maid-users` / `maid-user-detect` | `maid` (NixOS only) | → `users.users.<name>.maid` |
| `host-to-wsl-host` / `wsl-to-host` | `wsl` | resolve `wsl-host` when `host.wsl.enable` on a NixOS host; route to host's `wsl.*` |

The three home-environment families are **not** written out in the source: they are generated by
`den.lib.home-env.makeHomeEnv`, which returns `{ battery, userDetect, hostConf }`. `hostConf`
declares the `<optionPath>.enable` / `.module` options (`home-manager`, `hjem`, `nix-maid`), and
the `*-user-detect` half covers users resolved by registry/policy rather than via `host.users`.

Two batteries ride along as **transition defaults** (until 2027-01-01 or the acknowledgement
flag, §7): `user-aspects` accepts each user's host-class output, and `mutual-provider` delivers
`provides.to-hosts` / `provides.<host>` host-class content. Both are opt-in after the transition,
and either can be excluded per host or fleet-wide.

Flake output traversal (`policies/flake.nix`):

| Policy | From → To |
|---|---|
| `flake-to-systems` | `flake` → `flake-system` (one per `den.systems` entry) |
| `system-to-os-outputs` | `flake-system` → `host` (+ instantiate) |
| `system-to-hm-outputs` | `flake-system` → `home` (+ instantiate) |
| `packages-to-flake`, `apps-to-flake`, `checks-to-flake`, `devShells-to-flake`, `legacyPackages-to-flake` | `flake-system` → flake outputs |

Flake-parts (opt-in via `den.schema`, only registered when `inputs.flake-parts` exists — never
included by default): `system-to-flake-parts` (`flake-system` → `flake-parts`, one `{ flake-parts }`
per system), `packages-to-flake-parts` (`packages` class → perSystem `packages`,
`collectSubtree = true`).

The `flake-scope` battery carries its own `den-flake-scope` policy for pipeline-arg enrichment.

### Conditional policies

```nix
den.schema.host.includes = [
  (den.lib.policy.when ({ host, ... }: host.wsl.enable) den.policies.wsl-support)
  (den.lib.policy.for den.hosts.x86_64-linux.igloo den.policies.igloo-only)
];
```

`den.lib.policy.when` over an **inline aspect** is different: it compiles to a conditional aspect
(`meta.guard`) whose guard is evaluated against the in-flight tree using a structural,
exclude-aware `hasAspect` — this is what makes `host.hasAspect den.aspects.git` safe. Failed
guards are parked and re-evaluated after siblings resolve (order-independent); unrecoverable
guards leave a visible tombstone.

### Inspecting policies

```nix
den.lib.policyInspect.inspect {
  kind = "host";
  context = { host = den.hosts.x86_64-linux.laptop; };
}
```

Returns per-policy targets, routing type, source/destination entity kinds. Calls resolve
functions directly — no full pipeline run.

---

## 6. Reference: quirks & pipes

A **quirk** is named structured data emitted by aspects; a **pipe** is a policy effect that
routes / filters / transforms / aggregates it. Use quirks to decouple producers from consumers.

### 1. Declare

```nix
den.quirks.firewall = { description = "Firewall port declarations"; };
```

Quirk names must not collide with `den.classes` names (asserted at eval).

### 2. Produce

```nix
den.aspects.nginx   = { nixos.services.nginx.enable = true;       firewall = { ports = [ 80 443 ]; }; };
den.aspects.postgres = { nixos.services.postgresql.enable = true; firewall = { ports = [ 5432 ]; }; };
```

Any Nix value is allowed; **list values are auto-flattened**.

### 3. Consume

```nix
den.aspects.networking = {
  nixos = { firewall, lib, ... }: {
    networking.firewall.allowedTCPPorts = lib.concatMap (f: f.ports or []) firewall;
  };
};
```

The quirk arg is a **list of all values in the consuming scope**, whatever the class; `[]` when
no producers. Consumers are deferred until pipe assembly ⇒ **include order does not matter**.
No pipe policy is needed for same-scope aggregation.

### Scope model (default: scope-local)

| Emitted on | Read by | Sees |
|---|---|---|
| `igloo` | `igloo.nixos` | igloo's values |
| `tux` | `tux.homeManager` / `tux.nixos` | tux's values |
| `tux` | `igloo.nixos` | nothing (user data stays in user scope) |
| `alice` | `tux.homeManager` | nothing (siblings isolated) |
| `igloo` | `tux.homeManager` | nothing unless a host-scope pipe policy binds the pipe — **and only if the user emits nothing of its own** |

Isolation can be tightened per kind with `den.schema.<kind>.isolated = true`, which is
**deprecated and warns** in v0.20.0: every entity scope is already a boundary. It still keeps a
scope of that kind (including one with no entity of its own) out of its ancestors, and withholds
its users from a host's `user-aspects`; it never blocks a delivery that names its receiver.

### Pipe stages (`den.lib.policy.pipe`)

```nix
den.policies.my-pipe = { host, ... }:
  let inherit (den.lib.policy) pipe; in
  [ (pipe.from "firewall" [ … ]) ];        # pipeName = string or den.quirks.firewall
```

Transform stages (chain left → right):

| Stage | Effect |
|---|---|
| `pipe.filter pred` | keep entries where `pred` is `true` |
| `pipe.transform fn` | `[a,b]` → `[fn a, fn b]` |
| `pipe.fold fn init` | `[10,20,30]` → `[60]` (consumer gets a 1-element list) |
| `pipe.append v` | append a value |
| `pipe.for fn` | **replace the whole list**; `fn` must return a list. At most one per pipe per scope |

Routing stages (put these *after* transforms):

| Stage | Effect |
|---|---|
| `pipe.expose` | push data child → parent; merges with parent's local data |
| `pipe.collect pred` | harvest from **sibling** scopes (non-terminal) |
| `pipe.collectAll pred` | harvest from **every** matching scope (fleet-wide) |
| `pipe.broadcast pred` | push broadcaster's value to **every** other matching scope (fleet-wide) |
| `pipe.to aspects` | route data to specific aspects by identity |
| `pipe.as "other-quirk"` | rename output → derived quirk (must differ from source) |
| `pipe.withProvenance` | wrap entries as `{ value, source }` |

```nix
pipe.from "http-backends" [
  (pipe.collect ({ host, ... }: true))     # sibling hosts
  (pipe.filter (b: b.port != 8080))
  (pipe.transform (b: "${b.addr}:${toString b.port}"))
  (pipe.as "monitoring-targets")
]
```

**Entity-kind filtering is automatic** for `collect`/`collectAll`/`broadcast`: a scope is
considered only when its own entity kind is among the predicate's required args. `({ host, ... }: …)`
matches host scopes only; `(_: true)` matches no entity scope.

`pipe.broadcast` gotchas: source values are the broadcaster's **raw emits** (data exposed *into*
it is not folded in); receivers get values **after** their own transforms, appended to their pool.

`pipe.withProvenance`: consumers receive `{ value; source }`; `pipe.filter`/`pipe.transform` then
see **unresolved** config thunks — don't mix with config-thunk producers.

### Config-dependent thunks

```nix
den.aspects.my-service.firewall = { config, ... }: { ports = [ config.services.my-service.port ]; };
```

- `config` is always the **producer's** config (class + scope where it was produced).
- Nested classes get the owning host's config under the class's `parentArg` (`osConfig`).
- Local thunks resolve lazily inside `evalModules`; **cross-host** thunks (`collect`/`broadcast`)
  resolve **eagerly** against the source's instantiated config. Cross-host config-dependent
  dependencies must form a DAG — a↔B reads ⇒ infinite recursion.
- Context-parametric quirk values (asking only for context args) are **called at the producing
  scope**, so consumers get a plain record.

### Fleet example (end to end)

```nix
den.quirks.http-backends = { description = "HTTP backend endpoints"; };
den.aspects.igloo   = { http-backends = { addr = "10.0.0.1"; port = 8080; }; };
den.aspects.iceberg = { http-backends = { addr = "10.0.0.2"; port = 80; }; };

den.policies.fleet-backends = { host, ... }:
  let inherit (den.lib.policy) pipe; in
  [ (pipe.from "http-backends" [ (pipe.collect ({ host, ... }: true)) ]) ];
den.schema.host.includes = [ den.policies.fleet-backends ];

den.aspects.haproxy = {
  nixos = { http-backends, lib, ... }: {
    services.haproxy.config = lib.concatMapStringsSep "\n"
      (b: "server ${b.addr} ${b.addr}:${toString b.port}") http-backends;
  };
};
den.aspects.igloo.includes = [ den.aspects.haproxy ];
```

Custom fleet hierarchy (the `fleet` entity kind is pre-registered):

```nix
den.policies.to-fleet = _: [ (den.lib.policy.resolve.to "fleet" { fleet = { name = "production"; }; }) ];
den.policies.fleet-to-hosts = { fleet, ... }: /* resolve.to "host" + instantiate for each host */;
den.schema.flake.includes = [ den.policies.to-fleet ];
den.schema.fleet.includes = [ den.policies.fleet-to-hosts ];
```

### Choose the mechanism

| What | When |
|---|---|
| **Quirks + pipes** | structured data aggregation within/across scopes |
| **Policies** | entity topology (fan-out, routing, enrichment) |
| **`provides`** | cross-entity aspect delivery (host ↔ user) |
| **Class modules** | NixOS / Darwin / HM configuration |

When config "doesn't apply", check **scope delivery** first (§4, *Where class content actually
lands*) before suspecting parametric dispatch.

---

## 7. Reference: batteries

Aliases: `den.batteries` = `den.provides` = `den._`. Note the name collision with an aspect's own
`provides` — on an *aspect* `provides`/`_` means sub-aspects; at the *top level* `den.provides`
means batteries.

Two categories: **opt-in** (you list them in `includes`) and **auto-activated** (they define classes
or integration layers and have nothing to include — their headings name the class they add).

### Opt-in (place in an `includes` list)

| Battery | Effect |
|---|---|
| `den.batteries.define-user` | creates `users.users.<name>` (+ home dir, `isNormalUser` on NixOS, HM `home.username`/`homeDirectory`) |
| `den.batteries.hostname` | sets `networking.hostName` from `host.hostName` (nixos/darwin/wsl) |
| `den.batteries.primary-user` | NixOS: `wheel` + `networkmanager`; Darwin: `system.primaryUser`; WSL: `defaultUser` |
| `(den.batteries.user-shell "zsh")` | enables `programs.<shell>`, sets login shell at OS + HM |
| `(den.batteries.unfree [ "vscode" ])` | `allowUnfreePredicate` in nixos/darwin/homeManager; on a user also allowed on the host's OS config. Predicate builder auto-included in `den.default` |
| `(den.batteries.insecure [ "openssl-1.1.1w" ])` | `permittedInsecurePackages`; predicate builder auto-included in `den.default` |
| `den.batteries.host-aspects` | projects user-relevant classes (e.g. `homeManager`) from a host aspect tree onto opted-in users |
| `den.batteries.user-aspects` | **v0.20.0** — host accepts each user's whole host-class output (`nixos`/`darwin`/`os` and any class the host collects); `(den.batteries.user-aspects { users = [ "tux" ]; })` narrows it; host side only |
| `den.batteries.mutual-provider` | **v0.20.0** — delivers a user's `provides.to-hosts` / `provides.<host>` host-class content to the host |
| `(den.batteries.tty-autologin "alice")` | systemd getty autologin on TTY1 (NixOS) |
| `(den.batteries.vm-autologin "alice")` | VM autologin (NixOS VMs) |
| `den.batteries.forward { … }` | generic forwarding primitive / custom class factory; accepts `receiver` |
| `den.batteries.import-tree` | auto-import `.nix` files; class from dir name (`_<class>/`) |
| `den.batteries.flake-scope` | exposes `lib`, `inputs`, `den` to pipeline functions *and* class modules (tagged `pipelineOnly`) |
| `den.batteries.inputs'` | `inputs'` as a top-level module arg (per-system inputs) |
| `den.batteries.self'` | `self'` as a top-level module arg |

`user-aspects` and `mutual-provider` are the #694 replacement for the old unconditional
user→host merge. Until 2027-01-01 (or `den.migrations.user-host-content.acknowledged = true`)
each also applies as a **transition default** on every host, so existing configs keep working and
the host warns about content that arrives only that way. After the transition they are opt-in:
include them on the host (`den.schema.host.includes`), or exclude them to opt out early:

```nix
den.schema.host.includes = [ den.batteries.user-aspects den.batteries.mutual-provider ];
den.schema.host.excludes = [ den.batteries.mutual-provider ];   # every host
den.aspects.igloo.excludes = [ den.batteries.mutual-provider ]; # one host
```

During the transition, excluding `mutual-provider` alone does not stop `to-hosts` content: the
`user-aspects` default still lifts the user's whole host-class output. Exclude both to stop it
before acknowledging. The two are independent — including one does not imply the other.

```nix
den.default.includes = [ den.batteries.define-user den.batteries.hostname den.batteries.flake-scope ];
den.aspects.alice.includes = [
  den.batteries.primary-user
  (den.batteries.user-shell "zsh")
  (den.batteries.unfree [ "nvidia-x11" "steam" ])
];
```

Batteries compose freely with inline config in the same `includes` list.

### Auto-activated (define classes / integration layers — nothing to include)

| Class / layer | Requires | Behaviour |
|---|---|---|
| `os` | — | `os` content lands in the host's own OS class (fires in every scope binding a host) |
| `user` | — | forwards to `users.users.<userName>`; default entry of `users.<name>.classes` |
| `wsl` | `inputs.nixos-wsl` or `host.wsl.module` | activates on `nixos` hosts with `wsl.enable = true`; creates `wsl-host` kind; routes to host `wsl.*` |
| `homeManager` | `inputs.home-manager` (or `host.home-manager.module`) | NixOS + Darwin; imports HM OS module; forwards into `home-manager.users.<name>`; `osConfig` = host config |
| `hjem` | `inputs.hjem` | forwards into `hjem.users.<name>` |
| `maid` | `inputs.nix-maid`, NixOS only | forwards into `users.users.<name>.maid` |
| `flake-parts` | `inputs.flake-parts` | per-system `perSystem` modules |

`os`, `user` and `wsl` are wired with the lighter `den.lib.policy.route`; `homeManager`, `hjem`
and `maid` use `den.batteries.forward` (via `makeHomeEnv`) internally. `os` and `wsl` are
*in-place* routes/aliases in the scope that fires (`os` → the host's OS class at `path = []`,
`wsl` → `<host.class>.wsl`), so user-scope `os`/`wsl` output reaches the host the same way any
other user host-class content does (#694 transition or `user-aspects`). `user-to-host` and every
home-env forward name `receiver = host`, so they keep landing where they did before #694.

**Activation rule**: writing `homeManager`/`hjem`/`maid` on an aspect is *not enough* — at least
one user must list the class in `users.<name>.classes` (default `[ "user" ]`). Each home-env
battery declares a `<optionPath>.{enable,module}` pair on the host (`home-manager`, `hjem`,
`nix-maid`); `enable` defaults to "some user has the class", `module` defaults to the module from
the flake input. Set `module` to pin, patch, or supply a module without the input.

The `homeManager` battery also reads `den.schema.hm-host.includes` — declare that kind yourself
(`den.schema.hm-host.includes = [ … ]`) to add aspects to every host that enables home-manager.
The battery does not create the kind (§3).

```nix
den.hosts.x86_64-linux.igloo.users.alice.classes = [ "homeManager" "hjem" ];
den.schema.user.classes = lib.mkDefault [ "homeManager" ];      # default for all users
den.aspects.alice.homeManager.programs.git.enable = true;
den.aspects.alice.hjem = { pkgs, ... }: { packages = [ pkgs.ripgrep ]; };
```

Standalone homes (host need not be Den-managed):

```nix
den.homes.x86_64-linux."tux@igloo" = { };
den.homes.x86_64-linux.tux = { };        # fully standalone
```

⚠️ Content pushed from the **host** side (host policies, `provides.<user>`, `host-aspects`) does
**not** reach a standalone `user@host` home. Put host-specific config on the user side
(`tux.provides.igloo`).

### `forward` spec

```nix
den.batteries.forward {
  each = lib.attrValues host.users;          # items to forward
  fromClass = item: "myClass";               # source class
  intoClass = item: host.class;              # target class
  intoPath  = item: [ "users" "users" item.userName ];   # or `args: path`
  fromAspect = item: item.aspect;            # defaults to item.resolved
  guard = args: bool;                        # optional
  adaptArgs = args: attrs;                   # optional
  adapterModule = { … };                     # optional, submodule type override
  receiver = host;                           # optional (v0.20.0), defaults to the source scope
}
```

`intoClass`/`intoPath` may be omitted entirely if the source class declares
`den.classes.<name>.forwardTo = { class; path?; }`.

With `receiver`, the forward lands in the first scope up the source's ancestor chain whose own
entity is that record (§5), and the receiver's `admits` applies; without it the content stays in
the source scope. A *tier-1* forward (no guard/adaptArgs/adapterModule, static `intoPath`, source
already collected in the same scope) keeps its fast path with `receiver` attached; anything more
complex becomes a `__complexForward` route that carries the whole spec. A forward written directly
as aspect content, or built by a function at walk time, skips the acceptance check.

Guard forms: `lib.optionalAttrs` when testing whether an **option is defined**; `lib.mkIf` when
testing a **config value**.

### Custom classes without `forward`

```nix
den.classes.files = { };
den.policies.files-to-flake-parts = _: [
  (den.lib.policy.route { fromClass = "files"; intoClass = "flake-parts"; path = [ "files" ]; })
];
den.schema.flake-parts.includes = [ den.policies.files-to-flake-parts ];
```

`den.classes.<name>` fields (`classSchemaType` in `modules/options.nix`):

| Field | Type | Meaning |
|---|---|---|
| `description` | str | **required** |
| `forwardTo` | nullOr `{ class; path?; }` | default routing target for the `forward` battery |
| `parentPath` | nullOr `name: path` | for nested classes, the path of a named member inside the enclosing config owner |
| `parentArg` | nullOr str | module arg by which a member reaches the enclosing owner (`osConfig` for HM) |

Den's own: `den.classes.homeManager.parentPath = u: [ "home-manager" "users" u ]`,
`den.classes.homeManager.parentArg = "osConfig"`.

### `import-tree`

```nix
den.schema.host.includes = [ (den.batteries.import-tree.provides.host ./hosts) ];
den.schema.user.includes = [ (den.batteries.import-tree.provides.user ./users) ];
den.schema.home.includes = [ (den.batteries.import-tree.provides.home ./homes) ];
den.aspects.laptop.includes = [ (den.batteries.import-tree ./disko) ];
```

`provides.host`/`user`/`home` read `<root>/<entity name>/_nixos/` and friends; requires
`inputs.import-tree`.

### flake-parts integration

```nix
den.default.includes = [ den.batteries.inputs' den.batteries.self' ];
# perSystem
perSystem = { pkgs, ... }: { packages = den.lib.nh.denPackages { fromFlake = true; } pkgs; };
```

---

## 8. Reference: outputs

```
den.hosts + den.homes  →  resolution  →  flake.*Configurations
```

Per host:

```nix
host.instantiate {
  modules = [ host.mainModule { nixpkgs.hostPlatform = lib.mkDefault host.system; } ];
}
```

Per home:

```nix
home.instantiate { pkgs = home.pkgs; modules = [ home.mainModule ]; }
```

| Option | Type | Default |
|---|---|---|
| `den.systems` | listOf str | union of host/home system keys; falls back to `lib.systems.flakeExposed` |
| `flake.nixosConfigurations.<name>` | | hosts with `class = "nixos"` |
| `flake.darwinConfigurations.<name>` | | hosts with `class = "darwin"` |
| `flake.homeConfigurations.<name>` | | homes |
| `flake.systemConfigs.<name>` | | `class = "systemManager"` |
| `flake.denful.<ns>` | raw | exported namespaces (mirror of `den.ful.<ns>`) |

`instantiate` defaults: `nixos` → `inputs.nixpkgs.lib.nixosSystem`, `darwin` →
`inputs.darwin.lib.darwinSystem`, `systemManager` → `inputs.system-manager.lib.makeSystemConfig`.
Override `instantiate` per entity for a pinned nixpkgs or a `specialArgs` you need. `intoAttr = [ ]`
skips placing the configuration entirely.

`inputs.den.flakeOutputs` only declares the `flake.*` options that need **merge** semantics
(`flakeNames`: nixosConfigurations / darwinConfigurations / homeConfigurations, and `systemNames`:
devShells / packages / apps / checks / tests / legacyPackages). Without flake-parts, import
`inputs.den.flakeOutputs.flake` for the top-level `flake` attrset, or the single specific one
(`inputs.den.flakeOutputs.nixosConfigurations`) if you only need that merge point. With
flake-parts loaded, define your own `options.flake.*` instead.

Contributing `packages` / `checks` / `devShells` / `legacyPackages` / `apps` from aspects
(needed without flake-parts, or with multiple definitions to merge):

```nix
# modules/outputs.nix
{ inputs, ... }: { imports = [ inputs.den.flakeOutputs.packages ]; }

den.schema.flake-system.includes = [ den.aspects.foo ];

den.aspects.foo.packages = { pkgs, ... }: { inherit (pkgs) hello; };
```

Any host or user aspect can produce them — `system-to-os-outputs` handles the per-host fan-out;
you only need the `flake-system` schema include to attach the aspect.

With flake-parts, use its own `perSystem` and `den.batteries.inputs'` / `self'`.

### `den.lib.nh` wrappers

`den.lib.nh.denPackages args pkgs`, `denShell`, `denApps`, `hostApps`, `homeApps`.
`args`: `fromFlake` (default `true`), `fromPath` (`"."`), `outPrefix` (`[]`),
`defaultAction` (`"build"`), `defaultArgs` (`[]`).

---

## 9. Reference: namespaces, custom classes, extensions

### Namespaces — shareable aspect libraries

```nix
# modules/namespace.nix
{ inputs, den, ... }: {
  imports = [ (inputs.den.namespace "my" false) ];      # local only
  imports = [ (inputs.den.namespace "eg" true) ];       # create + export to flake.denful.eg
  imports = [ (inputs.den.namespace "shared" [ inputs.team-config true ]) ];  # import + re-export
}

# modules/aspects/vim.nix
{ eg.vim = { homeManager.programs.vim.enable = true; }; }

# modules/aspects/desktop.nix
{ eg, ... }: { eg.desktop = { includes = [ eg.vim ]; nixos.services.xserver.enable = true; }; }

# modules/hosts.nix
{ eg, ... }: { den.aspects.laptop.includes = [ eg.desktop eg.vim ]; }
```

Second arg = boolean (export?) or list of upstream sources whose `flake.denful.<name>` merges in;
include `true` in the list to also export. `den.namespace` creates three things: `den.ful.<name>`
(the container), a module-arg alias `<name>`, and (when exporting) `flake.denful.<name>`.

With `den.lib.__findFile` installed (`_module.args.__findFile = den.lib.__findFile;`) you can
reference `<eg/desktop>`. This repo does exactly that — `modules/den.nix` wires `__findFile` and
`modules/assignments.nix` uses `<chimera/…>` angle-bracket refs.

⚠️ In one module you may take `den` as an argument **or** use `<den/…>` string refs — not both.
Taking `den` makes path lookup self-referential, `__findFile` stops resolving and Nix falls through
to the NIX search path (`error: cannot look up '<chimera/...>' in pure evaluation mode`).

### Custom classes

See §7 (`forward` / `route`). A class forwards its content into a target attrpath on another
class. Use it for nested namespaces and integration layers (home-manager, hjem, maid, WSL,
terranix, microvm guests, …).

### Custom entity kinds

Writing a key under `den.schema` registers a kind. Built-ins inherit `conf`; a custom kind should
too, so shared options and `hasAspect` land on its instances:

```nix
{ den, lib, ... }: {
  den.schema.organization = {
    inherits = [ den.schema.conf ];
    options.label = lib.mkOption { type = lib.types.str; };
  };
}
```

Build the registry's element type with `den.lib.schema.mkInstanceType` — **options first, kind
second**. Pass `strict = den.schema.<kind>.isStrict` so the registry follows the kind's strict
mode; without it gen-schema reads the kind value's own `strict`, not den's `isStrict`:

```nix
options.den.organizations = lib.mkOption {
  type = lib.types.attrsOf (den.lib.schema.mkInstanceType {
    strict = den.schema.organization.isStrict;
  } den.schema.organization);
  default = { };
};
```

Each instance gets `name` (the registry key), the kind's options, everything inherited from
`conf`, and `hasAspect`. A plain `types.submodule { imports = [ den.schema.organization ]; }`
still evaluates but warns and stays open even when the kind is strict. The kind-first call
`mkInstanceType den.schema.organization { … }` is also deprecated and warns.

Resolve each instance into the pipeline with a policy:

```nix
den.policies.to-organizations = _:
  lib.mapAttrsToList (_: organization:
    den.lib.policy.resolve.to "organization" { inherit organization; })
    config.den.organizations;
den.schema.flake.includes = [ den.policies.to-organizations ];

den.schema.organization.includes = [ den.policies.collect-org ];
den.policies.collect-org = { organization, ... }:
  [ (den.lib.policy.instantiate {
      name = "org-${organization.name}";
      class = "org";
      instantiate = { modules, ... }: modules;
      intoAttr = [ "orgOutputs" organization.name ];
    })
  ];
```

The binding name is the kind name, so aspects and policies take `{ organization, ... }` the way
they take `{ host, ... }`. For a kind nested under another entity, set
`den.schema.site.parent = "organization"` and resolve it from the parent's scope instead of the
flake. See https://den.denful.dev/guides/custom-entity-kinds/ for the full guide and
https://den.denful.dev/tutorials/microvm/ for a worked custom class.

### `den.lib` surface

Verified against `den.lib` in a config that enables home-manager, hjem, maid, WSL and
flake-parts. Public-ish entries worth knowing:

| Entry | Notes |
|---|---|
| `den.lib.__findFile` | angle-bracket resolver |
| `den.lib.aspects.resolve` / `resolveImports` / `resolveWithPaths` / `resolveWithState` | **internal** resolution helpers. `resolveWithPaths` is what `mainModule` uses so the pipeline runs once per entity; `resolveWithState` feeds `den.lib.capture`. `resolveImports` is the static path (no entity instantiation): it materializes `policy.spawn`, so `host-aspects` projections survive it, and resolving a *user* with its host in the context now seeds the host as parent for that materialization |
| `den.lib.aspects.fx.constraints` | `exclude`, `substitute`, `filterBy` handler records for `meta.handleWith` |
| `den.lib.aspects.fx.keyClassification.isStructuralKey` | what makes a key structural (used by the settings generator) |
| `den.lib.aspects.hasAspectIn`, `collectPathSet`, `mkEntityHasAspect`, `mkProjectedHasAspect` | entity `hasAspect` building blocks |
| `den.lib.resolveEntity kind ctx` | **public** entity resolver (used by `config.resolved` and the flake outputs). Not a rename of `resolveStage` to worry about — there is no `den.lib.resolveStage` |
| `den.lib.policy.{resolve,include,exclude,route,provide,instantiate,spawn,deliver,pipe,pipelineOnly,mkPolicy,for,when,strict}` | `include` also has `.at` / `.atClass` (§5); `strict` marks a policy registrant-only |
| `den.lib.policyInspect.inspect` | |
| `den.lib.acceptance` | #694 reception plumbing: acceptance context keys, `atCtx`, channel checks |
| `den.lib.enforcement` | `strictest` — the `policyEnforcement` layer order used by schema/aspect merging |
| `den.lib.migrations` | `removalDate` (`2027-01-01`) and `transitionActive` |
| `den.lib.argsName` | `setOf` / `pathOf` / `withoutStoreHash` — identity strings for battery arguments |
| `den.lib.home-env.{makeHomeEnv,mkDetectHost,mkIntoClassUsers}` | build a home-env battery |
| `den.lib.forward` | the `forward` implementation behind `den.batteries.forward` |
| `den.lib.capture` (+ `den-diagram`) | `capture`, `captureAll`, `captureWithPaths`, `captureWithPathsWith`, `captureFleet` |
| `den.lib.nh.{denPackages,denShell,denApps,hostApps,homeApps}` | nh wrappers |
| `den.lib.fx` | `nix-effects` API (§10) |
| `den.lib.strict` | schema entry `{ isStrict = true; }` — assign to a kind (`den.schema.host = den.lib.strict`) |
| `den.lib.nixModule` | the whole Den module set as one nix module (no flake) |
| `den.lib.schema.mkInstanceType { extraModules, strict, specialArgs } kind` | build a registry's instance type; options first, kind second |
| `den.lib.schema.mkInstanceRegistry` | gen-schema passthrough; since v0.20.0 it supplies nixpkgs `lib` to its modules like `mkInstanceType` |
| `den.lib.nsTypes` / `den.lib.schema` / `den.lib.schemaUtil` | namespace + gen-schema plumbing (mostly internal) |
| `den.lib.synthesizePolicies` | policy synthesis helper |

**Deprecated / legacy** (all still evaluate, all warn or no-op):

- `den.lib.parametric` and `.{atLeast,exactly,fixedTo,expands}` — identity passthroughs.
  `fixedTo`/`expands` still return a parametric wrapper. Every aspect already has a `__functor`.
- `den.lib.canTake` and `.{atLeast,exactly,upTo}` — pure predicates, do **not** warn; still used
  by the type system.
- `den.lib.take.{exactly,atLeast,upTo}` — context guards; `exactly` warns and gates on exact
  context, `atLeast`/`upTo` warn and return the function unchanged. `take.unused` is a plain
  helper, does not warn.
- `den.lib.perHost` / `perUser` / `perHome` — now thin aliases for `({ host, ... }: …)`. They no
  longer self-suppress: the binding-half rewrite means a config that relied on the old silent `{}`
  will now see the wrapped aspect bind.
- `den.schema.<kind>.imports = [ den.lib.strict ]` — still makes the kind strict, but warns. Use
  `den.schema.<kind> = den.lib.strict` or `.isStrict = true`. Only a direct `den.lib.strict` in
  the entry's `imports` is recognised; one reached through a nested import is not.
- `den.lib.schema.mkInstanceType kind options` — kind-first argument order still works and warns;
  use `mkInstanceType options kind`.
- `den.schema.<kind>.isolated = true` — still evaluates, but warns: entity scopes are bounded
  already. It only keeps non-entity scopes out of ancestors and withholds those users from a
  host's `user-aspects`.
- `den.ctx` — compat shim; see https://den.denful.dev/guides/migrate-ctx/.

**Removed**: `den.stages.<kind>.includes` now throws with a migration message. Use
`den.schema.<kind>.includes`; for providers use `policy.aspects` with direct aspect references
(`modules/removed-stages.nix`).


---

## 10. Under the hood: effects (for contributors)

Den's pipeline is built on `nix-effects` — algebraic effects + handlers, trampoline-based
evaluation. API via `den.lib.fx`.

```nix
fx.handle { handlers = {}; } (fx.pure 22)          # => { state = null; value = 22; }
fx.send "hostName" null                             # an Effect Request; crashes if unhandled

fx.handle {
  handlers.hostName = { param, state }: { resume = "igloo"; inherit state; };
  state = {};
} (fx.send "hostName" null)

fx.bind.fn {} myFn   # turns any pure fn into a computation: one request per arg
```

A handler receives `{ param, state }` and returns `{ resume, state }`. Mocking handlers gives
cheap unit tests of derivation-producing functions.

How Den uses it: each aspect arg (`host`, `user`) becomes an effect request; the pipeline is the
handler supplying values per machine/person. Aspects additionally *contribute* class content via
requests, enabling centralized dedup, feature detection, aspect replacement and inter-aspect
messaging.

Lineage: `denful/nix-effects` → `denful/nfx` → `denful/fx-rs` → `denful/fx.go`.
Den is moving onto **gen** (https://gen.wtf/) for typed entities; see
https://den.denful.dev/future/.

---

## 11. Pipeline walk order (walk-then-instantiate)

1. **Walk** the scope tree from `flake`, collecting aspects, pipe data, routes and instantiate
   requests into scope-partitioned state. Includes are deduplicated by `"${scope}/${identityKey}"`,
   and each policy records its **registrant** — the nearest own entity of the scope that registered
   it. Scope IDs are `key=value` pairs sorted lexicographically (`"host=igloo,user=tux"`).
2. **Per-scope wrapping** (`wrapClassModule`): each scope's class imports get that scope's entity
   context pre-applied, so the module system only sees its own args.
3. **Pipe assembly** (`assemblePipes`, post-walk): expose pass → broadcast pass → per-scope
   assembly (extract raw entries, merge exposed child data, mark local config thunks, apply
   untargeted pipe effects, route inbound `pipe.as`, build `pipe.to` targets) → inject into scope
   contexts.
4. **Delivery**: `route` / `provide` / forward specs read source content from scope partitions and
   inject into target classes. With `receiver = <record>`, the target scope is the first one up
   the source's ancestor chain whose own entity matches by identity; the delivery is then checked
   against the receiver's `admits`. Without one, a provide/route from a policy firing below its
   registrant is aimed at the registrant for the registrant's own class (and `os`).
5. **Per-host extraction** (`applyInstantiates`): filter shared state to each host's subtree
   (host scope + descendants + ancestors such as `flake-system`, whose routes/provides must stay
   visible), then re-run class wrapping, provides and routes with the host as root scope.
6. **Instantiation** via each entity's `instantiate`.

⇒ `pipe.collect` always sees all hosts' data; no walk-order sensitivity.

Two mechanisms must stay in sync during every scope transition: `scope.provide` (which context
handlers are visible to parametric resolution) and `state.currentScope` (which partition emissions
write to). Both are set in the same `fx.bind` chain. If they diverge, content lands in the wrong
scope — that is the shape of most "my config went to the wrong host" bugs.

Three more identity-keyed inputs participate since v0.20.0: the **registrant** (a policy applies
to the entity it was registered on, wherever it fires), the **receiver** (`receiver = <record>`,
matched by `id_hash` or by value), and the **origin chain** an exclude matches against. The
transition-default batteries publish acceptance keys into context (`den.lib.acceptance`); those
keys are host-`id_hash`-scoped, so a guest nested under an accepting host does not inherit the
acceptance.

Built-in policy graph:

```
flake ──flake-to-systems──> flake-system
flake-system ──system-to-os-outputs──> host
flake-system ──system-to-hm-outputs──> home
host ──host-to-users──> user
host ──host-to-hm-users──> home-manager users
```

---

## 12. Gotchas checklist

**Where config lands** (the #1 source of confusion)
- Host scope delivers `nixos`/`darwin`/`os` only. User scope delivers `homeManager`/`user`.
  A `homeManager` key written on a host aspect (or on an aspect the host includes, even a
  `{ user, ... }:` one) is **dropped silently**.
- ⚠️ v0.20.0 ([#694](https://github.com/denful/den/issues/694)): a user aspect's untargeted
  `nixos`/`darwin`/`os` no longer reaches its hosts by nesting. Until 2027-01-01 (or
  `den.migrations.user-host-content.acknowledged = true`) the transition defaults still carry it,
  with one warning per host and class; afterwards it stays with the user. Keep it deliberately
  with `user-aspects` on the host, or deliver with `receiver = host` / `provides.to-hosts` +
  `mutual-provider`.
- `policy.include` lands in the scope the policy **fires** in: a user policy's `nixos` is emitted
  at the user scope (during the transition `user-aspects` still lifts it, warned). Use
  `include.at host`, `provide { receiver = host; }`, or `provides.to-hosts` to target the host
  deliberately.
- `den.aspects.<host>.<username>` (host aspect child named after a user) still reaches **every**
  user on that host, not just that one. Use `provides.<username>`.
- `den.default` owned configs are deduped and land once, but a parametric function in
  `den.default.includes` runs in every scope whose context has its arguments. A `{ host }`
  function runs at the host **and** each user: with the transition defaults on the host gets both
  copies (list options duplicate), and after acknowledgement the user-scope copy stays with the
  user. A `{ host, user }` function instead fans out over the users at the host scope and lands
  on the host once, acknowledged or not. Use `den.schema.host.includes` for host-only parametric
  aspects.

**Class modules / dispatch**
- Flat-form class modules need `...`; aspect-level context wrappers should omit it.
- Full application (all args are context args) needs no `...`.
- Missing **entity** arg in a class module ⇒ skipped + `lib.warn` (not an error).
- A parametric aspect whose entity kind is unreachable at that scope is a **silent no-op**.
- Aspect-arg collisions with `specialArgs`/`_module.args` **error** by default; opt into
  `den-wins` / `class-wins`.
- Class modules naming a **descendant** entity kind fan out **class-locally** at the including
  scope, once per instance of that kind. Only the module that needs the descendant fans
  (v0.20.0, #761): the aspect's includes/provides/static content stay once, a host with no users
  keeps them, and `user ? null` is not fanned.
- A class key defined more than once where one definition needs the descendant is emitted per
  definition — at the fanning scope and again at the kind's own scope.
- Prefer **named** aspects over inline anonymous functions in `includes` — better traces, and they
  show up in diagrams.

**Entities**
- Darwin hosts have `class = "darwin"`, not `"nixos"`. `host.class` is the OS class, not the
  context type.
- Home-env classes (`homeManager`, `hjem`, `maid`) need the class in `users.<name>.classes`;
  writing the aspect key alone is inert.
- Host-side content (`provides.<user>`, `host-aspects`, host policies) does **not** reach a
  standalone `user@host` home — put it on the user side.
- A bare **string** in `den.schema.<kind>.includes` / `.excludes` throws; use the attrset.
- Strictness is per kind: `den.schema.<kind>.isStrict = true` (or `= den.lib.strict`). The old
  `imports = [ den.lib.strict ]` spelling still works but warns.
- Kind inheritance is `den.schema.<kind>.inherits = [ … ]`; importing a kind value in `imports`
  still works but warns.
- `den.schema.<kind>.admits` and `.policyEnforcement` are typed receiver controls (also on an
  entity's own aspect). `den.schema.<kind>.isolated` is deprecated and warns.
- gen-merge refuses an option **declared twice where both declarations carry `description`**
  (same rule as nixpkgs). Declare it once, or drop one `description`; a silent fold is no longer
  the failure mode.
- `hm-host` is not a battery-created kind: `den.schema.hm-host.includes = [ … ]` both creates it
  and feeds it to the `homeManager` battery.
- Files under `modules/` starting with `_` are skipped by `import-tree`.
- `den.systems` (not hosts directly) drives the flake→system fan-out.

**Policies / deliveries**
- `receiver` must name an entity record on the source scope's **ancestor chain** (or the source
  itself), matched by identity. A non-entity value, or a record from off the chain, is an error; a
  `//` copy keeps the original's identity.
- A policy belongs to its **registrant**, not to where it fires. A host-registered
  `{ host, user, … }` policy firing at a user scope still puts its host-class include on the host,
  and its `provide`/`route` without `receiver` is aimed there when it targets the host's class (or
  `os`). A policy registered on the user itself stays in the user without `receiver`.
- A standalone home binds a `host` it does not sit under — guard user-side deliveries with
  `host ? class && home == null`, as den's batteries do.
- `den.lib.policy.include.at` accepts only the instance's **relata** (entities bound in the
  policy's context); anything else throws. An entity with no class needs `include.atClass`.
- `admits.default = "deny"` needs `den.batteries.user-aspects` in `admits.allow` when the host
  uses it, including its transition-default form. Den's built-in channels always land.
- Excludes match by **origin**: an aspect exclude removes the policies it carries; a policy
  exclude removes exactly that record, by value. A constructor called twice builds two records, so
  the exclude removes nothing (den warns); bind it once or register it in `den.policies`.
- `policy.when` / `for` / `strict` wrappers stay reachable by an exclude of the inner record only
  while unmodified — any `//` makes it a different record.
- `den.aspects.<host>.excludes` reaches the host **and its users**, like
  `den.hosts.<sys>.<host>.excludes`. `excludes` inside `provides.<user>` / `provides.to-users`
  throws.
- `policyEnforcement = "strict"` means only a policy's registrant may exclude it; a policy
  registered on both sides (`den.default`) stays excludable from either side.
- A `forward` written as aspect content (outside a policy include), or built by a function at walk
  time, is not checked by `admits`.

**Pipes / quirks**
- Quirk names must not collide with `den.classes` names (asserted at eval).
- A quirk **function** value is *called* unless it asks for unbound args (`config`, `pkgs`).
  To deliver a function itself (an overlay), wrap it: `_: [ overlay ]`.
- `pipe.for`'s function must return a **list**; max one `pipe.for` per pipe per scope.
- `pipe.as` must target a different quirk; self-targeting errors.
- `pipe.broadcast`: receiver transforms don't apply; the broadcaster doesn't fold in exposed data.
- `pipe.withProvenance` makes `filter`/`transform` see unresolved thunks.
- Host → user quirk flow happens only if the user emits nothing itself on that pipe.
- Cross-host config-dependent thunks must form a DAG.

**Aspects**
- `meta` is freeform: a stale `meta.provider` is silently absorbed. `meta.adapter` no longer
  exists (`meta.handleWith` replaced it). `meta.aspect-chain`: `null` ≠ `[]` (`null` = unset,
  `[]` = root).
- Exclude matching, wrappers, constructor-built records and the host-aspect reach: see
  **Policies / deliveries** above.
- Host-scope `{ user, ... }` aspects do not deliver `homeManager` content to users; route via
  `provides.to-users`, a policy, or the `host-aspects` battery.
- Reserved keys (`settings`) are **not merged** across modules — last definition wins silently.
- `settings` must be declared on the static aspect attrset, and holds declarations, not values.
- In one module you may take `den` as an argument **or** use `<den/…>` string refs — never both.

**Removed**
- `den.stages` throws. Use `den.schema.<kind>.includes`.

---

## 13. Debugging & tooling

```nix
# expose den temporarily, then remove (this repo keeps it on purpose for `nix repl`)
{ den, ... }: { flake.den = den; }
```

```console
nix repl                # then :lf .
just repl               # upstream Justfile: nix repl --override-input den . ./templates/ci
                        # loads denTest + den.lib (does NOT load your project definitions)
```

- **Inspect the live registry** (works in this repo as-is):
  ```console
  nix eval --json .#den --apply 'd: {
    kinds      = builtins.attrNames d.schema;      # ignore the _-prefixed introspection attrs
    classes    = builtins.attrNames d.classes;
    batteries  = builtins.attrNames d.batteries;
    policies   = builtins.attrNames d.policies;
    lib        = builtins.attrNames d.lib;
    denconfig  = d.config;                          # classModuleCollisionPolicy
  }'
  ```
- **Policy inspection**: `den.lib.policyInspect.inspect { kind = "host"; context = { host = …; }; }`
- **Reception / migration state**: `den.migrations` is a flake-level option (this repo exports the
  whole den config as `flake.den`), so `nix eval --json .#den.migrations` shows
  `user-host-content.acknowledged`. The transition warning names every entry (nested entity +
  aspect) that arrives only through `user-aspects` / `mutual-provider`, one message per host and
  class. In a traced context, `den.lib.acceptance.isAcceptanceKey` separates the published
  acceptance keys from real policy args.
- **Trace context**: `den.aspects.laptop.includes = [ ({ host, ... }@ctx: builtins.trace ctx { … }) ];`
  (`builtins.break ctx` to drop into a debugger)
- **Manual resolve**:
  ```nix
  module = den.lib.aspects.resolve "nixos" den.aspects.laptop   # internal
  module = den.lib.aspects.resolveImports "homeManager"        # internal, static (no instantiate)
    (den.lib.resolveEntity "user" { inherit host user; })
  module = den.hosts.x86_64-linux.igloo.mainModule             # supported
  cfg = (lib.nixosSystem { modules = [ module ]; }).config
  ```
  `resolveImports` keeps `policy.spawn` alive, so `host-aspects` still projects through it; a
  user root gets its host seeded as parent when `host` is in the context.
- **Diagrams**:
  ```nix
  diagram = inputs.den-diagram.lib;
  captured = den.lib.capture.captureWithPathsWith {
    classes = [ "nixos" "homeManager" ];
    root = den.lib.resolveEntity "host" { inherit host; };
    ctx = { inherit host; };
  };
  diagram.toMermaid (diagram.context { entries = captured.entries; name = host.name; })
  ```
- Common symptoms: duplicate list entries (parametric `den.default.includes`), missing attribute
  (context lacks the expected param — trace keys), wrong class (Darwin), module not found (`_`
  prefix or outside `modules/`), config "not applying" (check scope delivery first — §4),
  a user's `nixos` config missing on the host (it stayed with the user — `user-aspects`,
  `receiver = host`, or the acknowledgement flag), a delivery refused (receiver's `admits`), an
  exclude that removed nothing (constructor-built record, wrapper modified with `//`, or an
  origin that never registered).

Templates to start from: `minimal`, `default`, `noflake`, `nvf-standalone`, `example`,
`microvm`, `flake-parts-modules`, `bogus`, `ci`. Demos (repo-local, `path:../..`): `fleet-demo`,
`terranix-demo`, `diagram-demo`, `scoped-import-tree`. See
https://den.denful.dev/tutorials/overview/.

---

## 14. Doc index (URLs)

Every slug below corresponds to a file under `docs/src/content/docs/` at **v0.20.0**
(`9bdfbc2`, checked 2026-11-16). CI probe cells the docs cite live under
`templates/ci/modules/public/c1-aspects-schema` … `c5-kernel-gaps`. The live site tracks `main`, so
a slug may move after this release.

**Start**: `/overview/` · `/motivation/` · `/whats-changed/` · `/guides/from-zero-to-den/` ·
`/guides/from-flake-to-den/` · `/guides/migrate/` · `/explanation/coming-from/` · `/future/`

**Understand**: `/explanation/core-principles/` · `/explanation/entities/` ·
`/explanation/aspects/` · `/explanation/class-modules/` · `/explanation/parametric/` ·
`/explanation/structural-introspection/` · `/explanation/policies/` ·
`/explanation/policy-activation/` · `/explanation/quirks-and-pipes/` · `/explanation/fleet/` ·
`/explanation/context-pipeline/` · `/explanation/scope-partitioning/` ·
`/explanation/effects/` · `/explanation/diagrams/` · `/explanation/library-vs-framework/` ·
`/explanation/where-config-lands/` · `/explanation/crossing-scopes/` ·
`/explanation/receiving-content/` · `/explanation/choosing-a-mechanism/`

**Build**: `/guides/declare-hosts/` · `/guides/configure-aspects/` · `/guides/home-manager/` ·
`/guides/standalone-home-manager/` · `/guides/mutual/` · `/guides/quirks/` ·
`/guides/quirks-cross-scope/` · `/guides/quirk-recipes/` · `/guides/aspect-settings/` ·
`/guides/nixpkgs/` · `/guides/flake-outputs/` · `/guides/batteries/` · `/reference/batteries/`

**Extend**: `/guides/custom-classes/` · `/guides/custom-class-examples/` · `/guides/namespaces/` ·
`/guides/angle-brackets/` · `/guides/custom-entity-kinds/`

**Troubleshoot**: `/guides/debug/` · `/tutorials/bogus/`

**Examples**: `/tutorials/overview/` · `/tutorials/fleet-demo/` · `/tutorials/microvm/` ·
`/tutorials/terranix-demo/` · `/guides/acl-environments/` ·
`/tutorials/case-study-kubernetes/` · `/tutorials/case-study-disks-impermanence/` ·
`/tutorials/case-study-diagrams/`

**Templates**: `/tutorials/minimal/` · `/tutorials/default/` · `/tutorials/example/` ·
`/tutorials/noflake/` · `/tutorials/nvf-standalone/` · `/tutorials/flake-parts-modules/` ·
`/tutorials/ci/` · `/tutorials/bogus/`

**Reference**: `/reference/glossary/` · `/reference/schema/` · `/reference/aspects/` ·
`/reference/batteries/` · `/reference/quirks/` · `/reference/policies/` · `/reference/lib/` ·
`/reference/diag/` · `/reference/output/` · legacy: `/reference/lib-deprecated/`,
`/explanation/context-system/`, `/guides/migrate-ctx/`

**Project**: `/releases/` (bleeding-edge) · `/contributing/` · `/maintainers/` · `/community/`

**Ecosystem**: https://denful.dev (sponsor) · `import-tree`, `flake-aspects`, `flake-file`,
`with-inputs`, `denful`, `dendrix` · `gen`, `gen-schema`, `gen-merge`, `gen-scope`, `gen-graph` ·
DeepWiki: https://deepwiki.com/denful/den · Matrix `#den-lib:matrix.org`

⚠️ Note `/guides/acl-environments/` — it lives under **guides**, not `/tutorials/`, despite being
a "Case Study". `/tutorials/acl-environments/` and `/tutorials/case-study-acl-environments/` both
404. Likewise the docs prose still links `github.com/denful/import-tree` while every template pins
`github:vic/import-tree`; trust the templates.
