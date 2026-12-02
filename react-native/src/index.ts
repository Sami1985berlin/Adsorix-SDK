/**
 * Rewarded ads from Adsorix for React Native apps (Android and iOS).
 *
 * ```ts
 * await initialize({});
 * const ad = await loadRewarded('YOUR_ZONE_KEY', 'player-7');
 * const result = await ad.show();
 * if (result.earned) console.log(`+${result.reward?.amount} ${result.reward?.name}`);
 * ```
 *
 * The page the visitor watches is the same player as on the web; this package only opens it. `onUserEarnedReward` lets the app show
 * the reward at once; if the placement has a callback address, Adsorix also tells **your server** with a signed call, which is the
 * one to trust before giving anything of value.
 */
import { NativeEventEmitter, NativeModules } from 'react-native';

export const VERSION = '0.2.0';

/** An ad can be used for 25 minutes after it was loaded (the links in it are good for 30). */
export const EXPIRES_AFTER_MS = 25 * 60 * 1000;

/** Why something did not work. The same six codes as in the Android and iOS SDKs. */
export type AdsorixErrorCode =
  | 'INVALID_CONFIG'
  | 'NO_FILL'
  | 'NETWORK'
  | 'EXPIRED'
  | 'NOT_AVAILABLE'
  | 'PLAYER_FAILED';

export const AdsorixErrorCodes: readonly AdsorixErrorCode[] = [
  'INVALID_CONFIG',
  'NO_FILL',
  'NETWORK',
  'EXPIRED',
  'NOT_AVAILABLE',
  'PLAYER_FAILED',
];

/** What went wrong, with a [code] to react to. [message] is for developers (logs), not for visitors. */
export class AdsorixError extends Error {
  readonly code: AdsorixErrorCode;

  constructor(code: AdsorixErrorCode, message: string) {
    super(message);
    this.name = 'AdsorixError';
    this.code = code;
    // Keeps `instanceof AdsorixError` true when the code is compiled down to older JavaScript.
    Object.setPrototypeOf(this, AdsorixError.prototype);
  }
}

/**
 * The visitor's choices. `gdprApplies` and `tcString` are the IAB TCF values when the app has a consent platform; `childDirected` must
 * be true for an app aimed at children (nothing that recognises the visitor is used then).
 */
export interface Consent {
  gdprApplies?: boolean;
  tcString?: string;
  childDirected?: boolean;
  /** The visitor agreed to be recognised for advertising (this is what allows the advertising ID to be sent). */
  advertising?: boolean;
}

/** What the app tells the SDK once, when it starts (see [initialize]). */
export interface AdsorixConfig {
  /** Address of the Adsorix ad server. Must be https; plain http is only accepted with `allowInsecure` (development). */
  baseUrl?: string;
  /** Accept an http `baseUrl`. Never switch this on in a released app. */
  allowInsecure?: boolean;
  /**
   * Tell the server whether this looks like an emulator, a rooted phone or a side-loaded app when a reward is claimed. The server
   * does not give rewards for such claims. Switch off only for tests on an emulator. Debuggable builds are never flagged.
   */
  deviceChecks?: boolean;
  consent?: Consent;
  /** The Google advertising ID or the IDFA, if the app has it. It is only sent with `consent.advertising`, never for a child. */
  advertisingId?: string;
}

/** What a rewarded ad gives, as set for the placement in the Adsorix panel. */
export interface Reward {
  name: string;
  amount: number;
}

/** How a shown ad ended. `reward` is present only when `earned` is true. */
export interface ShowResult {
  earned: boolean;
  reward?: Reward;
}

/** A rewarded ad that was loaded. It can be shown once. */
export interface RewardedAdHandle {
  /** What watching this ad gives. */
  readonly reward: Reward;
  /** True 25 minutes after the ad was loaded; load a new one then. */
  readonly isExpired: boolean;
  /** Called once, while the ad is on the screen, when the visitor has earned the reward. Returns a function that removes the listener. */
  onUserEarnedReward(listener: (reward: Reward) => void): () => void;
  /** Opens the player. Settles when the visitor closes it. Rejects with an [AdsorixError]. */
  show(): Promise<ShowResult>;
}

