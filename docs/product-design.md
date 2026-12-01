# Gigi dance community product design

Gigi helps dancers discover a routine, practice a difficult move, and post their own take. The weekly challenge connects discovery, practice, and publishing. A dancer can follow a creator or start a conversation from the same work.

The supplied artwork establishes four tabs, a black canvas with mint and lime accents, and a community organized around dancers, tutorials, challenges, and messages. This proposal adapts the former live area to recorded short videos. Product labels and owned content are in English. The target is iPhone.

## Navigation

| Tab | First screen | Main actions |
| --- | --- | --- |
| Home | Current challenge, suggested dancers, and tutorials | Join a challenge, find a dancer, practice a routine, or create a post with the top-right plus button. |
| Clips | Two-column grid with All and Popular filters | Tap a cover to play the clip or its avatar to open the dancer’s profile. The top-right more button offers reporting and blocking on another dancer’s clip. |
| Messages | Friends and conversations | Find a dancer to follow, start a chat with a friend, or resume a private conversation. |
| Profile | Cover, avatar, handle, bio, relationships, wallet, and published works | Manage posts, saved works, the wallet, daily check-in, profile details, and settings. |

Tab changes preserve the selected filter and scroll position. Closing a clip returns to its original card. A post has one identity across Home, Clips, challenges, profiles, and Saved. Likes, saves, comments, and moderation changes follow that identity.

Home, Clips, and Messages display the same profile photo for a given account. Each studio-managed account has its own photographic portrait. Home recommends dancers with a profile photo. Members who have yet to upload a photo appear with their initial in search and conversations.

Page backgrounds reach all four iPhone display edges. Profile covers and account artwork extend behind the status bar. Video playback, post previews and the full-screen chat photo viewer fit the entire source frame on screen. Landscape videos have black space above and below the image on a portrait iPhone. Navigation buttons, form fields, and playback controls respect the safe area. The tab bar and wallet carry their own background below the home indicator.

## Discover a routine and join a challenge

- Each cold launch shows the full-screen group dance photograph from onboarding board 3, with the Gigi wordmark and the original “Connect with Dancers” title above the dancers. **Welcome to Gigi** opens email and password sign-in. Each form has a filled submit button with the agreement checkbox and policy links above it and a centered account-switch prompt as the final row below it. Switching preserves the email and consent and clears both passwords. Registration requires a valid email address, matching password entries, and agreement consent. After the server acknowledges registration, the form returns to sign-in with the email preserved and the passwords cleared. The member can sign in immediately without an email link or code. The sign-in form offers no password recovery action. Both agreement links open public, versioned PDFs. Failures appear in native modal alerts.
- The Home banner shows a challenge title, cover, current period, and **Join Now**. The reference shows a confirmation sheet. The proposed destination adds the prompt, deadline, an example routine when supplied, and approved entries. **Create My Entry** opens the composer with the challenge attached. Cancel returns to Home. After the deadline, entries remain viewable and the submission action closes.
- Gigi's editorial team schedules the weekly challenge and selects approved tutorial clips. Members can watch the example or browse entries before joining. Challenge submissions accept video. Photo updates are available in the regular composer. When a challenge ends during upload, the author can keep the draft or remove the challenge and post an ordinary clip. Launch content needs a scheduled challenge, an approved example routine, and editorially selected tutorials with media rights.
- Suggested dancer cards show an avatar, name, and follow state. The portrait opens the profile. The small plus changes to a check after a successful follow. The search icon opens results grouped by **Dancers**, **Clips**, and **Challenges**. Dancers can be found by their displayed @handle or by entering the username without its prefix.
- Tutorial cards show a dancer, cover, like count, and save count. Tap the cover to play or the creator’s avatar to open their profile. Playback and pause share one control. Saving a tutorial puts it in the owner's private **Saved** collection. For practice, the proposed player can loop a move and play at 0.5x, 0.75x, or 1x. Controls fade so a dancer's feet and upper body stay visible.

## Watch dance clips

