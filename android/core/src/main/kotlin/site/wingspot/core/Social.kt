package site.wingspot.core

import java.net.URLEncoder
import java.util.UUID
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

/** One check-in as the feed and the check-in page get it from the server. */
@Serializable
data class FeedItem(
    val id: String,
    @SerialName("user_id") val userId: String,
    val username: String,
    @SerialName("display_name") val displayName: String? = null,
    val kind: String,
    /** The time exactly as the server sent it. Paging sends it back unchanged, because rounding it would skip or repeat rows. */
    @SerialName("occurred_at") val occurredAt: String,
    /** The time the list is sorted by, to ask for the next page. Missing from older servers: the event time is used then. */
    @SerialName("cursor_time") val cursorTime: String? = null,
    val registration: String? = null,
    @SerialName("type_icao") val typeIcao: String? = null,
    @SerialName("type_name") val typeName: String? = null,
    @SerialName("airport_id") val airportId: Long? = null,
    @SerialName("airport_code") val airportCode: String? = null,
    @SerialName("origin_id") val originId: Long? = null,
    @SerialName("destination_id") val destinationId: Long? = null,
    @SerialName("origin_code") val originCode: String? = null,
    @SerialName("destination_code") val destinationCode: String? = null,
    @SerialName("flight_number") val flightNumber: String? = null,
    @SerialName("distance_km") val distanceKm: Int? = null,
    /** Cabin and seat are only sent for your own check-ins. */
    val cabin: String? = null,
    val seat: String? = null,
    val salutes: Int = 0,
    val comments: Int = 0,
    val saluted: Boolean = false,
    /** False when only the day is known (a date-only entry): then no time of day is shown. */
    @SerialName("time_known") val timeKnown: Boolean = true,
) {
    /** The name to show: the display name if there is one. */
    val who: String get() = displayName?.takeIf { it.isNotBlank() } ?: username

    /** What to show as the title. */
    val title: String
        get() = when (kind) {
            "flown" -> "${originCode ?: "?"} → ${destinationCode ?: "?"}"
            "airport" -> airportCode ?: "?"
            else -> registration ?: typeIcao ?: "?"
        }
}

/** Where the next page starts: the time and id of the last check-in so far. */
data class FeedCursor(val time: String, val id: String)

/** What the Feed tab is sorted by. [wire] is what the server expects. */
enum class FeedSort(val wire: String) {
    /** The day of the event: the flight, the sighting or the visit. */
    OCCURRED("occurred"),
    /** When it was checked in, so a flight added later shows at the top. */
    CREATED("created"),
}

@Serializable
data class Person(
    val id: String,
    val username: String,
    @SerialName("display_name") val displayName: String? = null,
    @SerialName("is_private") val isPrivate: Boolean = false,
) {
    val who: String get() = displayName?.takeIf { it.isNotBlank() } ?: username
}

@Serializable
data class CommentAuthor(val username: String, @SerialName("display_name") val displayName: String? = null)

@Serializable
data class CheckInComment(
    val id: String,
    @SerialName("user_id") val userId: String,
    val body: String,
    @SerialName("created_at") val createdAt: String,
    val profiles: CommentAuthor? = null,
) {
    val who: String get() = profiles?.displayName?.takeIf { it.isNotBlank() } ?: profiles?.username ?: "?"
}

/** A photo on someone's check-in, with a link that works for a while. */
data class FeedPhoto(val id: String, val checkInId: String, val url: String, val width: Int?, val height: Int?)

@Serializable
private data class PhotoRow(
    val id: String,
    @SerialName("checkin_id") val checkInId: String,
    @SerialName("storage_path") val storagePath: String,
    val width: Int? = null,
    val height: Int? = null,
)

/** A few numbers about one airport or aircraft type over the last 30 days. [other] is the aircraft (airport) or airports (type). */
data class Activity(val checkIns: Int, val other: Int, val topSpotters: List<Spotter>)

@Serializable
data class Spotter(
    @SerialName("user_id") val userId: String,
    val username: String,
    @SerialName("display_name") val displayName: String? = null,
    @SerialName("checkins") val checkIns: Int,
) {
    val who: String get() = displayName?.takeIf { it.isNotBlank() } ?: username
}

@Serializable
data class ActiveAirport(
    @SerialName("airport_id") val airportId: Long,
    @SerialName("airport_code") val code: String,
    @SerialName("airport_name") val name: String,
    val city: String? = null,
    @SerialName("checkins") val checkIns: Int,
    val people: Int = 0,
)

/** Who may see your check-ins. The names are what the server stores. */
enum class SharingChoice(val wire: String) { ONLY_ME("private"), FRIENDS("friends"), FOLLOWERS("followers"), EVERYONE("public") }

enum class ReportKind(val wire: String) { USER("user"), CHECKIN("checkin"), COMMENT("comment"), PHOTO("photo") }

/** The social features of the server, as the signed-in person: feed, salutes, comments, follows, blocks and reports. */
class SocialApi(private val rest: Rest, private val storageUrl: String) {
    private val json get() = rest.json

    /**
     * Called after a follow, a salute on a check-in or a new comment went through, the moments the iPhone app picks to
     * offer notifications (`socialActionHappened`). Not for taking a salute back, unfollowing or saluting a comment.
     * Runs on the caller's thread.
     */
    var onSocialAction: (() -> Unit)? = null

    private fun enc(text: String) = URLEncoder.encode(text, "UTF-8")

    private fun feedParams(cursor: FeedCursor?, pageSize: Int, target: String? = null): String = buildJsonObject {
        target?.let { put("target", it) }
        put("before_time", cursor?.time?.let(::JsonPrimitive) ?: kotlinx.serialization.json.JsonNull)
        put("before_id", cursor?.id?.let(::JsonPrimitive) ?: kotlinx.serialization.json.JsonNull)
        put("page_size", pageSize)
    }.toString()

    private fun items(text: String): List<FeedItem> = json.decodeFromString(ListSerializer(FeedItem.serializer()), text)

    suspend fun feed(after: FeedCursor?, pageSize: Int = 30, sort: FeedSort = FeedSort.OCCURRED): List<FeedItem> =
        items(rest.call("POST", "/rest/v1/rpc/get_feed", feedParams(after, pageSize).withKey("sort_by", sort.wire)))

    suspend fun personCheckIns(person: String, after: FeedCursor?, pageSize: Int = 30): List<FeedItem> =
        items(rest.call("POST", "/rest/v1/rpc/get_person_checkins", feedParams(after, pageSize, person)))

