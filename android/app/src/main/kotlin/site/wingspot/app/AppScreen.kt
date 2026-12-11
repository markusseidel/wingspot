package site.wingspot.app

import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationRail
import androidx.compose.material3.NavigationRailItem
import androidx.compose.material3.NavigationRailItemDefaults
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import java.util.UUID
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import site.wingspot.core.ApiException
import site.wingspot.core.BoardingPass
import site.wingspot.core.FeedPhoto
import site.wingspot.core.Registration
import site.wingspot.core.Username

@Composable
fun AppScreen(app: WingspotApp, model: AppViewModel, reference: ReferenceViewModel, checkIn: CheckInViewModel, social: SocialViewModel, badges: BadgesViewModel, announcements: AnnouncementsViewModel) {
    val state by model.state.collectAsState()
    val socialState by social.state.collectAsState()
    val refState by reference.state.collectAsState()
    val checkInState by checkIn.state.collectAsState()
    val session = state.session
    val me = session?.user?.id
    val editing = checkInState.editing
    val formOpen = checkInState.isOpen || editing != null
    val page = social.stack.lastOrNull()
    // Badges follow the signed-in person and are refreshed when check-ins reach the server.
    val synced = checkInState.recent.count { it.syncState == site.wingspot.core.SyncState.SYNCED }
    // On Android 13 and newer notifications need the person's yes. As on the iPhone, the app offers them once, after the
    // first follow, salute or comment, with a sentence on why (Push.socialActionHappened); Push.register runs when given.
    val askForNotifications = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted -> if (granted) Push.register(app) }
    val isAskingForNotifications by Push.isAsking.collectAsState()
    LaunchedEffect(me) {
        checkIn.reload()
        badges.begin(me)
        if (me != null) {
            app.terms.sync(me)
            Push.register(app)
        }
    }
    if (isAskingForNotifications && me != null) AlertDialog(
        onDismissRequest = { Push.isAsking.value = false },
        title = { Text(stringResource(R.string.push_ask_title)) },
        text = { Text(stringResource(R.string.push_ask_message)) },
        confirmButton = {
            TextButton(onClick = {
                Push.isAsking.value = false
                askForNotifications.launch(android.Manifest.permission.POST_NOTIFICATIONS)
            }, modifier = Modifier.testTag("push-ask-turn-on")) { Text(stringResource(R.string.push_ask_turn_on)) }
        },
        dismissButton = { TextButton(onClick = { Push.isAsking.value = false }) { Text(stringResource(R.string.not_now)) } },
    )
    // The photos of the check-in being edited, so the edit screen can show them.
    LaunchedEffect(checkInState.editing?.id, me) { checkInState.editing?.let { if (me != null) social.ensurePhotos(it.id.toString()) } }
    // Also when it goes down: deleting a check-in can take a badge back.
    LaunchedEffect(synced) { if (me != null) badges.refresh() }
    // After a check-in, a flight or an edit went up, the lists show it without a pull to refresh.
    LaunchedEffect(me) { app.uploads.collect { if (me != null) { checkIn.reload(); social.refresh() } } }
    CelebrationDialog(badges)
    // Taking over a friend's flight (#273): the question when you already have it, and the inbox dropping an answered request.
    CompanionAskDialog(checkInState, checkIn)
    if (!formOpen) checkInState.ended?.let { SpotSessionEndedDialog(it, checkIn::acknowledgeEnded) }
    // A backup picked or opened from another app (#310).
    BackupRestoreDialog(app, signedIn = me != null) { checkIn.reload() }
    LaunchedEffect(checkInState.companionAnswered) { checkInState.companionAnswered?.let { social.requestAnswered(it) } }
    social.pendingInvite?.let { owner ->
        if (me != null) AlertDialog(
            onDismissRequest = social::dismissInvite,
            title = { Text(stringResource(R.string.invite_follow_title, owner.who)) },
            text = { Text(stringResource(R.string.invite_follow_message)) },
            confirmButton = { TextButton(onClick = social::followPendingInvite) { Text(stringResource(R.string.follow)) } },
            dismissButton = { TextButton(onClick = social::dismissInvite) { Text(stringResource(R.string.not_now)) } },
        )
    }

    BackHandler(enabled = page != null) { social.back() }
    BackHandler(enabled = page == null && formOpen) { if (editing != null) checkIn.cancelEdit() else checkIn.close() }

    val tabScrolls = androidx.compose.runtime.rememberCoroutineScope()
    // "Check-in deleted · Undo" for the five seconds a delete can be undone, and a note when a delete did not work (#437).
    val snackbar = androidx.compose.runtime.remember { SnackbarHostState() }
    val deleteWaiting by app.pendingDelete.undoable.collectAsState()
    val deleteFailed by app.pendingDelete.failed.collectAsState()
    val deleteKind by app.pendingDelete.kind.collectAsState()
    val deletedText = stringResource(when (deleteKind) {
        site.wingspot.core.PendingDelete.Kind.COMMENT -> R.string.comment_deleted
        site.wingspot.core.PendingDelete.Kind.PHOTO -> R.string.photo_deleted
        site.wingspot.core.PendingDelete.Kind.CHECKIN -> R.string.checkin_deleted
    })
    val undoText = stringResource(R.string.undo)
    val deleteFailedText = stringResource(when (deleteKind) {
        site.wingspot.core.PendingDelete.Kind.COMMENT -> R.string.delete_comment_failed
        site.wingspot.core.PendingDelete.Kind.PHOTO -> R.string.delete_photo_failed
        site.wingspot.core.PendingDelete.Kind.CHECKIN -> R.string.delete_failed
    })
    LaunchedEffect(deleteWaiting) {
        // Leaving the effect (the wait is over) takes the bar away.
        if (deleteWaiting && snackbar.showSnackbar(deletedText, undoText, duration = SnackbarDuration.Indefinite) == SnackbarResult.ActionPerformed) app.pendingDelete.undo()
    }
    LaunchedEffect(deleteFailed) {
        if (deleteFailed) { snackbar.showSnackbar(deleteFailedText); app.pendingDelete.clearFailed() }
    }
    // From 600 dp the tabs move to a rail on the left and the content keeps a readable width, like on the iPad.
    // The window decides, not the device: a phone turned sideways or a small window stays a phone.
    val wide = androidx.compose.ui.platform.LocalConfiguration.current.screenWidthDp >= 600
    // A list with the page a row opens beside it, in a wide window, for Feed and Explore (the iPad does the same).
    val split = androidx.compose.ui.platform.LocalConfiguration.current.screenWidthDp >= 840 && !formOpen && (social.tab == Tab.FEED || social.tab == Tab.EXPLORE) &&
        (page == null || page is Route.CheckInPage || page is Route.PersonPage || page is Route.ComparePage || page is Route.AirportPage ||
            page is Route.SpotPage || page is Route.TypePage || page is Route.RegistrationPage)
    val showTabs = !formOpen && (page == null || split)
    // Same order and symbols as the iPhone app: Feed, Explore, Check in, Badges, Profile. The middle one opens
    // the check-in form straight away instead of switching tabs, like the iPhone's sheet (docs/UX-RULES-AUDIT.md E).
    // The Flight atlas is only in a wide window, after Explore, as in the iPad's sidebar.
    val tabs = listOfNotNull(
        Triple(Tab.FEED, R.string.tab_feed, R.drawable.ic_tab_feed), Triple(Tab.EXPLORE, R.string.tab_explore, R.drawable.ic_tab_explore),
        if (wide) Triple(Tab.ATLAS, R.string.tab_atlas, R.drawable.ic_glyph_globe) else null,
        Triple(Tab.CHECK_IN, R.string.tab_check_in, R.drawable.ic_tab_check_in), Triple(Tab.BADGES, R.string.tab_badges, R.drawable.ic_tab_badges),
        Triple(Tab.PROFILE, R.string.tab_profile, R.drawable.ic_tab_profile),
    )
    // A window that turns narrow while the atlas is shown goes back to Explore.
    LaunchedEffect(wide) { if (!wide && social.tab == Tab.ATLAS) social.tab = Tab.EXPLORE }
    // A tap on the shown tab scrolls it to the top. From another tab it only shows the tab, where it was left.
    val onTab: (Tab) -> Unit = { tab ->
        when {
            tab == Tab.CHECK_IN -> checkIn.open()
            tab == social.tab -> tabScrolls.launch { social.scrollToTop(tab) }
            else -> social.tab = tab
        }
    }
    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        snackbarHost = { SnackbarHost(snackbar) },
        bottomBar = {
            if (showTabs) Column {
            SpotSessionBar(checkInState, checkIn)
            if (!wide) NavigationBar(containerColor = MaterialTheme.colorScheme.surfaceContainerLowest) {
                for ((tab, label, icon) in tabs) NavigationBarItem(
                    selected = social.tab == tab, onClick = { onTab(tab) },
                    icon = { Icon(painterResource(icon), contentDescription = null) }, label = { Text(stringResource(label)) }, colors = tabColors(), modifier = Modifier.testTag("tab-$tab"),
                )
            }
            }
        },
    ) { padding ->
        // The rail stands beside the content, not above it, and gives the content what is left.
        Row(
            Modifier.fillMaxSize().padding(padding)
                // Where a button is pinned to the bottom, the system bars count once, or it floats high above the keyboard.
                .then(if (formOpen || page is Route.EditProfile) Modifier.consumeWindowInsets(padding) else Modifier),
        ) {
        if (wide && showTabs) NavigationRail(containerColor = MaterialTheme.colorScheme.surfaceContainerLowest) {
            for ((tab, label, icon) in tabs) NavigationRailItem(
                selected = social.tab == tab, onClick = { onTab(tab) },
                icon = { Icon(painterResource(icon), contentDescription = null) }, label = { Text(stringResource(label)) },
                colors = NavigationRailItemDefaults.colors(
                    selectedIconColor = MaterialTheme.colorScheme.primary, selectedTextColor = MaterialTheme.colorScheme.primary,
                    unselectedIconColor = MaterialTheme.colorScheme.onSurface, unselectedTextColor = MaterialTheme.colorScheme.onSurface,
                    indicatorColor = MaterialTheme.colorScheme.surfaceContainerHigh,
                ),
                modifier = Modifier.testTag("tab-$tab"),
            )
        }
        Box(
            Modifier.weight(1f).fillMaxHeight()
                .then(if (wide && showTabs) Modifier.consumeWindowInsets(WindowInsets.safeDrawing.only(WindowInsetsSides.Start)) else Modifier),
            contentAlignment = Alignment.TopCenter,
        ) {
        Column(
            Modifier.fillMaxHeight().widthIn(max = if (wide) contentWidth(split || page is Route.ExploreMap || page is Route.AirportsMap || page is Route.CheckInHistory, page != null || formOpen, social.tab) else Dp.Infinity)
                .fillMaxWidth().safeDrawingPadding().padding(horizontal = 16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            androidx.compose.runtime.CompositionLocalProvider(LocalCheckIns provides checkInState.all) {
                val body: @Composable (Route?) -> Unit = { page ->
                when {
                    // The check-in and edit forms scroll by themselves, above their pinned button.
                    editing != null -> {
                        // The photos the check-in has on the server can be deleted here.
                        val existing = socialState.photos[editing.id.toString()].orEmpty()
                        val deletePhoto: suspend (FeedPhoto) -> Boolean = { photo ->
                            social.deletePhoto(photo).also { if (it) runCatching { app.checkIns.removePhoto(UUID.fromString(photo.id)) } }
                        }
                        if (editing.kind == "flown") FlownEditScreen(editing, checkInState, refState, checkIn, existing, deletePhoto)
                        else SimpleEditScreen(app, editing, checkInState, refState, checkIn, existing, deletePhoto)
                    }
                    checkInState.isOpen -> CheckInScreen(checkInState, refState, checkIn)
                    page is Route.CheckInPage && me != null -> CheckInPage(app, social, checkIn, page.id, me, refState)
                    page is Route.PersonPage && me != null -> PersonPage(app, social, page.id, me)
                    page is Route.ComparePage && me != null -> ComparePage(app, social, page.id, page.name, me)
                    page is Route.AirportPage -> Scrolling { AirportPage(app, social, page.id, me, refState, checkInState.all) }
                    page is Route.AddSpot && me != null -> Scrolling { AddSpotPage(app, social) }
                    page is Route.ReviewSpots && me != null -> ReviewSpotsPage(app, social)
                    page is Route.SpotPage && me != null -> Scrolling { SpotPage(app, social, page.id) }
                    page is Route.TypePage -> Scrolling { TypePage(app, social, page.code, me, checkInState.all) }
                    page is Route.RegistrationPage -> Scrolling { RegistrationPage(app, social, page.registration, me, checkInState.all) }
                    page is Route.ExploreMap -> ExploreMapPage(app, me, checkInState.all, refState, social)
                    page is Route.AirportsMap -> AirportsMapPage(checkInState.all, refState, social)
                    page is Route.Collections -> CollectionsPage(app, checkInState.all, social, refState)
                    page is Route.CheckInHistory && androidx.compose.ui.platform.LocalConfiguration.current.screenWidthDp >= 840 && checkInState.all.isNotEmpty() ->
                        CheckInTable(app, checkInState, checkIn, refState, social, me, social::back)
                    page is Route.CheckInHistory -> Scrolling { CheckInHistoryPage(checkInState, checkIn, social::back) }
                    page is Route.CollectionDetail -> CollectionDetailPage(app, page.kind, page.key, checkInState.all, social, refState)
                    page is Route.Leaderboard && me != null -> LeaderboardPage(app, social, me)
                    page is Route.Invite && me != null -> InvitePage(app, social, me)
                    page is Route.Inbox && me != null -> InboxPage(app, social, checkIn)
                    page is Route.Settings -> SettingsPage(app, me, social)
                    page is Route.Backup -> Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        PageHeader(stringResource(R.string.backup_title), social::back)
                        BackupSection(app)
                    }
                    page is Route.ReleaseNotes -> ReleaseNotesPage(app, social)
                    page is Route.Imprint -> ImprintPage(social)
                    page is Route.Licenses -> LicensesPage(social)
                    page is Route.EditProfile && me != null -> EditProfilePage(app, me, refState, social)
                    else -> when (social.tab) {
                        Tab.FEED -> SocialGate(
                            app, me, announcements, onSignIn = { social.tab = Tab.PROFILE },
                            // The "younger than 16" path (docs/MINIMUM-AGE-PLAN.md): the same steps as in the profile.
                            leave = AccountLeave(
                                signOut = { Push.unregister(app); social.clear(); PhotoCache.clear(app); badges.begin(null); model.signOut() },
                                delete = {
                                    model.deleteAccount()
                                    social.clear(); badges.begin(null)
                                    me?.let { app.prefs.forget(it) }
                                    me?.let { app.checkIns.deleteAccount(it) }
                                    checkIn.reload()
                                },
                            ),
                        ) { FeedTab(social, it, announcements, checkIn) }
                        // ExploreTab scrolls by itself, as ProfileTab does.
                        Tab.EXPLORE -> ExploreTab(app, social, me, refState, checkInState.all)
                        Tab.ATLAS -> FlightAtlasTab(app, me, checkInState.all, refState, social, onCheckIn = checkIn::open)
                        // Never shown: the Check in tab opens the form (see the tab bar above).
                        Tab.CHECK_IN -> Unit
                        Tab.BADGES -> {
                            val shareContext = androidx.compose.ui.platform.LocalContext.current
                            val shareScope = androidx.compose.runtime.rememberCoroutineScope()
                            BadgesTab(badges, me != null, { social.tab = Tab.PROFILE }, social.badgesList) { card -> if (me != null) shareScope.launch { ShareCards.share(app, shareContext, me, card) } }
                        }
                        // ProfileTab scrolls by itself; a second scroll around it crashes ("infinite height").
                        Tab.PROFILE -> ProfileTab(
                            app, state, model, badges, social, refState, reference::search, reference::refresh, checkInState.all, checkIn::reload,
                            // The flight form has "Import a KML file".
                            onCheckIn = checkIn::open, onImport = { checkIn.openKind(Kind.FLOWN) },
                        )
                    }
                }
                }
                if (split) Row(Modifier.fillMaxSize()) {
                    Box(Modifier.width(400.dp).fillMaxHeight()) { body(null) }
                    androidx.compose.material3.VerticalDivider()
                    Box(Modifier.weight(1f).fillMaxHeight().padding(start = 16.dp)) {
                        if (page == null) EmptyState(R.drawable.ic_tab_explore, stringResource(R.string.nothing_selected), stringResource(R.string.choose_from_list))
                        else body(page)
                    }
                } else body(page)
            }
        }
        }
        }
    }
}

