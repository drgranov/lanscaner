# Graph Report - Source  (2026-12-30)

## Corpus Check
- 9 files · ~7,696 words
- Verdict: corpus is large enough that graph structure adds value.
- Unclassified: 1 file(s) not represented in the graph (top: .plist 1)

## Summary
- 219 nodes · 442 edges · 11 communities (8 shown, 3 thin omitted)
- Extraction: 93% EXTRACTED · 7% INFERRED · 0% AMBIGUOUS · INFERRED: 32 edges (avg confidence: 0.85)
- Token cost: 0 input · 0 output

## Community Hubs (Navigation)
- Dashboard
- Device
- Summary
- Bonjour
- LocalNetwork
- WakePanel
- .rows
- RangePanel
- DeviceTarget
- DeviceError

## God Nodes (most connected - your core abstractions)
1. `Device` - 37 edges
2. `LocalNetwork` - 36 edges
3. `Dashboard` - 28 edges
4. `DeviceTarget` - 21 edges
5. `LocalSpan` - 18 edges
6. `.body` - 16 edges
7. `RangePanel` - 16 edges
8. `Service` - 14 edges
9. `AssistantPanel` - 13 edges
10. `WakePanel` - 13 edges

## Surprising Connections (you probably didn't know these)
- `Dashboard` --calls--> `Bonjour`  [INFERRED]
  App.swift → Bonjour.swift
- `.scoped` --references--> `DeviceTarget`  [INFERRED]
  App.swift → DeviceActions.swift
- `.body` --calls--> `RangePanel`  [INFERRED]
  App.swift → Configuration.swift
- `.body` --calls--> `PortsPanel`  [INFERRED]
  App.swift → DevicePanels.swift
- `.body` --calls--> `WakePanel`  [INFERRED]
  App.swift → DevicePanels.swift

## Import Cycles
- None detected.

## Communities (11 total, 3 thin omitted)

### Community 0 - "Dashboard"
Cohesion: 0.11
Nodes (14): AddressCell, .body, AssistantPanel, .body, .busy, .token, Dashboard, .active (+6 more)

### Community 1 - "Device"
Cohesion: 0.12
Nodes (14): .scoped, Device, .displayName, .fields, .id, .localMAC, .seenLabel, .title (+6 more)

### Community 4 - "LocalNetwork"
Cohesion: 0.14
Nodes (10): IOKit, LocalNetwork, .eligible, .first, .id, .label, .last, LocalSpan (+2 more)

### Community 5 - "WakePanel"
Cohesion: 0.24
Nodes (7): WakePanel, .body, .entries, .known, .trimmed, .valid, SwiftUI

### Community 7 - ".rows"
Cohesion: 0.22
Nodes (4): dnssd, MulticastName, ReferenceLabel, SMBName

### Community 8 - "RangePanel"
Cohesion: 0.13
Nodes (10): Column, NetworkDetails, RangePanel, .body, .lan, .saved, .span, .key (+2 more)

### Community 9 - "DeviceTarget"
Cohesion: 0.08
Nodes (17): DeviceTarget, .id, Service, files, .id, .name, printer, remote (+9 more)

### Community 10 - "DeviceError"
Cohesion: 0.18
Nodes (7): Darwin, DeviceError, disconnected, .errorDescription, invalidHost, invalidMAC, Foundation

## Knowledge Gaps
- **45 isolated node(s):** `UniformTypeIdentifiers`, `.moreColumns`, `.active`, `.busy`, `.token` (+40 more)
  These have ≤1 connection - possible missing edges. (Counts symbols only; 78 node(s) total have ≤1 connection when file, concept and rationale nodes are included.)
- **3 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `Dashboard` connect `Dashboard` to `Device`, `Bonjour`, `LocalNetwork`, `RangePanel`, `DeviceTarget`?**
  _High betweenness centrality (0.272) - this node is a cross-community bridge._
- **Are the 3 inferred relationships involving `Device` (e.g. with `.body` and `.refresh()`) actually correct?**
  _`Device` has 3 INFERRED edges - model-reasoned connections that need verification._
- **What connects `UniformTypeIdentifiers`, `.moreColumns`, `.active` to the rest of the system?**
  _45 weakly-connected nodes found - possible missing edges._
- **Should `Dashboard` be split into smaller, more focused modules?**
  _Cohesion score 0.11290322580645161 - nodes in this community are weakly interconnected._
- **Why does `Device` connect `Device` to `Dashboard`, `Summary`, `Bonjour`, `LocalNetwork`, `.rows`, `RangePanel`?**
  _High betweenness centrality (0.243) - this node is a cross-community bridge._
- **Are the 2 inferred relationships involving `DeviceTarget` (e.g. with `.refresh()` and `.scoped`) actually correct?**
  _`DeviceTarget` has 2 INFERRED edges - model-reasoned connections that need verification._
- **Should `Device` be split into smaller, more focused modules?**
  _Cohesion score 0.11576354679802955 - nodes in this community are weakly interconnected._