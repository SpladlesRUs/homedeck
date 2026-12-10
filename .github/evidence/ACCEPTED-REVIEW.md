# Independent terminal-source-map review

Verdict: ACCEPTED SCOPED READ-ONLY FINDINGS. The source map correctly identifies the remaining terminal operations and an unavailable matching implementation boundary. It establishes no initiating cause, getter publication semantics, error-free conversion, global absence or authority for another execution. No new checkpoint is implemented or proposed here. No Windows/hosted/AppDomain/native/real process fixture/app/owner/device/product/publication action, SDK/model execution or byte acquisition occurred during review.

## Identity and bounded verification

Verified report `8698015561a7f872a534ac0c5610923847e0cea8b4be0ec41cc3355b9e54d016`, operation map `bc07413824f2681467f0502bf24ad96dce3cbf3048e6afd64392896d180bff38`, ZIP `3d83d69902939bc7faf652a6259e85b0d7ca90c62a7a9392b021624c06924fc5`, manifest `346ea8938ddc35cd078e2bf7ae60d7b38942917f8499b9438646190b886aa72d` and adjacent PINS `75fc508d24b21c51f2ed80237e7f6e367cd051e69c065cb25ad5a43be47217c5`. All27 files are0444; all26 payload hashes/sizes, manifest and unique archive member bytes/CRC match. Every INPUT-PINS source/evidence copy matches its original file and recorded identity. No input was changed.

Independently re-read all18 listed external inventories and verified their hashes/row counts:20,029 indexed row visits, zero payload rows matching exact SMA hash `126ac1c6a64b8836ba4e3b4e9f3ab93b48e8291bb05eceb1fd298bae71e09207`. These are18 paths but17 distinct manifest hashes; one retained inventory is duplicated by location, and rows are not a count of globally unique binaries. Repeated the two exact recorded filename searches within staging and the named author workspace; both return exit1/empty output as recorded.

These searches examine named retained inventories and filenames only. The rg commands use normal ignore/hidden-file behavior, do not identify binary contents by filename, do not scan every unindexed archive and do not search the whole machine. Therefore “matching implementation unavailable” is supported only for the examined retained evidence. It is not proof of universal absence. No Core/different SDK source or assembly was substituted.

## Terminal payload and reachable getters

Pinned Local source ends at line153 with the exact eight-field Hashtable piped to ConvertTo-Json -Depth30. Line152 is the existing void callback. Verified field names/expressions: scope literal; count=$rows.Count; rows=$rows.ToArray(); replays=$replays.ToArray(); constructorControls=$construction; serializationContract=$serializationContract; parses=$parses; runtimeReady=false. There is one remaining Count property read and two explicit ToArray calls. Existing test rows, earlier resultJson strings, captured constructor records, serializer-control values and completed parse records are reused; no Test, C-Assemble, constructor run, FrameworkRoundTrip or ParseFile is explicitly rerun by this final expression.

The ordinary Hashtable is not ordered. Source text does not establish engine expression evaluation/member traversal/enumeration order. Engine adaptation, parameter binding, serializer conversion and completion behavior remain implementation questions.

The constructor payload uses original ConstructorControlRow objects, not the frozen ConstructorRowSnapshot sidecar representation. Its value graph contains captured fields and ConstructorDiagnostic's six reachable custom getters: Steps, Operations, CaptureErrors, DataKeys, Exceptions and Scopes. Verified that each returns a typed clone of its initialized backing array. Scope/Exception/Closure detail entries hold captured scalar/string fields, not live exception/lease/owner/callback objects. Earlier exception Message/StackTrace/ToString capture is not terminal live-exception formatting. The getters have no explicit intentional throw/report/catch; no concrete terminal getter failure is observed.

Clone/allocation/member resolution still occur, and source initialization is not a certificate that an adapter/serializer cannot fail or report internally. Without the matching serializer implementation, neither exact getter invocation count/order nor handling of getter/conversion/depth/reporting faults is established. The earlier frozen Depth60 sidecar traversal is separate from final original Depth30 conversion, and later outer Depth100 schema3 serializationError=null describes that outer envelope only. Valid final JSON and272 positive controls do not establish error-free inner conversion or waive fatal HadErrors.

## Recorded threading and unavailable semantics

Independently verified actual Local callback thread17 versus host checkpoint thread9, all14 rows in domain3 with the same SDK instance/invocation. The initial host and ten Local observations are false; three post-Invoke host reads are true. Last false read is within3461413058–3461413095; first true is within3461648761–3461648797. Conservative observed bracket3461413058 through3461648797 remains unchanged.

