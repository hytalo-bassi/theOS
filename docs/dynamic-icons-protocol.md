# Dynamic Icon Protocol (DIP)

## Version 1.0 — Draft Specification

**Status:** Proposed draft; not an approved industry standard  
**Format:** One `manifest.json` per icon collection; one SVG file per icon  
**Intended scope:** Portable static and parameterized vector icons for desktop environments, panels, OSDs, widgets, applications, and other UI systems

---

## Abstract

The Dynamic Icon Protocol (DIP) defines a portable package format and rendering contract for static and dynamic SVG icons. Every icon is described in a collection-level `manifest.json`. The manifest identifies the icon, names its SVG file, declares whether it is static or dynamic, and—when dynamic—defines its public parameters, types, ranges, and defaults.

DIP also defines how parameter values bind to SVG elements, how renderers prepare and update icons, and common semantic interfaces for frequently used desktop-system icons: battery, volume, Wi-Fi, clock, brightness, and keyboard layout, plus the static `airplane-mode` icon.

DIP is independent of any particular operating system, desktop environment, programming language, IPC mechanism, or SVG rendering library. A DIP consumer may be implemented in Rust, C, C++, Python, JavaScript, or another language, provided it follows this specification.

## 1. Conventions and terminology

The key words **MUST**, **MUST NOT**, **REQUIRED**, **SHALL**, **SHALL NOT**, **SHOULD**, **SHOULD NOT**, **RECOMMENDED**, **MAY**, and **OPTIONAL** are to be interpreted as normative requirements.

- **Collection:** A directory containing one `manifest.json` and the SVG assets referenced by it.
- **Icon ID:** The stable name used by a consumer to request an icon, such as `battery` or `volume`.
- **Asset:** The SVG file referenced by an icon definition.
- **Parameter:** A typed value accepted by a dynamic icon, such as `level`, `muted`, or `color`.
- **Binding:** A declarative instruction in an SVG that connects a manifest parameter to a visual property.
- **Consumer:** An application or UI component that loads and renders DIP icons.
- **Renderer:** The implementation responsible for parsing SVG, applying bindings, and producing pixels or another native vector surface.
- **Prepared icon:** A parsed and validated icon whose bindings have already been resolved and can be updated without reparsing the files.

## 2. Design goals

DIP has the following goals:

1. **One package contract:** Static and dynamic icons use the same collection layout and manifest model.
2. **Self-description:** Every icon has a manifest entry, including static icons.
3. **Interoperability:** Icon IDs and contexts follow Freedesktop naming conventions where practical.
4. **Renderer independence:** The manifest and binding semantics do not prescribe a particular SVG engine.
5. **Deterministic updates:** The same input values and asset MUST produce the same visual result within the supported SVG subset.
6. **Efficient runtime:** Parsing, validation, and binding discovery happen during preparation, not on every parameter update.
7. **Safe assets:** SVGs are declarative and MUST NOT execute scripts or load arbitrary external resources.
8. **Extensibility:** Future versions can add parameter types and rendering targets without changing the meaning of existing ones.

DIP 1.0 intentionally does not define a theme-selection UI, theme inheritance algorithm, icon registry service, IPC protocol, animation timeline, or application-specific event model. Collections MAY be distributed through themes or registries, but those systems are outside the core format.

## 3. Collection layout

A DIP collection MUST contain exactly one `manifest.json` at its root and MUST NOT contain a second DIP manifest. Every icon MUST have one SVG asset referenced by its manifest entry.

A collection SHOULD use Freedesktop-style context directories:

```text
my-dip-icons/
├── manifest.json
├── devices/
│   ├── battery.svg
│   └── network-wireless.svg
└── status/
    ├── audio-volume.svg
    ├── clock.svg
    ├── display-brightness.svg
    └── keyboard-layout.svg
```

The `file` property in the manifest is authoritative. Consumers MUST NOT derive an asset filename from the icon ID. For example, the `volume` icon ID may reference `status/audio-volume.svg`.

The context directory names SHOULD use the Freedesktop contexts `actions`, `animations`, `apps`, `categories`, `devices`, `emblems`, `mimetypes`, `places`, and `status`. A collection MAY use another lowercase context name for a domain-specific extension.

### 3.1 Asset paths

The `file` value MUST:

- Be a relative path from the directory containing `manifest.json`.
- Use `/` as its path separator.
- Refer to an SVG file with a lowercase `.svg` extension.
- Contain no empty path component, `.` component, or `..` component.
- Not be an absolute path, URL, URI scheme, or network location.

A consumer MUST resolve the path and verify that the final file remains inside the collection directory. Implementations SHOULD reject symlinks that escape the collection directory. A manifest MUST NOT cause a consumer to load files outside its collection.

## 4. `manifest.json`

The manifest is the single source of truth for collection metadata and icon definitions. It MUST be UTF-8 JSON. Duplicate object keys MUST be rejected.

### 4.1 Top-level structure

The following fields are REQUIRED:

| Field | Type | Meaning |
|---|---|---|
| `protocol` | string | MUST be `DIP`. |
| `protocol_version` | string | DIP specification version, currently `1.0`. |
| `name` | string | Human-readable collection name. |
| `author` | object | Collection author metadata; `name` is required. |
| `description` | string | Short description of the collection. |
| `icons` | object | Map of icon IDs to icon definitions. |

The following field is RECOMMENDED:

