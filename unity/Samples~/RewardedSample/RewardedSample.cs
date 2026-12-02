using AdsorixSDK;
using UnityEngine;
using UnityEngine.UI;

/// <summary>
/// Put this on any GameObject of a scene with a UI Button and a Text, and fill in the three fields. Press the button: an ad is loaded,
/// shown, and the player gets coins when the reward is earned. In the editor a stub stands in for the real player (see the README).
/// </summary>
public class RewardedSample : MonoBehaviour
{
    [Tooltip("The 16-character key of your rewarded zone, from the Adsorix panel.")]
    [SerializeField] private string zoneKey = "";

    [Tooltip("Who is playing, in your own system. It comes back to your server with the reward.")]
    [SerializeField] private string userId = "player-1";

    [SerializeField] private Button watchButton;
    [SerializeField] private Text statusText;

    private int coins;

    private void Start()
    {
        try
        {
            // The defaults: the Adsorix ad server, device checks on, no consent given (so no advertising ID is sent).
            Adsorix.Initialize(new AdsorixConfig());
        }
        catch (AdsorixError error)
        {
            SetStatus("Adsorix is not set up: " + error.Message);
            watchButton.interactable = false;
            return;
        }
        watchButton.onClick.AddListener(WatchAd);
        SetStatus("Coins: 0");
    }

    private void WatchAd()
    {
        watchButton.interactable = false;
        SetStatus("Loading an ad...");
        RewardedAd.Load(
            zoneKey,
            userId,
            ad =>
            {
                SetStatus("Showing: " + ad.Reward.Name + " x" + ad.Reward.Amount);
                ad.Show(
                    reward =>
                    {
                        // This is for the player to see. Your server gets the signed call and is the one to trust.
                        coins += reward.Amount;
                        SetStatus("Coins: " + coins);
                    },
                    earned => watchButton.interactable = true,
                    error => Failed(error));
            },
            error => Failed(error));
    }

    private void Failed(AdsorixError error)
    {
        Debug.LogWarning(error);
        SetStatus(error.Code == AdsorixErrorCode.NoFill ? "No ad right now, try again later." : "Could not show the ad (" + error.CodeName + ").");
        watchButton.interactable = true;
    }

    private void SetStatus(string text)
    {
        if (statusText != null) statusText.text = text;
    }
}
