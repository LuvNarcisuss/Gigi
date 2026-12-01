# Gigi iPhone acceptance

The November 30 repair retest covered messaging, drafts, playback, discovery, discussion, notifications and the local wallet. Its password recovery case predates the removal of that flow. [November 30 functional repair retest](functional-repairs-2026-11-30.md).

After the password recovery entry was removed on November 30, both account-entry tests passed on Gigi QA (iPhone 17 Pro, iOS 26.3.1). The sign-in and registration forms exposed only their expected credential fields. Submitting an empty form showed a dismissible validation alert. A new temporary member registered, signed in immediately using the same email and password, and reached Home without opening an email or entering a verification code. The test then signed out and removed the temporary account.

The Debug configuration runs on the dedicated Gigi QA simulator, an iPhone 17 Pro with iOS 26.3. The app and its XCTest runner share one destination. The shipping app supports iPhone on iOS 17 and later. This run used a simulator build signed for local execution.

## Test conditions

For account entry, check that the sign-in form offers email and password without a recovery action. Register with a new email address, matching passwords and agreement consent. After acknowledging registration, sign in directly without opening a mailbox or entering a verification code.

For the dashboard sign-in regression, create a fresh, confirmed Gigi QA password account in **Authentication → Users** and pass its UUID as `GIGI_QA_DASHBOARD_ID` alongside the matching email, password and public client key. Run `GigiJourneyTests/testDashboardPasswordAccountCanSignIn` on Gigi QA, then clean up the temporary account using its own authenticated deletion endpoint. The test signs out before returning.

The journeys use temporary members on Gigi's dedicated Supabase project. Test addresses must match `gigi-qa-<32 lowercase hexadecimal characters>@example.com`. Tests receive credentials at runtime, verify the signed-in member before destructive operations and use the authenticated self-deletion endpoint. The media picker uses the project's licensed seven-second Footwork Exchange clip. The device's Password AutoFill setting is restored after the test that changes it.

For an authorized rerun, supply the UI test runner with `GIGI_QA_PUBLIC_KEY` and a new email and password pair for each prefix `GIGI_QA_`, `GIGI_QA_COMMUNITY_` and `GIGI_QA_PEER_`. Append `EMAIL` or `PASSWORD` to those prefixes. With xcodebuild, use the `TEST_RUNNER_` prefix to forward the variables. Select the named simulator, turn off parallel testing, and import the bundled `footwork.mp4` into its Photos library before the publishing journey.

At the time of the earlier community and publishing runs, the nine coin packs had blank prices, quantities and product IDs. The wallet tests check the disabled checkout, shared balance, daily check-in and first-post debit. They do not initiate an Apple purchase. StoreKit Test transactions, Apple sandbox or production transactions, physical camera capture, signing for distribution and App Store submission are outside these results.

## Wallet checkout on Gigi QA

On November 30, 2026, `testSingleCreditAndRelaunch` passed on Gigi QA (iPhone 17 Pro, iOS 26.3.1). A temporary member had 10 Coins from daily check-in and received another 400 from one Xcode purchase. Profile and Wallet both showed 410, including on the first visit to Profile after relaunching without the local checkout launch variable. Wallet showed one balance under **My Coins**. The hosted ledger retained the 10-Coin check-in. [Profile balance](wallet-balance-profile.jpg) · [Wallet balance](wallet-balance-detail.jpg)

On the same build, `testCatalogAndCancellation` passed using a second account. Its profile and wallet showed zero before checkout, and cancelling at either confirmation kept the balance at zero. Both temporary accounts were deleted after verification.

The shared Gigi Debug Run uses the US storefront in `Configuration/GigiCoins.storekit`. On November 27, 2026, `GigiPurchaseTests/testCatalogAndCancellation` passed on Gigi QA (iPhone 17 Pro, iOS 26.3). It opened Profile → My Wallet, checked all nine selectable quantities and prices, canceled the in-app confirmation, reopened checkout, canceled the native $0.99 payment sheet, and verified the unchanged local balance. [Wallet showing all nine prices](wallet-pack-prices.jpg).

