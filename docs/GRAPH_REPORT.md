# Graph Report - lanscaner 0.8.0  (2027-01-02)

## Corpus Check
- 55 files · ~36,311 words
- Verdict: corpus is large enough that graph structure adds value.

## Summary
- 985 nodes · 2606 edges · 46 communities (34 shown, 12 thin omitted)
- Extraction: 83% EXTRACTED · 17% INFERRED · 0% AMBIGUOUS · INFERRED: 431 edges (avg confidence: 0.85)
- Token cost: 0 input · 0 output

## Community Hubs (Navigation)
- LocalNetwork
- ScanRecord
- VendorRegistry
- MainWindow
- Lanscaner
- Dictionary
- RouterProfile
- Device
- Summary
- Device
- Program.Test
- Discovery
- Dashboard
- NetworkMap
- ModelTests.Run
- RouterIssue
- Service
- MCPBridge
- Store
- L
- GlassButton
- .start
- Foundation
- ServiceHealth
- Bonjour
- VendorStore
- ServiceProfile
- .fields
- View
- DeviceTarget
- InventoryCommand
- App.swift
- Home
- mcp.py
- SwiftUI
- WakePanel
- Label
- Tests/main.swift
- Column
- call
- .socket
- .luminance
- MainWindow.Ask
- Vendor

## God Nodes (most connected - your core abstractions)
1. `MainWindow` - 112 edges
2. `L()` - 51 edges
3. `Device` - 50 edges
4. `LocalNetwork` - 48 edges
5. `Dashboard` - 44 edges
6. `.body` - 40 edges
7. `Device` - 40 edges
8. `DeviceTarget` - 29 edges
9. `VendorRegistry` - 28 edges
10. `ScanRecord` - 26 edges

## Surprising Connections (you probably didn't know these)
- `call()` --calls--> `InventoryCommand`  [INFERRED]
  MCP/main.swift → Source/LocalChannel.swift
- `mapped()` --calls--> `DHCPTable`  [INFERRED]
  Tests/main.swift → Source/OpenWrt.swift
- `.body` --calls--> `L()`  [INFERRED]
  Source/App.swift → Source/Language.swift
- `.body` --calls--> `L()`  [INFERRED]
  Source/MCPSettings.swift → Source/Language.swift
- `.body` --calls--> `L()`  [INFERRED]
  Source/PrivateMACPanel.swift → Source/Language.swift

## Import Cycles
- None detected.

## Communities (46 total, 12 thin omitted)

### Community 0 - "LocalNetwork"
Cohesion: 0.05
Nodes (25): dnssd, IOKit, RangePanel, .body, .lan, .span, LocalNetwork, .eligible (+17 more)

### Community 1 - "ScanRecord"
Cohesion: 0.06
Nodes (21): ScanArchive, Binding, Profile, ScanRecord, Change, .id, Entry, .title (+13 more)

### Community 2 - "VendorRegistry"
Cohesion: 0.07
Nodes (19): RouterRPC, LocalOnly, VendorRegistry, Chunk, .digits, Failure, .errorDescription, http (+11 more)

### Community 3 - "MainWindow"
Cohesion: 0.12
Nodes (4): MainWindow, Network, Selected, Scope

### Community 6 - "RouterProfile"
Cohesion: 0.12
Nodes (14): Combine, Security, NetworkDetails, RouterProfile, RouterSecrets, RouterStore, .active, .inactiveStatus (+6 more)

### Community 7 - "Device"
Cohesion: 0.09
Nodes (20): Network, .scoped, Device, .appleHint, .confidence, .confidenceTitle, .displayName, .fields (+12 more)

### Community 8 - "Summary"
Cohesion: 0.09
Nodes (6): Summary, .text, APITests, MockOpenAI, RouterMock, RouterTests

### Community 9 - "Device"
Cohesion: 0.11
Nodes (16): CardLayout, DeviceRows, Device, DNS, Group, Identity, IP, Kind (+8 more)

### Community 10 - "Program.Test"
Cohesion: 0.12
Nodes (4): Connector, Name, Program, RouterProfile

### Community 11 - "Discovery"
Cohesion: 0.15
Nodes (4): Discovery, Lan, First, Last

### Community 12 - "Dashboard"
Cohesion: 0.16
Nodes (9): AssistantPanel, .busy, .token, Dashboard, .active, .body, .moreColumns, .router (+1 more)

### Community 14 - "ModelTests.Run"
Cohesion: 0.19
Nodes (5): Snapshot, ModelTests, ServiceRun, ServiceSample, Lost

### Community 15 - "RouterIssue"
Cohesion: 0.10
Nodes (19): DeviceError, disconnected, .errorDescription, invalidHost, invalidMAC, ReadError, .errorDescription, invalid (+11 more)

### Community 16 - "Service"
Cohesion: 0.14
Nodes (15): Service, altTLS, altWeb, files, .id, .name, printer, remote (+7 more)

### Community 19 - "L"
Cohesion: 0.21
Nodes (12): .body, AppLanguage, .current, de, en, fr, ru, .title (+4 more)

