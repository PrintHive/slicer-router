------------------------------- MODULE Moves -------------------------------
EXTENDS FiniteSets, Integers

CONSTANT Mutation

VARIABLES transfer, source, destination, occupied, sourceBeforeReplacement,
          attempt, recognizedPath, report

Paths == 1..2
NoPath == 0
IdleAttempt == [path |-> NoPath, phase |-> "Idle"]
AttemptPhases == {"Selected", "PartialCopy", "CopiedOriginal",
                  "CopiedCorrupt", "VerifiedCopy", "Published"}
Transfers == {"SameVolume", "CrossVolume"}
SourceFiles == {"Original", "Replacement"}
PendingReport == [status |-> "Pending", source |-> "Unchecked"]
PublishedPaths == {path \in Paths : destination[path] = "VerifiedOriginal"}
FreePaths == {path \in Paths : destination[path] = "Empty"}

Init ==
    /\ transfer \in Transfers
    /\ source = "Original"
    /\ destination = [path \in Paths |-> "Empty"]
    /\ occupied = {}
    /\ sourceBeforeReplacement = "None"
    /\ attempt = IdleAttempt
    /\ recognizedPath = NoPath
    /\ report = PendingReport

OccupyDestination ==
    \E path \in FreePaths :
        /\ destination' = [destination EXCEPT ![path] = "Existing"]
        /\ occupied' = occupied \cup {path}
        /\ UNCHANGED <<source, sourceBeforeReplacement, attempt, recognizedPath, report, transfer>>

ReplaceSource ==
    /\ sourceBeforeReplacement = "None"
    /\ sourceBeforeReplacement' = source
    /\ source' = "Replacement"
    /\ UNCHANGED <<destination, occupied, attempt, recognizedPath, report, transfer>>

SelectDestination ==
    /\ source = "Original"
    /\ attempt = IdleAttempt
    /\ recognizedPath = NoPath
    /\ report = PendingReport
    /\ PublishedPaths = {} \/ Mutation = "ForgetPublicationOnRetry"
    /\ \E path \in FreePaths :
        /\ \A earlier \in FreePaths : path <= earlier
        /\ attempt' = [path |-> path, phase |-> "Selected"]
    /\ UNCHANGED <<source, destination, occupied, sourceBeforeReplacement,
                   recognizedPath, report, transfer>>

RenameOriginal ==
    /\ transfer = "SameVolume"
    /\ attempt.phase = "Selected"
    /\ source = "Original"
    /\ attempt.path \in FreePaths \/ Mutation = "OverwriteOnRename"
    /\ source' = "Empty"
    /\ destination' = [destination EXCEPT ![attempt.path] = "VerifiedOriginal"]
    /\ attempt' = [attempt EXCEPT !.phase = "Published"]
    /\ UNCHANGED <<occupied, sourceBeforeReplacement, recognizedPath, report, transfer>>

StartCopy ==
    /\ transfer = "CrossVolume"
    /\ attempt.phase = "Selected"
    /\ source = "Original"
    /\ attempt' = [attempt EXCEPT !.phase = "PartialCopy"]
    /\ UNCHANGED <<source, destination, occupied, sourceBeforeReplacement,
                   recognizedPath, report, transfer>>

FinishCopy ==
    /\ attempt.phase = "PartialCopy"
    /\ \E phase \in {"CopiedOriginal", "CopiedCorrupt"} :
        attempt' = [attempt EXCEPT !.phase = phase]
    /\ UNCHANGED <<source, destination, occupied, sourceBeforeReplacement,
                   recognizedPath, report, transfer>>

VerifyCopy ==
    /\ attempt.phase = "CopiedOriginal"
    /\ attempt' = [attempt EXCEPT !.phase = "VerifiedCopy"]
    /\ UNCHANGED <<source, destination, occupied, sourceBeforeReplacement,
                   recognizedPath, report, transfer>>

DiscardAttempt ==
    /\ attempt.phase \in AttemptPhases \ {"Published"}
    /\ \/ attempt.path \notin FreePaths
       \/ source = "Replacement"
    /\ attempt' = IdleAttempt
    /\ UNCHANGED <<source, destination, occupied, sourceBeforeReplacement,
                   recognizedPath, report, transfer>>

PublishCopy ==
    /\ \/ attempt.phase = "VerifiedCopy"
       \/ /\ Mutation = "SkipVerification"
          /\ attempt.phase \in {"CopiedOriginal", "CopiedCorrupt"}
    /\ attempt.path \in FreePaths \/ Mutation = "OverwriteDestination"
    /\ destination' = [destination EXCEPT ![attempt.path] =
                          IF attempt.phase = "VerifiedCopy"
                          THEN "VerifiedOriginal" ELSE "Unverified"]
    /\ attempt' = [attempt EXCEPT !.phase = "Published"]
    /\ UNCHANGED <<source, occupied, sourceBeforeReplacement, recognizedPath, report, transfer>>

RecognizePublication ==
    /\ attempt = IdleAttempt \/ attempt.phase = "Published"
    /\ recognizedPath = NoPath
    /\ report = PendingReport
    /\ recognizedPath' \in PublishedPaths
    /\ attempt' = IdleAttempt
    /\ UNCHANGED <<source, destination, occupied, sourceBeforeReplacement, report, transfer>>

DeleteSource ==
    /\ transfer = "CrossVolume"
    /\ recognizedPath \in PublishedPaths
    /\ report = PendingReport
    /\ \/ source = "Original"
       \/ /\ Mutation = "DeleteReplacement"
          /\ source = "Replacement"
    /\ source' = "Empty"
    /\ UNCHANGED <<destination, occupied, sourceBeforeReplacement, attempt,
                   recognizedPath, report, transfer>>