A separate run confirmed one 400-Coin Xcode purchase. The buying test stopped while the system success dialog was still open. StoreKit returned one unfinished transaction on relaunch. After the recovery fix, `GigiPurchaseTests/testRecoverExistingCredit` passed in 48.393 seconds using that original transaction. It showed exactly one +400 purchase in Activity and 400 test Coins, with the hosted account balance still at zero. It terminated the app and reopened Wallet with the launch marker disabled. All nine prices reappeared and the balance remained 400. [Wallet after relaunch](wallet-after-relaunch.jpg) · [Single credit in Activity](wallet-local-activity.jpg).

To repeat catalog and cancellation coverage, run the shared Gigi scheme on Gigi QA once to activate the Xcode store, then select `testCatalogAndCancellation` with `TEST_RUNNER_GIGI_WALLET_ACCEPTANCE=1`. For checkout checks, supply the dedicated temporary member’s UUID, email and password through `TEST_RUNNER_GIGI_WALLET_QA_ID`, `TEST_RUNNER_GIGI_WALLET_QA_EMAIL` and `TEST_RUNNER_GIGI_WALLET_QA_PASSWORD`. The tests verify the account before checkout. An isolated run can supply the Base64-encoded contents of `Configuration/GigiCoins.storekit` through `TEST_RUNNER_GIGI_WALLET_STOREKIT_FIXTURE`. The recovery check only reads or settles an existing order. The separate purchase test creates a new local order and requires its own approved test scope. Apple sandbox and production checkout have not been exercised.

## Evidence

[Design comparison](visual-review.pdf) pairs the reference boards with the reviewed app screens. [Design coverage](visual-coverage.md) identifies the source of each plate. [Backend verification](../backend.md) records independent checks of authorization, review, repeat requests, participant isolation and data deletion.

## Results on November 27, 2026

| Journey | Observed result |
| --- | --- |
| Identity and entry | The three onboarding pages, both network-loaded agreement PDFs and a native email validation alert were observed. The registration-specific test passed in run 08. It created a real temporary account, acknowledged the native confirmation, verified that the email persisted and both passwords cleared, then removed the account. |
| Discovery and playback | Run 09 exercised Home search, the challenge invitation and cancellation, challenge details, both composer entry points, the two-column All and Popular filters, advancing video time, pause, half speed, the practice loop control, comments, work details and return to the original grid. Its later publishing step stopped at the keyboard. The fix and successful publishing rerun are recorded below. |
| Two-member community | The full community test passed in run 07 in 151.629 seconds. Two isolated members exercised profile editing, follows, followers, a private conversation, realtime inbox changes and read state. The test also passed blocking and unblocking, the English language page, reporting and receipt, a creator card, all eight gifts, the calculated shortfall, the wallet round trip and return to the selected clip. |
| Wallet, publication and deletion | The publishing scope passed in run 10 in 140.626 seconds. It verified all nine unavailable pack slots, claimed the daily 10 Coins, and read the balance in Backpack. It imported a 7.048-second dance clip from the system picker, changed its trim and poster, previewed it, supplied a caption and rights confirmation, confirmed the one-time price, and received the server's review receipt. My Posts and work details showed Pending. Backpack showed 0 Coins. Deleting the member returned to account entry and subsequent sign-in failed. |

Gigi's final QA checks confirmed that each of the three UI test addresses returned invalid credentials. The independent backend acceptance used three additional temporary identities and checked their removal separately. No purchase was initiated. The access-controlled diagnostic movies and run credentials are excluded from the project deliverables.

## Moderation

On December 1, 2026, the `playerBlock` scope of `testTwoMemberCommunityJourney` passed on Gigi QA (iPhone 17 Pro, iOS 26.3.1). A temporary author opened their own clip and had no block or report button. A second member opened the same clip, cancelled a report, and tapped the dedicated block button. The confirmation named the author. Cancelling kept the current video. Confirming displayed **Dancer blocked** over the refreshed Clips grid. After tapping **OK**, the member could no longer see the creator's works. The creator's authenticated snapshot still contained the original video. A database check confirmed removal of the temporary accounts, clips and related records after testing. [Block confirmation](player-block-confirmation.jpg) · [Success receipt](player-block-receipt.jpg)