    /** One check-in by id, or null when it doesn't exist or can't be seen. */
    suspend fun checkIn(id: String): FeedItem? =
        items(rest.call("POST", "/rest/v1/rpc/get_checkin", """{"target":"$id"}""")).firstOrNull()

    // Salutes and comments ---------------------------------------------------------------------------------------------

    suspend fun setSalute(on: Boolean, checkIn: String, me: String) {
        if (on) {
            try {
                rest.call("POST", "/rest/v1/salutes", """{"user_id":"$me","checkin_id":"$checkIn"}""", prefer = "return=minimal")
            } catch (e: ApiException.Failed) {
                if (e.code != "23505") throw e // already saluted
            }
            onSocialAction?.invoke()
        } else {
            rest.call("DELETE", "/rest/v1/salutes?user_id=eq.$me&checkin_id=eq.$checkIn")
        }
    }

    suspend fun comments(checkIn: String): List<CheckInComment> = json.decodeFromString(
        ListSerializer(CheckInComment.serializer()),
        rest.call("GET", "/rest/v1/comments?select=id,user_id,body,created_at,profiles(username,display_name)&checkin_id=eq.$checkIn&order=created_at.asc"),
    )

    /** Throws [ApiException.Failed] with code `23514` when the word filter or the length limit refuses the text. */
    suspend fun addComment(body: String, checkIn: String, me: String): CheckInComment {
        val payload = buildJsonObject { put("checkin_id", checkIn); put("user_id", me); put("body", body) }.toString()
        val text = rest.call(
            "POST", "/rest/v1/comments?select=id,user_id,body,created_at,profiles(username,display_name)", payload,
            prefer = "return=representation",
        )
        return json.decodeFromString(ListSerializer(CheckInComment.serializer()), text).first().also { onSocialAction?.invoke() }
    }

    /** A person named in a comment with @username. */
    @Serializable
    data class CommentMention(val id: String, val username: String)

    /** What a comment has besides its text: salutes, and the people it mentions (`get_comment_extras`). */
    @Serializable
    data class CommentExtra(
        @SerialName("comment_id") val commentId: String,
        val salutes: Int = 0,
        val saluted: Boolean = false,
        val mentions: List<CommentMention> = emptyList(),
    )

    /** The salutes and mentions of the comments under a check-in, by comment id. */
    suspend fun commentExtras(checkIn: String): Map<String, CommentExtra> {
        val body = buildJsonObject { put("p_checkin", checkIn) }.toString()
        return json.decodeFromString(ListSerializer(CommentExtra.serializer()), rest.call("POST", "/rest/v1/rpc/get_comment_extras", body))
            .associateBy { it.commentId }
    }

    suspend fun setCommentSalute(comment: String, on: Boolean) {
        val body = buildJsonObject { put("p_comment", comment); put("p_on", on) }.toString()
        rest.call("POST", "/rest/v1/rpc/set_comment_salute", body)
    }

    suspend fun deleteComment(id: String) {
        rest.call("DELETE", "/rest/v1/comments?id=eq.$id")
    }

    suspend fun report(kind: ReportKind, target: String, reason: String): String {
        val payload = buildJsonObject { put("report_kind", kind.wire); put("report_target", target.lowercase()); put("report_reason", reason) }.toString()
        return json.parseToJsonElement(rest.call("POST", "/rest/v1/rpc/report", payload)).jsonPrimitive.content
    }

    suspend fun deleteCheckIn(id: String) {
        rest.call("POST", "/rest/v1/rpc/delete_checkin", """{"target":"$id"}""")
        cleanupPhotoFiles()
    }

    /**
     * Deletes one photo of your own check-in for good, file included. The check-in, its other photos, salutes and comments
     * stay. Does nothing if the photo is already gone.
     */
    suspend fun deletePhoto(checkInId: String, photoId: String) {
        rest.call("DELETE", "/functions/v1/checkins/${checkInId.lowercase()}/photos/${photoId.lowercase()}")
    }

    /** Asks the server to remove the files of deleted check-ins. If it fails they stay queued for the next time. */
    private suspend fun cleanupPhotoFiles() {
        try { rest.call("POST", "/functions/v1/checkins/cleanup-photos") } catch (e: ApiException) { }
    }

    // Photos --------------------------------------------------------------------------------------------------------

    /** The photos of these check-ins that the caller may see, in order, with signed links valid for an hour. */
    suspend fun photos(checkIns: List<String>): List<FeedPhoto> {
        if (checkIns.isEmpty()) return emptyList()
        val rows = json.decodeFromString(
            ListSerializer(PhotoRow.serializer()),
            rest.call("GET", "/rest/v1/checkin_photos?select=id,checkin_id,storage_path,width,height,position&checkin_id=in.(${checkIns.joinToString(",")})&order=position.asc"),
        )
        if (rows.isEmpty()) return emptyList()
        val payload = buildJsonObject { put("expiresIn", 3600); put("paths", JsonArray(rows.map { JsonPrimitive(it.storagePath) })) }.toString()
        val signed = json.parseToJsonElement(rest.call("POST", "/storage/v1/object/sign/photos", payload)).jsonArray
            .associate { it.jsonObject["path"]!!.jsonPrimitive.content to it.jsonObject["signedURL"]?.jsonPrimitive?.content }
        return rows.mapNotNull { row ->
            val link = signed[row.storagePath] ?: return@mapNotNull null
            FeedPhoto(row.id, row.checkInId, storageUrl.trimEnd('/') + link, row.width, row.height)
        }
    }

    // Friends on check-ins ------------------------------------------------------------------------------------------

    @Serializable
    private data class TagRow(
        @SerialName("checkin_id") val checkInId: String,
        @SerialName("user_id") val userId: String,
        val username: String,
        @SerialName("display_name") val displayName: String? = null,
    )

    /** A badge a check-in earned, as its card shows it. */
    @Serializable
    data class FeedBadge(
        @SerialName("checkin_id") val checkInId: String,
        @SerialName("badge_id") val badgeId: String,
        val name: Map<String, String> = emptyMap(),
        val category: String = "",
        val levels: List<Int> = emptyList(),
        val level: Int = 0,
    ) {
        val isSingle: Boolean get() = levels.size <= 1
        fun title(languages: List<String>) = LocalizedText(name).resolved(languages)
    }

