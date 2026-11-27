# Gigi iPhone acceptance

The Debug configuration runs on the dedicated Gigi QA simulator, an iPhone 17 Pro with iOS 26.3. The app and its XCTest runner share one destination. The shipping app supports iPhone on iOS 17 and later. This run used a simulator build signed for local execution.

## Test conditions

For the dashboard sign-in regression, create a fresh, confirmed Gigi QA password account in **Authentication → Users** and pass its UUID as `GIGI_QA_DASHBOARD_ID` alongside the matching email, password and public client key. Run `GigiJourneyTests/testDashboardPasswordAccountCanSignIn` on Gigi QA, then clean up the temporary account using its own authenticated deletion endpoint. The test signs out before returning.

The journeys use temporary members on Gigi's dedicated Supabase project. Test addresses must match `gigi-qa-<32 lowercase hexadecimal characters>@example.com`. Tests receive credentials at runtime, verify the signed-in member before destructive operations and use the authenticated self-deletion endpoint. The media picker uses the project's licensed seven-second Footwork Exchange clip. The device's Password AutoFill setting is restored after the test that changes it.

For an authorized rerun, supply the UI test runner with `GIGI_QA_PUBLIC_KEY` and a new email and password pair for each prefix `GIGI_QA_`, `GIGI_QA_COMMUNITY_` and `GIGI_QA_PEER_`. Append `EMAIL` or `PASSWORD` to those prefixes. With xcodebuild, use the `TEST_RUNNER_` prefix to forward the variables. Select the named simulator, turn off parallel testing, and import the bundled `footwork.mp4` into its Photos library before the publishing journey.

The nine coin packs have blank prices, quantities and product IDs. The wallet tests check the disabled checkout, shared balance, daily check-in and first-post debit. They do not initiate an Apple purchase. StoreKit Test transactions, Apple sandbox or production transactions, physical camera capture, signing for distribution and App Store submission are outside these results.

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
