// The wrapper is tested against a stand-in for the native module and its event emitter.
type Listener = (event: unknown) => void;

const ZONE = 'AbCdEfGh12345678';

interface Harness {
  sdk: typeof import('../src/index');
  native: {
    initialize: jest.Mock;
    load: jest.Mock;
    show: jest.Mock;
    addListener: jest.Mock;
    removeListeners: jest.Mock;
  };
  listeners: Map<string, Listener[]>;
  emit: (name: string, event: unknown) => void;
}

/** Loads a fresh copy of the module, so that no state (initialised, ad on screen) leaks from one test to the next. */
function setup(options: { withNative?: boolean } = {}): Harness {
  const listeners = new Map<string, Listener[]>();
  const native = {
    initialize: jest.fn().mockResolvedValue(undefined),
    load: jest.fn().mockResolvedValue({ id: 'ad-1', name: 'coins', amount: 50 }),
    show: jest.fn().mockResolvedValue(undefined),
    addListener: jest.fn(),
    removeListeners: jest.fn(),
  };
  let sdk!: typeof import('../src/index');
  jest.isolateModules(() => {
    jest.doMock(
      'react-native',
      () => ({
        NativeModules: options.withNative === false ? {} : { AdsorixReactNative: native },
        NativeEventEmitter: class {
          addListener(name: string, listener: Listener) {
            listeners.set(name, [...(listeners.get(name) ?? []), listener]);
            return { remove: () => undefined };
          }
        },
      }),
      { virtual: true },
    );
    sdk = require('../src/index');
  });
  return { sdk, native, listeners, emit: (name, event) => (listeners.get(name) ?? []).forEach((l) => l(event)) };
}

async function ready(): Promise<Harness> {
  const h = setup();
  await h.sdk.initialize({});
  return h;
}

async function expectCode(promise: Promise<unknown>, code: string): Promise<void> {
  await expect(promise).rejects.toMatchObject({ name: 'AdsorixError', code });
}

afterEach(() => {
  jest.restoreAllMocks();
});

describe('initialize', () => {
  it('passes the defaults to the native module', async () => {
    const h = setup();
    await h.sdk.initialize();
    expect(h.native.initialize).toHaveBeenCalledWith({
      baseUrl: 'https://ads.adsorix.com',
      allowInsecure: false,
      deviceChecks: true,
      consent: { gdprApplies: null, tcString: null, childDirected: false, advertising: false },
      advertisingId: null,
    });
  });

  it('passes consent and the advertising id through and trims the trailing slash', async () => {
    const h = setup();
    await h.sdk.initialize({
      baseUrl: 'https://ads.example.com/',
      deviceChecks: false,
      consent: { gdprApplies: true, tcString: 'CPx', advertising: true },
      advertisingId: 'abcdef12-3456',
    });
    expect(h.native.initialize).toHaveBeenCalledWith(
      expect.objectContaining({
        baseUrl: 'https://ads.example.com',
        deviceChecks: false,
        consent: { gdprApplies: true, tcString: 'CPx', childDirected: false, advertising: true },
        advertisingId: 'abcdef12-3456',
      }),
    );
  });

  it('accepts http only with allowInsecure', async () => {
    const h = setup();
    await expectCode(h.sdk.initialize({ baseUrl: 'http://10.0.2.2:3000' }), 'INVALID_CONFIG');
    expect(h.native.initialize).not.toHaveBeenCalled();
    await h.sdk.initialize({ baseUrl: 'http://10.0.2.2:3000', allowInsecure: true });
    expect(h.native.initialize).toHaveBeenCalledTimes(1);
  });

  it.each(['', 'ads.adsorix.com', 'ftp://ads.adsorix.com', 'https://', 'https://user@ads.adsorix.com', 'javascript:alert(1)'])(
    'refuses the address %p',
    async (baseUrl) => {
      const h = setup();
      await expectCode(h.sdk.initialize({ baseUrl, allowInsecure: true }), 'INVALID_CONFIG');
      expect(h.native.initialize).not.toHaveBeenCalled();
    },
  );

  it('maps a native rejection to its code, in either case', async () => {
    const h = setup();
    h.native.initialize.mockRejectedValue({ code: 'invalid_config', message: 'nope' });
    await expectCode(h.sdk.initialize({}), 'INVALID_CONFIG');
  });

  it('says so when the native module is not linked', async () => {
    const h = setup({ withNative: false });
    await expect(h.sdk.initialize({})).rejects.toThrow(/native module AdsorixReactNative was not found/);
  });
});

