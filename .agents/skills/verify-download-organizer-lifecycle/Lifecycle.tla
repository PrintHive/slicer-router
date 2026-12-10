------------------------------- MODULE Lifecycle -------------------------------
EXTENDS Integers, FiniteSets, Sequences

CONSTANTS MaxStarts, Mutation

Files == {"existing", "download1", "download2"}
Owners == {"desktop1", "desktop2"}
Destinations == {"libraryA", "libraryB"}
NoDestination == ""
NotArrived == -1
Epochs == 1..MaxStarts
NeverAsked == [phase |-> "never-asked", destination |-> NoDestination]
Off == [phase |-> "off", destination |-> NoDestination]
Enabled(destination) == [phase |-> "enabled", destination |-> destination]
Settings == {NeverAsked, Off} \cup {Enabled(destination) : destination \in Destinations}
Picker == [phase : {"closed", "choosing", "review"}, destination : Destinations \cup {NoDestination}]
ClosedPicker == [phase |-> "closed", destination |-> NoDestination]
Event == [file : Files, epoch : Epochs, destination : Destinations]
MoveEffect == [file : Files, eventEpoch : Epochs, activeEpoch : 0..MaxStarts,
               destination : Destinations, activeDestination : Destinations \cup {NoDestination},
               active : BOOLEAN]

VARIABLES settings, confirmed, picker, setupOffered, running, owners, epoch, baseline, arrival,
          notifications, pending, moves

vars == <<settings, confirmed, picker, setupOffered, running, owners, epoch, baseline, arrival,
          notifications, pending, moves>>

Init ==
    /\ settings = NeverAsked
    /\ confirmed = settings
    /\ picker = ClosedPicker
    /\ setupOffered = FALSE
    /\ running = FALSE
    /\ owners = {}
    /\ epoch = 0
    /\ baseline = {}
    /\ arrival = [file \in Files |-> IF file = "existing" THEN 0 ELSE NotArrived]
    /\ notifications = {}
    /\ pending = <<>>
    /\ moves = {}

InDownloads(file) ==
    /\ arrival[file] # NotArrived
    /\ \A move \in moves : move.file # file

Active == running /\ settings.phase = "enabled" /\ owners # {}

Current(event) ==
    /\ Active
    /\ event.epoch = epoch
    /\ event.destination = settings.destination

