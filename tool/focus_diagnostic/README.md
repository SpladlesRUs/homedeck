# Isolated hosted focus qualification

Baseline: `eaa52175250783057b4069a32e9f6bfd76192a2b`.
The initial ten production diagnostic files matched the reviewed December 23
#116 manifest byte for byte. The additional child/Enter observation layer
was authorized for local review while product CI runs. Diagnostics require
the existing opt-ins. This branch contains no focus correction.

The original smoke stays byte-identical. Its general CI workflow excludes
this diagnostic branch; the only push workflow here is the bounded,
read-only hosted Windows compile/qualification. No PR, capture, game launch,
profile reuse, autostart write, or device operation is part of this workflow.
Artifacts use an explicit allowlist and exclude raw sinks and profiles.

Qualification exercises the watchdog with an inert synthetic child, then
starts one fresh, private, no-target HomeDeck fixture without navigation.
The harness verifies its root ownership and owned process identity, retains
the terminal trace ledger, checks dispatch completeness after owned exit,
and removes its private temporary sink. Missing receipts remain unknown.
The 400 ms post-Up boundary and five-second Pencil gate in the original
probe are unchanged. The optional `-ThroughEnter` plan adds the original
single Enter after a successful original Chrome Up, with its original
400 ms key boundary and five-second edit gate. It is prepared but unexecuted.
No trial input is sent by qualification. No repair or retry is added.

Navigation trials are blocked even if startup safety succeeds: the engine's
SetFocus origin remains unobservable at these app-level boundaries. The
new own-child observer records navigation and focus messages, passes every
message through once, and never records HWNDs or foreign window properties.
Attachment is restricted to this process's exact Flutter child on the same
GUI thread, after parenting. Removal occurs before controller teardown or
on child destruction. A missing attachment or observer exception blocks
qualification. Child message records have no invented native input token.

Native Enter posts carry the exact hook token only when posted directly
from that hook. Window-delivered and other callbacks use token zero. The
existing original route can reach Dart through `launchFocused` with an empty
mirror or `confirmFocused`; both channels now retain their exact opt-in
token. Dart records actual guard outcomes and focus state without altering
guard thresholds or action routing. Async scopes use Zones so overlapping
callbacks cannot borrow one another's token. `input` identifies explicit
channel receipts only; `context` on other callbacks is execution context,
never a claim of origin. Hardware and semantics events always have input 0.
Local tests exercise concurrent, failing and off-mode callback delivery.

Engine source inspection shows UIA SetFocus dispatching kFocus, the common
delegate dispatching didGainAccessibilityFocus without origin metadata,
and engine FOCUS_CHANGED calling the Windows delegate's accSelect focus
path. A child focus message or semantics action therefore cannot distinguish
a fresh external request from an internal/restoration request. No engine
binary, provider vtable or global hook is modified to bridge that boundary.
No timing, callback context, or action delivery is treated as origin proof.
The original smoke also contains capture and later synthetic launch phases
that cannot run unchanged in this scope.
`qualification.json` records these blockers and `qualified=false`. No
navigation matrix is submitted without that required provenance. The saved
SetFocus and Tab/Shift-Tab probe paths remain prepared, unexecuted artifacts;
unsupported/stale providers must never be counted as accepted UIA requests.