`testPracticeFramingAndWorkLinks` verified that the player footer refreshed the queue in place and shared the current clip's exact public work link through the native share sheet. `testInteractiveClipPaging` also passed. The test swiped forward and backward, cancelled a partial drag, returned from details and comments to the same clip, and cancelled a report from the independent flag button.

On December 1, 2026, the cover-actions scope of `testTwoMemberCommunityJourney` passed on Gigi QA (iPhone 17 Pro, iOS 26.3.1). In All, the 44-point More button opened from the upper right of the cover. Closing the menu or cancelling the report kept the clip. A confirmed report hid only that clip. In Popular, cancelling the block preserved the tile, and a confirmed block hid the creator’s remaining clips. Both operations showed their success receipts and kept the selected filter. The author still saw both works. The two temporary accounts, both works, and associated interactions and moderation records were removed after verification. On the final build, `testClipCoverControls` reopened the menu on a studio clip, confirmed the three black dots were visible against the white control, and exercised the independent avatar and playback targets under both filters. The signed-in member’s own cover had no moderation button. [Clip cover](clip-cover-more.jpg) · [Cover actions](clip-cover-actions.jpg)

`testStudioPublisherProfile` checked the Gigi Studio profile's adjacent Block and Report cards, the separate close control, and all five report reasons on Gigi QA. Dismissing the report chooser and cancelling the native block confirmation both returned to the same profile. The test left the publisher's account untouched. [Profile actions](report-profile-actions.jpg)

The December 1 Gigi QA run on iPhone 17 Pro with iOS 26.3.1 covered the lime-to-white report panels. In `testTwoMemberCommunityJourney`, a temporary member reported the other test account, acknowledged the success panel, and found the report in Settings. Cancelling withdrawal preserved the report. Confirming withdrawal restored the other member in the server snapshot. The test also exercised blocking and unblocking the temporary member. Both accounts were removed after the run. [Withdrawal confirmation](report-withdrawal.jpg)

In `testCommentAndClipReportDestinations`, the tester swiped to a temporary clip and checked the five report reasons and the **Report received** panel. Cancelling a comment report kept the discussion open. After a submission from the player discussion, work details, or a shared link, **OK** opened the video containing that comment. Reopening the discussion confirmed that the reporter could no longer see the comment. The author's snapshot still contained the video and all three comments. [Video report reasons](report-clip-reasons.jpg) · [Comment receipt](report-comment-receipt.jpg)

Reporting the entire video from the player or work details returned to the originating Clips list and hid the video card. The shared-link case began on a different video and also verified the correct destination. Supabase checks found zero remaining test accounts, temporary videos, or comments for these runs. The earlier December 1 screenshots document the navigation before the visual update. [Earlier confirmation](comment-report-confirmation.jpg) · [Player after confirmation](comment-report-player.jpg)

The Gigi QA two-member safety journey uses newly registered accounts. For video coverage, set `GIGI_QA_COMMUNITY_SCOPE=safety` and `GIGI_QA_SAFETY_CLIP` to the ID of an approved temporary work belonging to this run's peer. The test verifies ownership against the peer's authenticated snapshot before selecting the video. Account cleanup removes the temporary work and the reporter's records.

The November 27 simulator run on Gigi QA (iPhone 17 Pro) exercised the player flag, cancellation, a successful report, the receipt over the Clips grid, removal of the video, a changed first remaining card, independent peer visibility and withdrawal in Settings after a relaunch. The same journey blocked the temporary dancer from the player’s creator profile, Home search and Messages. Each block returned to the originating tab, displayed its receipt and could be undone in Settings. The account-report receipt also appeared over the refreshed inbox. The final safety run passed with one executed XCTest and zero skips. The temporary accounts, video fixtures and associated fixture events were checked for removal. [Simulator receipts](moderation-receipts.jpg)

A separate rolled-back database test used two isolated identities. It verified both orders of withdrawing a work report and unblocking its author, restoration of the saved work and conversation, denial of blocked sends, comment-only filtering, failed-write isolation, retry idempotence, self-report rejection and private operator history after undo.

## Welcome and account forms