| Field | Type | Meaning |
|---|---|---|
| `version` | string | Collection release version, preferably Semantic Versioning. |

Optional author fields are `email` and `url`. Optional collection fields MAY include `license`, `homepage`, and `repository`.

### 4.2 Icon definition

Each key in `icons` is an icon ID. Each icon definition MUST contain:

| Field | Type | Meaning |
|---|---|---|
| `file` | string | Relative path to the SVG asset. |
| `type` | string | Either `static` or `dynamic`. |
| `parameters` | object | Parameter definitions; MUST be empty for static icons and contain the declared interface for dynamic icons. |

Each icon definition SHOULD also include `context`, using a Freedesktop-style context such as `devices` or `status`. It MAY include `freedesktop_names`, an array of equivalent Freedesktop icon names where a genuine semantic equivalent exists.

Icon IDs MUST be lowercase ASCII and SHOULD follow the Freedesktop icon naming pattern: lowercase letters, digits, hyphens, underscores, and periods. IDs MUST NOT contain spaces, slashes, backslashes, or colons. IDs are case-sensitive; producers SHOULD use lowercase only.

### 4.3 Static and dynamic icons

A `static` icon:

- MUST have `parameters: {}`.
- MUST NOT contain DIP binding attributes in its SVG.
- MUST be renderable without parameter input.

A `dynamic` icon:

- MUST declare at least one parameter.
- MUST contain at least one valid DIP binding in its SVG.
- MUST define a `default` for every parameter.
- MAY declare parameters that are not used by a particular artwork revision only if those parameters are reserved by a future compatible extension; otherwise, unused declared parameters SHOULD be avoided.

Both types MUST use an SVG asset in DIP 1.0. A static icon is not required to have a separate raster version.

### 4.4 Parameter definitions

A parameter definition MUST declare a `type` and a `default`. Type-specific constraints are:

| Type | Required fields | Rules |
|---|---|---|
| `number` | `min`, `max`, `default` | All values MUST be finite numbers; `min < max`; default MUST be within the range. |
| `boolean` | `default` | Default MUST be JSON `true` or `false`. |
| `string` | `max_length`, `default` | Values MUST be valid Unicode strings; `min_length` and `max_length` (when present) are measured in Unicode scalar values. `max_bytes` MAY additionally limit the UTF-8 encoded length in octets. |
| `color` | `default` | Default and values MUST use `#RRGGBB` or `#RRGGBBAA`. |
| `enum` | `values`, `default` | `values` MUST be a non-empty array of unique strings; default MUST be one of them. |

A string definition MAY include `min_length`, `max_bytes`, and `pattern`. `min_length` and `max_length` count Unicode scalar values; `max_bytes`, when present, limits the UTF-8 encoded value length in octets. `pattern` MUST be an anchored, portable regular expression using the common subset of ECMAScript regular expressions. A number definition MAY include `unit` and `description`. A parameter MAY include `description` for documentation. DIP 1.0 does not define cross-parameter constraints: a parameter's validity MUST be decidable from that parameter's own definition and value. Standard interfaces that might otherwise require cross-field rules MUST represent mutually exclusive or compound states with an `enum` parameter instead of interdependent booleans.

Parameter names MUST be lowercase ASCII identifiers matching `[a-z][a-z0-9_]*`. Names are case-sensitive.

### 4.5 Complete example manifest

This example defines all six standard dynamic desktop-system icons plus the static `airplane-mode` icon. A real collection may omit any icon it does not provide. The values and defaults below are normative for the standard icon interfaces in Section 8.

```json
{
  "protocol": "DIP",
  "protocol_version": "1.0",
  "name": "Example System Icons",
  "version": "1.0.0",
  "author": {
    "name": "Example Author",
    "url": "https://example.org"
  },
  "description": "A collection of static and dynamic desktop system icons.",
  "icons": {
    "battery": {
      "file": "devices/battery.svg",
      "type": "dynamic",
      "context": "devices",
      "freedesktop_names": ["battery"],
      "parameters": {
        "level": { "type": "number", "min": 0, "max": 100, "default": 0, "unit": "percent" },
        "charging": { "type": "boolean", "default": false },
        "color": { "type": "color", "default": "#E9E8DF" }
      }
    },
    "volume": {
      "file": "status/audio-volume.svg",
      "type": "dynamic",
      "context": "status",
      "freedesktop_names": [
        "audio-volume-high",
        "audio-volume-medium",
        "audio-volume-low",
        "audio-volume-muted"
      ],
      "parameters": {
        "level": { "type": "number", "min": 0, "max": 100, "default": 0, "unit": "percent" },
        "muted": { "type": "boolean", "default": false },
        "color": { "type": "color", "default": "#E9E8DF" }
      }
    },
    "wifi": {
      "file": "devices/network-wireless.svg",
      "type": "dynamic",
      "context": "devices",
      "freedesktop_names": ["network-wireless"],
      "parameters": {
        "state": { "type": "enum", "values": ["disabled", "disconnected", "connecting", "connected"], "default": "disabled" },
        "internet_state": { "type": "enum", "values": ["unknown", "available", "unavailable", "captive-portal"], "default": "unknown" },
        "signal": { "type": "number", "min": 0, "max": 100, "default": 0, "unit": "percent" },
        "ssid": { "type": "string", "max_length": 32, "default": "" },
        "vpn_state": { "type": "enum", "values": ["inactive", "connecting", "connected", "error"], "default": "inactive" },
        "color": { "type": "color", "default": "#E9E8DF" }
      }
    },
    "clock": {
      "file": "status/clock.svg",
      "type": "dynamic",
      "context": "status",
      "parameters": {
        "hour_angle": { "type": "number", "min": 0, "max": 360, "default": 0, "unit": "degrees" },
        "minute_angle": { "type": "number", "min": 0, "max": 360, "default": 0, "unit": "degrees" },
        "second_angle": { "type": "number", "min": 0, "max": 360, "default": 0, "unit": "degrees" },
        "time": { "type": "string", "max_length": 8, "pattern": "^(?:[01][0-9]|2[0-3]):[0-5][0-9](?::[0-5][0-9])?$", "default": "00:00" },
        "color": { "type": "color", "default": "#E9E8DF" }
      }
    },
    "brightness": {
      "file": "status/display-brightness.svg",
      "type": "dynamic",
      "context": "status",
      "parameters": {
        "level": { "type": "number", "min": 0, "max": 100, "default": 0, "unit": "percent" },
        "color": { "type": "color", "default": "#E9E8DF" }
      }
    },
    "keyboard-layout": {
      "file": "status/keyboard-layout.svg",
      "type": "dynamic",
      "context": "status",
      "parameters": {
        "layout": { "type": "string", "min_length": 1, "max_length": 8, "max_bytes": 32, "default": "EN", "description": "Unicode display label; may be an XKB-derived abbreviation or an IME mode label such as あ or A." },
        "color": { "type": "color", "default": "#E9E8DF" }
      }
    },
    "airplane-mode": {
      "file": "status/airplane-mode.svg",
      "type": "static",
      "context": "status",
      "parameters": {}
    }
  }
}
```