/**
 * How wide the content is on a wide screen, the same as on the iPad: 700 dp, 1040 dp for the badges, and the whole
 * width for the maps and the Explore list.
 */
private fun contentWidth(isMap: Boolean, isPage: Boolean, tab: Tab): Dp = when {
    isMap -> Dp.Infinity
    isPage -> 700.dp
    tab == Tab.EXPLORE || tab == Tab.ATLAS -> Dp.Infinity
    tab == Tab.BADGES -> 1040.dp
    else -> 700.dp
}

@Composable
private fun Scrolling(state: androidx.compose.foundation.ScrollState = rememberScrollState(), content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxSize().verticalScroll(state), verticalArrangement = Arrangement.spacedBy(12.dp), content = content)
}

/**
 * The social tabs need a signed-in person with a chosen username who has agreed to the community rules.
 * Shows what is missing instead, and the content once everything is in place.
 */
@Composable
private fun SocialGate(app: WingspotApp, me: String?, announcements: AnnouncementsViewModel, onSignIn: () -> Unit, leave: AccountLeave, content: @Composable (String) -> Unit) {
    if (me == null) {
        LaunchedEffect(Unit) { announcements.refresh() }
        Scrolling {
            Text(stringResource(R.string.tab_feed), style = MaterialTheme.typography.headlineMedium, modifier = Modifier.padding(top = 16.dp))
            AnnouncementCards(announcements)
            EmptyState(R.drawable.ic_tab_feed, stringResource(R.string.empty_feed_title), stringResource(R.string.sign_in_for_social)) {
                Button(onClick = onSignIn) { Text(stringResource(R.string.sign_in_title)) }
                // Coming from another phone: the routes and the check-ins that were only there (#310). Only while this phone has none.
                val empty by androidx.compose.runtime.produceState(false, BackupInbox.pending) { value = app.checkIns.all().isEmpty() && app.tracks.ids().isEmpty() }
                val pick = rememberBackupPicker()
                if (empty) TextButton(onClick = pick, modifier = Modifier.testTag("restore-backup-link")) { Text(stringResource(R.string.backup_restore_link)) }
            }
        }
        return
    }
    var needsName by remember(me) { mutableStateOf<Boolean?>(null) }
    LaunchedEffect(me) {
        needsName = try { app.social.person(me)?.username?.let(Username::isPlaceholder) ?: false } catch (e: ApiException) { false }
    }
    when {
        needsName == null -> CircularProgressIndicator()
        needsName == true -> Scrolling { ProfileSetup(app, me) { needsName = false } }
        app.terms.updateRequired -> Scrolling { UpdateScreen() }
        !app.terms.hasAccepted(me) -> Scrolling { TermsScreen(app, me, leave) }
        else -> content(me)
    }
}