    /** The badges these check-ins earned, for the ones the caller may see. Hidden badges are never in it. */
    suspend fun badges(checkIns: List<String>): Map<String, List<FeedBadge>> {
        val found = mutableMapOf<String, MutableList<FeedBadge>>()
        for (chunk in checkIns.chunked(200)) {
            val body = buildJsonObject { put("ids", JsonArray(chunk.map { JsonPrimitive(it) })) }.toString()
            val rows = json.decodeFromString(ListSerializer(FeedBadge.serializer()), rest.call("POST", "/rest/v1/rpc/get_checkin_badges", body))
            for (row in rows) found.getOrPut(row.checkInId) { mutableListOf() }.add(row)
        }
        return found
    }

    /** The friends tagged on these check-ins, for the ones the caller may see. The server answers for 200 at a time. */
    suspend fun tags(checkIns: List<String>): Map<String, List<Person>> {
        val found = mutableMapOf<String, MutableList<Person>>()
        for (chunk in checkIns.chunked(200)) {
            val body = buildJsonObject { put("ids", JsonArray(chunk.map { JsonPrimitive(it) })) }.toString()
            val rows = json.decodeFromString(ListSerializer(TagRow.serializer()), rest.call("POST", "/rest/v1/rpc/get_checkin_tags", body))
            for (row in rows) found.getOrPut(row.checkInId) { mutableListOf() }.add(Person(row.userId, row.username, row.displayName))
        }
        return found
    }

    /** The caller's mutual friends who allow being tagged. */
    /** The friends who added this check-in of the caller's to their own logbook. Empty for anyone but its author. */
    suspend fun checkInCopies(checkIn: String): List<Person> {
        val body = buildJsonObject { put("p_checkin", checkIn) }.toString()
        return json.decodeFromString(ListSerializer(CopyRow.serializer()), rest.call("POST", "/rest/v1/rpc/get_checkin_copies", body))
            .map { Person(it.userId, it.username, it.displayName) }
    }

    @Serializable
    private data class CopyRow(@SerialName("user_id") val userId: String, val username: String, @SerialName("display_name") val displayName: String? = null)

    /** One spotting location in the list of an airport. [status] is pending for your own place that waits for approval. */
    @Serializable
    data class SpotLocation(
        val id: Long, val name: String, val latitude: Double, val longitude: Double, val description: String? = null,
        val status: String, val mine: Boolean, val sessions: Int,
    ) {
        val isPending: Boolean get() = status == "pending"
    }

    /** One spotting location with its numbers. */
    @Serializable
    data class SpotDetail(
        val id: Long, @SerialName("airport_id") val airportId: Long, val airport: String, val iata: String? = null, val name: String,
        val latitude: Double, val longitude: Double, val description: String? = null,
        @SerialName("best_time") val bestTime: String? = null, val facing: String? = null, val tips: String? = null,
        @SerialName("legal_notes") val legalNotes: String? = null, val status: String, val mine: Boolean,
        val sessions: Int, val aircraft: Int, @SerialName("my_sessions") val mySessions: Int,
    ) {
        val isPending: Boolean get() = status == "pending"
    }

    /** One aircraft seen during a session. */
    @Serializable
    data class VisitSighting(
        val id: String, @SerialName("occurred_at") val occurredAt: String, val registration: String? = null,
        @SerialName("type_icao") val typeIcao: String? = null, @SerialName("time_known") val timeKnown: Boolean = true,
    )

    /** One aircraft spotted at a place: public sightings, and your own. */
    @Serializable
    data class SpotSighting(
        val id: String, @SerialName("occurred_at") val occurredAt: String, val registration: String? = null,
        @SerialName("type_icao") val typeIcao: String? = null, @SerialName("type_name") val typeName: String? = null,
        @SerialName("user_id") val userId: String, val username: String, @SerialName("display_name") val displayName: String? = null,
        @SerialName("time_known") val timeKnown: Boolean = true,
    ) {
        val title: String get() = registration ?: typeName ?: typeIcao ?: "?"
        val person: String get() = displayName ?: username
    }

    /** The aircraft spotted at a place, newest first. Page with the last row's time and id. */
    suspend fun spotSightings(place: Long, limit: Int = 20, beforeTime: String? = null, beforeId: String? = null): List<SpotSighting> {
        val body = buildJsonObject {
            put("p_place", place); put("p_limit", limit)
            if (beforeTime != null && beforeId != null) { put("p_before_time", beforeTime); put("p_before_id", beforeId) }
        }.toString()
        return json.decodeFromString(ListSerializer(SpotSighting.serializer()), rest.call("POST", "/rest/v1/rpc/get_spot_sightings", body))
    }

    /** What a check-in page shows about spotting locations. [sightings] is only set for a visit. */
    @Serializable
    data class CheckInSpot(
        @SerialName("visit_id") val visitId: String? = null, @SerialName("spot_id") val spotId: Long? = null,
        @SerialName("spot_name") val spotName: String? = null, val sightings: Int? = null,
    )

    /** The spotting locations of an airport: approved ones and your own waiting ones. */
    suspend fun spotLocations(airport: Long): List<SpotLocation> {
        val body = buildJsonObject { put("p_airport", airport) }.toString()
        return json.decodeFromString(ListSerializer(SpotLocation.serializer()), rest.call("POST", "/rest/v1/rpc/spotting_locations_at", body))
    }

    /** A suggested place that waits for a decision. */
    @Serializable
    data class PendingSpot(
        val id: Long, val name: String, val latitude: Double, val longitude: Double, val description: String? = null,
        @SerialName("best_time") val bestTime: String? = null, val facing: String? = null, val tips: String? = null,
        @SerialName("legal_notes") val legalNotes: String? = null,
        @SerialName("airport_name") val airportName: String, @SerialName("airport_code") val airportCode: String,
        @SerialName("author_username") val authorUsername: String? = null, @SerialName("author_name") val authorName: String? = null,
    )

    /** The answer to a decision: [status] `approved` or `rejected`; [code] says why it did not go through (`not_allowed`, `not_pending`, `invalid_request`). */
    @Serializable
    data class ReviewAnswer(val status: String, val code: String? = null)

    /** What you may do beyond the ordinary, e.g. `review_spots`. Empty for most people. */
    suspend fun myPermissions(): List<String> =
        json.decodeFromString(ListSerializer(kotlinx.serialization.serializer<String>()), rest.call("POST", "/rest/v1/rpc/my_permissions", "{}"))