| Source interaction | Gigi interaction |
| --- | --- |
| All and Popular room grids | Keep the two-column layout. Show a cover, duration, dancer, and style such as Hip-Hop or K-pop. All lists recent approved clips. Popular orders eligible clips by recent engagement after every refresh, with newer works first among ties and a stable work ID tie-breaker. Both filters support the same cover actions. The avatar opens the profile for that card’s author. On another dancer’s cover, the top-right more button opens **Report Clip** and **Block Dancer**. Reporting asks for a reason, and blocking asks for confirmation with the dancer’s name. Both actions keep the active filter and update the grid after the service confirms success. Tapping the rest of the cover opens its player. Returning from the profile restores the grid and selected filter. Empty lists offer discovery or a return to All. |
| Live badge, watching count, and Watch Live | Use a duration badge and **Watch Clip**. Display a view count when backed by playback data. Count a view after three seconds of playback, or completion for a shorter clip, once per viewer per clip per day under the proposed metric. |
| Full-screen room, live audience, and message overlay | Use a vertical player with play/pause, progress, scrubbing and vertical swipes to adjacent clips. Clips with an audio track offer Mute and Unmute. Dragging moves the video and its controls with the finger. A short drag settles back onto the current frame. Swiping far enough or flicking advances one page. The two neighboring clips prepare silently, and playback starts when the incoming page settles. Vertical swipes and VoiceOver scrolling use the same paging movement. **Refresh Clips** reloads the feed in place and keeps the current clip when it remains eligible. Pause playback when the app goes into the background. |
| Host sheet | Tapping the creator in the player header opens a creator sheet with name, optional public location, **View Profile**, **Message**, and **Follow**. |
| Live chat and floating gifts | The clip discussion sheet and the work detail page show the same comment thread. Reply selects a specific comment. Replies stay with their discussion and keep their chronological order across refreshes. |
| Room cover, slogan, and Start | **Record** and **Upload** lead to trimming, selecting a cover, adding a caption, previewing, and submitting a finished clip. |

The detail screen retains the reference's composition of media, creator, tag, caption, likes, saves, and discussion. While watching another dancer’s clip, tap the flag to report the video or the adjacent block icon to open **Block Dancer** directly. The confirmation names the current author. Cancelling returns to the same clip and restores its playback state. A successful block returns to the source tab and shows **Dancer blocked** in the same lime-to-white dialog as a report receipt. The player’s lower controls offer **Refresh Clips** and **Details**. On approved works, **Share Work** in the player controls or the detail menu opens the native share sheet with a Gigi work link. Opening the link on an iPhone with Gigi installed requires sign-in and a fresh check that the work is approved and visible to that member. **Comments** opens the thread without losing the playback position. The detail screen gives comments more space and offers a menu on each comment. Authors can remove their own work or comment. Other members can report a specific work or comment.

## Create, publish, and review

1. Enter through the Home plus button or the challenge action. **Record** opens the camera and **Upload** opens the media picker. As a proposed first-release limit, accept clips up to 60 seconds. Let the creator trim a longer recording. Photo updates use the upload path and appear under **Photos** on the author's profile.
2. Show the selected media with replace, remove, and preview actions. For video, choose a cover frame and a dance style. Use the 50-character caption counter from the reference. Display the attached challenge and allow the author to remove it or change to a regular post.
3. Retain a draft through permission denial, an interrupted upload, or a trip to the wallet. **Saved Drafts** in the regular composer lists the member’s saved regular and challenge posts when there are challenge drafts to recover. When a challenge has ended or is no longer listed, **Make Regular Post** detaches the entry. Each draft retains its original media, edits and submission ID. Starting a new entry or submitting a recovered draft preserves the other drafts. Offer the relevant camera, microphone, or media-picker recovery action at the control that needs it.
4. The source mentions spending 10 coins to unlock posting. The proposed rule is one account-wide unlock covering both clips and photos. Show **Unlock Posting · 10 Coins** before the first submission and explain the one-time cost. A successful first submission creates the review record and unlocks posting together. A retry of the same submission cannot create another charge or post.
5. Only an acknowledged submission shows **Submitted for Review**. In **My Posts**, show the cover and current state. Approved works appear on public surfaces. An author can correct a rejected post using the review reason and resubmit under the existing unlock. A failed upload offers retry and keeps the draft. An expired challenge can be removed from the draft before resubmission.