## 5. SVG requirements

### 5.1 Document structure

Every asset MUST be a well-formed XML document whose root element is `<svg>` in the SVG namespace `http://www.w3.org/2000/svg`. Every SVG MUST declare a valid `viewBox` with positive width and height.

A dynamic SVG MUST also declare the DIP namespace:

```xml
xmlns:dip="urn:dip:1"
```

DIP 1.0 uses the namespace URI `urn:dip:1`. This URI identifies the major protocol namespace and MUST remain stable throughout the DIP 1.x series.

### 5.2 Supported SVG subset

A conforming DIP 1.0 renderer MUST support the following SVG constructs:

- Root and grouping: `svg`, `g`, `defs`, `symbol`, `use`.
- Basic geometry: `path`, `rect`, `circle`, `ellipse`, `line`, `polyline`, `polygon`.
- Color and clipping: `linearGradient`, `radialGradient`, `stop`, `clipPath`, `mask`.
- Text: `text`, `tspan`, including replacement of text content through a DIP binding.
- Metadata: `title`, `desc`.

A renderer MAY support additional SVG features, but a collection intended for broad interoperability SHOULD stay within the required subset.

DIP 1.0 does not require support for SVG filters, embedded raster images, CSS stylesheets, embedded fonts, or SVG animation elements. Authors SHOULD use SVG presentation attributes (such as `fill`, `stroke`, `stroke-width`, and `opacity`) instead of CSS classes or stylesheets for essential appearance.

### 5.3 Security restrictions

A DIP SVG MUST NOT contain:

- `<script>`, event-handler attributes such as `onload` or `onclick`, or executable script URLs.
- `<foreignObject>`, embedded HTML, or other active content.
- External resource references, including remote URLs, local filesystem URLs, or external stylesheets.
- External `<image>` resources or external `<use>` references.
- SMIL animation elements such as `<animate>`, `<animateTransform>`, or `<set>`.

A local fragment reference such as `href="#shape-1"` MAY be used when the referenced element is in the same SVG file. A renderer MUST reject external references rather than fetching them.

## 6. DIP binding language

DIP bindings are XML attributes in the `urn:dip:1` namespace. They are declarative; they do not contain code, expressions, or executable callbacks.

### 6.1 Binding attributes

| Attribute | Required | Meaning |
|---|---|---|
| `dip:bind` | Yes | Name of a parameter declared by this icon in `manifest.json`. |
| `dip:target` | Yes | SVG property or DIP rendering operation to update. |
| `dip:output-min` | Numeric targets only, optional | Lowest output value for linear mapping. |
| `dip:output-max` | Numeric targets only, optional | Highest output value for linear mapping. |
| `dip:origin` | `rotate` and `scale`, optional | Local-space origin as two numbers separated by whitespace. Defaults to `0 0`. |
| `dip:equals` | `visibility` only | Value that makes the element visible. |

Both `dip:output-min` and `dip:output-max` MUST be supplied together or omitted together.

Each bound element MUST have exactly one DIP binding target. A producer MUST NOT bind the same target on the same element more than once.

### 6.2 Supported targets and parameter types