    /** The role label a person shows on their profile, e.g. `founder`, or null. */
    suspend fun staffLabel(user: String): String? {
        val body = rest.call("POST", "/rest/v1/rpc/staff_label", buildJsonObject { put("p_user", user) }.toString()).trim()
        return if (body == "null") null else json.decodeFromString(kotlinx.serialization.serializer<String>(), body)
    }

    /** The places waiting for a decision. Empty unless you may review. */
    suspend fun pendingSpots(): List<PendingSpot> =
        json.decodeFromString(ListSerializer(PendingSpot.serializer()), rest.call("POST", "/rest/v1/rpc/pending_spots", "{}"))

    suspend fun reviewSpot(id: Long, approve: Boolean, note: String?): ReviewAnswer {
        val body = buildJsonObject { put("p_id", id); put("p_approve", approve); note?.let { put("p_note", it) } }.toString()
        return json.decodeFromString(ReviewAnswer.serializer(), rest.call("POST", "/rest/v1/rpc/review_spot", body))
    }

    /** One place with its numbers, or null when it doesn't exist or isn't visible to you. */
    suspend fun spotDetail(id: Long): SpotDetail? {
        val body = rest.call("POST", "/rest/v1/rpc/get_spotting_location", buildJsonObject { put("p_id", id) }.toString()).trim()
        return if (body == "null") null else json.decodeFromString(SpotDetail.serializer(), body)
    }

    /** The aircraft seen during a session, as far as you may see each one. */
    suspend fun visitSightings(visit: String): List<VisitSighting> {
        val body = buildJsonObject { put("p_visit", visit) }.toString()
        return json.decodeFromString(ListSerializer(VisitSighting.serializer()), rest.call("POST", "/rest/v1/rpc/get_visit_sightings", body))
    }

    /** The session a check-in belongs to, or null when it isn't part of one. */
    suspend fun checkInSpot(checkIn: String): CheckInSpot? {
        val body = rest.call("POST", "/rest/v1/rpc/get_checkin_spot", buildJsonObject { put("p_id", checkIn) }.toString()).trim()
        return if (body == "null") null else json.decodeFromString(CheckInSpot.serializer(), body)
    }

    /** A place the person suggests. */
    data class NewSpot(
        val name: String, val latitude: Double, val longitude: Double, val description: String? = null, val bestTime: String? = null,
        val facing: String? = null, val tips: String? = null, val legalNotes: String? = null,
    )

    /** The server's answer to a suggested place: [status] is `pending`, `duplicate` or `rejected`, and [code] says why it was rejected. */
    @Serializable
    data class NewSpotAnswer(val status: String, val id: Long? = null, val code: String? = null)

    /** Suggests a new place. It waits for approval and only its author sees it until then. */
    suspend fun addSpot(spot: NewSpot): NewSpotAnswer {
        val body = buildJsonObject {
            put("p_name", spot.name); put("p_latitude", spot.latitude); put("p_longitude", spot.longitude)
            spot.description?.let { put("p_description", it) }
            spot.bestTime?.let { put("p_best_time", it) }
            spot.facing?.let { put("p_facing", it) }
            spot.tips?.let { put("p_tips", it) }
            spot.legalNotes?.let { put("p_legal_notes", it) }
        }.toString()
        return json.decodeFromString(NewSpotAnswer.serializer(), rest.call("POST", "/rest/v1/rpc/add_spotting_location", body))
    }

    /** Someone with an invite code. */
    @Serializable
    data class InvitePerson(val id: String, val username: String, @SerialName("display_name") val displayName: String? = null) {
        val who: String get() = displayName?.takeIf { it.isNotBlank() } ?: username
    }

    /** Someone you may know. [reason] is `mutual` or `tagged`. */
    @Serializable
    data class Suggestion(
        @SerialName("user_id") val userId: String,
        val username: String,
        @SerialName("display_name") val displayName: String? = null,
        val reason: String = "mutual",
        val mutual: Int = 0,
    ) {
        val who: String get() = displayName?.takeIf { it.isNotBlank() } ?: username
    }

    suspend fun myInviteCode(): String = json.parseToJsonElement(rest.call("POST", "/rest/v1/rpc/get_my_invite_code", "{}")).jsonPrimitive.content

    suspend fun resetInviteCode(): String = json.parseToJsonElement(rest.call("POST", "/rest/v1/rpc/reset_my_invite_code", "{}")).jsonPrimitive.content

    /** Who owns the code. Null for an unknown code, a blocked person or yourself. */
    suspend fun inviteOwner(code: String): InvitePerson? {
        val body = buildJsonObject { put("p_code", code) }.toString()
        return json.decodeFromString(ListSerializer(InvitePerson.serializer()), rest.call("POST", "/rest/v1/rpc/invite_owner", body)).firstOrNull()
    }

    /** Follows the owner of the code and returns them. Null for an unknown code. */
    suspend fun followByCode(code: String): InvitePerson? {
        val body = buildJsonObject { put("p_code", code) }.toString()
        return json.decodeFromString(ListSerializer(InvitePerson.serializer()), rest.call("POST", "/rest/v1/rpc/follow_by_code", body)).firstOrNull()
            ?.also { onSocialAction?.invoke() }
    }

    suspend fun suggestions(): List<Suggestion> =
        json.decodeFromString(ListSerializer(Suggestion.serializer()), rest.call("POST", "/rest/v1/rpc/people_you_may_know", "{}"))

    suspend fun allowsSuggestions(me: String): Boolean =
        json.parseToJsonElement(rest.call("GET", "/rest/v1/profiles?select=allow_suggestions&id=eq.$me")).jsonArray.firstOrNull()
            ?.jsonObject?.get("allow_suggestions")?.jsonPrimitive?.content != "false"

    suspend fun setAllowsSuggestions(me: String, allowed: Boolean) {
        rest.call("PATCH", "/rest/v1/profiles?id=eq.$me", """{"allow_suggestions":$allowed}""", prefer = "return=minimal")
    }

    /** One place on the friends leaderboard. */
    @Serializable
    data class LeaderboardRow(
        @SerialName("user_id") val userId: String,
        val username: String,
        @SerialName("display_name") val displayName: String? = null,
        val value: Long = 0,
        @SerialName("is_me") val isMe: Boolean = false,
    ) {
        val who: String get() = displayName?.takeIf { it.isNotBlank() } ?: username
    }

