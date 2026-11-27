# Gigi dance community product design

Gigi helps dancers discover a routine, practice a difficult move, and post their own take. The weekly challenge connects discovery, practice, and publishing. A dancer can follow a creator or start a conversation from the same work.

The supplied artwork establishes four tabs, a black canvas with mint and lime accents, and a community organized around dancers, tutorials, challenges, messages, and gifts. This proposal adapts the former live area to recorded short videos. Product labels and owned content are in English. The target is iPhone.

## Navigation

| Tab | First screen | Main actions |
| --- | --- | --- |
| Home | Current challenge, suggested dancers, and tutorials | Join a challenge, find a dancer, practice a routine, or create a post with the top-right plus button. |
| Clips | Two-column grid with All and Popular filters | Pick a dance by its cover, watch it full screen, open the discussion, and visit the creator. |
| Messages | Recent contacts and conversations | Resume a private conversation, read new messages, or open a dancer's profile. |
| Profile | Cover, avatar, handle, bio, relationships, wallet, and published works | Manage posts, saved works, check-in, gifts, profile details, and settings. |

Tab changes preserve the selected filter and scroll position. Closing a clip returns to its original card. A post has one identity across Home, Clips, challenges, profiles, and Saved. Likes, saves, comments, and moderation changes follow that identity.

## Discover a routine and join a challenge

- The launch screen uses a revised Gigi mascot. Three swipeable onboarding scenes introduce discovering styles, practicing moves, and sharing with dancers. The last scene opens sign-in. Returning members with a valid session land on Home. Gigi uses email and password sign-in on the adapted entry screen. Registration requires a valid email, a password, matching confirmation, and agreement consent. After the registration acknowledgment, the form returns to sign-in with the email preserved and passwords cleared. Both agreement links open public, versioned PDFs. Failures appear in native modal alerts.
- The Home banner shows a challenge title, cover, current period, and **Join Now**. The reference shows a confirmation sheet. The proposed destination adds the prompt, deadline, an example routine when supplied, and approved entries. **Create My Entry** opens the composer with the challenge attached. Cancel returns to Home. After the deadline, entries remain viewable and the submission action closes.
- Gigi's editorial team schedules the weekly challenge and selects approved tutorial clips. Members can watch the example or browse entries before joining. Challenge submissions accept video. Photo updates are available in the regular composer. When a challenge ends during upload, the author can keep the draft or remove the challenge and post an ordinary clip. Launch content needs a scheduled challenge, an approved example routine, and editorially selected tutorials with media rights.
- Suggested dancer cards show an avatar, name, and follow state. The portrait opens the profile. The small plus changes to a check after a successful follow. The search icon opens results grouped by **Dancers**, **Clips**, and **Challenges**.
- Tutorial cards show a dancer, cover, like count, and save count. Tap the cover to play. Playback and pause share one control. Saving a tutorial puts it in the owner's private **Saved** collection. For practice, the proposed player can loop a move and play at 0.5x, 0.75x, or 1x. Controls fade so a dancer's feet and upper body stay visible.

## Watch dance clips

| Source interaction | Gigi interaction |
| --- | --- |
| All and Popular room grids | Keep the two-column layout. Show a cover, duration, dancer, and style such as Hip-Hop or K-pop. All lists recent approved clips. Popular orders eligible clips by recent engagement. Empty lists offer discovery or a return to All. |
| Live badge, watching count, and Watch Live | Use a duration badge and **Watch Clip**. Display a view count when backed by playback data. Count a view after three seconds of playback, or completion for a shorter clip, once per viewer per clip per day under the proposed metric. |
| Full-screen room, live audience, and message overlay | Use a vertical player with play/pause, progress, scrubbing, mute, and vertical swipe to the adjacent clip. Provide accessible previous and next actions. Pause playback when the app goes into the background. |
| Host sheet | Tapping the avatar opens a creator sheet with name, optional public location, **View Profile**, **Message**, and **Follow**. |
| Live chat and floating gifts | Comments attach to a specific work. A discussion sheet shows the same thread as the detail page. Gifts attach to the work and its creator. A successful send gets a brief receipt for the sender. |
| Room cover, slogan, and Start | **Record** and **Upload** lead to trimming, selecting a cover, adding a caption, previewing, and submitting a finished clip. |