@Composable
internal fun SignInForm(isWorking: Boolean, onSend: (String) -> Unit, onPassword: (String, String) -> Unit, onApple: () -> Unit, onGoogle: (() -> Unit)?) {
    var email by rememberSaveable { mutableStateOf("") }
    var password by rememberSaveable { mutableStateOf("") }
    var withPassword by rememberSaveable { mutableStateOf(false) }
    Text(stringResource(R.string.sign_in_title), style = MaterialTheme.typography.titleLarge)
    AppleSignInButton(onClick = onApple, enabled = !isWorking, modifier = Modifier.fillMaxWidth().testTag("apple"))
    if (onGoogle != null) {
        GoogleSignInButton(onClick = onGoogle, enabled = !isWorking, modifier = Modifier.fillMaxWidth().testTag("google"))
    }
    Text(stringResource(R.string.or_with_email), style = MaterialTheme.typography.bodySmall)
    OutlinedTextField(
        value = email, onValueChange = { email = it }, singleLine = true,
        label = { Text(stringResource(R.string.email_label)) },
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email),
        modifier = Modifier.fillMaxWidth().testTag("email"),
    )
    if (withPassword) {
        OutlinedTextField(
            value = password, onValueChange = { password = it }, singleLine = true,
            label = { Text(stringResource(R.string.password_label)) },
            visualTransformation = androidx.compose.ui.text.input.PasswordVisualTransformation(),
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
            modifier = Modifier.fillMaxWidth().testTag("password"),
        )
        Button(onClick = { onPassword(email, password) }, enabled = !isWorking && email.isNotBlank() && password.isNotEmpty(), modifier = Modifier.fillMaxWidth().testTag("sign-in-password")) {
            if (isWorking) CircularProgressIndicator(Modifier.height(20.dp)) else Text(stringResource(R.string.sign_in_title))
        }
        TextButton(onClick = { withPassword = false }) { Text(stringResource(R.string.use_link_instead)) }
    } else {
        Text(stringResource(R.string.sign_in_hint), style = MaterialTheme.typography.bodySmall)
        Button(onClick = { onSend(email) }, enabled = !isWorking && email.isNotBlank(), modifier = Modifier.fillMaxWidth().testTag("send")) {
            if (isWorking) CircularProgressIndicator(Modifier.height(20.dp)) else Text(stringResource(R.string.send_link))
        }
        TextButton(onClick = { withPassword = true }, modifier = Modifier.testTag("use-password")) { Text(stringResource(R.string.use_password_instead)) }
    }
    LegalLinksSection(compact = true)
}