## People, messages, and safety

| Area | Member experience |
| --- | --- |
| Creator profile | Large cover, avatar, name, stable handle, optional city, bio, Follow, Message for accounts that can receive private messages, and Videos/Photos. Follow and unfollow update the same relationship everywhere. |
| My profile | Edit the cover, avatar, display name, and bio. Keep the account handle stable. Open Following and Followers, view published works and review status, and revisit privately saved works. Relationship lists link to profiles and conversations. Two equal-width shortcuts share one row, with **My Wallet** and the current Coin balance on the left and **Daily check-in** on the right. The Videos, Photos, Saved, and My Posts tabs follow them. The settings gear leads to Blocked Accounts and Language. |
| Messages | The contact strip shows each dancer the member follows or has exchanged messages with, once per person. Pinned chats appear below the contact strip, newest pin first. The rest follow in latest-message order. A member with neither follows nor conversations sees a welcome card with **Find Dancers**. Search by name or username and tap **Follow** to add a friend. Tapping the broom asks the member to confirm marking all unread messages as read. When there are no unread messages, it shows an **All caught up** alert. |
| Conversation actions | Swipe a chat to the left to reveal **Pin** or **Unpin**, **Mark Read** or **Mark Unread**, and **Delete Chat**. A manual unread reminder appears as a dot and clears when the member opens the chat or marks it as read. Deletion asks for confirmation and clears the current member’s history through the message shown when the alert opened. A later message brings the conversation back. Other active sessions for the same member refresh after a pin, manual unread change or deletion. |
| One-to-one chat | Text, photos, and short voice messages. Members can listen to a recorded message before sending it. Unsent text is saved per member and conversation. A failed message and its Retry action survive a restart. Retrying reuses the original message ID. The conversation header links to the other profile. The plus button at the right of the composer reveals Photo, Voice Call, and Video Call below the input. Tapping the plus again or returning to the text field closes the panel. |
| Block and report | The profile menu groups **Block** and **Report** in two black tiles with orange and yellow icons. Across profiles, clips, work details, discussion, and Reported Items, report dialogs use the same centered lime-to-white panel on a dimmed backdrop, with black action buttons and a separate round close control. This includes reason selection, submission receipts, and withdrawal confirmation. Report categories preserve the five source topics using Sexual Content, Abusive Language, Religious Discrimination, Incorrect Content, and Gender Discrimination. When a comment report succeeds, the discussion shows **Report received**. Tapping **OK** returns to the same video, including when the member swiped to it or opened its details directly. On a photo, **OK** keeps the member on the photo details. The reported comment is hidden for that member. Reporting a video closes its player and details and returns to the list it was opened from. An account report returns to the preceding available page. Blocking a dancer returns to the originating tab root. For these clip and account actions the refreshed destination presents the receipt. Its remaining discovery cards change order while the selected filter and individual chat timelines are preserved. Pulling to refresh a discovery list also rearranges the eligible cards after a successful read. A cancelled or rejected action keeps the current page. |
| Blocked accounts | Hide the blocked account's content from discovery and prevent direct messaging and following between the pair. The blocked list offers Unblock. Unblocking permits future interaction and leaves prior follow decisions intact without automatically reconnecting the pair. |
| Settings | Reported Items, Blocked Accounts, Privacy Policy, Terms of Use, Language, and Notifications appear as full-width rows. The narrower, centered **Log Out** button follows Notifications by 24 points, with **Delete Account** 10 points below it. Reported Items and Blocked Accounts support confirmed undo through the row action or a long press. Withdrawing and unblocking each remove only their own visibility restriction. Account deletion has a distinct confirmation and server acknowledgment. The source also shows six languages and a switch confirmation. Gigi's initial release uses English throughout. Show English as a read-only language value. Notifications offers an optional daily check-in reminder at 7 PM local time. Turning it off, changing accounts or signing out cancels the schedule. |