| `dip:target` | Parameter type | Behavior |
|---|---|---|
| `fill` | `color` | Sets the element's SVG `fill` presentation property. |
| `stroke` | `color` | Sets the element's SVG `stroke` presentation property. |
| `text` | `string` | Replaces the element's text content. The target element MUST NOT contain child elements. |
| `visibility` | `boolean` or `enum` | Shows the element when its value matches `dip:equals`; otherwise hides it. |
| `opacity` | `number` | Sets opacity. |
| `fill-opacity` | `number` | Sets fill opacity. |
| `stroke-opacity` | `number` | Sets stroke opacity. |
| `stroke-width` | `number` | Sets stroke width. |
| `stroke-dashoffset` | `number` | Sets stroke dash offset. |
| `x`, `y`, `cx`, `cy`, `r`, `rx`, `ry`, `width`, `height`, `font-size` | `number` | Sets the corresponding SVG numeric attribute. |
| `rotate` | `number` | Applies a rotation in degrees around `dip:origin`. |
| `scale` | `number` | Applies uniform scaling around `dip:origin`. |
| `translate-x`, `translate-y` | `number` | Applies a translation in SVG user units. |

A binding whose parameter type does not match its target MUST be rejected during preparation.

For `visibility`, `dip:equals` is REQUIRED. For a boolean parameter, its value is the literal string `true` or `false`. For an enum parameter, it MUST be one of the declared enum values. The element is visible only when the parameter equals that value; otherwise it is hidden. This permits multiple state-specific groups in one SVG.

### 6.3 Numeric mapping

A numeric parameter has a manifest range `[min, max]`. If `dip:output-min` and `dip:output-max` are present, the renderer MUST map the input parameter linearly to the output range:

```text
normalized = (value - parameter_min) / (parameter_max - parameter_min)
output = output_min + normalized * (output_max - output_min)
```

The renderer MUST validate the input against the manifest range before mapping. It MUST NOT silently clamp out-of-range input values. An invalid update MUST be rejected, and the last successfully rendered state MUST remain unchanged.

If output mapping is omitted, the input value is applied directly to the target. Authors MUST ensure that the direct value is valid for that SVG target. For example, SVG opacity targets require values in the range 0–1, so a `level` parameter in the range 0–100 should use `dip:output-min="0"` and `dip:output-max="1"`.

### 6.4 Transform behavior

`rotate`, `scale`, `translate-x`, and `translate-y` MUST NOT overwrite an element's original static `transform` attribute. A renderer MUST compose the DIP transform with the original transform using SVG's local coordinate system. The DIP transform is applied to the element's local geometry before the element's original transform; ancestor transforms are then applied according to normal SVG transform processing.

`rotate` takes degrees. `scale` is uniform and MUST be greater than zero. `dip:origin` specifies the pivot in the element's local user coordinate system. If omitted, the pivot is `0 0`.

### 6.5 Binding examples

Numeric level controls opacity:

```xml
<path
  d="..."
  fill="#E9E8DF"
  dip:bind="level"
  dip:target="opacity"
  dip:output-min="0.12"
  dip:output-max="1" />
```

A color parameter controls a fill:

```xml
<path
  d="..."
  dip:bind="color"
  dip:target="fill" />
```

A boolean parameter controls visibility:

```xml
<path
  d="..."
  dip:bind="muted"
  dip:target="visibility"
  dip:equals="true" />
```

An enum parameter selects one of multiple visual states:

```xml
<g dip:bind="state" dip:target="visibility" dip:equals="connected">
  <!-- connected-state artwork -->
</g>
<g dip:bind="state" dip:target="visibility" dip:equals="connecting">
  <!-- connecting-state artwork -->
</g>
<g dip:bind="internet_state" dip:target="visibility" dip:equals="captive-portal">
  <!-- captive-portal artwork -->
</g>
```

A string parameter replaces text content:

```xml
<text
  x="32"
  y="45"
  text-anchor="middle"
  dip:bind="layout"
  dip:target="text">US</text>
```

Clock hands rotate around the center of the icon:

```xml
<g dip:bind="hour_angle" dip:target="rotate" dip:origin="32 32">
  <!-- hour hand -->
</g>
<g dip:bind="minute_angle" dip:target="rotate" dip:origin="32 32">
  <!-- minute hand -->
</g>
```

## 7. Parameter update and rendering model

DIP standardizes the observable rendering behavior, not the renderer's internal data structures.

### 7.1 Preparation

Before an icon is used, a consumer MUST:

1. Read and parse the collection's `manifest.json`.
2. Find the requested icon definition.
3. Resolve and validate its relative SVG path.
4. Parse the SVG document.
5. Validate its SVG structure and security restrictions.
6. Resolve every `dip:bind` reference against the icon's declared parameters.
7. Validate each binding's parameter type, target, and mapping.
8. Build a prepared representation that can be updated without reparsing the manifest or SVG.
9. Initialize the icon's parameter state using all manifest defaults.

If preparation fails, the consumer MUST report the icon as unavailable and MUST NOT execute or fetch content from the asset.

### 7.2 Setting values

A consumer supplies a JSON-like object whose keys are parameter names and whose values match their declared types. For example:

```json
{
  "level": 68,
  "muted": false,
  "color": "#E9E8DF"
}
```

On initial preparation, every parameter starts at its declared default. Subsequent updates are **partial patches**: omitted parameters retain their current values. To process an update, the consumer MUST:

1. Copy the icon's current complete parameter state.
2. Apply the supplied fields to that copy.
3. Validate every supplied value and the resulting complete state against the manifest definitions.
4. Commit the candidate state atomically only if validation succeeds.

If any supplied field is invalid, unknown, or violates a parameter definition, the entire update MUST be rejected and the previously committed state MUST remain unchanged. Validation applies to the **merged candidate state**, not to the patch object in isolation. For example, after an icon has `charging: true`, an update of `{ "charging": false }` changes only that parameter; an update omitting `charging` leaves it true. `null` is not a deletion instruction and MUST be rejected unless a future parameter type explicitly permits null.

