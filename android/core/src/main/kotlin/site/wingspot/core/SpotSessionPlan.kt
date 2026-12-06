package site.wingspot.core

/** What saving a sighting or an airport visit does to the running spotting session (#493). Same rule on the iPhone. */
enum class SpotSessionPlan {
    /** The sighting joins the running session. */
    JOIN,
    /** No session before, none after. */
    NONE,
    /** The running session ends, because this is at another airport; nothing new starts. */
    END_ONLY,
    /** A session starts with this sighting. */
    START,
    /** The running session ends (other airport) and a new one starts. */
    END_AND_START;

    val endsCurrent: Boolean get() = this == END_ONLY || this == END_AND_START
    val startsNew: Boolean get() = this == START || this == END_AND_START

    companion object {
        /**
         * [sessionAirportId]: the airport of the running session, null when none runs. [airportId]: the airport of the sighting, null when none
         * was chosen (it then belongs to the session). [spotId]: the chosen spotting location. [startSession]: the switch "Start a spotting session here".
         */
        fun decide(sessionAirportId: Long?, airportId: Long?, spotId: Long?, startSession: Boolean): SpotSessionPlan {
            val wantsStart = airportId != null && spotId != null && startSession
            if (sessionAirportId != null) {
                if (airportId == null || airportId == sessionAirportId) return JOIN
                return if (wantsStart) END_AND_START else END_ONLY
            }
            return if (wantsStart) START else NONE
        }
    }
}