The detail screen retains the reference's composition of media, creator, tag, caption, likes, saves, and discussion. The player optimizes for watching. **Comments** opens the thread without losing the playback position. The detail screen gives comments more space and offers a menu on each comment. Authors can remove their own work or comment. Other members can report a specific work or comment.

## Create, publish, and review

1. Enter through the Home plus button or the challenge action. **Record** opens the camera and **Upload** opens the media picker. As a proposed first-release limit, accept clips up to 60 seconds. Let the creator trim a longer recording. Photo updates use the upload path and appear under **Photos** on the author's profile.
2. Show the selected media with replace, remove, and preview actions. For video, choose a cover frame and a dance style. Use the 50-character caption counter from the reference. Display the attached challenge and allow the author to remove it or change to a regular post.
3. Retain a draft through permission denial, an interrupted upload, or a trip to the wallet. Offer the relevant camera, microphone, or media-picker recovery action at the control that needs it.
4. The source mentions spending 10 coins to unlock posting. The proposed rule is one account-wide unlock covering both clips and photos. Show **Unlock Posting · 10 Coins** before the first submission and explain the one-time cost. A successful first submission creates the review record and unlocks posting together. A retry of the same submission cannot create another charge or post.
5. Only an acknowledged submission shows **Submitted for Review**. In **My Posts**, show the cover and current state. Approved works appear on public surfaces. An author can correct a rejected post using the review reason and resubmit under the existing unlock. A failed upload offers retry and keeps the draft. An expired challenge can be removed from the draft before resubmission.

## People, messages, and safety

| Area | Member experience |
| --- | --- |
| Creator profile | Large cover, avatar, name, stable handle, optional city, bio, Follow, Message, and Videos/Photos. Follow and unfollow update the same relationship everywhere. |
| My profile | Edit the cover, avatar, display name, and bio. Keep the account handle stable. Open Following and Followers, view published works and review status, and revisit privately saved works. Relationship lists link to profiles and conversations. |
| Messages | Quick contacts above a list with previews, timestamps, and unread badges. The broom in the design is ambiguous. Assign it **Mark All as Read**. Show presence only when the messaging service supplies it. |
| One-to-one chat | Text, photos, and short voice messages. Allow voice preview or cancellation before sending. A failed message stays in the thread with Retry. The conversation header links to the other profile. |
| Block and report | The profile menu offers Block and Report. Report categories preserve the five source topics using Sexual Content, Abusive Language, Religious Discrimination, Incorrect Content, and Gender Discrimination. Store the reported account, work, or comment with its reason and acknowledge receipt only after submission. |
| Blocked accounts | Hide the blocked account's content from discovery and prevent direct messaging and following between the pair. The blocked list offers Unblock. Unblocking permits future interaction and leaves prior follow decisions intact without automatically reconnecting the pair. |
| Settings | Notifications, Privacy Policy, Terms of Use, Blocked Accounts, Log Out, and Delete Account. Account deletion has a distinct confirmation and server acknowledgment. The source also shows six languages and a switch confirmation. Gigi's initial release uses English throughout. Show English as a read-only language value. |

## Coins, gifts, and daily check-in

Use **Coins** consistently across publishing, Wallet, Backpack, check-in, and gifts. Wallet and Backpack read the same account balance.