The single welcome screen supersedes the three onboarding pages recorded above. An earlier build offered saved-account and guest actions. All three entry tests for that build passed on Gigi QA (iPhone 17 Pro, iOS 26.3.1) with zero skips. They covered a cold launch with and without a saved session, both form-switch links, the agreement PDFs, empty submissions and missing consent on both forms, retained email and checkbox state, successful registration, password clearing, email/password sign-in and logout. A signed-out visitor opened a bundled film and dismissed its discussion sign-in prompt back to the film. A returning member continued from that prompt into the same film's authenticated discussion. The registration test cleaned up its temporary account. [Welcome, sign-in and sign-up screenshots](account-entry.jpg)

After adopting the group photograph from onboarding board 3, `testWelcomeAndAccountForms` passed again on Gigi QA with one test executed and zero skips. The 1206 × 2622 welcome screenshot was compared with the supplied board. The dancers retain their positions and scale, and the photograph reaches the top and bottom edges. Tapping **Welcome to Gigi** opened email sign-in. [Original design on the left and simulator capture on the right](welcome-guide-comparison.jpg)

The current sign-in form ends with the **Sign up** link. After the footer change, both `testWelcomeAndAccountForms` and `testSavedSessionShowsSignInAfterRelaunch` passed on Gigi QA with zero skips. The checks covered both removed actions, a relaunch with an existing session, and switching between sign-in and registration. [Current account screens](account-entry.jpg)

After the welcome cover retouch, the welcome-to-sign-in UI test passed on Gigi QA. The simulator capture shows one arm extending from each shoulder of the central dancer and a clear waistline. [Detail from the simulator](welcome-dancer-detail.jpg)

The hand retouch was built and installed on Gigi QA (iPhone 17 Pro, iOS 26.3.1). All eleven edited regions in the 1206 × 2622 cold-launch welcome capture were checked against the revised cover. The group detail includes the raised hands, the central dancer, and both foreground dancers. [Simulator detail at capture resolution](welcome-dancer-detail.jpg)

## Short-video controls

On November 30, 2026, `testInteractiveClipPaging` passed on Gigi QA (iPhone 17 Pro, iOS 26.3.1), with one test executed and zero skips. The test checked the clip grid, work details, discussion and another creator’s published clip for the absence of the gift action. It also exercised playback, swipe paging and cancelling the report sheet for Footwork Exchange.

## Personal profile shortcuts and clip covers

On November 30, 2026, `testStudioProfileDisplayEdges` passed on Gigi QA (iPhone 17 Pro, iOS 26.3.1), with one test executed and zero skips. On the personal profile, the test verified that My Wallet and Daily Check-In occupy one row in that order, with equal widths and heights. It opened both destinations, confirmed the Backpack shortcut was absent, and checked the spacing above the collection tabs. Blocked Accounts and Language were available in Settings. [Personal profile](profile-shortcuts.jpg)

In both All and Popular, tapping the avatar on a clip cover opened the corresponding dancer’s profile. Tapping the center of the same cover started that clip. Returning from either destination preserved the selected filter. The All case verified Blair Ellis’s profile and her clip “Float the last count.” [Clip covers](clip-cover-avatar.jpg)

## Settings account actions

On November 30, 2026, `testSettingsAccountActions` passed on Gigi QA (iPhone 17 Pro, iOS 26.3.1). Log Out appeared 24 points below Notifications, followed by Delete Account after a 10-point gap. Both buttons were centered. Both were narrower than the preference rows and provided at least 44 points of tap height. Each opened its own confirmation, and Cancel returned to Settings. [Settings screenshot](settings-account-actions.jpg)

## Local voice and video previews

On November 30, 2026, `testChatCallPreviews` passed on Gigi QA (iPhone 17 Pro, iOS 26.3.1). Both previews opened from Blair Ellis’s conversation with the microphone off. The speaker control toggled independently. Voice preview stayed muted when returning from the Home Screen. Video preview presented the native camera-unavailable alert on this simulator. Ending each preview returned to the same conversation with the unsent text intact. [Voice preview](chat-voice-preview.jpg)