DIP 1.0 does not define cross-parameter validation rules. Therefore, a renderer MUST NOT invent relationships between parameters. The standard `battery` and `wifi` interfaces use scalar or enum parameters so that partial updates remain unambiguous. For example, if the current battery state is `{ "level": 74, "charging": true }`, the patch `{ "charging": false }` produces `{ "level": 74, "charging": false }`; it does not change `level` and does not require a `plugged_in` value. Future protocol versions that add cross-parameter constraints MUST evaluate them against the merged candidate state before committing the update.

For a `string` parameter bound to `text`, the renderer MUST insert the value as text content. It MUST NOT interpret the string as XML, markup, an SVG fragment, or an attribute value.

### 7.3 Rendering

After a successful update, the renderer MUST:

1. Re-evaluate only the bindings affected by changed parameters.
2. Apply the resulting presentation-property, text, visibility, or transform changes to the prepared SVG representation.
3. Render the icon at the requested output dimensions and scale.
4. Preserve the SVG `viewBox` aspect ratio using centered `meet` behavior unless the consuming API explicitly requests another documented fit mode.
5. Produce transparent pixels outside the artwork unless the SVG itself paints a background.

A consumer MAY render to a raster image, GPU texture, or native vector surface. DIP does not mandate PNG or a particular pixel format.

### 7.4 Runtime efficiency and caching

A conforming implementation MUST separate preparation from parameter updates.

After preparation, normal value updates MUST NOT:

- Re-read `manifest.json`.
- Re-read the SVG file.
- Re-parse JSON or SVG XML.
- Re-discover parameter bindings.

The implementation MUST retain a prepared representation and a resolved binding table for the lifetime of the prepared icon. It SHOULD update only the properties affected by changed parameters.

Static rendered output SHOULD be cached by asset identity and output dimensions. Dynamic renderers MAY cache raster results for repeated parameter states, but MUST NOT require such a cache for correctness. Consumers MAY coalesce multiple pending updates and render only the latest state before the next display frame.

### 7.5 Animation

DIP 1.0 defines state updates, not an animation language. A consumer MAY interpolate numeric values between the old and new state as a presentation choice, but it MUST eventually render the exact requested target values. Producers MUST NOT rely on interpolation being available. SVG-native animation elements are prohibited in DIP 1.0.

## 8. Standard system icon interfaces

The following icon IDs and parameters form the DIP 1.0 standard system icon set: six dynamic semantic interfaces and one static icon. A collection MAY implement any subset. When it implements one of these IDs, it MUST use the parameter names, types, ranges, and meanings defined here. It MAY add collection-specific parameters, but SHOULD avoid changing the meaning of standard parameters. DIP 1.0 does not define cross-parameter constraints for these interfaces; mutually exclusive states are represented by enums, and independent values remain independent.

The `color` parameter is a common optional presentation parameter for dynamic standard icons. If declared, it MUST be a `color` parameter with a default of `#E9E8DF`. It controls the icon's principal foreground color wherever the artwork binds it. The parameter MAY be omitted when the artwork intentionally uses a fixed multicolor design.

### 8.1 `battery`

**Purpose:** Current battery charge state.

| Parameter | Type | Range / values | Default | Meaning |
|---|---|---|---|---|
| `level` | number | 0–100 | 0 | State of charge as a percentage. Not voltage or battery health. |
| `charging` | boolean | `true` / `false` | `false` | Whether charge is actively flowing into the battery. |
| `color` | color | `#RRGGBB` or `#RRGGBBAA` | `#E9E8DF` | Optional principal foreground color. |

The standard battery interface intentionally contains only `level` and `charging` as state parameters. It does not expose separate `present` or `plugged_in` fields and therefore has no cross-field requirements. A host that has no battery SHOULD hide or omit the `battery` icon rather than inventing an absent-battery parameter state.

`charging` means active charging, not merely that external power is connected. `level` MUST be retained when charging changes; consumers MUST NOT force it to zero or 100 based on `charging`. The host supplies the latest values independently.

Freedesktop equivalent: `battery` (device context). `battery-low` and `battery-caution` are status variants, not aliases for the same exact state interface.

### 8.2 `volume`

**Purpose:** Current output volume state.

| Parameter | Type | Range / values | Default | Meaning |
|---|---|---|---|---|
| `level` | number | 0–100 | 0 | Output volume scalar exposed by the audio system. |
| `muted` | boolean | `true` / `false` | `false` | Whether output is muted. |
| `color` | color | `#RRGGBB` or `#RRGGBBAA` | `#E9E8DF` | Principal foreground color, if used. |

`level` is the system's user-facing volume percentage; it is not a physical sound-pressure measurement. When `muted` is true, the `level` value is retained and MUST NOT be forced to zero by the consumer.

Freedesktop equivalents: `audio-volume-high`, `audio-volume-medium`, `audio-volume-low`, and `audio-volume-muted` (status context). All may resolve to the same DIP dynamic icon for a DIP-aware consumer.

### 8.3 `wifi`

**Purpose:** Current Wi-Fi radio, access-point association, Internet reachability, captive-portal, and system VPN status.