| Feature | Proposed rule |
| --- | --- |
| Wallet | The source has a nine-cell product grid with repeated prices and quantities. Keep exactly nine slots. The price, coin quantity, and product identifier in each slot are empty by owner request. Use StoreKit 1 localized prices when real products and fulfillment become available. Only a verified transaction grants coins, once per transaction. Pending, canceled, and failed purchases retain the previous balance. |
| Gifts on a clip | The two-row panel has eight gifts. The artwork shows Rainbow, Winged Heart, Microphone, and Victory Sign at 50 coins each, and Goldfish, Finger Heart, Rose, and Bear at 100 each. Treat those prices as proposed catalog defaults. Select a gift and quantity, display the recipient and total, and require confirmation before spending. |
| Spend and top up | A confirmed send records one debit and one gift receipt together. With insufficient coins, open Wallet and preserve the clip, gift, and quantity. Returning from a purchase shows the updated total for a fresh gift confirmation. |
| Backpack | The original screen shows accumulated coins and a redemption button. **Use Coins for Gifts** opens a clip picker, then the same gift panel used by the player. The balance is debited once when the gift is sent. |
| Daily check-in | The eight cells show 10 through 80 coins in increments of 10. The source button explicitly describes a preview with no reward. For Gigi, propose an actual claim once per account per service day, beginning at 00:00 UTC. A missed day pauses progress. After the eighth claim the next eligible day starts a new cycle. Show **Claimed** and update the shared balance only after a successful claim. |

Gift recipients see appreciation associated with the work. The proposal uses gifts for community recognition and defines no creator cash-out or exchange rate.

## Artwork and screen coverage

The two archives contain 37 product PNGs and 333 slice PNGs. The slices form 111 named groups, each supplied at 1x, 2x, and 3x. The principal screen artwork is 780 by 1688 pixels. The personal and public profiles are taller scroll layouts. The tab-state sheet and square logo are separate references.

| Source artwork (descriptive names) | Count | Design use |
| --- | ---: | --- |
| Logo, launch, onboarding scenes 1 to 3, original sign-in composition | 6 | Identity, first launch, and account entry |
| Tab state sheet, Home, join challenge prompt | 3 | Navigation, discovery, and challenge entry |
| Start a room or post, empty video composer, populated composer, publication result | 4 | Recording, uploading, preview, and submission acknowledgment |
| Video details and discussion | 1 | Shared work details and comments |
| Full-screen room, All grid, host sheet, Popular grid, gift picker, insufficient funds, spend confirmation | 7 | Clips, playback, creator interactions, and gift spending |
| Public profile, profile action menu, report categories | 3 | Public identity, relationships, and moderation |
| Messages, one-to-one conversation | 2 | Inbox and chat |
| My profile, profile editing, fans | 3 | Account identity and relationships |
| Daily check-in, wallet top-up, backpack | 3 | Rewards and coin use |
| Settings, language list, language confirmation, blocked list, empty state | 5 | Account controls, language scope, and empty states |

The following inventory groups the 111 base exports by use. Each name or range includes its two higher-density variants. Frame numbers in parentheses follow the export names.