**Chat call screens.** Voice Call and Video Call both use the other dancer’s display name as their only heading. The voice screen shows the dancer’s profile image. The video screen shows the member’s front camera and supports switching cameras on equipped devices. Both start muted. Tapping the microphone enables a local input-level meter. The speaker button selects the audio route. Ending the session releases the devices and returns to the conversation with its draft. Media stays on the member’s iPhone. Opening either screen does not contact the other dancer or create a recording, message, or call history.

## Coins and daily check-in

Use **Coins** consistently across publishing, Wallet, and daily check-in. The **My Wallet** profile shortcut and the **My Coins** wallet header show the same current quantity. Both update after a confirmed balance change.

| Feature | Proposed rule |
| --- | --- |
| Wallet | Show the nine configured coin packs in a three-column grid, in ascending US reference-price order. A member selects a pack, reviews its quantity and localized StoreKit 1 price, and confirms before the native Apple payment sheet. Keep unavailable packs visible with their quantities and a reload action. Activity shows recent purchases and other wallet changes. Only a verified transaction grants coins, once per transaction. Pending, canceled, and failed purchases retain the previous balance. |
| Daily check-in | The eight cells show 10 through 80 coins in increments of 10. The source button explicitly describes a preview with no reward. For Gigi, propose an actual claim once per account per service day, beginning at 00:00 UTC. A missed day pauses progress. After the eighth claim the next eligible day starts a new cycle. Show **Claimed** and update the shared balance only after a successful claim. |

Existing gift debits appear in wallet activity. Recipients can expand historical gift receipts under the corresponding work in **My Posts**.

## Artwork and screen coverage

The two archives contain 37 product PNGs and 333 slice PNGs. The slices form 111 named groups, each supplied at 1x, 2x, and 3x. The principal screen artwork is 780 by 1688 pixels. The personal and public profiles are taller scroll layouts. The tab-state sheet and square logo are separate references.

| Source artwork (descriptive names) | Count | Design use |
| --- | ---: | --- |
| Logo, launch, onboarding scenes 1 to 3, original sign-in composition | 6 | Identity, first launch, and account entry |
| Tab state sheet, Home, join challenge prompt | 3 | Navigation, discovery, and challenge entry |
| Start a room or post, empty video composer, populated composer, publication result | 4 | Recording, uploading, preview, and submission acknowledgment |
| Video details and discussion | 1 | Shared work details and comments |
| Full-screen room, All grid, host sheet, Popular grid, gift picker, insufficient funds, spend confirmation | 7 | Clips, playback, and creator interactions. The gift screens document the former gifting flow. |
| Public profile, profile action menu, report categories | 3 | Public identity, relationships, and moderation |
| Messages, one-to-one conversation | 2 | Inbox and chat |
| My profile, profile editing, fans | 3 | Account identity and relationships |
| Daily check-in, wallet top-up, backpack | 3 | Daily rewards, coin packs, and the archived backpack design |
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
3. In All or Popular, a viewer taps a cover avatar, sees that clip’s author, and returns to the same grid position and filter. Tapping the video cover then opens the corresponding clip.
4. A member opens **My Wallet** from Profile to view their coin balance and activity, then returns to Profile and opens **Daily check-in**.
5. A dancer retries a first post or a check-in after losing connectivity. The same accepted action produces one post or one reward. Moderation, message delivery, and coin credit use their respective service acknowledgments.
6. Blocking a dancer removes their work from the viewer's discovery surfaces and closes the messaging and follow paths. The viewer can find the account in Blocked Accounts and unblock it.

The accepted implementation uses the one-time publishing fee, 60-second clip limit, and eight-day check-in schedule above. The dedicated Supabase deployment, real service boundaries, and operational dependencies are recorded in backend.md. The operator name and contact email are intentionally blank in both public agreements.