describe('loadRewarded', () => {
  it('refuses before initialize', async () => {
    const h = setup();
    await expectCode(h.sdk.loadRewarded(ZONE, 'player-7'), 'INVALID_CONFIG');
    expect(h.native.load).not.toHaveBeenCalled();
  });

  it.each(['', 'short', 'AbCdEfGh1234567', 'AbCdEfGh123456789', 'AbCdEfGh1234567-', 'AbCdEfGh1234567 '])(
    'refuses the zone key %p before calling native',
    async (zone) => {
      const h = await ready();
      await expectCode(h.sdk.loadRewarded(zone), 'INVALID_CONFIG');
      expect(h.native.load).not.toHaveBeenCalled();
    },
  );

  it.each(['', 'a b', 'player/7', 'x'.repeat(65), 'café'])('refuses the user id %p before calling native', async (user) => {
    const h = await ready();
    await expectCode(h.sdk.loadRewarded(ZONE, user), 'INVALID_CONFIG');
    expect(h.native.load).not.toHaveBeenCalled();
  });

  it.each(['player-7', 'a_b.c:d@e-f', 'x'.repeat(64), '7'])('accepts the user id %p', async (user) => {
    const h = await ready();
    await h.sdk.loadRewarded(ZONE, user);
    expect(h.native.load).toHaveBeenCalledWith(ZONE, user);
  });

  it('works without a user id', async () => {
    const h = await ready();
    const ad = await h.sdk.loadRewarded(ZONE);
    expect(h.native.load).toHaveBeenCalledWith(ZONE, null);
    expect(ad.reward).toEqual({ name: 'coins', amount: 50 });
    expect(ad.isExpired).toBe(false);
  });

  it.each([
    ['NO_FILL', 'NO_FILL'],
    ['network', 'NETWORK'],
    ['INVALID_CONFIG', 'INVALID_CONFIG'],
    ['something_else', 'NETWORK'],
  ])('maps the native code %p to %p', async (nativeCode, expected) => {
    const h = await ready();
    h.native.load.mockRejectedValue({ code: nativeCode, message: 'x' });
    await expectCode(h.sdk.loadRewarded(ZONE), expected);
  });

  it('keeps the message of the native error', async () => {
    const h = await ready();
    h.native.load.mockRejectedValue({ code: 'NETWORK', message: 'the ad server answered 503' });
    await expect(h.sdk.loadRewarded(ZONE)).rejects.toThrow('the ad server answered 503');
  });

  it('produces real AdsorixError instances', async () => {
    const h = setup();
    const error = await h.sdk.loadRewarded(ZONE).catch((e: unknown) => e);
    expect(error).toBeInstanceOf(h.sdk.AdsorixError);
    expect(error).toBeInstanceOf(Error);
  });
});

describe('expiry', () => {
  it('expires 25 minutes after the load, not before', async () => {
    const h = await ready();
    const now = jest.spyOn(Date, 'now').mockReturnValue(1_000_000);
    const ad = await h.sdk.loadRewarded(ZONE);
    now.mockReturnValue(1_000_000 + 25 * 60 * 1000);
    expect(ad.isExpired).toBe(false);
    now.mockReturnValue(1_000_000 + 25 * 60 * 1000 + 1);
    expect(ad.isExpired).toBe(true);
  });

  it('does not show an expired ad and does not call native', async () => {
    const h = await ready();
    const now = jest.spyOn(Date, 'now').mockReturnValue(5_000);
    const ad = await h.sdk.loadRewarded(ZONE);
    now.mockReturnValue(5_000 + 26 * 60 * 1000);
    await expectCode(ad.show(), 'EXPIRED');
    expect(h.native.show).not.toHaveBeenCalled();
  });
});

