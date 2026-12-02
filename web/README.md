# Adsorix rewarded ads for websites and web games

No install and no build step: one script tag.

```html
<script async src="https://ads.adsorix.com/rewarded.js" data-zone="YOUR_ZONE_KEY"></script>
<button id="watch">Watch an ad for coins</button>
<script>
  document.getElementById("watch").addEventListener("click", function () {
    Adsorix.rewarded.show({
      user: "player-7",
      onReward: function (reward) { /* show reward.amount and reward.name */ },
    }).then(
      function (result) { /* result.earned is true or false */ },
      function (error) { /* error.code: no_fill, unavailable, busy ... */ }
    );
  });
</script>
```

The page must be on the domain of a website that is verified and approved in your Adsorix account; the zone is a **rewarded** placement of that website. `adsorix-rewarded.d.ts` has the types for TypeScript projects.

The reward shown on the page is for the player to see. Anything of value must be given by **your server**, when it receives the signed call that Adsorix sends for each earned reward (see the documentation on adsorix.com/en/sdk).
