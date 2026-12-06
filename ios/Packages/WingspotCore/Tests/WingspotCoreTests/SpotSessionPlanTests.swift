import Testing
@testable import WingspotCore

@Suite struct SpotSessionPlanTests {
    @Test func startsWithALocationAndTheSwitchOn() {
        #expect(SpotSessionPlan.decide(sessionAirportID: nil, airportID: 1, spotID: 5, startSession: true) == .start)
    }

    @Test func doesNotStartWithTheSwitchOffOrNoLocationOrNoAirport() {
        #expect(SpotSessionPlan.decide(sessionAirportID: nil, airportID: 1, spotID: 5, startSession: false) == .none)
        #expect(SpotSessionPlan.decide(sessionAirportID: nil, airportID: 1, spotID: nil, startSession: true) == .none)
        #expect(SpotSessionPlan.decide(sessionAirportID: nil, airportID: nil, spotID: 5, startSession: true) == .none)
    }

    @Test func joinsAtTheSameAirportOrWhenNoneWasChosen() {
        #expect(SpotSessionPlan.decide(sessionAirportID: 1, airportID: 1, spotID: nil, startSession: true) == .join)
        #expect(SpotSessionPlan.decide(sessionAirportID: 1, airportID: nil, spotID: nil, startSession: true) == .join)
    }

    @Test func endsAtAnotherAirport() {
        #expect(SpotSessionPlan.decide(sessionAirportID: 1, airportID: 2, spotID: nil, startSession: true) == .endOnly)
        let next = SpotSessionPlan.decide(sessionAirportID: 1, airportID: 2, spotID: 7, startSession: true)
        #expect(next == .endAndStart)
        #expect(next.endsCurrent && next.startsNew)
    }
}