    /** The caller and the people they follow who switched it on, ranked. [metric]: distance, flights, countries or airports. [period]: year or all. */
    suspend fun leaderboard(metric: String, period: String): List<LeaderboardRow> {
        val body = buildJsonObject { put("p_metric", metric); put("p_period", period) }.toString()
        return json.decodeFromString(ListSerializer(LeaderboardRow.serializer()), rest.call("POST", "/rest/v1/rpc/get_leaderboard", body))
    }

    suspend fun showsOnLeaderboard(me: String): Boolean =
        json.parseToJsonElement(rest.call("GET", "/rest/v1/profiles?select=show_on_leaderboard&id=eq.$me")).jsonArray.firstOrNull()
            ?.jsonObject?.get("show_on_leaderboard")?.jsonPrimitive?.content == "true"

    suspend fun setShowsOnLeaderboard(me: String, shown: Boolean) {
        rest.call("PATCH", "/rest/v1/profiles?id=eq.$me", """{"show_on_leaderboard":$shown}""", prefer = "return=minimal")
    }

    /** The numbers of one side of a comparison. */
    @Serializable
    data class CompareStats(
        val flights: Int = 0,
        @SerialName("distance_km") val distanceKm: Int = 0,
        val airports: Int = 0,
        val countries: Int = 0,
        val airlines: Int = 0,
        val types: Int = 0,
    )

    /** An airport, country, airline or aircraft type in a comparison. A country has only a code. */
    @Serializable
    data class CompareItem(val code: String, val name: String? = null)

    /** What is in both lists, only in yours and only in theirs. */
    @Serializable
    data class CompareSet(val common: List<CompareItem> = emptyList(), val mine: List<CompareItem> = emptyList(), val theirs: List<CompareItem> = emptyList())

    /** You next to a friend (`compare_with`). Only what you may see of them is in it. */
    @Serializable
    data class CompareResult(
        val me: CompareStats, val them: CompareStats,
        val airports: CompareSet, val countries: CompareSet, val airlines: CompareSet, val types: CompareSet,
    )

    /** The caller next to a friend. Null when their profile can't be seen. */
    suspend fun compare(target: String): CompareResult? {
        val body = buildJsonObject { put("p_target", target) }.toString()
        val text = rest.call("POST", "/rest/v1/rpc/compare_with", body).trim()
        return if (text == "null") null else json.decodeFromString(CompareResult.serializer(), text)
    }

    /** One flight of a person that the caller may see, for the Flight atlas: the date and the two airports, nothing else. */
    @Serializable
    data class FriendFlight(
        @SerialName("occurred_at") val occurredAt: String,
        @SerialName("origin_id") val originId: Long,
        @SerialName("destination_id") val destinationId: Long,
    )

    /** The flights of a person that the caller may see (`get_friend_flights`). Empty when none. */
    suspend fun friendFlights(target: String): List<FriendFlight> {
        val body = buildJsonObject { put("p_target", target) }.toString()
        return json.decodeFromString(ListSerializer(FriendFlight.serializer()), rest.call("POST", "/rest/v1/rpc/get_friend_flights", body))
    }

    /** The people [me] follows, with their names. */
    suspend fun following(me: String): List<Person> {
        val ids = relations(me).first
        if (ids.isEmpty()) return emptyList()
        return json.decodeFromString(
            ListSerializer(Person.serializer()),
            rest.call("GET", "/rest/v1/profiles?select=id,username,display_name,is_private&id=in.(${ids.joinToString(",")})&order=username"),
        )
    }

    suspend fun taggableFriends(): List<Person> =
        json.decodeFromString(ListSerializer(Person.serializer()), rest.call("POST", "/rest/v1/rpc/get_taggable_friends", "{}"))

    /** Sets the caller's profile image: uploads the JPEG, then keeps its address on the profile. */
    suspend fun uploadAvatar(me: String, jpeg: ByteArray, projectUrl: String) {
        rest.storage(
            "POST", "/storage/v1/object/avatars/${AvatarImage.folder(me)}/avatar.jpg", jpeg, "image/jpeg",
            mapOf("x-upsert" to "true", "cache-control" to "max-age=${AvatarImage.CACHE_SECONDS}"),
        )
        val address = AvatarImage.url(projectUrl, me) + "?v=${System.currentTimeMillis() / 1000}"
        rest.call("PATCH", "/rest/v1/profiles?id=eq.$me", """{"avatar_url":"$address"}""", prefer = "return=minimal")
    }

    /** Removes the caller's profile image. */
    suspend fun removeAvatar(me: String) {
        rest.storage("DELETE", "/storage/v1/object/avatars/${AvatarImage.folder(me)}/avatar.jpg")
        rest.call("PATCH", "/rest/v1/profiles?id=eq.$me", """{"avatar_url":null}""", prefer = "return=minimal")
    }

    /** One row of the activity inbox. [createdAt] is the time as the server sent it, to be sent back to page. */
    @Serializable
    data class ActivityItem(
        val id: String,
        /** What happened: follow, salute, comment, checkin, tagged, and the kinds later features add. */
        val kind: String,
        @SerialName("actor_id") val actorId: String,
        val username: String,
        @SerialName("display_name") val displayName: String? = null,
        /** The check-in it is about, if the caller may still see it. */
        @SerialName("checkin_id") val checkInId: String? = null,
        /** The route, airport or registration of that check-in. */
        val subject: String? = null,
        val snippet: String? = null,
        @SerialName("created_at") val createdAt: String,
        @SerialName("is_read") val isRead: Boolean = false,
    ) {
        val who: String get() = displayName?.takeIf { it.isNotBlank() } ?: username
    }

    /** The caller's inbox, newest first. [before] is the createdAt of the last row of the page before. */
    suspend fun activity(before: String?, limit: Int = 30): List<ActivityItem> {
        val body = buildJsonObject {
            put("before", before?.let(::JsonPrimitive) ?: kotlinx.serialization.json.JsonNull)
            put("lim", limit)
        }.toString()
        return json.decodeFromString(ListSerializer(ActivityItem.serializer()), rest.call("POST", "/rest/v1/rpc/get_notifications", body))
    }

    /** How many are unread, up to 99. */
    suspend fun unreadActivityCount(): Int = rest.call("POST", "/rest/v1/rpc/unread_notification_count", "{}").trim().toIntOrNull() ?: 0

    suspend fun markActivityRead() {
        rest.call("POST", "/rest/v1/rpc/mark_notifications_read", "{}")
    }

    /** Marks the one row read, when the person opens it. */
    suspend fun markActivityRead(id: String) {
        rest.call("POST", "/rest/v1/rpc/mark_notification_read", """{"p_id":"$id"}""")
    }