| Slice family | Groups | Identifiers and artwork |
| --- | ---: | --- |
| Shared controls and feedback | 20 | Frame (unnumbered) and Frame(1-4, 5, 6, 8-10, 18-19, 31, 43, 49, 52-55), plus image_963. Empty state, menus, add, close, send, back, navigation arrow, and gradient ticket. |
| Brand and account entry | 6 | Group_1361 through Group_1364, image_960, and the square mascot logo export. The four groups contain the login and onboarding compositions. |
| Home and media cards | 12 | Sing_Clip, Group_645, Group_1337, Group_1338(1), and Frame(11-17, 30). Headings, search, follow states, like, save, create, play, and pause. |
| Composer | 5 | Frame(7), Group_1365, Group_1366, Group_1367, and Group_1368. Preview eye, room field headings, and composer mode labels. |
| Clips discovery | 5 | Group_1369 through Group_1372 and Group_1341. Section wordmark, dancer illustration, All and Popular filters, and legacy live badge. |
| Gift panel | 11 | Group_782, Group_673, Rectangle_1106 through Rectangle_1108, Rectangle_1113 through Rectangle_1116, and Frame(32-33). Gift button, eight gifts, and quantity controls. |
| Wallet | 6 | Group_1378, Rectangle_748, Rectangle_469, image_977, image_964, and image_972. Balance banner, product tile, price capsule, and coin illustrations. |
| Check-in | 7 | Group_1377, Rectangle_1284, Rectangle_1349, Rectangle_1351, Rectangle_1346, Rectangle_1352, and Frame(42). Calendar header, day cards, labels, and claim checkmark. |
| Messaging | 8 | Frame(22, 29, 44), Group_1373, Group_1236, Group_1062, Group_905, and Group_904. Chat, inbox action, profile link, send, image, and microphone. |
| Tab bar | 8 | Frame(34-41). Four outline icons and their four green selected states. |
| Profiles and shortcuts | 13 | Group_560, Group_559, Group_1338, Frame(45-48, 50-51), Sing_Clip(1), and Group_1374 through Group_1376. Relationship buttons, video heading, image editing, settings, wallet, check-in, and backpack. |
| Preferences and moderation | 10 | Frame(20-21, 23-28), Group_136, and Group_135. Remove, notification switch, six flag exports, Block, and Report. |

**Asset reuse.** Keep the two-state tab icons, ticket-shaped gradient sheet, playback controls, gift illustrations, coin artwork, check-in tiles, profile shortcuts, messaging controls, and magnifying-glass empty state. Use real text for headings, buttons, balances, and prices. The exported onboarding and sign-in illustrations include complete screens. Some cutouts contain control labels. Recreate the text and controls as separate elements before reusing the underlying artwork.

**Brand changes.** Both mascot icon exports carry a Live speech bubble. Replace it with a dance or music motif while preserving the two mascots. Replace Groove headings and live copy in onboarding, the red LIVE badge, the room-cover and slogan headings, and the old check-in preview copy. Remove the room audience and gift ticker. Use Gigi for the brand, Clips for the tab, and Creator for the person. Keep the original black backgrounds, white bottom bar, green selected icons, bold section headers, and mint-to-lime actions.

**Additional designs and content.** Prepare challenge detail and entries, search results, Saved, capture/trim/cover selection, playback controls, review status and reason, and loading, retry, blocked, and empty states. Reuse the empty-state illustration with a specific action such as **Browse Clips** or **Try Again** when appropriate. Keep alternative text and readable labels for icon-only actions and give touch controls at least a 44 pt target. Both archives contain still PNGs. Production playback requires actual dance footage, covers, and appropriate rights for the footage and music.

## Acceptance journeys

1. A dancer opens the weekly challenge, previews the routine, records a response, and sees its review state. An approved entry appears under the challenge, the author's profile, and the applicable clip grid.
2. A viewer finds a tutorial, slows and loops the move, saves it, and returns from Saved to the same work. A like or comment is reflected on its other entry points.
3. A viewer opens a clip from Popular, opens the creator sheet, follows the dancer, sends a private message, and returns to the same grid position.
4. A viewer chooses two 50-coin gifts with a balance of 80. The panel shows a total of 100 and a shortfall of 20. Cancel keeps the balance at 80. A verified top-up returns to confirmation. Confirming once delivers two gifts against one 100-coin debit.
5. A dancer retries a first post or a check-in after losing connectivity. The same accepted action produces one post or one reward. Moderation, message delivery, and coin credit use their respective service acknowledgments.
6. Blocking a dancer removes their work from the viewer's discovery surfaces and closes the messaging and follow paths. The viewer can find the account in Blocked Accounts and unblock it.

The accepted implementation uses the one-time publishing fee, 60-second clip limit, eight-day check-in schedule, and gift prices above. The dedicated Supabase deployment, real service boundaries, and operational dependencies are recorded in backend.md. The operator name and contact email are intentionally blank in both public agreements.