describe('show and the event flow', () => {
  it('resolves with the reward when the visitor earned it and closed the ad', async () => {
    const h = await ready();
    const ad = await h.sdk.loadRewarded(ZONE, 'player-7');
    const seen: unknown[] = [];
    ad.onUserEarnedReward((reward) => seen.push(reward));
    const result = ad.show();
    await Promise.resolve();
    expect(h.native.show).toHaveBeenCalledWith('ad-1');
    h.emit('adsorixReward', { id: 'ad-1' });
    expect(seen).toEqual([{ name: 'coins', amount: 50 }]);
    h.emit('adsorixClosed', { id: 'ad-1', earned: true });
    await expect(result).resolves.toEqual({ earned: true, reward: { name: 'coins', amount: 50 } });
  });

  it('resolves without a reward when the visitor left early', async () => {
    const h = await ready();
    const ad = await h.sdk.loadRewarded(ZONE);
    const result = ad.show();
    h.emit('adsorixClosed', { id: 'ad-1', earned: false });
    await expect(result).resolves.toEqual({ earned: false });
  });

  it('rejects with the code of an error event', async () => {
    const h = await ready();
    const ad = await h.sdk.loadRewarded(ZONE);
    const result = ad.show();
    h.emit('adsorixError', { id: 'ad-1', code: 'PLAYER_FAILED', message: 'the player could not be loaded' });
    await expectCode(result, 'PLAYER_FAILED');
    await expect(result).rejects.toThrow('the player could not be loaded');
  });

  it('rejects when native refuses to show', async () => {
    const h = await ready();
    h.native.show.mockRejectedValue({ code: 'not_available', message: 'unknown or already shown ad' });
    const ad = await h.sdk.loadRewarded(ZONE);
    await expectCode(ad.show(), 'NOT_AVAILABLE');
  });

  it('shows an ad once', async () => {
    const h = await ready();
    const ad = await h.sdk.loadRewarded(ZONE);
    const first = ad.show();
    h.emit('adsorixClosed', { id: 'ad-1', earned: false });
    await first;
    await expectCode(ad.show(), 'NOT_AVAILABLE');
    expect(h.native.show).toHaveBeenCalledTimes(1);
  });

  it('keeps one ad on the screen, and frees the screen when it closes', async () => {
    const h = await ready();
    h.native.load
      .mockResolvedValueOnce({ id: 'ad-1', name: 'coins', amount: 50 })
      .mockResolvedValueOnce({ id: 'ad-2', name: 'coins', amount: 50 });
    const first = await h.sdk.loadRewarded(ZONE);
    const second = await h.sdk.loadRewarded(ZONE);
    const playing = first.show();
    await expectCode(second.show(), 'NOT_AVAILABLE');
    h.emit('adsorixClosed', { id: 'ad-1', earned: false });
    await playing;
    const next = second.show();
    h.emit('adsorixClosed', { id: 'ad-2', earned: true });
    await expect(next).resolves.toMatchObject({ earned: true });
  });

  it('frees the screen after an error', async () => {
    const h = await ready();
    h.native.load
      .mockResolvedValueOnce({ id: 'ad-1', name: 'coins', amount: 50 })
      .mockResolvedValueOnce({ id: 'ad-2', name: 'coins', amount: 50 });
    const first = await h.sdk.loadRewarded(ZONE);
    const second = await h.sdk.loadRewarded(ZONE);
    const playing = first.show();
    h.emit('adsorixError', { id: 'ad-1', code: 'PLAYER_FAILED', message: 'x' });
    await expectCode(playing, 'PLAYER_FAILED');
    const next = second.show();
    h.emit('adsorixClosed', { id: 'ad-2', earned: false });
    await expect(next).resolves.toEqual({ earned: false });
  });

  it('ignores events of other ads and events without an id', async () => {
    const h = await ready();
    const ad = await h.sdk.loadRewarded(ZONE);
    const seen: unknown[] = [];
    ad.onUserEarnedReward((reward) => seen.push(reward));
    const result = ad.show();
    h.emit('adsorixReward', { id: 'other' });
    h.emit('adsorixReward', {});
    h.emit('adsorixClosed', { id: 'other', earned: true });
    expect(seen).toEqual([]);
    h.emit('adsorixClosed', { id: 'ad-1', earned: false });
    await expect(result).resolves.toEqual({ earned: false });
  });

  it('stops calling a listener that was removed, and survives a listener that throws', async () => {
    const h = await ready();
    const ad = await h.sdk.loadRewarded(ZONE);
    const removed = jest.fn();
    const kept = jest.fn();
    ad.onUserEarnedReward(removed)();
    ad.onUserEarnedReward(() => {
      throw new Error('app bug');
    });
    ad.onUserEarnedReward(kept);
    const result = ad.show();
    h.emit('adsorixReward', { id: 'ad-1' });
    h.emit('adsorixClosed', { id: 'ad-1', earned: true });
    await result;
    expect(removed).not.toHaveBeenCalled();
    expect(kept).toHaveBeenCalledWith({ name: 'coins', amount: 50 });
  });

  it('subscribes to each of the three events only once, however many ads are loaded', async () => {
    const h = await ready();
    await h.sdk.loadRewarded(ZONE);
    await h.sdk.loadRewarded(ZONE);
    expect(h.listeners.get('adsorixReward')).toHaveLength(1);
    expect(h.listeners.get('adsorixClosed')).toHaveLength(1);
    expect(h.listeners.get('adsorixError')).toHaveLength(1);
  });
});

describe('module facts', () => {
  it('lists the same six codes as the native SDKs', () => {
    const h = setup();
    expect([...h.sdk.AdsorixErrorCodes].sort()).toEqual(
      ['EXPIRED', 'INVALID_CONFIG', 'NETWORK', 'NOT_AVAILABLE', 'NO_FILL', 'PLAYER_FAILED'].sort(),
    );
  });

  it('reports version 0.2.0', () => {
    expect(setup().sdk.VERSION).toBe('0.2.0');
  });
});