| Parameter | Type | Range / values | Default | Meaning |
|---|---|---|---|---|
| `state` | enum | `disabled`, `disconnected`, `connecting`, `connected` | `disabled` | Wi-Fi radio and access-point association state. |
| `internet_state` | enum | `unknown`, `available`, `unavailable`, `captive-portal` | `unknown` | Host's assessment of Internet reachability; `captive-portal` identifies a detected sign-in requirement. |
| `signal` | number | 0–100 | 0 | Normalized Wi-Fi signal-quality percentage supplied by the network stack. |
| `ssid` | string | 0–32 Unicode scalar values | `""` | User-visible display form of the current or target network SSID, when available. |
| `vpn_state` | enum | `inactive`, `connecting`, `connected`, `error` | `inactive` | State of the system's active VPN connection, independent of Wi-Fi association. |
| `color` | color | `#RRGGBB` or `#RRGGBBAA` | `#E9E8DF` | Optional principal foreground color. |

The `state` values have these exact meanings:

- `disabled`: the Wi-Fi radio or adapter is administratively disabled or unavailable.
- `disconnected`: Wi-Fi is enabled but is not currently associated with an access point.
- `connecting`: the system is scanning, associating, or authenticating to an access point.
- `connected`: association with an access point is established. This says nothing by itself about Internet reachability.

The `internet_state` values have these meanings:

- `unknown`: the host has not tested Internet reachability or cannot currently determine it.
- `available`: the host has successfully verified general Internet reachability.
- `unavailable`: the host has determined that general Internet reachability is unavailable.
- `captive-portal`: the host has detected a captive portal or sign-in requirement. This is not equivalent to unrestricted Internet availability.

The `vpn_state` values have these meanings:

- `inactive`: no active VPN connection is configured or requested.
- `connecting`: a VPN connection is being established.
- `connected`: a VPN tunnel is established.
- `error`: a configured or requested VPN connection failed or is in an error state.

`internet_state` and `vpn_state` are intentionally independent of Wi-Fi association `state`. Internet may be available through Ethernet or another transport while Wi-Fi is disabled or disconnected. A VPN can be carried over Ethernet, Wi-Fi, cellular, or another transport. A renderer MAY show Internet and VPN states as overlays or badges on the Wi-Fi artwork, but MUST NOT infer one parameter from another.

`signal` and `ssid` are independent optional observations. Hosts SHOULD report `signal: 0` when no useful signal measurement exists and `ssid: ""` when the network name is unavailable. They MUST NOT be used to infer any enum state. Signal is a normalized quality value, not raw RSSI in dBm; the host is responsible for converting device-specific measurements to 0–100. An IEEE 802.11 SSID is at most 32 octets. The `ssid` parameter is its user-visible text representation, not the raw octet sequence: hosts MUST decode valid UTF-8 as-is and replace each invalid UTF-8 octet with U+FFFD before publishing the value. The resulting display string MUST satisfy the 0–32 Unicode scalar-value limit. Hosts MUST NOT silently truncate an SSID.

This interface uses enums for Wi-Fi association, Internet reachability, and VPN lifecycle rather than interdependent booleans. Partial updates are therefore unambiguous and require no cross-field validation.

Freedesktop equivalent: `network-wireless` (device context). `network-offline` and `network-error` are distinct broader network conditions and MUST NOT be treated as exact aliases for this Wi-Fi interface.

### 8.4 `clock`

**Purpose:** Current local time for analog or digital clock artwork.

| Parameter | Type | Range / values | Default | Meaning |
|---|---|---|---|---|
| `hour_angle` | number | 0–360 degrees | 0 | Rotation angle for the hour hand. |
| `minute_angle` | number | 0–360 degrees | 0 | Rotation angle for the minute hand. |
| `second_angle` | number | 0–360 degrees | 0 | Rotation angle for the second hand. |
| `time` | string | `HH:MM` or `HH:MM:SS`, 24-hour local time | `"00:00"` | Text value for digital clock artwork. |
| `color` | color | `#RRGGBB` or `#RRGGBBAA` | `#E9E8DF` | Principal foreground color, if used. |

Clock angles are clockwise degrees from the 12-o'clock position. Hand artwork MUST be drawn pointing to 12 o'clock at zero rotation. Given local time components `hour` (0–23), `minute` (0–59), and `second` (0–59), a consumer MUST calculate:

```text
hour_angle   = ((hour % 12) + minute / 60 + second / 3600) * 30
minute_angle = (minute + second / 60) * 6
second_angle = second * 6
```

The `time` string MUST use a 24-hour format. It represents local display time; timezone conversion and localization are the consumer's responsibility. DIP 1.0 does not prescribe a dedicated Freedesktop icon name for this semantic interface.

### 8.5 `brightness`

**Purpose:** Current display brightness level.

| Parameter | Type | Range / values | Default | Meaning |
|---|---|---|---|---|
| `level` | number | 0–100 | 0 | User-facing brightness control percentage. |
| `color` | color | `#RRGGBB` or `#RRGGBBAA` | `#E9E8DF` | Principal foreground color, if used. |

`level` represents the brightness value exposed by the host system. It does not promise a linear relationship with measured panel luminance. DIP 1.0 defines `brightness` as a DIP semantic name; consumers MAY also provide a static Freedesktop-compatible fallback under a conventional display-brightness icon name if their icon theme supports one.

### 8.6 `keyboard-layout`

**Purpose:** Current active keyboard layout or input-method mode label.

