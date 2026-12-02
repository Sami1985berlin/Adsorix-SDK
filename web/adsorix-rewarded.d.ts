/**
 * Types for the web player of rewarded ads: add
 *   <script async src="https://ads.adsorix.com/rewarded.js" data-zone="YOUR_ZONE_KEY"></script>
 * to the page and call `Adsorix.rewarded.show(...)` from a click. Put this file in your project to get completion and type checks.
 */
export {};

declare global {
  interface AdsorixReward {
    name: string;
    amount: number;
  }

  interface AdsorixRewardedResult {
    /** True when the ad was watched and the reward was earned. */
    earned: boolean;
    name?: string;
    amount?: number;
  }

  interface AdsorixRewardedOptions {
    /** The placement key. Defaults to the data-zone of the script tag. */
    zone?: string;
    /** Who is watching, in your own system. Required when the placement calls your server. Letters, digits and _ . : @ - (up to 64). */
    user?: string;
    /** An identifier for frequency capping. Only pass it if the visitor agreed to be recognised for advertising. */
    uid?: string;
    /** What the visitor agreed to: IAB TCF values, and `child: true` for a page aimed at children. */
    consent?: { gdpr?: boolean; tc?: string; child?: boolean };
    /** The ad was watched; show the reward. Give anything of value only after your server received the signed call. */
    onReward?: (reward: AdsorixReward) => void;
    /** The player was closed. */
    onClose?: (earned: boolean) => void;
  }

  /** The promise rejects with an Error whose `code` is one of: no_zone, busy, no_fill, unavailable, ... */
  interface AdsorixRewardedApi {
    show(options?: AdsorixRewardedOptions): Promise<AdsorixRewardedResult>;
  }

  interface Window {
    Adsorix: { rewarded: AdsorixRewardedApi };
  }
}
