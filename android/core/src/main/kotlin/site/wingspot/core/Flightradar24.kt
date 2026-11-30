package site.wingspot.core

/**
 * Where to look a flight or an aircraft up on Flightradar24. The link only opens the page; the app sends nothing else.
 * Shared with the iPhone app and checked against `contracts/test-vectors/flightradar24.json`.
 */
object Flightradar24 {
    /** The page of a flight number such as `LH400`, which lists the aircraft that flew it. */
    fun flight(flightNumber: String): String? {
        val code = flightNumber.filter { it.isLetterOrDigit() }.lowercase()
        return if (code.isEmpty()) null else "https://www.flightradar24.com/data/flights/$code"
    }

    /** The page of a registration such as `D-AIMA`, which shows where the aircraft is. Null if it isn't a valid registration. */
    fun aircraft(registration: String): String? =
        Registration.parse(registration)?.let { "https://www.flightradar24.com/data/aircraft/${it.value.lowercase()}" }
}