@Composable
internal fun CheckEmail(address: String, onOther: () -> Unit) {
    val context = androidx.compose.ui.platform.LocalContext.current
    val mailApp = remember { mailAppIntent(context) }
    Text(stringResource(R.string.check_email_title), style = MaterialTheme.typography.titleLarge)
    Text(stringResource(R.string.check_email_body, address))
    // Opens the mail app, so nobody has to leave the app to find the link. Hidden when the phone has none.
    if (mailApp != null) Button(onClick = { runCatching { context.startActivity(mailApp) } }, modifier = Modifier.fillMaxWidth().testTag("open-mail")) {
        Text(stringResource(R.string.open_mail_app))
    }
    TextButton(onClick = onOther) { Text(stringResource(R.string.use_other_email)) }
}

/**
 * The phone's email app: the one Android names as the email app (Gmail, Outlook, Samsung Email and most others), and if
 * none does, the first app that handles email links. Android shows a choice when several apps qualify. Null without one.
 */
private fun mailAppIntent(context: android.content.Context): android.content.Intent? {
    val packages = context.packageManager
    val emailApp = android.content.Intent(android.content.Intent.ACTION_MAIN).addCategory(android.content.Intent.CATEGORY_APP_EMAIL)
    if (packages.queryIntentActivities(emailApp, 0).isNotEmpty()) {
        return android.content.Intent.makeMainSelectorActivity(android.content.Intent.ACTION_MAIN, android.content.Intent.CATEGORY_APP_EMAIL)
            .addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
    }
    val handler = packages.queryIntentActivities(android.content.Intent(android.content.Intent.ACTION_SENDTO, android.net.Uri.parse("mailto:")), 0)
        .firstOrNull() ?: return null
    return packages.getLaunchIntentForPackage(handler.activityInfo.packageName)?.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
}

