# Graph Report - lanscaner 0.6.7  (2026-12-31)

## Corpus Check
- 27 files · ~20,723 words
- Verdict: corpus is large enough that graph structure adds value.

## Summary
- 461 nodes · 993 edges · 15 communities (13 shown, 2 thin omitted)
- Extraction: 89% EXTRACTED · 11% INFERRED · 0% AMBIGUOUS · INFERRED: 114 edges (avg confidence: 0.85)
- Token cost: 0 input · 0 output

## Community Hubs (Navigation)
- LocalNetwork
- Dashboard
- DeviceTarget
- VendorRegistry
- Device
- MCPBridge
- ScanRecord
- DHCPTable
- Summary
- Foundation
- Label
- SwiftUI
- Bonjour
- .cleanLabel
- mcp.py

## God Nodes (most connected - your core abstractions)
1. `Device` - 51 edges
2. `LocalNetwork` - 43 edges
3. `Dashboard` - 38 edges
4. `VendorRegistry` - 28 edges
5. `.body` - 27 edges
6. `ScanRecord` - 22 edges
7. `DeviceTarget` - 19 edges
8. `LocalSpan` - 18 edges
9. `RangePanel` - 16 edges
10. `Label` - 15 edges

## Surprising Connections (you probably didn't know these)
- `mapped()` --calls--> `DHCPTable`  [INFERRED]
  Tests/main.swift → Source/OpenWrt.swift
- `mapped()` --references--> `Device`  [EXTRACTED]
  Tests/main.swift → Source/Inventory.swift
- `Dashboard` --calls--> `Bonjour`  [INFERRED]
  Source/App.swift → Source/Bonjour.swift
- `Dashboard` --calls--> `HistoryStore`  [INFERRED]
  Source/App.swift → Source/HistoryPanel.swift
- `Dashboard` --calls--> `MCPBridge`  [INFERRED]
  Source/App.swift → Source/MCPBridge.swift

## Import Cycles
- None detected.

## Communities (15 total, 2 thin omitted)

### Community 0 - "LocalNetwork"
Cohesion: 0.07
Nodes (20): IOKit, NetworkDetails, RangePanel, .body, .lan, .span, LocalNetwork, .eligible (+12 more)

### Community 1 - "Dashboard"
Cohesion: 0.07
Nodes (20): AddressCell, .body, AssistantPanel, .busy, .token, Dashboard, .active, .body (+12 more)

### Community 2 - "DeviceTarget"
Cohesion: 0.06
Nodes (24): DeviceTarget, .id, Service, files, .id, .name, printer, remote (+16 more)

### Community 3 - "VendorRegistry"
Cohesion: 0.08
Nodes (22): .saved, VendorPanel, .body, VendorStore, .databaseStatus, VendorRegistry, Chunk, .digits (+14 more)

### Community 4 - "Device"
Cohesion: 0.09
Nodes (18): Network, .scoped, Column, Device, .displayName, .fields, .homeHint, .id (+10 more)

### Community 5 - "MCPBridge"
Cohesion: 0.11
Nodes (9): call(), definition(), exchange(), launch(), respond(), LocalChannel, .directory, .path (+1 more)

### Community 6 - "ScanRecord"
Cohesion: 0.13
Nodes (9): ScanArchive, Profile, ScanRecord, Change, .id, Entry, .title, .replies (+1 more)

### Community 7 - "DHCPTable"
Cohesion: 0.12
Nodes (10): HomeCatalog, IdentityHistory, Evidence, DHCPTable, Entry, ReadError, .errorDescription, invalid (+2 more)

### Community 8 - "Summary"
Cohesion: 0.12
Nodes (5): .body, Summary, .text, APITests, MockOpenAI

### Community 9 - "Foundation"
Cohesion: 0.09
Nodes (13): Darwin, Foundation, DeviceError, disconnected, .errorDescription, invalidHost, invalidMAC, TabularData (+5 more)

### Community 10 - "Label"
Cohesion: 0.17
Nodes (3): SSDP, Label, LocalOnly

### Community 11 - "SwiftUI"
Cohesion: 0.12
Nodes (4): Theme, SwiftUI, ThemeTests, UserNotifications

### Community 13 - ".cleanLabel"
Cohesion: 0.22
Nodes (3): dnssd, MulticastName, ReferenceLabel

## Knowledge Gaps
- **70 isolated node(s):** `UniformTypeIdentifiers`, `.moreColumns`, `.active`, `.busy`, `.token` (+65 more)
  These have ≤1 connection - possible missing edges. (Counts symbols only; 157 node(s) total have ≤1 connection when file, concept and rationale nodes are included.)
- **2 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `Dashboard` connect `Dashboard` to `LocalNetwork`, `DeviceTarget`, `VendorRegistry`, `Device`, `MCPBridge`, `ScanRecord`, `DHCPTable`, `Bonjour`?**
  _High betweenness centrality (0.196) - this node is a cross-community bridge._
- **Are the 6 inferred relationships involving `Device` (e.g. with `.body` and `.mcpReply()`) actually correct?**
  _`Device` has 6 INFERRED edges - model-reasoned connections that need verification._
- **What connects `UniformTypeIdentifiers`, `.moreColumns`, `.active` to the rest of the system?**
  _70 weakly-connected nodes found - possible missing edges._
- **Should `LocalNetwork` be split into smaller, more focused modules?**
  _Cohesion score 0.07457627118644068 - nodes in this community are weakly interconnected._
- **Why does `Device` connect `Device` to `LocalNetwork`, `Dashboard`, `ScanRecord`, `DHCPTable`, `Summary`, `Foundation`, `.cleanLabel`?**
  _High betweenness centrality (0.191) - this node is a cross-community bridge._
- **Are the 4 inferred relationships involving `Dashboard` (e.g. with `Bonjour` and `HistoryStore`) actually correct?**
  _`Dashboard` has 4 INFERRED edges - model-reasoned connections that need verification._
- **Should `Dashboard` be split into smaller, more focused modules?**
  _Cohesion score 0.070578231292517 - nodes in this community are weakly interconnected._