| Parameter | Type | Range / values | Default | Meaning |
|---|---|---|---|---|
| `layout` | string | 1–8 Unicode scalar values; at most 32 UTF-8 octets | `"EN"` | Unicode display label, such as `EN`, `PT`, `DE`, `あ`, `A`, `かな`, or `한`. |
| `color` | color | `#RRGGBB` or `#RRGGBBAA` | `#E9E8DF` | Optional principal foreground color. |

`layout` MUST accept Unicode text. It MUST NOT be restricted to uppercase ASCII or an ASCII-only regular expression. The value MUST contain at least one and at most eight Unicode scalar values, MUST encode to no more than 32 UTF-8 octets, and MUST NOT contain Unicode control characters. Producers SHOULD normalize the value to Unicode NFC before publishing it. Consumers MUST render it as literal text and MUST NOT parse it as markup.

#### XKB-to-label mapping

To make labels consistent across shells, a host that publishes the `keyboard-layout` parameter from XKB state MUST derive the label using this algorithm. The DIP SVG renderer itself does not perform XKB lookup; it receives the already-resolved `layout` string from the host:

1. Obtain the active input source's XKB rules/model/layout/variant/options (RMLVO) selection and active group from the host's input-source manager or session configuration. Do not attempt to reconstruct these identifiers from the compiled keymap alone: XKB RMLVO names are rules lookup inputs and are not guaranteed to be recoverable from the compiled keymap.
2. Resolve the active variant's `configItem` in the active XKB rules registry (normally `evdev.xml`). If the variant provides `shortDescription`, use it. Otherwise use the parent layout's `shortDescription`.
3. If a `shortDescription` is available, treat it as the short language label defined by xkeyboard-config and convert ASCII letters to uppercase using locale-independent ASCII casing. Do not use the long `description` field as the short label.
4. If no registry `shortDescription` is available, use the XKB layout identifier and convert ASCII letters to uppercase using locale-independent ASCII casing.
5. Validate the result against the DIP `layout` length and control-character requirements. If it cannot be represented, use `?` as the fallback label.

