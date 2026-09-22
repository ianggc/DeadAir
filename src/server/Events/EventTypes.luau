--!strict

-- Cancellation contract:
-- Start/Run may yield, but must cooperate via context.Wait() or IsCancelled().
-- Wait returns false after cancellation; return immediately and stop applying effects.
-- Contexts expire on completion, timeout, stop, recovery, or a newer event. Expired
-- contexts reject Eliminate and return no contestants from GetAliveIds.
-- The manager cancels the main event worker and then calls Cleanup, even after errors.
-- Each event must track/cancel its own spawned tasks and disconnect its connections in
-- Cleanup; the manager cannot discover those resources. Cleanup must be idempotent,
-- must not yield, and must tolerate partially completed Start/Run. Create and Eliminate
-- must not yield either. A non-yielding infinite loop cannot be preempted by a timeout.
-- TimeoutSeconds bounds Start + preparation + Run. MatchSnapshot.Deadline is an
-- absolute workspace:GetServerTimeNow() timestamp; only the server ends the event.

export type EventContext = {
	MatchId: number,
	Round: number,
	GetAliveIds: () -> { string },
	Eliminate: (id: string, reason: string) -> boolean,
	IsCancelled: () -> boolean,
	Wait: (seconds: number) -> boolean,
	Log: (message: string) -> (),
}

export type Event = {
	Start: (self: any, context: EventContext) -> (),
	Run: (self: any, context: EventContext) -> (),
	-- Notification after authoritative elimination; must not yield.
	Eliminate: (self: any, context: EventContext, participantId: string, reason: string) -> (),
	-- Release event-owned tasks/connections/resources; must not yield; safe to repeat.
	Cleanup: (self: any, context: EventContext) -> (),
}

export type Definition = {
	Id: string,
	MinParticipants: number,
	StudioOnly: boolean?,
	TimeoutSeconds: number?, -- Required for non-StudioOnly definitions; validated by EventRegistry.
	Create: () -> Event,
}

return table.freeze({})