DeleteBeforePublish ==
    /\ Mutation = "DeleteBeforePublish"
    /\ source = "Original"
    /\ attempt.phase = "VerifiedCopy"
    /\ source' = "Empty"
    /\ UNCHANGED <<destination, occupied, sourceBeforeReplacement, attempt,
                   recognizedPath, report, transfer>>

DeleteFails ==
    /\ recognizedPath \in PublishedPaths
    /\ report = PendingReport
    /\ source = "Original"
    /\ report' = [status |-> CASE Mutation = "ReportMovedOnDeleteFailure" -> "Moved"
                                  [] Mutation = "ReportSourceRetainedAfterPublish" -> "SourceRetained"
                                  [] OTHER -> "BothPresent",
                  source |-> source]
    /\ UNCHANGED <<source, destination, occupied, sourceBeforeReplacement, attempt, recognizedPath, transfer>>

ReportMoved ==
    /\ recognizedPath \in PublishedPaths
    /\ report = PendingReport
    /\ source = "Empty"
    /\ report' = [status |-> IF Mutation = "ReportBothPresentAfterDelete"
                               THEN "BothPresent" ELSE "Moved",
                  source |-> source]
    /\ UNCHANGED <<source, destination, occupied, sourceBeforeReplacement, attempt, recognizedPath, transfer>>

ReportSourceRetained ==
    /\ source = "Original"
    /\ report = PendingReport
    /\ PublishedPaths = {}
    /\ \/ attempt.phase \in AttemptPhases \ {"Published"}
       \/ /\ attempt = IdleAttempt
          /\ FreePaths = {}
    /\ report' = [status |-> "SourceRetained", source |-> source]
    /\ attempt' = IdleAttempt
    /\ UNCHANGED <<source, destination, occupied, sourceBeforeReplacement, recognizedPath, transfer>>

ReportReplacement ==
    /\ source = "Replacement"
    /\ attempt = IdleAttempt
    /\ report = PendingReport
    /\ PublishedPaths = {} \/ recognizedPath \in PublishedPaths
    /\ report' = [status |-> IF PublishedPaths = {} THEN "SourceRetained" ELSE "BothPresent",
                  source |-> source]
    /\ UNCHANGED <<source, destination, occupied, sourceBeforeReplacement, attempt, recognizedPath, transfer>>

Retry ==
    /\ report.status \in {"BothPresent", "SourceRetained"}
    /\ recognizedPath' = NoPath
    /\ report' = PendingReport
    /\ UNCHANGED <<source, destination, occupied, sourceBeforeReplacement, attempt, transfer>>

Crash ==
    /\ \/ attempt # IdleAttempt
       \/ recognizedPath # NoPath
       \/ report # PendingReport
    /\ attempt' = IdleAttempt
    /\ recognizedPath' = NoPath
    /\ report' = PendingReport
    /\ UNCHANGED <<source, destination, occupied, sourceBeforeReplacement, transfer>>

Quiescent ==
    /\ report.status = "Moved"
    /\ UNCHANGED <<source, destination, occupied, sourceBeforeReplacement,
                   attempt, recognizedPath, report, transfer>>

Next ==
    \/ OccupyDestination
    \/ ReplaceSource
    \/ SelectDestination
    \/ RenameOriginal
    \/ StartCopy
    \/ FinishCopy
    \/ VerifyCopy
    \/ DiscardAttempt
    \/ PublishCopy
    \/ RecognizePublication
    \/ DeleteSource
    \/ DeleteBeforePublish
    \/ DeleteFails
    \/ ReportMoved
    \/ ReportSourceRetained
    \/ ReportReplacement
    \/ Retry
    \/ Crash
    \/ Quiescent

TypeOK ==
    /\ transfer \in Transfers
    /\ source \in SourceFiles \cup {"Empty"}
    /\ destination \in [Paths -> {"Empty", "Existing", "VerifiedOriginal", "Unverified"}]
    /\ occupied \subseteq Paths
    /\ sourceBeforeReplacement \in {"None", "Original", "Empty"}
    /\ attempt \in {IdleAttempt} \cup [path : Paths, phase : AttemptPhases]
    /\ recognizedPath \in Paths \cup {NoPath}
    /\ report \in {PendingReport} \cup [status : {"BothPresent", "Moved", "SourceRetained"},
                                          source : SourceFiles \cup {"Empty"}]

ExistingDestinationsUnchanged ==
    \A path \in occupied : destination[path] = "Existing"

OnlyVerifiedCopiesPublished ==
    \A path \in Paths : destination[path] # "Unverified"

OriginalPreserved ==
    source = "Original" \/ sourceBeforeReplacement = "Original" \/ PublishedPaths # {}

ReplacementPreserved ==
    sourceBeforeReplacement # "None" => source = "Replacement"

AtMostOnePublication ==
    Cardinality(PublishedPaths) <= 1

BothPresentHasBothFiles ==
    report.status = "BothPresent" => (recognizedPath \in PublishedPaths /\ report.source \in SourceFiles)

SourceRetainedHasOnlySource ==
    report.status = "SourceRetained" => (PublishedPaths = {} /\ report.source \in SourceFiles)

MovedHasDestinationAndNoSource ==
    report.status = "Moved" => (recognizedPath \in PublishedPaths /\ report.source = "Empty")

=============================================================================
