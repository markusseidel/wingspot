package site.wingspot.app

import android.app.Application
import java.io.File
import site.wingspot.core.ApiClient
import site.wingspot.core.ApiException
import site.wingspot.core.AuthException
import site.wingspot.core.CheckInStore
import site.wingspot.core.FlightTrackFiles
import site.wingspot.core.Outbox
import site.wingspot.core.ReferenceDataInstaller
import site.wingspot.core.Rest
import site.wingspot.core.AnnouncementsApi
import site.wingspot.core.SocialApi
import site.wingspot.core.SupabaseAuth

/** The pieces the screens and the background upload share. */
class WingspotApp : Application() {
    override fun onCreate() {
        super.onCreate()
        Push.createChannel(this)
        // Before the next line, which creates the marker this one reads.
        adoptOldCheckIns()
        afterAutoBackupRestore()
    }

    /**
     * Once, on the first start of a version that keeps each check-in's account (#418): the older ones get the account of this
     * phone if only one ever used it. Not for a logbook that came from a phone backup, whose settings stayed on the old phone.
     */
    private fun adoptOldCheckIns() {
        val done = File(noBackupFilesDir, "owners-assigned")
        if (done.exists()) return
        runCatching {
            if (File(noBackupFilesDir, "logbook-is-local").exists() && File(filesDir, "checkins.sqlite").exists()) {
                val keys = listOf("prefs", "terms").flatMap { getSharedPreferences(it, MODE_PRIVATE).all.keys }
                val known = site.wingspot.core.accountIdsIn(keys) + listOfNotNull(sessions.load()?.user?.id)
                kotlinx.coroutines.runBlocking { checkIns.adoptOldCheckIns(known) }
            }
            done.createNewFile()
        }
    }

    /**
     * Android Auto Backup (#310) brings the logbook to a new phone, but it may be older than what the server has. A marker that is never
     * backed up tells a restored logbook from this phone's own: when it is missing, the next sign-in fetches the server's check-ins again
     * and adds the missing ones.
     */
    private fun afterAutoBackupRestore() {
        val marker = File(noBackupFilesDir, "logbook-is-local")
        if (marker.exists()) return
        if (File(filesDir, "checkins.sqlite").exists()) kotlinx.coroutines.runBlocking { checkIns.forgetRestored() }
        runCatching { marker.createNewFile() }
    }


    /** A check-in delete that can still be undone (#437). Runs on the main thread; the app is not a screen, so it outlives them. */
    val pendingDelete by lazy { site.wingspot.core.PendingDelete(kotlinx.coroutines.CoroutineScope(kotlinx.coroutines.SupervisorJob() + kotlinx.coroutines.Dispatchers.Main)) }
    val sessions by lazy { SessionStore(this) }
    val auth by lazy { SupabaseAuth(BuildConfig.SUPABASE_URL, BuildConfig.PUBLISHABLE_KEY) }
    /** The tracks of imported flights. They stay on this phone and are never uploaded. */
    val tracks by lazy { FlightTrackFiles(File(filesDir, "flight-tracks")) }
    val checkIns by lazy { CheckInStore.open(File(filesDir, "checkins.sqlite").path, tracks).also { it.owner = { sessions.load()?.user?.id } } }
    val referenceInstaller by lazy { ReferenceDataInstaller(File(filesDir, "refdata"), BuildConfig.SUPABASE_URL + "/functions") }
    val prefs by lazy { Prefs(this) }
    val terms by lazy { TermsStore(this, site.wingspot.core.TermsApi(rest)).also { it.updateRequired = needsUpdate() } }
    val rest by lazy { Rest(BuildConfig.SUPABASE_URL, BuildConfig.PUBLISHABLE_KEY, ::accessToken) }
    val announcements by lazy { AnnouncementsApi(rest) }
    val releaseNotes by lazy { site.wingspot.core.ReleaseNotesApi(rest) }
    val social by lazy {
        SocialApi(rest, BuildConfig.SUPABASE_URL + "/storage/v1").also { api -> api.onSocialAction = { Push.socialActionHappened(this) } }
    }
    val api by lazy {
        ApiClient(BuildConfig.SUPABASE_URL + "/functions", restUrl = BuildConfig.SUPABASE_URL + "/rest/v1", apiKey = BuildConfig.PUBLISHABLE_KEY)
    }
    /**
     * Reads the KML switches from the server (docs/KML-IMPORT-PLAN.md). The last answer is kept, so nothing changes
     * when the server can't be reached. Turning the routes off deletes the ones saved on this phone.
     */
    suspend fun refreshKmlSwitches() {
        val config = try { api.config() } catch (e: ApiException) { return }
        // Below the minimum, the social parts wait for an update (docs/MINIMUM-AGE-PLAN.md 4a). Kept for the next offline start.
        prefs.rememberMinimumVersion(config.minimumAndroid)
        applyMinimumVersion()
        val kml = site.wingspot.core.KmlSwitches.from(config.featureFlags)
        prefs.rememberKmlImport(kml.importOn)
        // "Your year in review" shows only when the server says so (docs/YEAR-IN-REVIEW-PLAN.md 5.2).
        prefs.rememberYearReview(config.featureFlags[YearReviewGate.FLAG] ?: false)
        if (!kml.keepRoutes) tracks.deleteAll()
    }

    private fun needsUpdate() = site.wingspot.core.AppVersion.needsUpdate(BuildConfig.VERSION_NAME, prefs.minimumVersion)

    private fun applyMinimumVersion() {
        terms.updateRequired = needsUpdate()
    }

    val outbox by lazy { Outbox(checkIns, api, ::accessToken).also { it.userId = { sessions.load()?.user?.id } } }

    /** Emits when check-ins or photos went up, so the Feed and the lists can refresh by themselves. */
    val uploads = kotlinx.coroutines.flow.MutableSharedFlow<Unit>(extraBufferCapacity = 1)

    /** Deletes the account on the server for good. A refused token is refreshed once. Throws [ApiException] when it fails. */
    suspend fun deleteAccount() {
        val token = accessToken(false) ?: throw ApiException.Unauthorized
        try {
            api.deleteAccount(token)
        } catch (e: ApiException.Unauthorized) {
            api.deleteAccount(accessToken(true) ?: throw ApiException.Unauthorized)
        }
    }

    /** A valid access token, refreshed when it is about to expire or after the server refused it. Null if signed out. */
    suspend fun accessToken(forceRefresh: Boolean): String? {
        val session = sessions.load() ?: return null
        if (!forceRefresh && !sessions.expiresSoon()) return session.accessToken
        return try {
            val fresh = auth.refresh(session.refreshToken)
            sessions.save(fresh)
            fresh.accessToken
        } catch (e: AuthException.Offline) {
            throw ApiException.Retry
        } catch (e: AuthException.Unknown) {
            throw ApiException.Retry
        } catch (e: AuthException) {
            // The refresh token itself was refused: the session is over.
            sessions.clear()
            null
        }
    }
}
