# Tips

The heart on Hark's main page opens three one-time tips. They unlock nothing and Hark
keeps no record of them. App Store rules require in-app purchase for this and
reserve "donate" for registered charities, so the app says "tip" or "support".

## Create them in App Store Connect

Until these exist, the page says "No tips right now". Product IDs are
permanent, so paste them. Values must match `Tips.storekit` and `TipStore.ids`.

| Type | Reference name | Product ID | Price (Thailand) | Display name | Description |
| --- | --- | --- | --- | --- | --- |
| Consumable | Tip Small | `com.chaninlaw.Hark.tip.small` | ฿35 | Small tip | A small tip for Hark's developer |
| Consumable | Tip Medium | `com.chaninlaw.Hark.tip.medium` | ฿99 | Medium tip | A medium tip for Hark's developer |
| Consumable | Tip Large | `com.chaninlaw.Hark.tip.large` | ฿349 | Large tip | A large tip for Hark's developer |

Each one also needs a review screenshot of the Support page: run
`scripts/screenshots.sh` and use `build/app-store/iap-review.png`. The first in-app
purchases must be submitted together with an app version.

## Try them by hand

Save any sound you want first: opening another copy of Hark deletes unsaved sound.

1. Quit Hark, open the project in Xcode, choose **Hark Local Tips** and run.
2. Heart > drag to Small tip > Leave a tip. The payment sheet appears and the popover stays open.
3. Confirm: the wave fills and says "Thank you!". Go back and return: it is gone.
4. Buy again and cancel: nothing is shown.
5. Click outside the popover: it closes as usual.