The xkeyboard-config registry defines `shortDescription` as the ISO 639 language code for layouts and variants, and `description` as the human-readable entry name. Implementations SHOULD use that registry metadata rather than maintaining separate per-shell lookup tables. See the [libxkbcommon custom configuration documentation](https://xkbcommon.org/doc/current/custom-configuration.html) and the [xkeyboard-config configuration guide](https://xkeyboard-config.freedesktop.org/doc/config/).

#### Input-method / IME labels

When an input-method engine is active and provides a short current-mode label, the host MUST prefer that label over the XKB-derived label. The label MUST be preserved as Unicode text without ASCII uppercasing. Examples include `あ` for a Japanese Hiragana mode, `A` for direct Latin input, `かな` for a kana mode, and `한` for a Korean input mode. If the input method does not provide a short label, the host MUST fall back to the XKB-to-label algorithm above.

The `layout` parameter is a presentation label, not a raw XKB rules name, variant identifier, locale tag, or keymap serialization. DIP 1.0 does not define a dedicated Freedesktop icon name for this semantic interface. The `keyboard-layout` ID is a DIP semantic name.



### 8.7 `airplane-mode`

**Purpose:** Static artwork representing airplane mode.

`airplane-mode` is a standard static icon ID. Its manifest definition MUST use `"type": "static"` and `"parameters": {}`. Its SVG depicts the airplane-mode symbol only; it does not encode whether airplane mode is currently enabled. The consumer controls whether to display the icon based on system state. This keeps the asset static and reusable while leaving state ownership with the host application.

Example manifest entry:

```json
{
  "file": "status/airplane-mode.svg",
  "type": "static",
  "context": "status",
  "parameters": {}
}
```

DIP does not assign a `freedesktop_names` alias to `airplane-mode` in version 1.0. A collection MAY publish additional aliases only when they are known to be semantically equivalent.

## 9. Freedesktop compatibility and naming

DIP adopts the Freedesktop icon naming conventions where practical:

- Names are lowercase ASCII.
- Hyphens separate levels of specificity.
- Context directories organize assets conceptually (for example, `devices` and `status`).
- A manifest may map one DIP icon ID to one or more exact Freedesktop icon names through `freedesktop_names`.

The `freedesktop_names` field is OPTIONAL. It MUST contain only names that are semantically equivalent to the DIP icon. A consumer MAY use these names for integration with a Freedesktop icon lookup system. The field does not make the DIP collection itself a complete Freedesktop icon theme: DIP's `manifest.json` does not replace the Freedesktop `index.theme` file.

DIP collection lookup is direct: a consumer reads the collection manifest, looks up the exact icon ID, and loads the referenced file. DIP 1.0 does not define theme inheritance or cross-collection fallback. A consumer MAY implement fallback policies outside the protocol, but MUST NOT change the meaning of an icon's declared parameters.

## 10. Compatibility and extension rules

- A consumer that does not support the manifest's major `protocol_version` MUST reject the collection.
- A consumer supporting DIP 1.x MAY read a 1.y manifest where `y` is greater than its supported minor version only if no unsupported required feature is used; otherwise it MUST reject the affected icon or collection.
- Producers MAY add extension fields whose names begin with `x-`.
- Consumers MUST ignore unknown `x-` extension fields.
- Consumers MUST NOT reinterpret an unknown parameter type or binding target as a known one.
- New standard parameter names MUST NOT change the meaning or type of existing standard parameters.
- Collection-specific parameters SHOULD use a collection-specific prefix, such as `vendor_name_parameter`, to reduce naming collisions.

## 11. Conformance

### 11.1 Conforming collection

A collection conforms to DIP 1.0 when:

1. It contains one valid root `manifest.json`.
2. Every icon definition satisfies Section 4.
3. Every referenced asset satisfies Sections 3 and 5.
4. Every dynamic binding satisfies Section 6.
5. Any implemented standard system icon uses the parameter interface in Section 8.

### 11.2 Conforming consumer

A consumer conforms to DIP 1.0 when:

1. It validates manifests and asset paths.
2. It enforces the supported SVG subset and security restrictions.
3. It resolves and validates bindings during preparation.
4. It validates parameter updates and applies them atomically.
5. It implements the binding and numeric mapping semantics in Section 6.
6. It separates preparation from rendering updates as required by Section 7.
7. It implements the standard system icon meanings for any standard icon IDs it advertises as supported.

### 11.3 Recommended validation tests

A DIP validator SHOULD test at least:

- Valid static icon with an empty parameter object.
- Valid dynamic icon with numeric, boolean, string, and color parameters.
- Missing referenced SVG file.
- Path traversal attempt such as `../../outside.svg`.
- Unknown parameter referenced by `dip:bind`.
- Binding with a mismatched parameter type and target.
- Numeric value below minimum or above maximum.
- Invalid color string.
- `keyboard-layout` labels at the minimum and maximum lengths, including non-ASCII IME labels such as `あ` and `かな`.
- Rejection of `keyboard-layout` values containing control characters or exceeding 32 UTF-8 octets.
- SVG containing a script, event handler, or external resource reference.
- Partial update preserving all unspecified parameter values, including `{ "charging": false }` preserving the current battery `level`.
- Every Wi-Fi association enum value (`disabled`, `disconnected`, `connecting`, `connected`), Internet enum value (`unknown`, `available`, `unavailable`, `captive-portal`), and VPN enum value (`inactive`, `connecting`, `connected`, `error`).
- Repeated value update without reparsing the manifest or SVG.

## 12. Reference material and relationship to existing specifications

DIP is an independent proposed protocol. It borrows naming and organization conventions from the following established specifications but does not replace or claim to extend them:

1. **Freedesktop Icon Naming Specification:** naming conventions, contexts, and common icon names.  
   <https://specifications.freedesktop.org/icon-naming/>
2. **Freedesktop Icon Theme Specification:** theme organization, directory contexts, lookup, and inheritance.  
   <https://specifications.freedesktop.org/icon-theme/latest/>
3. **GTK Symbolic Icon Format:** an existing example of SVG-derived icon assets with named states and transitions. DIP uses a different, parameter-oriented manifest and binding model.  
   <https://docs.gtk.org/gtk4/icon-format.html>
4. **libxkbcommon custom configuration:** documents the XKB rules-registry metadata used by the keyboard-layout label algorithm, including `shortDescription` and `description`.
   <https://xkbcommon.org/doc/current/custom-configuration.html>
5. **xkeyboard-config configuration guide:** describes XKB layout and variant configuration.
   <https://xkeyboard-config.freedesktop.org/doc/config/>
6. **xkeyboard-config contributing guide:** recommends `shortDescription` for keyboard indicators that display labels.
   <https://xkeyboard-config.pages.freedesktop.org/website/doc/contributing/>
7. **IEEE 802.11:** defines the SSID information element and its 0–32-octet length limit.

---

## Appendix A. Minimal dynamic volume SVG

This example illustrates the DIP namespace and binding syntax. It is intentionally small; a production icon may use substantially more complex SVG geometry while following the same contract.

```xml
<svg xmlns="http://www.w3.org/2000/svg"
     xmlns:dip="urn:dip:1"
     viewBox="0 0 64 64">
  <path d="M7 24 H19 L34 12 V52 L19 40 H7 Z"
        dip:bind="color"
        dip:target="fill" />

  <g fill="none"
     stroke="#E9E8DF"
     stroke-width="3"
     stroke-linecap="round"
     dip:bind="level"
     dip:target="opacity"
     dip:output-min="0.12"
     dip:output-max="1">
    <path d="M42 22 Q52 32 42 42" />
    <path d="M48 14 Q64 32 48 50" />
  </g>

  <path d="M42 22 L56 42 M56 22 L42 42"
        fill="none"
        stroke="#C28E61"
        stroke-width="3"
        stroke-linecap="round"
        dip:bind="muted"
        dip:target="visibility"
        dip:equals="true" />
</svg>
```

## Appendix B. Example update lifecycle

```text
Collection directory
      |
      v
Read manifest.json                 (once)
      |
      v
Resolve icon ID -> file            (once)
      |
      v
Parse and validate SVG             (once)
      |
      v
Resolve DIP bindings               (once)
      |
      v
Prepared icon + default values
      |
      +------ set_values({level: 68})
      |                |
      |                v
      |        Validate partial update
      |                |
      |                v
      |        Update affected bindings
      |                |
      |                v
      |        Render at requested size
      |                |
      +------ set_values({muted: true})
                       |
                       v
               Update affected bindings
                       |
                       v
               Render at requested size
```

A conforming implementation does not repeat manifest parsing, SVG parsing, or binding discovery during the two updates shown above.