Observer locking orders its records and sequential reads. It does not establish the engine writer's locking, when the getter's underlying state is set/published, or whether in-flight false excludes an earlier internal condition. Cross-thread reads and Invoke-return are not evidence of a memory race or proof of deferred publication. No recorded Error event is not proof that no internal error occurred or that an error was cleared. Retained host source shows no escaping original host-catch error, but not every possible command/engine reporting path. The initiating cause remains unknown.

## Exact identities and smallest next evidence requirement

Known observed identity metadata, shown with ordinary Windows path separators for readability (the companion requirements JSON preserves the recorded strings):

| Role | Observed path | SHA256 |
|---|---|---|
| Exact Framework SMA needed | C:\Windows\Microsoft.Net\assembly\GAC_MSIL\System.Management.Automation\v4.0_3.0.0.0__31bf3856ad364e35\System.Management.Automation.dll | `126ac1c6a64b8836ba4e3b4e9f3ab93b48e8291bb05eceb1fd298bae71e09207` |
| Existing compiler context | C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe | `baef2676444878d5818628f46483f4e55241d6380ecff0bbb855c470852e1872` |
| Runtime reference context | C:\Windows\Microsoft.NET\Framework64\v4.0.30319\mscorlib.dll | `11ac114c43ecf6996bef58ba3c99fba3693a4560a84eeadde54d193060dc626c` |
| Diagnostic XML reference, not terminal JSON | C:\Windows\Microsoft.Net\assembly\GAC_MSIL\System.Xml\v4.0_4.0.0.0__b77a5c561934e089\System.Xml.dll | `08bb5145db0ec469eb1818ef386bf8f8ae74696f947300ad7299d1b7328314c4` |

Runtime context is Desktop5.1.20348.5773, CLR4.0.30319.42000, x64, OS10.0.20348.0 and QPC10MHz. These are recorded identities, not matching implementation bytes in this packet. Native CLR DLL path/hash is not established by the version string. CodeDom numeric compiler exit stays unexposed/null. No compiler execution or compiler-byte acquisition is needed to answer the immediate getter question.

Crucially, the actually resolved ConvertTo-Json command's module/version, implementing type, assembly path/hash and serializer dependency identities were not recorded. They must stay unknown. Do not assign System.Xml, the Framework BinaryFormatter, an assumed utility-cmdlet path or Newtonsoft dependency as the terminal JSON implementation merely from names. A known diagnostic XML reference is not a resolved terminal JSON implementation binding.

The smallest useful separately authorized acquisition is (1) read-only bytes matching the exact recorded SMA hash and provenance, and (2) a bound identity record plus bytes for the actual terminal JSON implementation and only the dependencies required to inspect that path. Capture path, size, file/assembly identity/MVID where available, SHA256 and before-copy/after-copy hashes; preserve original bytes. Use mscorlib matching its observed hash only if needed for resolving relevant metadata. Do not collect a broad Windows image, rebuild assemblies, install a toolchain or run copied code. A fresh session's command-resolution record, if separately authorized later, is not automatically proof of the old invocation's resolution; if historical resolution cannot be recovered, label the candidate and remaining binding gap explicitly.

Offline inspection should parse/disassemble matching PE/CLR bytes without Assembly.Load, running a getter, starting a PowerShell pipeline or invoking the serializer. Limit engine inspection to the HadErrors getter/backing or computed state, its write sites, and synchronous Invoke/completion publication. Limit JSON inspection to the resolved terminal conversion/getter/depth/error/reporting/completion paths and necessary metadata dependencies. Report what the exact code supports and what remains unavailable; do not substitute current Core or a merely same-version build.

This is an acquisition prerequisite, not an authorization or command to perform Windows/device reads now. The machine-readable independent ACQUISITION-REQUIREMENTS file retains the exact observed identities and explicit null JSON identities. No acquisition, new checkpoint, hosted retry, flag reset/stream clear, timeout extension, pipeline split, acceptance redesign or new cause conclusion is proposed as an implemented action. A new after-serialization callback would change the terminal statement sequence and still lack a visibility contract; it is not presently justified.

Original v3 failed diagnostic, case01 pass/case02 fatal flag, v10 independent Framework/component positives and unknown cause, all earlier formatting/schema failures, missing later proof and native/owner/runtime/point/cleanup gates remain unchanged. The parked legacy lane remains parked.

Independent file/source/inventory audit `/private/tmp/m60-terminal-map-independent.py` completed successfully. Only shell/Python file and metadata reads were used.
