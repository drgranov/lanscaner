# Graph Report - lanscaner 0.6.8  (2026-12-31)

## Corpus Check
- 31 files · ~23,845 words
- Verdict: corpus is large enough that graph structure adds value.

## Summary
- 570 nodes · 1235 edges · 26 communities (20 shown, 6 thin omitted)
- Extraction: 89% EXTRACTED · 11% INFERRED · 0% AMBIGUOUS · INFERRED: 142 edges (avg confidence: 0.85)
- Token cost: 0 input · 0 output

## Community Hubs (Navigation)
- LocalSpan
- Dashboard
- WakePanel
- VendorRegistry
- Device
- MCPBridge
- ScanRecord
- Foundation
- Summary
- Lanscaner.cs
- Label
- SwiftUI
- Bonjour
- Lan
- mcp.py
- DeviceTarget
- Program.Test
- Service
- RangePanel
- MainWindow
- Device
- Engine
- LocalNetwork
- LocalNetwork.swift
- Column

## God Nodes (most connected - your core abstractions)
1. `Device` - 54 edges
2. `LocalNetwork` - 43 edges
3. `Dashboard` - 38 edges
4. `.body` - 28 edges
5. `VendorRegistry` - 28 edges
6. `MainWindow` - 24 edges
7. `ScanRecord` - 22 edges
8. `HistoryStore` - 21 edges
9. `DeviceTarget` - 19 edges
10. `LocalSpan` - 18 edges

## Surprising Connections (you probably didn't know these)
- `mapped()` --calls--> `DHCPTable`  [INFERRED]
  Tests/main.swift → Source/OpenWrt.swift
- `Dashboard` --calls--> `Bonjour`  [INFERRED]
  Source/App.swift → Source/Bonjour.swift
- `Dashboard` --calls--> `HistoryStore`  [INFERRED]
  Source/App.swift → Source/HistoryPanel.swift
- `Dashboard` --calls--> `MCPBridge`  [INFERRED]
  Source/App.swift → Source/MCPBridge.swift
- `Dashboard` --calls--> `VendorStore`  [INFERRED]
  Source/App.swift → Source/VendorPanel.swift

## Import Cycles
- None detected.

## Communities (26 total, 6 thin omitted)

### Community 0 - "LocalSpan"
Cohesion: 0.18
Nodes (4): .scoped, .scopeLabel, LocalSpan, .count

### Community 1 - "Dashboard"
Cohesion: 0.09
Nodes (18): AddressCell, .body, AssistantPanel, .body, .busy, .token, Dashboard, .active (+10 more)

### Community 2 - "WakePanel"
Cohesion: 0.14
Nodes (9): PortsPanel, .body, WakePanel, .body, .entries, .key, .known, .trimmed (+1 more)

### Community 3 - "VendorRegistry"
Cohesion: 0.09
Nodes (20): .saved, .body, VendorStore, .databaseStatus, VendorRegistry, Chunk, .digits, Failure (+12 more)

### Community 4 - "Device"
Cohesion: 0.10
Nodes (19): Network, Device, .appleHint, .confidence, .confidenceTitle, .displayName, .fields, .homeHint (+11 more)

### Community 5 - "MCPBridge"
Cohesion: 0.09
Nodes (13): call(), definition(), exchange(), launch(), respond(), LocalChannel, .directory, .path (+5 more)

### Community 6 - "ScanRecord"
Cohesion: 0.08
Nodes (19): ScanArchive, Binding, Profile, ScanRecord, Change, .id, Entry, .title (+11 more)

### Community 7 - "Foundation"
Cohesion: 0.06
Nodes (23): Darwin, Foundation, DeviceError, disconnected, .errorDescription, invalidHost, invalidMAC, HomeCatalog (+15 more)

### Community 8 - "Summary"
Cohesion: 0.13
Nodes (4): Summary, .text, APITests, MockOpenAI

### Community 10 - "Label"
Cohesion: 0.17
Nodes (3): SSDP, Label, LocalOnly

### Community 11 - "SwiftUI"
Cohesion: 0.13
Nodes (3): Theme, SwiftUI, ThemeTests

### Community 12 - "Bonjour"
Cohesion: 0.09
Nodes (5): dnssd, Bonjour, MulticastName, ReferenceLabel, SMBName

### Community 13 - "Lan"
Cohesion: 0.17
Nodes (3): Lan, First, Last

### Community 15 - "DeviceTarget"
Cohesion: 0.17
Nodes (7): DeviceTarget, .id, State, open, refused, timeout, unavailable

### Community 17 - "Service"
Cohesion: 0.15
Nodes (8): Service, files, .id, .name, printer, remote, secureWeb, web

### Community 18 - "RangePanel"
Cohesion: 0.24
Nodes (5): RangePanel, .body, .lan, .span, .label

### Community 19 - "MainWindow"
Cohesion: 0.17
Nodes (3): MainWindow, Network, Selected

### Community 20 - "Device"
Cohesion: 0.17
Nodes (10): Device, IP, Kind, LastSeen, MAC, Name, Observations, Ping (+2 more)

### Community 22 - "LocalNetwork"
Cohesion: 0.25
Nodes (6): LocalNetwork, .eligible, .first, .id, .label, .last

### Community 23 - "LocalNetwork.swift"
Cohesion: 0.25
Nodes (4): IOKit, marketingName(), PingDeadline, Synchronization

## Knowledge Gaps
- **87 isolated node(s):** `UniformTypeIdentifiers`, `.moreColumns`, `.active`, `.busy`, `.token` (+82 more)
  These have ≤1 connection - possible missing edges. (Counts symbols only; 199 node(s) total have ≤1 connection when file, concept and rationale nodes are included.)
- **6 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `Device` connect `Device` to `LocalSpan`, `Dashboard`, `ScanRecord`, `Foundation`, `Summary`, `Bonjour`, `LocalNetwork`, `Column`?**
  _High betweenness centrality (0.133) - this node is a cross-community bridge._
- **Are the 12 inferred relationships involving `Device` (e.g. with `.body` and `.detail()`) actually correct?**
  _`Device` has 12 INFERRED edges - model-reasoned connections that need verification._
- **What connects `UniformTypeIdentifiers`, `.moreColumns`, `.active` to the rest of the system?**
  _87 weakly-connected nodes found - possible missing edges._
- **Should `Dashboard` be split into smaller, more focused modules?**
  _Cohesion score 0.09250693802035152 - nodes in this community are weakly interconnected._
- **Why does `Dashboard` connect `Dashboard` to `LocalSpan`, `VendorRegistry`, `MCPBridge`, `ScanRecord`, `Foundation`, `Bonjour`, `DeviceTarget`, `LocalNetwork`, `Column`?**
  _High betweenness centrality (0.127) - this node is a cross-community bridge._
- **Are the 4 inferred relationships involving `Dashboard` (e.g. with `Bonjour` and `HistoryStore`) actually correct?**
  _`Dashboard` has 4 INFERRED edges - model-reasoned connections that need verification._
- **Should `WakePanel` be split into smaller, more focused modules?**
  _Cohesion score 0.14035087719298245 - nodes in this community are weakly interconnected._