# Graph Report - Source  (2026-12-29)

## Corpus Check
- 7 files · ~5,919 words
- Verdict: corpus is large enough that graph structure adds value.
- Unclassified: 1 file(s) not represented in the graph (top: .plist 1)

## Summary
- 153 nodes · 303 edges · 9 communities (6 shown, 3 thin omitted)
- Extraction: 92% EXTRACTED · 8% INFERRED · 0% AMBIGUOUS · INFERRED: 23 edges (avg confidence: 0.85)
- Token cost: 0 input · 0 output

## Community Hubs (Navigation)
- Dashboard
- Device
- Summary
- Bonjour
- LocalNetwork
- Column
- .rows
- LocalSpan

## God Nodes (most connected - your core abstractions)
1. `Device` - 33 edges
2. `Dashboard` - 26 edges
3. `LocalNetwork` - 26 edges
4. `LocalSpan` - 17 edges
5. `RangePanel` - 16 edges
6. `AssistantPanel` - 13 edges
7. `Summary` - 12 edges
8. `Bonjour` - 11 edges
9. `.body` - 10 edges
10. `Column` - 8 edges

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

## Communities (9 total, 3 thin omitted)

### Community 0 - "Dashboard"
Cohesion: 0.12
Nodes (14): AddressCell, .body, AssistantPanel, .body, .busy, .token, Dashboard, .active (+6 more)

### Community 1 - "Device"
Cohesion: 0.12
Nodes (13): .inventory, Device, .displayName, .fields, .id, .localMAC, .seenLabel, .title (+5 more)

### Community 4 - "LocalNetwork"
Cohesion: 0.17
Nodes (8): .scoped, IOKit, LocalNetwork, .eligible, .first, .label, .last, marketingName()

### Community 5 - "Column"
Cohesion: 0.24
Nodes (4): Column, NetworkDetails, SwiftUI, SystemConfiguration

### Community 7 - ".rows"
Cohesion: 0.22
Nodes (5): .rows, dnssd, MulticastName, ReferenceLabel, SMBName

### Community 8 - "LocalSpan"
Cohesion: 0.15
Nodes (8): RangePanel, .body, .lan, .saved, .span, LocalSpan, .count, .label

## Knowledge Gaps
- **27 isolated node(s):** `UniformTypeIdentifiers`, `.moreColumns`, `.active`, `.busy`, `.token` (+22 more)
  These have ≤1 connection - possible missing edges. (Counts symbols only; 50 node(s) total have ≤1 connection when file, concept and rationale nodes are included.)
- **3 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `Dashboard` connect `Dashboard` to `Device`, `Bonjour`, `LocalNetwork`, `Column`, `.rows`, `LocalSpan`?**
  _High betweenness centrality (0.356) - this node is a cross-community bridge._
- **Are the 5 inferred relationships involving `Device` (e.g. with `.body` and `.refresh()`) actually correct?**
  _`Device` has 5 INFERRED edges - model-reasoned connections that need verification._
- **What connects `UniformTypeIdentifiers`, `.moreColumns`, `.active` to the rest of the system?**
  _27 weakly-connected nodes found - possible missing edges._
- **Should `Dashboard` be split into smaller, more focused modules?**
  _Cohesion score 0.12169312169312169 - nodes in this community are weakly interconnected._
- **Why does `Device` connect `Device` to `Dashboard`, `LocalNetwork`, `Column`, `.rows`?**
  _High betweenness centrality (0.311) - this node is a cross-community bridge._
- **Should `Device` be split into smaller, more focused modules?**
  _Cohesion score 0.11692307692307692 - nodes in this community are weakly interconnected._
- **Why does `LocalNetwork` connect `LocalNetwork` to `Dashboard`, `Column`, `.rows`, `LocalSpan`?**
  _High betweenness centrality (0.189) - this node is a cross-community bridge._