### Community 21 - ".start"
Cohesion: 0.16
Nodes (5): ServiceRun, ServiceSample, .changed, .lost, .valid

### Community 22 - "Foundation"
Cohesion: 0.16
Nodes (5): Darwin, Foundation, TabularData, BridgeTest, HistoryTests

### Community 23 - "ServiceHealth"
Cohesion: 0.18
Nodes (3): .key, ServiceHealth, Watch

### Community 25 - "VendorStore"
Cohesion: 0.26
Nodes (5): .saved, VendorPanel, .body, VendorStore, .databaseStatus

### Community 26 - "ServiceProfile"
Cohesion: 0.15
Nodes (11): ServiceProfile, camera, extended, nas, printer, quick, router, server (+3 more)

### Community 27 - ".fields"
Cohesion: 0.22
Nodes (3): HomeCatalog, IdentityHistory, Evidence

### Community 28 - "View"
Cohesion: 0.20
Nodes (4): Theme, ToolbarSurface, .body, View

### Community 29 - "DeviceTarget"
Cohesion: 0.35
Nodes (6): DeviceTarget, .id, PortsPanel, .body, .results, .watching

### Community 30 - "InventoryCommand"
Cohesion: 0.20
Nodes (7): InventoryCommand, compare_scans, device_history, export_csv, monitor_network, set_device_name, update_database

### Community 31 - "App.swift"
Cohesion: 0.20
Nodes (6): AddressCell, .body, LanscanerApp, .body, LookupBatch, UniformTypeIdentifiers

### Community 32 - "Home"
Cohesion: 0.20
Nodes (10): Home, connections, disabled_by, mac, name, name_by_user, RegistryData, devices (+2 more)

### Community 34 - "SwiftUI"
Cohesion: 0.22
Nodes (3): ConfidenceBadge, .body, SwiftUI

### Community 35 - "WakePanel"
Cohesion: 0.31
Nodes (6): WakePanel, .body, .entries, .key, .known, .trimmed

### Community 36 - "Label"
Cohesion: 0.28
Nodes (5): MCPBadge, .body, MCPSettings, .body, Label

### Community 37 - "Tests/main.swift"
Cohesion: 0.28
Nodes (3): check(), mapped(), reply066()

### Community 39 - "call"
Cohesion: 0.57
Nodes (5): call(), definition(), exchange(), launch(), respond()

### Community 41 - ".socket"
Cohesion: 0.39
Nodes (3): LocalChannel, .directory, .path

### Community 43 - "MainWindow.Ask"
Cohesion: 0.29
Nodes (6): Content, text, Output, content, Result, output

### Community 44 - "Vendor"
Cohesion: 0.33
Nodes (5): Vendor, asus, keenetic, openwrt, tplink

## Knowledge Gaps
- **145 isolated node(s):** `UniformTypeIdentifiers`, `.router`, `.moreColumns`, `.active`, `.busy` (+140 more)
  These have ≤1 connection - possible missing edges. (Counts symbols only; 291 node(s) total have ≤1 connection when file, concept and rationale nodes are included.)
- **12 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `Dashboard` connect `Dashboard` to `LocalNetwork`, `ScanRecord`, `RouterProfile`, `Device`, `MCPBridge`, `L`, `ServiceHealth`, `Bonjour`, `VendorStore`, `View`, `DeviceTarget`, `App.swift`, `Column`?**
  _High betweenness centrality (0.066) - this node is a cross-community bridge._
- **Are the 2 inferred relationships involving `MainWindow` (e.g. with `GlassButton` and `GlassButton.GlassButton()`) actually correct?**
  _`MainWindow` has 2 INFERRED edges - model-reasoned connections that need verification._
- **What connects `UniformTypeIdentifiers`, `.router`, `.moreColumns` to the rest of the system?**
  _145 weakly-connected nodes found - possible missing edges._
- **Should `LocalNetwork` be split into smaller, more focused modules?**
  _Cohesion score 0.05095839177185601 - nodes in this community are weakly interconnected._
- **Why does `Device` connect `Device` to `LocalNetwork`, `ScanRecord`, `Summary`, `Dashboard`, `NetworkMap`, `L`, `.fields`, `View`?**
  _High betweenness centrality (0.056) - this node is a cross-community bridge._
- **Are the 44 inferred relationships involving `L()` (e.g. with `.body` and `.body`) actually correct?**
  _`L()` has 44 INFERRED edges - model-reasoned connections that need verification._
- **Should `ScanRecord` be split into smaller, more focused modules?**
  _Cohesion score 0.057512797350195724 - nodes in this community are weakly interconnected._
## Windows device identity

- `Windows/DeviceRows.cs` separates the MCP endpoint from the shared MAC profile. Each row belongs to the selected adapter, subnet and address.
- `CardLayout` reserves positions before placing new cards. `Windows/NetworkMap.cs` handles drawing, selection and dragging.
- `Tests/languages.py` is a top-level script. Graphify reported no symbols for it. Structural extraction covers source code and tests, excluding assets, user data and documentation.
- The integrity check found no missing endpoints or collapsed edges and six self-loops. This graph includes inferred links. A self-loop alone does not establish runtime recursion.