    /** Someone's level and the badges they earned. Null when their profile can't be seen: private, or blocked. */
    suspend fun personProgress(id: String): UserProgress? {
        val body = rest.call("POST", "/rest/v1/rpc/get_person_progress", """{"target":"$id"}""").trim()
        return if (body == "null") null else json.decodeFromString(UserProgress.serializer(), body)
    }

    /** The caller leaves a check-in they are tagged on, for good. */
    /** A friend's flight or airport visit you are tagged on and have not taken over yet (`get_companion_requests`, #273). */
    @Serializable
    data class CompanionRequest(
        @SerialName("checkin_id") val checkInId: String, @SerialName("author_id") val authorId: String, val username: String,
        @SerialName("display_name") val displayName: String? = null, val kind: String, @SerialName("occurred_at") val occurredAt: String,
        @SerialName("flight_number") val flightNumber: String? = null,
        @SerialName("origin_id") val originId: Long? = null, @SerialName("destination_id") val destinationId: Long? = null,
        @SerialName("origin_code") val originCode: String? = null, @SerialName("destination_code") val destinationCode: String? = null,
        @SerialName("airport_id") val airportId: Long? = null, @SerialName("airport_code") val airportCode: String? = null,
        @SerialName("distance_km") val distanceKm: Int? = null,
    ) {
        val who: String get() = displayName?.takeIf { it.isNotBlank() } ?: username

        /** "FRA → JFK", or the airport's code for a visit. */
        val title: String get() = if (kind == "flown" && originCode != null && destinationCode != null) "$originCode → $destinationCode" else airportCode ?: "?"
    }

    /** One of your own flights that is the same flight as the one you were tagged on (`find_matching_flight`). [reason] is `number` or `route`. */
    @Serializable
    data class MatchingFlight(
        val id: String, val reason: String, @SerialName("seconds_apart") val secondsApart: Int = 0,
        @SerialName("flight_number") val flightNumber: String? = null, @SerialName("occurred_at") val occurredAt: String,
        @SerialName("origin_code") val originCode: String? = null, @SerialName("destination_code") val destinationCode: String? = null,
    )

    /** The facts "Replace the flight data" took over from the friend's flight (`replace_flight_data`). */
    @Serializable
    data class ReplacedFlight(
        @SerialName("flight_number") val flightNumber: String? = null, @SerialName("origin_id") val originId: Long,
        @SerialName("destination_id") val destinationId: Long, @SerialName("occurred_at") val occurredAt: String,
        val registration: String? = null, @SerialName("type_icao") val typeIcao: String? = null, @SerialName("distance_km") val distanceKm: Int? = null,
    )

    suspend fun companionRequests(): List<CompanionRequest> =
        json.decodeFromString(ListSerializer(CompanionRequest.serializer()), rest.call("POST", "/rest/v1/rpc/get_companion_requests", "{}"))

    suspend fun matchingFlights(source: String): List<MatchingFlight> =
        json.decodeFromString(ListSerializer(MatchingFlight.serializer()), rest.call("POST", "/rest/v1/rpc/find_matching_flight", buildJsonObject { put("p_source", source) }.toString()))

    /** "Keep mine": links a check-in you have to the friend's. False when the server refuses. */
    suspend fun linkCompanion(mine: String, source: String): Boolean {
        val body = buildJsonObject { put("p_mine", mine); put("p_source", source) }.toString()
        return rest.call("POST", "/rest/v1/rpc/link_companion", body).trim() == "true"
    }

    /** "Replace the flight data": the new facts, or null when the server refuses. */
    suspend fun replaceFlightData(mine: String, source: String): ReplacedFlight? {
        val body = buildJsonObject { put("p_mine", mine); put("p_source", source) }.toString()
        val text = rest.call("POST", "/rest/v1/rpc/replace_flight_data", body).trim()
        return if (text == "null" || text.isEmpty()) null else json.decodeFromString(ReplacedFlight.serializer(), text)
    }

    /** On a copy of yours: the person whose check-in it was taken from, or null. */
    suspend fun checkInSource(copy: String): Person? {
        val body = buildJsonObject { put("p_checkin", copy) }.toString()
        return json.decodeFromString(ListSerializer(CopyRow.serializer()), rest.call("POST", "/rest/v1/rpc/get_checkin_source", body))
            .firstOrNull()?.let { Person(it.userId, it.username, it.displayName) }
    }

    suspend fun removeMyTag(checkIn: String) {
        rest.call("POST", "/rest/v1/rpc/remove_my_tag", """{"checkin":"$checkIn"}""")
    }

    suspend fun allowsTags(me: String): Boolean =
        json.parseToJsonElement(rest.call("GET", "/rest/v1/profiles?select=allow_tags&id=eq.$me")).jsonArray.firstOrNull()
            ?.jsonObject?.get("allow_tags")?.jsonPrimitive?.content != "false"

    suspend fun setAllowsTags(me: String, allowed: Boolean) {
        rest.call("PATCH", "/rest/v1/profiles?id=eq.$me", """{"allow_tags":$allowed}""", prefer = "return=minimal")
    }

    // People --------------------------------------------------------------------------------------------------------

    suspend fun searchPeople(text: String, me: String, limit: Int = 20): List<Person> = json.decodeFromString(
        ListSerializer(Person.serializer()),
        rest.call("GET", "/rest/v1/profiles?select=id,username,display_name,is_private&username=ilike.*${enc(text.trim())}*&id=neq.$me&order=username.asc&limit=$limit"),
    )

    /** The check-ins at one airport that the caller may see, newest first. */
    suspend fun airportCheckIns(airport: Long, after: FeedCursor?, pageSize: Int = 30): List<FeedItem> =
        items(rest.call("POST", "/rest/v1/rpc/get_airport_checkins", feedParams(after, pageSize).withKey("airport", airport.toString(), number = true)))

    /** The check-ins of one aircraft type that the caller may see, newest first. */
    suspend fun typeCheckIns(type: String, after: FeedCursor?, pageSize: Int = 30): List<FeedItem> =
        items(rest.call("POST", "/rest/v1/rpc/get_type_checkins", feedParams(after, pageSize).withKey("type_code", type)))

    /** The check-ins of one aircraft, by registration, that the caller may see, newest first. */
    suspend fun registrationCheckIns(registration: String, after: FeedCursor?, pageSize: Int = 30): List<FeedItem> =
        items(rest.call("POST", "/rest/v1/rpc/get_registration_checkins", feedParams(after, pageSize).withKey("registration", registration)))

