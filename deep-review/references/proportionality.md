# Proportionality rule

Don't trade real complexity for theoretical safety. A rare edge case — an
unlikely race condition, a failure that needs several unusual things to go wrong
at once, an input no real caller produces — is worth fixing only when the fix is
small and local. If handling it would add significant complexity (new locking or
synchronization, retry machinery, extra state, restructured control flow) for a
scenario that is unlikely in practice and does no serious harm when it happens
(no lost or corrupted persisted data, no security hole), it is not a finding.
Finders still report such candidates; verifiers and the fixer apply this rule.