StartApp ==
    /\ ~running
    /\ running' = TRUE
    /\ settings' =
          CASE Mutation = "AutoEnable" -> Enabled("libraryA")
            [] Mutation = "RestartEnables" /\ settings = Off -> Enabled("libraryA")
            [] OTHER -> settings
    /\ setupOffered' = (settings' = NeverAsked \/ (Mutation = "RepromptAfterSkip" /\ settings' = Off))
    /\ UNCHANGED <<confirmed, picker, owners, epoch, baseline, arrival, notifications, pending, moves>>

ExitApp ==
    /\ running
    /\ running' = FALSE
    /\ setupOffered' = FALSE
    /\ owners' = {}
    /\ picker' = ClosedPicker
    /\ UNCHANGED <<settings, confirmed, epoch, baseline, arrival, notifications, pending, moves>>

OpenPicker ==
    /\ running
    /\ picker.phase = "closed"
    /\ picker' = [phase |-> "choosing", destination |-> NoDestination]
    /\ UNCHANGED <<settings, confirmed, setupOffered, running, owners, epoch, baseline, arrival, notifications, pending, moves>>

SelectDestination(destination) ==
    /\ picker.phase = "choosing"
    /\ picker' = [phase |-> "review", destination |-> destination]
    /\ UNCHANGED <<settings, confirmed, setupOffered, running, owners, epoch, baseline, arrival, notifications, pending, moves>>

CancelPicker ==
    /\ picker.phase # "closed"
    /\ picker' = ClosedPicker
    /\ settings' =
          IF Mutation = "CancelEnables"
          THEN Enabled("libraryA")
          ELSE settings
    /\ UNCHANGED <<confirmed, setupOffered, running, owners, epoch, baseline, arrival, notifications, pending, moves>>

SkipSetup ==
    /\ setupOffered
    /\ picker' = ClosedPicker
    /\ setupOffered' = FALSE
    /\ settings' =
          CASE Mutation = "SkipEnables" -> Enabled("libraryA")
            [] Mutation = "ForgetSkip" -> settings
            [] OTHER -> Off
    /\ confirmed' = Off
    /\ UNCHANGED <<running, owners, epoch, baseline, arrival, notifications, pending, moves>>

ConfirmDestination ==
    /\ picker.phase = "review"
    /\ picker' = ClosedPicker
    /\ setupOffered' = FALSE
    /\ settings' = Enabled(picker.destination)
    /\ confirmed' = Enabled(picker.destination)
    /\ owners' = IF settings' = settings THEN owners ELSE {}
    /\ UNCHANGED <<running, epoch, baseline, arrival, notifications, pending, moves>>

Disable ==
    /\ running
    /\ settings.phase = "enabled"
    /\ settings' = Off
    /\ confirmed' = Off
    /\ owners' = {}
    /\ picker' = ClosedPicker
    /\ setupOffered' = FALSE
    /\ UNCHANGED <<running, epoch, baseline, arrival, notifications, pending, moves>>

StartWatcher(owner) ==
    /\ running
    /\ settings.phase = "enabled" \/ Mutation = "StartWhileOff"
    /\ epoch < MaxStarts
    /\ owner \notin owners
    /\ owners = {} \/ Mutation = "DoubleWatcher"
    /\ owners' = owners \cup {owner}
    /\ epoch' = IF owners = {} THEN epoch + 1 ELSE epoch
    /\ baseline' = IF Mutation = "Unbaselined" THEN {} ELSE {file \in Files : InDownloads(file)}
    /\ UNCHANGED <<settings, confirmed, picker, setupOffered, running, arrival, notifications, pending, moves>>

Arrive(file) ==
    /\ arrival[file] = NotArrived
    /\ arrival' = [arrival EXCEPT ![file] = IF Active THEN epoch ELSE 0]
    /\ UNCHANGED <<settings, confirmed, picker, setupOffered, running, owners, epoch, baseline, notifications, pending, moves>>

Observe(file) ==
    /\ Active
    /\ InDownloads(file)
    /\ file \notin baseline
    /\ LET event == [file |-> file, epoch |-> epoch, destination |-> settings.destination]
       IN notifications' = notifications \cup {event}
    /\ UNCHANGED <<settings, confirmed, picker, setupOffered, running, owners, epoch, baseline, arrival, pending, moves>>

PendingFiles == {pending[index].file : index \in 1..Len(pending)}

Deliver ==
    \E event \in notifications :
        /\ Current(event)
        /\ InDownloads(event.file)
        /\ Len(pending) < Cardinality(Files)
        /\ event.file \notin PendingFiles \/ Mutation = "Duplicate"
        /\ pending' = Append(pending, event)
        /\ UNCHANGED <<settings, confirmed, picker, setupOffered, running, owners, epoch,
                       baseline, arrival, notifications, moves>>

RemovePending(index) == SubSeq(pending, 1, index - 1) \o SubSeq(pending, index + 1, Len(pending))

Discard ==
    \E index \in 1..Len(pending) :
        /\ ~Current(pending[index])
        /\ pending' = RemovePending(index)
        /\ UNCHANGED <<settings, confirmed, picker, setupOffered, running, owners, epoch,
                       baseline, arrival, notifications, moves>>

Finish ==
    \E index \in 1..Len(pending) :
        LET event == pending[index]
        IN /\ InDownloads(event.file)
           /\ \/ Current(event)
              \/ Mutation = "DisabledFinish" /\ settings.phase # "enabled"
              \/ Mutation = "OldSessionFinish" /\ Active /\ event.epoch # epoch
                        /\ event.destination = settings.destination
              \/ Mutation = "OldDestinationFinish" /\ Active /\ event.destination # settings.destination
           /\ moves' = moves \cup {[file |-> event.file, eventEpoch |-> event.epoch, activeEpoch |-> epoch,
                                    destination |-> event.destination, activeDestination |-> settings.destination,
                                    active |-> Active]}
           /\ pending' = RemovePending(index)
           /\ UNCHANGED <<settings, confirmed, picker, setupOffered, running, owners, epoch,
                          baseline, arrival, notifications>>

Next ==
    \/ StartApp
    \/ ExitApp
    \/ OpenPicker
    \/ \E destination \in Destinations : SelectDestination(destination)
    \/ CancelPicker
    \/ SkipSetup
    \/ ConfirmDestination
    \/ Disable
    \/ \E owner \in Owners : StartWatcher(owner)
    \/ \E file \in Files : Arrive(file) \/ Observe(file)
    \/ Deliver
    \/ Discard
    \/ Finish

Spec == Init /\ [][Next]_vars

TypeOK ==
    /\ settings \in Settings
    /\ confirmed \in Settings
    /\ picker \in Picker
    /\ setupOffered \in BOOLEAN
    /\ running \in BOOLEAN
    /\ owners \subseteq Owners
    /\ epoch \in 0..MaxStarts
    /\ baseline \subseteq Files
    /\ arrival \in [Files -> {NotArrived, 0} \cup Epochs]
    /\ notifications \subseteq Event
    /\ Len(pending) <= Cardinality(Files)
    /\ \A index \in 1..Len(pending) : pending[index] \in Event
    /\ moves \subseteq MoveEffect

PersistedOptIn == settings = confirmed

NoSetupAfterDecision == setupOffered => confirmed = NeverAsked

SingleWatcherOwner == Cardinality(owners) <= 1

WatchersAuthorized ==
    owners # {} => running /\ confirmed.phase = "enabled"

NewDownloadsOnly ==
    \A index \in 1..Len(pending) :
        LET event == pending[index]
        IN arrival[event.file] = event.epoch

SinglePendingMove == Cardinality(PendingFiles) = Len(pending)

MovesRequireCurrentAuthorization ==
    \A move \in moves :
        /\ move.active
        /\ move.eventEpoch = move.activeEpoch
        /\ move.destination = move.activeDestination

=============================================================================