/** What the native module offers (see android/ and ios/). Visible so that tests can stand in for it. */
export interface AdsorixNativeModule {
  initialize(config: NativeConfig): Promise<void>;
  load(zoneKey: string, userId: string | null): Promise<{ id: string; name: string; amount: number }>;
  show(id: string): Promise<void>;
  addListener(eventName: string): void;
  removeListeners(count: number): void;
}

interface NativeConfig {
  baseUrl: string;
  allowInsecure: boolean;
  deviceChecks: boolean;
  consent: { gdprApplies: boolean | null; tcString: string | null; childDirected: boolean; advertising: boolean };
  advertisingId: string | null;
}

const DEFAULT_BASE_URL = 'https://ads.adsorix.com';
const ZONE_KEY = /^[0-9A-Za-z]{16}$/;
const USER_ID = /^[A-Za-z0-9_.:@-]{1,64}$/;
const BASE_URL = /^https?:\/\/([^/:?#@]+)(:\d{1,5})?(\/.*)?$/i;

const EVENT_REWARD = 'adsorixReward';
const EVENT_CLOSED = 'adsorixClosed';
const EVENT_ERROR = 'adsorixError';

/** The address rules, the same as in the Android SDK: https, or http only when the app allows it. */
function baseUrlAllowed(url: string, allowInsecure: boolean): boolean {
  const lower = url.trim().toLowerCase();
  if (!BASE_URL.test(lower)) return false;
  return lower.startsWith('https://') || (allowInsecure && lower.startsWith('http://'));
}

function nativeModule(): AdsorixNativeModule {
  const module = NativeModules.AdsorixReactNative as AdsorixNativeModule | undefined;
  if (!module) {
    throw new AdsorixError(
      'INVALID_CONFIG',
      'the native module AdsorixReactNative was not found: rebuild the app after installing the package (and run pod install on iOS)',
    );
  }
  return module;
}

/** Turns whatever the native side rejected with into an [AdsorixError]; [fallback] is used for a code we do not know. */
function toError(error: unknown, fallback: AdsorixErrorCode): AdsorixError {
  if (error instanceof AdsorixError) return error;
  const raw = error as { code?: unknown; message?: unknown } | null | undefined;
  const code = typeof raw?.code === 'string' ? raw.code.toUpperCase() : '';
  const message = typeof raw?.message === 'string' && raw.message ? raw.message : 'the native module failed';
  return new AdsorixError(AdsorixErrorCodes.includes(code as AdsorixErrorCode) ? (code as AdsorixErrorCode) : fallback, message);
}

let initialized = false;

/** Sets up the SDK. Call it once, before loading ads. */
export async function initialize(config: AdsorixConfig = {}): Promise<void> {
  const baseUrl = (config.baseUrl ?? DEFAULT_BASE_URL).trim();
  const allowInsecure = config.allowInsecure ?? false;
  if (!baseUrlAllowed(baseUrl, allowInsecure)) {
    throw new AdsorixError('INVALID_CONFIG', 'baseUrl must be an https address');
  }
  const consent = config.consent ?? {};
  const native = nativeModule();
  ensureListening(native);
  try {
    await native.initialize({
      baseUrl: baseUrl.replace(/\/+$/, ''),
      allowInsecure,
      deviceChecks: config.deviceChecks ?? true,
      consent: {
        gdprApplies: consent.gdprApplies ?? null,
        tcString: consent.tcString ?? null,
        childDirected: consent.childDirected ?? false,
        advertising: consent.advertising ?? false,
      },
      advertisingId: config.advertisingId ?? null,
    });
  } catch (error) {
    throw toError(error, 'INVALID_CONFIG');
  }
  initialized = true;
}

/**
 * Asks for an ad. `userId` is who is playing, in your own system: it comes back to your server with the reward, so it can say who
 * to give it to (letters, digits and `_ . : @ -`, up to 64 characters). It is required when the placement calls your server.
 */
export async function loadRewarded(zoneKey: string, userId?: string | null): Promise<RewardedAdHandle> {
  if (!initialized) throw new AdsorixError('INVALID_CONFIG', 'initialize was not called');
  if (typeof zoneKey !== 'string' || !ZONE_KEY.test(zoneKey) || (userId != null && !(typeof userId === 'string' && USER_ID.test(userId)))) {
    throw new AdsorixError('INVALID_CONFIG', 'the zone key or the user id has the wrong shape');
  }
  const native = nativeModule();
  ensureListening(native);
  let loaded: { id: string; name: string; amount: number };
  try {
    loaded = await native.load(zoneKey, userId ?? null);
  } catch (error) {
    throw toError(error, 'NETWORK');
  }
  return new Handle(loaded.id, { name: loaded.name, amount: loaded.amount }, Date.now());
}

/** The one ad that is on the screen: a second one is refused, as in the native SDKs. */
let onScreen: Handle | null = null;

interface Session {
  handle: Handle;
  resolve: (result: ShowResult) => void;
  reject: (error: AdsorixError) => void;
}

const sessions = new Map<string, Session>();

class Handle implements RewardedAdHandle {
  readonly reward: Reward;
  private shown = false;
  private readonly listeners = new Set<(reward: Reward) => void>();

  constructor(
    private readonly id: string,
    reward: Reward,
    private readonly loadedAt: number,
  ) {
    this.reward = reward;
  }

  get isExpired(): boolean {
    return Date.now() - this.loadedAt > EXPIRES_AFTER_MS;
  }

  onUserEarnedReward(listener: (reward: Reward) => void): () => void {
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  }

  notifyReward(): void {
    for (const listener of [...this.listeners]) {
      try {
        listener(this.reward);
      } catch {
        // A listener of the app that throws must not stop the ad from ending properly.
      }
    }
  }

  async show(): Promise<ShowResult> {
    if (this.isExpired) throw new AdsorixError('EXPIRED', 'this ad was loaded too long ago, load a new one');
    if (this.shown || onScreen !== null) {
      throw new AdsorixError('NOT_AVAILABLE', 'this ad was shown already, or another one is on the screen');
    }
    const native = nativeModule();
    ensureListening(native);
    this.shown = true;
    onScreen = this;
    return new Promise<ShowResult>((resolve, reject) => {
      // The session exists before the native call, so that no event can arrive before there is somebody to tell.
      sessions.set(this.id, { handle: this, resolve, reject });
      native.show(this.id).catch((error: unknown) => {
        finish(this.id)?.reject(toError(error, 'PLAYER_FAILED'));
      });
    });
  }
}

/** Ends the session of an ad: the screen is free again. */
function finish(id: string): Session | undefined {
  const session = sessions.get(id);
  if (!session) return undefined;
  sessions.delete(id);
  if (onScreen === session.handle) onScreen = null;
  return session;
}

let emitter: NativeEventEmitter | null = null;

/** The native side tells what happens while an ad is on the screen; every event names the ad it is about. */
function ensureListening(native: AdsorixNativeModule): void {
  if (emitter) return;
  emitter = new NativeEventEmitter(native as never);
  emitter.addListener(EVENT_REWARD, (event: { id?: string }) => {
    const session = event?.id ? sessions.get(event.id) : undefined;
    session?.handle.notifyReward();
  });
  emitter.addListener(EVENT_CLOSED, (event: { id?: string; earned?: boolean }) => {
    const session = event?.id ? finish(event.id) : undefined;
    if (!session) return;
    const earned = event.earned === true;
    session.resolve(earned ? { earned, reward: session.handle.reward } : { earned });
  });
  emitter.addListener(EVENT_ERROR, (event: { id?: string; code?: string; message?: string }) => {
    const session = event?.id ? finish(event.id) : undefined;
    session?.reject(toError({ code: event.code, message: event.message }, 'PLAYER_FAILED'));
  });
}