/** Airports and aircraft types, searched on the phone. The data is downloaded once and then works offline. */
@Composable
internal fun SearchSection(state: ReferenceState, onSearch: (String) -> Unit, onRetry: () -> Unit) {
    var text by rememberSaveable { mutableStateOf("") }
    LaunchedEffect(text, state.database) {
        delay(250)
        onSearch(text)
    }
    SectionHeader(stringResource(R.string.search_title))
    when {
        state.database == null && state.isDownloading -> {
            CircularProgressIndicator(Modifier.height(24.dp))
            Text(stringResource(R.string.search_downloading), style = MaterialTheme.typography.bodySmall)
        }
        state.database == null && state.failed -> {
            Text(stringResource(R.string.search_failed), color = MaterialTheme.colorScheme.error)
            OutlinedButton(onClick = onRetry) { Text(stringResource(R.string.try_again)) }
        }
        else -> {
            OutlinedTextField(
                value = text, onValueChange = { text = it }, singleLine = true,
                placeholder = { Text(stringResource(R.string.search_label), maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis) }, modifier = Modifier.fillMaxWidth().testTag("search"),
                leadingIcon = { Icon(painterResource(R.drawable.ic_search), contentDescription = null) },
            )
            if (text.isNotBlank() && state.airports.isEmpty() && state.types.isEmpty()) {
                Text(stringResource(R.string.nothing_found), color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            if (state.airports.isNotEmpty()) Text(stringResource(R.string.airports), style = MaterialTheme.typography.labelLarge)
            state.airports.forEach { airport ->
                Column {
                    Text(airport.code, style = MaterialTheme.typography.titleSmall)
                    Text(listOfNotNull(airport.name, airport.city).joinToString(", "), style = MaterialTheme.typography.bodySmall)
                }
            }
            if (state.types.isNotEmpty()) Text(stringResource(R.string.aircraft_types), style = MaterialTheme.typography.labelLarge)
            state.types.forEach { type ->
                Column {
                    Text(type.icaoCode, style = MaterialTheme.typography.titleSmall)
                    Text(type.name, style = MaterialTheme.typography.bodySmall)
                }
            }
        }
    }
}