`testChatMicrophoneDenial` passed on the same simulator. The first microphone tap triggered the iOS permission prompt. After denial, Gigi showed its recovery alert, kept the microphone off and returned to the composer on exit. An earlier attempt was interrupted during sign-in by the system password prompt. Both completed checks ran without skips. Physical camera capture and switching, microphone levels with real input, and physical audio routing remain unverified. [Conversation controls](chat-preview-actions.jpg)

After the three actions moved into the composer, `testChatCallPreviews` passed again on Gigi QA with one test executed and zero skips. The chat opened with the actions hidden. Tapping the plus revealed Photo, Voice preview, and Video preview below the input. Tapping the toggle again or editing the draft closed the panel. Canceling the system photo picker and ending each preview returned to the conversation with the draft intact.

On December 1, 2026, the updated call-screen UI test passed on Gigi QA (iPhone 17 Pro, iOS 26.3.1). The composer showed **Voice Call** and **Video Call**. Each screen displayed **Blair Ellis** once as its sole heading and returned to the same conversation with its draft. The video screen was checked after dismissing the simulator’s camera-unavailable alert. The microphone-denial test also passed on this simulator. These checks covered local media controls and navigation.

## Studio publisher profile

On November 30, 2026, `testStudioPublisherProfile` passed on Gigi QA (iPhone 17 Pro, iOS 26.3.1). Searching for `gigi_studio` and tapping the result opened the publisher’s Videos tab. The captured profile showed the dance studio group photo on the cover and the same individual portrait on the profile and the video’s author button. [Publisher profile](studio-publisher-profile.jpg)

## Community avatars across tabs

On November 30, 2026, `testCommunityPortraitsAcrossTabs` passed on Gigi QA (iPhone 17 Pro, iOS 26.3.1). All ten directory portraits matched their account photos, and the test found distinct portraits in all 45 pairwise comparisons. Fourteen avatar samples from Home, Clips, the inbox, and a conversation header matched their source photos. Blair Ellis appeared with the same portrait in all four placements. [Directory portraits](community-portraits.jpg) · [Cross-page comparison](community-avatar-surfaces.jpg)

## Messages and the first friend

On November 30, 2026, the first run of the friends scope of `testTwoMemberCommunityJourney` passed on Gigi QA (iPhone 17 Pro, iOS 26.3.1). A member with one incoming follower, no outgoing follows, and no conversations saw the welcome card. Searching by username and following a dancer added one chat shortcut. Both temporary accounts were deleted after the test. [Empty inbox](message-welcome.jpg) · [One friend before chatting](message-first-friend.jpg)

The updated inbox passed the same test with three temporary accounts. A dancer who was both followed and messaged appeared once in the contact strip. After unfollowing, the dancer’s avatar remained above the conversation and either entry opened the same chat. Messages from a second dancer and a new reply from the first moved the appropriate conversation to the top. All three temporary accounts were deleted. [Conversation history with no follows](message-conversation-contact.jpg)

The mark-all-as-read control passed the friends journey on Gigi QA (iPhone 17 Pro, iOS 26.3.1). Tapping it in an empty inbox or a fully read conversation displayed the native **All caught up** alert. With two unread messages, cancelling the confirmation kept both unread. Confirming marked both as read on the server and retained the conversation and its messages. [Read inbox alert](messages-all-caught-up.jpg)

## Conversation swipe actions

On November 30, 2026, the swipe scope of `testTwoMemberCommunityJourney` passed on Gigi QA (iPhone 17 Pro, iOS 26.3.1). A left swipe revealed **Pin**, **Mark Read**, and **Delete Chat** in that order. The test pinned and unpinned a conversation, checked its position, and verified that the pin and manual unread reminder survived signing out and back in. Marking one chat as read left the other chat unread. Marking it unread preserved the sender’s read receipt. Opening the chat or using **Mark all as read** cleared the reminder. [Swipe actions on iPhone](message-swipe-actions.jpg)

Cancelling deletion preserved the chat. Confirming removed its history from the member’s inbox while the sender retained the original message. A later message brought the chat back with only the new history. A message that arrived while the deletion alert was open also remained visible after confirmation.

The friends scope also passed on this build, covering the welcome card, contact strip, conversation order, and mark-all control. Across the two runs, both tests passed with zero skips. The temporary accounts were deleted after each run.
