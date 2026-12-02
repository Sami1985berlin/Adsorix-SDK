package com.adsorix.sdk

/**
 * What the app tells the SDK once, when it starts (see [Adsorix.initialize]).
 *
 * @property baseUrl Address of the Adsorix ad server. Must be https; plain http is only accepted with [allowInsecure] (development).
 * @property allowInsecure Accept an http [baseUrl]. Never switch this on in a released app.
 * @property deviceChecks Tell the server whether this looks like an emulator, a rooted phone or a side-loaded app when a reward is
 *   claimed. The server does not give rewards for such claims. Switch off only for tests on an emulator.
 * @property consent What the visitor agreed to. Without [Consent.advertising] no advertising identifier is ever sent.
 * @property advertisingId The Google advertising ID (GAID), if the app has it. It is only sent with [Consent.advertising]; the SDK
 *   itself never reads it.
 */
data class AdsorixConfig(
    val baseUrl: String = "https://ads.adsorix.com",
    val allowInsecure: Boolean = false,
    val deviceChecks: Boolean = true,
    val consent: Consent = Consent(),
    val advertisingId: String? = null,
)

/**
 * The visitor's choices. [gdprApplies] and [tcString] are the IAB TCF values when the app has a consent platform; [childDirected] must
 * be true for an app aimed at children (nothing that recognises the visitor is used then).
 */
data class Consent(
    val gdprApplies: Boolean? = null,
    val tcString: String? = null,
    val childDirected: Boolean = false,
    /** The visitor agreed to be recognised for advertising (this is what allows the advertising ID to be sent). */
    val advertising: Boolean = false,
)

/** What a rewarded ad gives, as set for the placement in the Adsorix panel. */
data class Reward(val name: String, val amount: Int)

/** Why something did not work. [message] is for developers (logs), not for visitors. */
class AdsorixError(val code: Code, override val message: String, cause: Throwable? = null) : Exception(message, cause) {
    enum class Code {
        /** The SDK was not initialised, or the zone or address is wrong. */
        INVALID_CONFIG,

        /** There is no ad for this visitor right now (or a limit was reached). Try again later. */
        NO_FILL,

        /** The ad server could not be reached or answered something unexpected. */
        NETWORK,

        /** The ad was loaded too long ago; load a new one. */
        EXPIRED,

        /** The ad was shown already, or another ad is on the screen. */
        NOT_AVAILABLE,

        /** The player could not be opened or failed to load. */
        PLAYER_FAILED,
    }

    override fun toString(): String = "AdsorixError($code: $message)"
}