    suspend fun airportActivity(airport: Long): Activity? = activity(rest.call("POST", "/rest/v1/rpc/get_airport_activity", """{"airport":$airport}"""), "aircraft_30d")

    suspend fun typeActivity(type: String): Activity? = activity(rest.call("POST", "/rest/v1/rpc/get_type_activity", """{"type_code":"$type"}"""), "airports_30d")

    private fun activity(text: String, otherKey: String): Activity? {
        val row = json.parseToJsonElement(text).jsonArray.firstOrNull()?.jsonObject ?: return null
        val spotters = row["top_spotters"]?.takeIf { it !is kotlinx.serialization.json.JsonNull }?.let {
            json.decodeFromJsonElement(ListSerializer(Spotter.serializer()), it)
        }.orEmpty()
        return Activity(row["checkins_30d"]?.jsonPrimitive?.content?.toIntOrNull() ?: 0, row[otherKey]?.jsonPrimitive?.content?.toIntOrNull() ?: 0, spotters)
    }

    /** The airports with the most check-ins in the last [days] days among the ones the caller may see, busiest first. */
    suspend fun activeAirports(days: Int = 7, limit: Int = 10): List<ActiveAirport> = json.decodeFromString(
        ListSerializer(ActiveAirport.serializer()), rest.call("POST", "/rest/v1/rpc/get_active_airports", """{"days":$days,"max_results":$limit}"""),
    )

    private fun String.withKey(key: String, value: String, number: Boolean = false): String =
        removeSuffix("}") + ",\"$key\":" + (if (number) value else "\"$value\"") + "}"

    suspend fun person(id: String): Person? = json.decodeFromString(
        ListSerializer(Person.serializer()),
        rest.call("GET", "/rest/v1/profiles?select=id,username,display_name,is_private&id=eq.$id"),
    ).firstOrNull()

    /** The people [me] follows, and the people who follow [me]. */
    suspend fun relations(me: String): Pair<Set<String>, Set<String>> {
        fun ids(text: String, key: String) = json.parseToJsonElement(text).jsonArray.map { it.jsonObject[key]!!.jsonPrimitive.content }.toSet()
        val following = ids(rest.call("GET", "/rest/v1/follows?select=follower,followee&follower=eq.$me"), "followee")
        val followers = ids(rest.call("GET", "/rest/v1/follows?select=follower,followee&followee=eq.$me"), "follower")
        return following to followers
    }

    suspend fun follow(id: String, me: String) {
        try {
            rest.call("POST", "/rest/v1/follows", """{"follower":"$me","followee":"$id"}""", prefer = "return=minimal")
        } catch (e: ApiException.Failed) {
            if (e.code != "23505") throw e
        }
        onSocialAction?.invoke()
    }

    suspend fun unfollow(id: String, me: String) {
        rest.call("DELETE", "/rest/v1/follows?follower=eq.$me&followee=eq.$id")
    }

    suspend fun block(id: String, me: String) {
        try {
            rest.call("POST", "/rest/v1/blocks", """{"blocker":"$me","blocked":"$id"}""", prefer = "return=minimal")
        } catch (e: ApiException.Failed) {
            if (e.code != "23505") throw e
        }
    }

    suspend fun unblock(id: String, me: String) {
        rest.call("DELETE", "/rest/v1/blocks?blocker=eq.$me&blocked=eq.$id")
    }

    suspend fun blocked(): List<Person> = json.decodeFromString(ListSerializer(Person.serializer()), rest.call("POST", "/rest/v1/rpc/get_blocks", "{}"))

    // My profile -----------------------------------------------------------------------------------------------------

    suspend fun sharing(me: String): SharingChoice {
        val rows = json.parseToJsonElement(rest.call("POST", "/rest/v1/rpc/get_profile", """{"target":"$me"}""")).jsonArray
        val value = rows.firstOrNull()?.jsonObject?.get("default_visibility")?.jsonPrimitive?.content
        return SharingChoice.entries.firstOrNull { it.wire == value } ?: SharingChoice.ONLY_ME
    }

    /** Returns how many existing check-ins were changed when [applyToExisting] is set. */
    suspend fun setSharing(choice: SharingChoice, applyToExisting: Boolean): Int {
        val payload = """{"new_default":"${choice.wire}","apply_to_existing":$applyToExisting}"""
        return rest.call("POST", "/rest/v1/rpc/set_sharing", payload).trim().toIntOrNull() ?: 0
    }

    /** Who can see one of your own check-ins, and whether you set that for this check-in (true) or it follows your sharing choice. Null if it isn't on the server or isn't yours. */
    suspend fun checkInVisibility(id: String): Pair<SharingChoice, Boolean>? {
        val row = json.parseToJsonElement(rest.call("POST", "/rest/v1/rpc/get_checkin_visibility", """{"target":"$id"}""")).jsonArray.firstOrNull()?.jsonObject ?: return null
        val choice = SharingChoice.entries.firstOrNull { it.wire == row["visibility"]?.jsonPrimitive?.content } ?: return null
        return choice to (row["is_custom"]?.jsonPrimitive?.content == "true")
    }

    /** Sets who can see one of your own check-ins. A null [choice] goes back to your sharing choice. Returns the level now, or null if there is no such check-in of yours. */
    suspend fun setCheckInVisibility(id: String, choice: SharingChoice?): SharingChoice? {
        val payload = buildJsonObject { put("target", id); put("new_visibility", choice?.wire?.let(::JsonPrimitive) ?: kotlinx.serialization.json.JsonNull) }.toString()
        val value = json.parseToJsonElement(rest.call("POST", "/rest/v1/rpc/set_checkin_visibility", payload)).let { (it as? JsonPrimitive)?.takeIf { p -> p.isString }?.content }
        return SharingChoice.entries.firstOrNull { it.wire == value }
    }

    /** XP, level and badges. Also catches up on badges for check-ins uploaded before they existed. Returns the answer as sent, to keep for offline use. */
    suspend fun progressJson(): String = rest.call("POST", "/rest/v1/rpc/get_my_progress", "{}")

    fun parseProgress(text: String): UserProgress = json.decodeFromString(UserProgress.serializer(), text)

    /** Everything stored about you, as the server's JSON. */
    suspend fun exportMyData(): String = rest.call("POST", "/rest/v1/rpc/export_my_data", "{}")

