package site.wingspot.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer
import okhttp3.HttpUrl.Companion.toHttpUrl

class AuthTests {
    private fun withServer(block: (MockWebServer, SupabaseAuth) -> Unit) {
        MockWebServer().use { server ->
            server.start()
            block(server, SupabaseAuth(server.url("/").toString(), "sb_publishable_test"))
        }
    }

    @Test
    fun theChallengeIsTheSha256OfTheVerifier() {
        // The example from RFC 7636, appendix B.
        assertEquals("E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM", Pkce.challengeFor("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"))
        val a = Pkce.create()
        val b = Pkce.create()
        assert(a.verifier != b.verifier)
        assertEquals(Pkce.challengeFor(a.verifier), a.challenge)
    }

    @Test
    fun askingForALinkSendsTheChallengeTheRedirectAndTheLanguage() = withServer { server, auth ->
        server.enqueue(MockResponse.Builder().code(200).body("{}").build())
        val pkce = Pkce.create()
        runBlocking { auth.sendSignInLink("anna@example.test", "de", pkce) }
        val request = server.takeRequest()
        assertEquals("/auth/v1/otp?redirect_to=wingspot%3A%2F%2Fauth-callback", request.url.encodedPath + "?" + request.url.encodedQuery)
        assertEquals("sb_publishable_test", request.headers["apikey"])
        val body = Json.parseToJsonElement(request.body!!.utf8()).jsonObject
        assertEquals("anna@example.test", body["email"]!!.jsonPrimitive.content)
        assertEquals(pkce.challenge, body["code_challenge"]!!.jsonPrimitive.content)
        assertEquals("s256", body["code_challenge_method"]!!.jsonPrimitive.content)
        assertEquals("de", body["data"]!!.jsonObject["language"]!!.jsonPrimitive.content)
    }

    @Test
    fun theWebSignInAddressCarriesTheProviderTheRedirectAndTheChallenge() = withServer { server, auth ->
        val pkce = Pkce.create()
        val url = auth.authorizeUrl("apple", pkce).toHttpUrl()
        assertEquals("/auth/v1/authorize", url.encodedPath)
        assertEquals("apple", url.queryParameter("provider"))
        assertEquals("wingspot://auth-callback", url.queryParameter("redirect_to"))
        assertEquals(pkce.challenge, url.queryParameter("code_challenge"))
        assertEquals("s256", url.queryParameter("code_challenge_method"))
    }

    @Test
    fun theLinkCodeIsTradedForASession() = withServer { server, auth ->
        server.enqueue(
            MockResponse.Builder().code(200).body(
                """{"access_token":"a","refresh_token":"r","expires_in":3600,"token_type":"bearer","user":{"id":"u1","email":"anna@example.test","aud":"x"}}""",
            ).build(),
        )
        val pkce = Pkce.create()
        val session = runBlocking { auth.completeSignIn("wingspot://auth-callback?code=abc123", pkce) }
        assertEquals("u1", session.user.id)
        assertEquals("a", session.accessToken)
        val request = server.takeRequest()
        assertEquals("pkce", request.url.queryParameter("grant_type"))
        val body = Json.parseToJsonElement(request.body!!.utf8()).jsonObject
        assertEquals("abc123", body["auth_code"]!!.jsonPrimitive.content)
        assertEquals(pkce.verifier, body["code_verifier"]!!.jsonPrimitive.content)
    }

    @Test
    fun aLinkWithoutACodeFailsWithoutAnyRequest() = withServer { server, auth ->
        assertFailsWith<AuthException.InvalidLink> { runBlocking { auth.completeSignIn("wingspot://auth-callback", Pkce.create()) } }
        assertFailsWith<AuthException.InvalidLink> { runBlocking { auth.completeSignIn("wingspot://auth-callback?error=access_denied", Pkce.create()) } }
        assertEquals(0, server.requestCount)
    }

