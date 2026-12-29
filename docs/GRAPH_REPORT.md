# Graph Report - Source  (2026-12-29)

## Corpus Check
- 9 files · ~7,357 words
- Verdict: corpus is large enough that graph structure adds value.
- Unclassified: 1 file(s) not represented in the graph (top: .plist 1)

## Summary
- 210 nodes · 415 edges · 11 communities (8 shown, 3 thin omitted)
- Extraction: 93% EXTRACTED · 7% INFERRED · 0% AMBIGUOUS · INFERRED: 31 edges (avg confidence: 0.85)
- Token cost: 0 input · 0 output

## Community Hubs (Navigation)
- Dashboard
- Device
- Summary
- Bonjour
- LocalNetwork
- WakePanel
- .rows
- LocalSpan
- DeviceTarget
- DeviceError

## God Nodes (most connected - your core abstractions)
1. `Device` - 36 edges
2. `LocalNetwork` - 35 edges
3. `Dashboard` - 29 edges
4. `DeviceTarget` - 19 edges
5. `LocalSpan` - 17 edges
6. `RangePanel` - 16 edges
7. `.body` - 14 edges
8. `AssistantPanel` - 13 edges
9. `Service` - 13 edges
10. `WakePanel` - 13 edges

## Surprising Connections (you probably didn't know these)
- `Dashboard` --calls--> `Bonjour`  [INFERRED]
  App.swift → Bonjour.swift
- `.scoped` --references--> `Device`  [INFERRED]
  App.swift → Inventory.swift
- `.rows` --references--> `Bonjour`  [INFERRED]
  App.swift → Bonjour.swift
- `.rows` --references--> `Device`  [INFERRED]
  App.swift → Inventory.swift
- `.body` --calls--> `RangePanel`  [INFERRED]
  App.swift → Configuration.swift

## Import Cycles
- None detected.

## Communities (11 total, 3 thin omitted)

### Community 0 - "Dashboard"
Cohesion: 0.12
Nodes (14): AddressCell, .body, AssistantPanel, .body, .busy, .token, Dashboard, .active (+6 more)

### Community 1 - "Device"
Cohesion: 0.12
Nodes (13): .inventory, Device, .displayName, .fields, .id, .localMAC, .seenLabel, .title (+5 more)

### Community 4 - "LocalNetwork"
Cohesion: 0.13
Nodes (11): .scoped, IOKit, LocalNetwork, .eligible, .first, .id, .label, .last (+3 more)

### Community 5 - "WakePanel"
Cohesion: 0.13
Nodes (10): PortsPanel, .body, WakePanel, .body, .entries, .key, .known, .trimmed (+2 more)

### Community 7 - ".rows"
Cohesion: 0.21
Nodes (5): .rows, dnssd, MulticastName, ReferenceLabel, SMBName

### Community 8 - "LocalSpan"
Cohesion: 0.13
Nodes (9): Column, NetworkDetails, RangePanel, .body, .lan, .saved, .span, .label (+1 more)

### Community 9 - "DeviceTarget"
Cohesion: 0.10
Nodes (15): DeviceTarget, .id, Service, files, .id, .name, printer, remote (+7 more)

### Community 10 - "DeviceError"
Cohesion: 0.18
Nodes (7): Darwin, DeviceError, disconnected, .errorDescription, invalidHost, invalidMAC, Foundation

## Knowledge Gaps
- **45 isolated node(s):** `UniformTypeIdentifiers`, `.moreColumns`, `.active`, `.busy`, `.token` (+40 more)
  These have ≤1 connection - possible missing edges. (Counts symbols only; 75 node(s) total have ≤1 connection when file, concept and rationale nodes are included.)
- **3 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `Dashboard` connect `Dashboard` to `Device`, `Bonjour`, `LocalNetwork`, `.rows`, `LocalSpan`, `DeviceTarget`?**
  _High betweenness centrality (0.283) - this node is a cross-community bridge._
- **Are the 5 inferred relationships involving `Device` (e.g. with `.body` and `.refresh()`) actually correct?**
  _`Device` has 5 INFERRED edges - model-reasoned connections that need verification._
- **What connects `UniformTypeIdentifiers`, `.moreColumns`, `.active` to the rest of the system?**
  _45 weakly-connected nodes found - possible missing edges._
- **Should `Dashboard` be split into smaller, more focused modules?**
  _Cohesion score 0.11612903225806452 - nodes in this community are weakly interconnected._
- **Why does `Device` connect `Device` to `Dashboard`, `Bonjour`, `LocalNetwork`, `.rows`, `LocalSpan`?**
  _High betweenness centrality (0.240) - this node is a cross-community bridge._
- **Should `Device` be split into smaller, more focused modules?**
  _Cohesion score 0.11692307692307692 - nodes in this community are weakly interconnected._
- **Why does `LocalNetwork` connect `LocalNetwork` to `Dashboard`, `WakePanel`, `.rows`, `LocalSpan`, `DeviceTarget`?**
  _High betweenness centrality (0.210) - this node is a cross-community bridge._