    /** The private-profile switch and the delay for public check-ins, in minutes. */
    data class Privacy(val isPrivate: Boolean, val postDelayMinutes: Int)

    suspend fun privacy(me: String): Privacy {
        val flag = json.parseToJsonElement(rest.call("GET", "/rest/v1/profiles?select=is_private&id=eq.$me")).jsonArray.firstOrNull()
            ?.jsonObject?.get("is_private")?.jsonPrimitive?.content == "true"
        val delay = json.parseToJsonElement(rest.call("POST", "/rest/v1/rpc/get_profile", """{"target":"$me"}""")).jsonArray.firstOrNull()
            ?.jsonObject?.get("post_delay_minutes")?.jsonPrimitive?.content?.toIntOrNull() ?: 0
        return Privacy(flag, delay)
    }

    suspend fun setPrivacy(me: String, privacy: Privacy) {
        val payload = """{"is_private":${privacy.isPrivate},"post_delay_minutes":${privacy.postDelayMinutes}}"""
        rest.call("PATCH", "/rest/v1/profiles?id=eq.$me", payload, prefer = "return=minimal")
    }

    /** Your own profile: username, name and home airport id. */
    data class MyProfile(val username: String, val displayName: String?, val homeAirport: Long?) {
        val who: String get() = displayName?.takeIf { it.isNotBlank() } ?: username
    }

    suspend fun myProfile(me: String): MyProfile? {
        val row = json.parseToJsonElement(rest.call("GET", "/rest/v1/profiles?select=username,display_name&id=eq.$me")).jsonArray.firstOrNull()?.jsonObject ?: return null
        val home = json.parseToJsonElement(rest.call("POST", "/rest/v1/rpc/get_profile", """{"target":"$me"}""")).jsonArray.firstOrNull()
            ?.jsonObject?.get("home_airport")?.jsonPrimitive?.content?.toLongOrNull()
        return MyProfile(row["username"]!!.jsonPrimitive.content, row["display_name"]?.jsonPrimitive?.content?.takeIf { it != "null" }, home)
    }

    suspend fun setHomeAirport(me: String, airportId: Long?) {
        rest.call("PATCH", "/rest/v1/profiles?id=eq.$me", """{"home_airport":${airportId ?: "null"}}""", prefer = "return=minimal")
    }

    // Notifications ---------------------------------------------------------------------------------------------------

    /** Which kinds of notification you get. `followedCheckins` is the master switch for alerts about people you follow. */
    @Serializable
    data class NotificationPrefs(
        @SerialName("new_followers") val newFollowers: Boolean = true,
        val salutes: Boolean = true,
        val comments: Boolean = true,
        @SerialName("followed_checkins") val followedCheckins: Boolean = true,
        /** A friend tagged you on a flight or an airport visit. */
        val tagged: Boolean = true,
    )

    suspend fun notificationPrefs(me: String): NotificationPrefs = json.decodeFromString(
        ListSerializer(NotificationPrefs.serializer()),
        rest.call("GET", "/rest/v1/notification_prefs?select=new_followers,salutes,comments,followed_checkins,tagged&user_id=eq.$me"),
    ).firstOrNull() ?: NotificationPrefs()

    suspend fun setNotificationPrefs(me: String, prefs: NotificationPrefs) {
        rest.call("PATCH", "/rest/v1/notification_prefs?user_id=eq.$me", json.encodeToString(NotificationPrefs.serializer(), prefs), prefer = "return=minimal")
    }

    /** What you want to hear about one person you follow. All three off means no rule. */
    @Serializable
    data class AlertRule(
        val target: String,
        val spotted: Boolean = false,
        val flown: Boolean = false,
        val airport: Boolean = false,
        val profiles: CommentAuthor? = null,
    ) {
        val isOn: Boolean get() = spotted || flown || airport
        val who: String get() = profiles?.displayName?.takeIf { it.isNotBlank() } ?: profiles?.username ?: "?"
    }

    suspend fun alertRules(me: String): List<AlertRule> = json.decodeFromString(
        ListSerializer(AlertRule.serializer()),
        rest.call("GET", "/rest/v1/notification_rules?select=target,spotted,flown,airport,profiles!notification_rules_target_fkey(username,display_name)&watcher=eq.$me"),
    )

    suspend fun saveAlertRule(me: String, rule: AlertRule) {
        if (rule.isOn) {
            val payload = """{"watcher":"$me","target":"${rule.target}","spotted":${rule.spotted},"flown":${rule.flown},"airport":${rule.airport}}"""
            rest.call("POST", "/rest/v1/notification_rules?on_conflict=watcher,target", payload, prefer = "resolution=merge-duplicates,return=minimal")
        } else {
            rest.call("DELETE", "/rest/v1/notification_rules?watcher=eq.$me&target=eq.${rule.target}")
        }
    }

    /** Tells the server this phone's Firebase token, so it can send notifications here. Safe to repeat. */
    suspend fun registerDevice(deviceId: String, appVersion: String, token: String, osVersion: String, locale: String) {
        val payload = buildJsonObject {
            put("device_id", deviceId); put("device_platform", "android"); put("device_app_version", appVersion)
            put("device_push_token", token); put("device_push_env", "production"); put("device_os_version", osVersion); put("device_locale", locale)
        }.toString()
        rest.call("POST", "/rest/v1/rpc/register_device", payload)
    }

    suspend fun removeDevice(deviceId: String) {
        rest.call("DELETE", "/rest/v1/devices?id=eq.$deviceId", prefer = "return=minimal")
    }

    suspend fun saveProfile(me: String, username: String, displayName: String?) {
        val payload = buildJsonObject {
            put("username", username)
            if (displayName.isNullOrBlank()) put("display_name", kotlinx.serialization.json.JsonNull) else put("display_name", displayName.trim())
        }.toString()
        rest.call("PATCH", "/rest/v1/profiles?id=eq.$me", payload, prefer = "return=minimal")
    }
}

/** The username rule, the same as the check on `profiles.username`. */
object Username {
    private val valid = Regex("[a-z0-9_]{3,30}")
    private val placeholder = Regex("user_[0-9a-f]{25}")

    fun normalized(text: String) = text.trim().lowercase()
    fun isValid(username: String) = valid.matches(username)

    /** Sign-up gives every account a made-up name like `user_3f9a…`. It means the person hasn't chosen one yet. */
    fun isPlaceholder(username: String) = placeholder.matches(username)
}