    @Test
    fun serverAnswersAreMapped() = withServer { server, auth ->
        server.enqueue(MockResponse.Builder().code(429).body("{}").build())
        assertFailsWith<AuthException.TooManyRequests> { runBlocking { auth.sendSignInLink("a@b.c", null, Pkce.create()) } }
        server.enqueue(MockResponse.Builder().code(422).body("""{"msg":"Unable to validate email address"}""").build())
        assertFailsWith<AuthException.InvalidEmail> { runBlocking { auth.sendSignInLink("nope", null, Pkce.create()) } }
        server.enqueue(MockResponse.Builder().code(400).body("""{"error_code":"flow_state_not_found"}""").build())
        assertFailsWith<AuthException.InvalidLink> { runBlocking { auth.completeSignIn("wingspot://auth-callback?code=x", Pkce.create()) } }
        server.enqueue(MockResponse.Builder().code(500).body("oops").build())
        assertFailsWith<AuthException.Unknown> { runBlocking { auth.sendSignInLink("a@b.c", null, Pkce.create()) } }
    }

    @Test
    fun queryParametersAreReadSafely() {
        assertEquals("a b", SupabaseAuth.queryParameter("wingspot://auth-callback?code=a%20b&x=1", "code"))
        assertNull(SupabaseAuth.queryParameter("wingspot://auth-callback?x=1", "code"))
        assertNull(SupabaseAuth.queryParameter("not a url", "code"))
    }
}

class PasswordAndGoogleSignInTests {
    private val sessionJson = """{"access_token":"a1","refresh_token":"r1","expires_in":3600,"user":{"id":"u1","email":"a@b.c"}}"""

    private fun withAuth(block: suspend (MockWebServer, SupabaseAuth) -> Unit) {
        MockWebServer().use { server ->
            server.start()
            kotlinx.coroutines.runBlocking { block(server, SupabaseAuth(server.url("/").toString(), "key")) }
        }
    }

    @Test
    fun aPasswordSignsIn() = withAuth { server, auth ->
        server.enqueue(MockResponse.Builder().code(200).body(sessionJson).build())
        assertEquals("a1", auth.signInWithPassword("a@b.c", "secret").accessToken)
        val request = server.takeRequest()
        assertEquals("password", request.url.queryParameter("grant_type"))
        assertEquals("key", request.headers["apikey"])
        assertTrue(request.body!!.utf8().contains(""""password":"secret""""))
    }

    @Test
    fun aWrongPasswordIsAnInvalidLoginAndNotAnInvalidLink() = withAuth { server, auth ->
        server.enqueue(MockResponse.Builder().code(400).body("""{"error_code":"invalid_credentials","msg":"Invalid login credentials"}""").build())
        assertFailsWith<AuthException.InvalidLogin> { auth.signInWithPassword("a@b.c", "wrong") }
        server.enqueue(MockResponse.Builder().code(429).body("{}").build())
        assertFailsWith<AuthException.TooManyRequests> { auth.signInWithPassword("a@b.c", "x") }
        server.close()
        assertFailsWith<AuthException.Offline> { auth.signInWithPassword("a@b.c", "x") }
    }

    @Test
    fun aGoogleTokenIsTradedForASession() = withAuth { server, auth ->
        server.enqueue(MockResponse.Builder().code(200).body(sessionJson).build())
        assertEquals("u1", auth.signInWithIdToken("google", "google-token", "raw-nonce").user.id)
        val request = server.takeRequest()
        assertEquals("id_token", request.url.queryParameter("grant_type"))
        val body = request.body!!.utf8()
        assertTrue(body.contains(""""provider":"google"""") && body.contains(""""id_token":"google-token"""") && body.contains(""""nonce":"raw-nonce""""))
        server.enqueue(MockResponse.Builder().code(400).body("{}").build())
        assertFailsWith<AuthException.InvalidLogin> { auth.signInWithIdToken("google", "bad", null) }
    }
}
