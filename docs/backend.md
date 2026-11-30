# Gigi backend

## Deployment

The dedicated Gigi project runs in the company account, Thingtill Org, in Singapore (`ap-southeast-1`). Its project reference is `kupmpskbsydgdgadjhvv`. The owner approved the quoted additional USD 10 per month. The project reported `ACTIVE_HEALTHY` on November 27, 2026. The iPhone target reads the public API URL and publishable key from `Configuration/Backend.plist`. Server credentials stay in the Edge environment.

The hosted migration history matches the files under `supabase/migrations`:

| Version | Migration |
| --- | --- |
| 20261127024449 | community |
| 20261127024728 | member_visibility |
| 20261127024834 | deletion_confirmation |
| 20261127025229 | private_message_events |
| 20261127053736 | dashboard_password_accounts |
| 20261127062244 | coin_purchases |
| 20261127074749 | safety_history |
| 20261130070335 | inbox_thread_preferences |
| 20261130070505 | inbox_read_boundary |

The deployed Edge Functions include `register-account` version 1, `delete-account` version 3 and `coin-purchase` version 1. The public schema exposes the agreement, snapshot and action RPCs and the participant-filtered message table. The private `gigi` schema holds the community data. Its tables use RLS with direct client access denied. The signed user ID is the authority for all member operations. Privileged registration, moderation and deletion preparation functions require the service role.

## Account entry and deletion

An administrator can open **Authentication → Users → Add user → Create new user** in the [Gigi dashboard](https://supabase.com/dashboard/project/kupmpskbsydgdgadjhvv/auth/users), enter the email address and password, keep **Auto confirm user?** selected, and choose **Create user**. The member can immediately use those credentials on the iPhone sign-in screen. Creating the Auth identity alone leaves the personal profile and wallet pending.

The member explicitly accepts the Terms of Use and Privacy Policy on the sign-in screen. After password authentication, the app calls `gigi_accept_agreement` with the displayed revision and the member's access token. On first entry the database records the revision and acceptance time and creates the profile and empty wallet in the same transaction. Repeat sign-ins keep the original acceptance, profile and wallet balance. The client saves the session after the server acknowledges this step.

The native form posts `email`, `password` and `data: {consent: true, agreement_revision: "2026-11-27"}` to `/functions/v1/register-account`. The registration function applies per-address, per-network and project-wide quotas, then asks GoTrue to create a new password account with email confirmation waived. Only a confirmed new identity returns HTTP 201. A duplicate email cannot replace a password or confirm an existing account. The consent revision and server timestamp are captured in the account creation transaction. Email addresses do not appear in public profiles. The iPhone app uses this registration function exclusively. Members can sign in immediately without opening an email or entering a verification code.

After acknowledging creation, the member signs in through the Supabase password token endpoint. The app refreshes the Supabase session with its refresh token. Signup and deletion functions have gateway JWT verification switched off. Registration is open, and the deletion function independently validates the presented access token with GoTrue.

After the member confirms deletion, the app posts `{"confirm":true}` to `/functions/v1/delete-account` with their bearer token. The handler rejects an explicit target or any other extra field, derives the subject from GoTrue, marks that account unavailable for new writes, deletes its media through the Storage API in batches, and deletes the auth identity. Database cascades remove the profile and dependent works, wallet, social rows, messages, reports filed by that account and gift ledger records belonging to that account. Reports filed by other members may retain a moderation reference. A partial storage or auth failure returns an error. Retrying continues the same deletion. Client roles cannot invoke the database preparation operation.

## Community and money

### Inbox actions

The authenticated member owns the conversation preferences. The snapshot's `threadPreferences` array identifies each peer with a pin timestamp or a manual unread reminder. Pinning twice preserves the original timestamp. Re-pinning after an unpin creates a new timestamp.

| Action | Fields | Result |
| --- | --- | --- |
| `pinChat` | `id` (peer), `enabled` | Set or clear the personal pin. |
| `unreadChat` | `id` (peer) | Set a personal unread reminder. The peer's message receipts retain their recorded values. |
| `read` | `id` (peer or `all`), optional `through` message ID for a peer | Clear the reminder and mark visible incoming messages as read. A supplied boundary covers only the selected peer's messages at or before that point. |
| `deleteChat` | `id` (peer), `through` (message ID displayed when deletion was requested) | Hide that member's history through the selected message and reset the pin and reminder. Later messages can reopen the conversation. The peer keeps their own history and preferences. |

The server resolves each boundary to the selected message's creation time and ID. The snapshot and direct message table apply the same visibility boundary. The Storage policy checks visible messages when a recipient requests a new attachment URL. Already issued media URLs keep their existing expiration.

On November 30, 2026, a rolled-back three-member test exercised both hosted migrations. It checked repeatable pins and deletion, pin order, independent read receipts, bounded and unbounded reads, mark-all-as-read, rejection of a boundary from another thread, filtering in snapshots and direct reads, preserved peer history, and new messages after deletion. Follow and message calls also returned the updated snapshot. The test left no accounts or messages.

### Community API

- `POST /rest/v1/rpc/gigi_snapshot` with `{}` returns the calling member's `CommunitySnapshot`. All entity IDs are UUID strings and all activity timestamps are ISO 8601 strings. The daily claim date is in UTC. The result includes profiles, approved works, the author's pending and rejected works, scheduled challenges, visible comments, both sides of the member's conversations, relationship IDs, personal likes and saves, gift receipts, and the member's wallet.
- `POST /rest/v1/rpc/gigi_action` takes `{"operation":"…","fields":{…}}` and returns the resulting snapshot. Like, save and follow accept an explicit `enabled` state. Comments accept a stable `requestID` and an optional `parentID` for a reply. The parent must belong to the same visible work. Only visible parent IDs appear in the returned comments. The snapshot exposes `messageEligible` on each dancer. Work and message IDs and gift request IDs support retries. The server serializes mutations per account and blocks crossing a block/follow/message race.
- A public work requires an approval decision. New uploads enter `pending`. The authenticated author can correct a rejected work with the same ID. A trusted operator calls the service-only `gigi_review_work(work_id,decision,review_reason)` to approve or reject it. The server requires a reason for rejection. A report hides that target for its reporter. A block hides both accounts from one another and closes their follow and chat paths. The blocker's private blocked list retains the name and handle for unblocking.
- The actor's snapshot includes active reports grouped by target with a static title and reason. The Settings action `withdrawReport` accepts the report kind and target ID, scoped to the authenticated actor. A withdrawal preserves other reports and blocks. The private `gigi.safety_events` table records the action, actor, target, author, available text and reason for operator review. Unblocking and withdrawing append events. Removing the acting account cleans up its own history. Older active block entries were imported at migration time.

- A qualifying playback sends `view`. The server accepts one view per work, viewer and UTC day. Recent engagement counts recent likes, saves, comments and daily views. Counts are computed from actions. The editorial account has no user inbox.
- The wallet starts empty. Daily check-in credits 10 through 80 Coins on successive claims, then repeats. A missed day preserves progress. First submission spends 10 Coins and unlocks posting in the same transaction. Gifts spend the server's unit price and record the sender, work, quantity and gift in one transaction. Only the sender and work author can see the corresponding gift receipt.
- Wallet lists the nine consumable products in `Gigi/Resources/CoinPacks.json`. The displayed currency and price come from the current StoreKit product. The purchase service reads the private `gigi.coin_packs` catalog. The general community action RPC rejects direct purchase grants.
- **Prepare.** After the member confirms the localized offer, the client calls `POST /functions/v1/coin-purchase` with their bearer token, action `prepare` and `productID`. The service resolves the account with GoTrue and checks its wallet, catalog and verifier configuration before the app submits one StoreKit 1 payment. The payment carries the Gigi member UUID as its Apple account token.
- **Deliver.** The same endpoint accepts action `deliver`, the product ID and the StoreKit transaction ID. It looks up the transaction through the App Store Server API and verifies Apple's signed transaction against the Apple Root CA - G3. The bundle must be `app.gigi.dance`. The environment, account token, transaction, consumable product, ownership type and single-unit quantity must match. Revoked purchases are declined. Only the service role can call `gigi_coin_order`. Its database transaction saves a unique environment/transaction receipt and updates the wallet balance together. A repeated transaction returns its original grant. The client refreshes the authoritative wallet before finishing the queue item. An interrupted delivery can resume on sign-in or from Wallet.
- **Activity.** The member-only `gigi_wallet_activity` RPC returns the latest 50 purchases, check-ins, gifts and posting charges in descending date order. The durable purchase registry has its own retention independent of this display limit.
- **Apple configuration.** Create or match all nine products as Consumables in the Gigi App Store Connect record. Configure the Gigi In-App Purchase private key in Supabase Edge Function Secrets as `GIGI_IAP_PRIVATE_KEY`, with its `GIGI_IAP_KEY_ID`, `GIGI_IAP_ISSUER_ID` and Gigi's numeric App Store Apple ID in `GIGI_APP_APPLE_ID`. The screenshot's collection identifier is not used as the Apple ID. These credentials are for the server-side lookup. [Apple server library and credential setup](https://github.com/apple/app-store-server-library-node/tree/v3.1.0)
- **Environments.** Regular Gigi members use Production. For Apple sandbox or TestFlight, use a dedicated Gigi test member with the operator-managed Auth app metadata `{"gigi_store_environment":"Sandbox"}` and the Apple sandbox storefront. The database rejects mixing environments in a wallet with existing purchases. The shared Gigi Debug Run selects `Configuration/GigiCoins.storekit` and enables `GIGI_STOREKIT_TEST`. On the simulator, checkout verifies the Xcode app environment and credits the signed-in member's local test ledger only after matching the member token on the payment and verifying the Xcode signature, receipt environment, bundle, transaction ID, product, quantity and revocation status. For an unfinished local order whose original callback or receipt is incomplete, the simulator checks StoreKit’s verified transaction, including its Xcode environment and member-specific account token, before recording it and finishing the original StoreKit 1 payment. Profile and Wallet show one balance. Debug simulator builds add the signed-in member’s verified credits on that simulator to their hosted balance, including when launched from the Home Screen. Device and Release builds show the hosted balance. Local activity persists across launches. Gifts and posting use the hosted balance. For an Apple-backed simulator run, set StoreKit Configuration to None and disable `GIGI_STOREKIT_TEST`. Device and Release builds always use the hosted verifier. The deployed verifier accepts only Apple sandbox or production transactions.
- **Deployment evidence, November 27, 2026.** The hosted migration, nine catalog rows, service-only credit permission and active verifier version 1 were read back. Both deployed TypeScript files matched the local sources. Gigi QA subsequently verified nine Xcode storefront prices, cancellation, and a single 400-Coin local order through recovery and relaunch. [Simulator checkout evidence](qa/runtime.md#wallet-checkout-on-gigi-qa). Apple product availability, server signing credentials, Apple sandbox delivery and production delivery remain unverified.

## Editorial and uploaded media

The studio cast has eight dedicated password identities with distinct public profiles. Its clips, photographs, tutorial selections and challenge entries are visible through the ordinary approved-work queries. Its private conversations involve cast members only. [Cast inventory and source credits](studio-cast.md)

Gigi Studio owns four approved editorial dance works. Footwork Exchange is the challenge example. Studio Duet and Neon Floorwork are additional practice picks. Cypher Session appears in Clips. Works reference the four bundled MP4s and named poster assets. Footwork Exchange ran from November 23 at 00:00 UTC until November 30 at 00:00 UTC, 2026. Studio Duet Exchange uses the original Studio Duet work and poster. It opened November 30, 2026 at 08:55:20 UTC and closes exactly seven days later on December 7. The exact event and example mapping are recorded in [the Studio Duet seed](../supabase/seeds/studio-duet-exchange.sql). Further challenges require editorial scheduling.

Member uploads use the private `gigi-media` bucket and `storage:<lowercase member UUID>/<file UUID>.<extension>` references. Upload the object with the current member token. Submit its reference to the appropriate RPC. The server checks owner, existence and MIME category. The Storage policy permits inserts in that member's folder and prevents client overwrites. Signed URLs require a matching owner, visible approved work, visible profile, or membership in an unblocked private conversation. Already issued URLs expire according to their signed lifetime. Photo, video and voice objects have a 50 MiB ceiling.

The Realtime publication emits inserts and updates only. It excludes deletes because Postgres Changes cannot apply participant RLS to a deleted row. The publication includes `public.gigi_messages`. Subscribers use `postgres_changes` inserts and updates to trigger a fresh authenticated snapshot. RLS allows a sender or recipient to read a message only while the account and conversation remain available. A client cannot insert directly into the message table or change another member's read state.

## Public agreements

The public, read-only `agreements` Edge Function, version 1, serves the frozen November 27, 2026 revision from two fixed routes. It accepts GET and HEAD. It uses no account or service credentials. The owner requested that the operating entity and contact email be left blank.

| Document | Public link | SHA-256 |
| --- | --- | --- |
| Terms of Use | [Terms PDF](https://kupmpskbsydgdgadjhvv.supabase.co/functions/v1/agreements/2026-11-27/terms.pdf) | `5742c353c12b2d0591e2fbd32b0d2c953ea42759cc3dd7d165691b5a0e2b4445` |
| Privacy Policy | [Privacy PDF](https://kupmpskbsydgdgadjhvv.supabase.co/functions/v1/agreements/2026-11-27/privacy.pdf) | `7cc073cdd3d11a2a738bd2c7747407c65e842d28e7d6024423445154ce24983e` |

Both public requests without credentials returned HTTP 200 with `application/pdf`. The 2,674-byte Terms and 2,799-byte Privacy responses matched the source PDFs byte for byte and matched the digests above.

## Verification

The management API confirmed the project health, migration history and deployed function versions. A catalog query confirmed four approved works, one editorial profile, one active challenge, a private media bucket and Realtime publication membership. It also confirmed that anonymous roles cannot mutate community data, ordinary members cannot write the message table directly, and ordinary members cannot moderate works. Security advisors returned informational notices for private tables with default-deny RLS. Performance advisors flagged unused indexes on the new project and the host's absolute Auth connection setting.

With the owner's subsequent authorization, an API acceptance run on November 27, 2026 used two temporary participants and one uninvolved temporary observer on the dedicated project. It used reserved example.com addresses and the app's registration function. No verification emails were sent.

| Area | Evidence |
| --- | --- |
| Identity | Three HTTP 201 registrations returned distinct identities. Password login worked for each. Missing consent and duplicate registration were rejected, and attempting to replace a password left the original credential usable. Anonymous snapshot access was denied. |
| Community | A member saved and liked an editorial work, followed another member, posted and retried the same comment, and sent the same view twice. Each retried item was counted once. Reporting a comment hid it only for the reporter. Another member could not remove the comment. |
| Wallet and submission | Two concurrent check-ins produced a balance of 10 and one claim. Two submissions with the same video ID created one pending work and one 10-Coin unlock. The owner saw its status, another member could neither see its video nor remove the post, and the normal member role could not approve it. A second photo submission used the existing unlock. Its author removed it successfully. Insufficient-balance gifts and unconfigured purchases were rejected. |
| Messaging and upload | Private image and MPEG-4 audio objects were uploaded, signed and downloaded. The bytes matched at the permitted recipients. An uninvolved account could neither sign the attachments nor read the messages through the snapshot or message table. Duplicate message IDs produced one message. Text replies, read state and a native-equivalent WebSocket subscription delivered real updates. Blocking revoked new signed URL access and closed follows and messaging. Unblocking restored access to the prior conversation without restoring follows. A profile edit and its visible avatar reference were read back. |
| Moderation and gifts | In an isolated database subtransaction, a trusted moderator rejected the temporary member's pending work. The author resubmitted with the same ID and without a second fee. After moderator approval, a temporary 100-Coin balance fixture exercised the deployed gift RPC twice with the same request. It produced one 100-Coin debit and a two-item receipt visible only to the author and sender. A third member's work report hid the work. The fixture, approval, gift and report all rolled back. Neither an Apple purchase nor real money funded this check. |
| Deletion and cleanup | The API rejected a request naming someone else's account, a request lacking explicit confirmation and a direct attempt to invoke the privileged preparation function. Each temporary member then deleted their own account and failed subsequent password login. A database query scoped to all three test IDs confirmed zero auth identities, profiles, works, wallets, ledger entries, direct messages, reports, comments, follows, blocks, reactions, views and private Storage objects. |

These are backend results. The API run did not exercise StoreKit, iOS hardware capture, media playback on an iPhone or the shipping app's UI.

### Dashboard-created password account

On November 27, 2026, an operator created a temporary user through the hosted Gigi dashboard using only an email and password with auto-confirm selected. The database showed a confirmed identity, no consent claim, and no profile or wallet. Its password authenticated, while community snapshot access stayed closed until agreement acceptance.

The native sign-in regression passed on Gigi QA (iPhone 17 Pro, iOS 26.3). Submitting without consent displayed the agreement alert. After acceptance the same credentials opened Home, the profile handle matched the dashboard user ID, Backpack showed zero Coins, and logging out returned to sign-in. Two subsequent authenticated agreement calls preserved a single profile and wallet, the original acceptance timestamp and a 10-Coin daily check-in reward.

The existing in-app registration flow also passed on the same simulator. It showed the creation confirmation, returned to sign-in with the email retained, and cleared the passwords. A separate API check confirmed that registration still provisioned an active profile and wallet immediately. All temporary users from these checks were removed.

### Inbox preference updates

Changes to a member’s pin, unread reminder or deletion boundary advance that member’s row in `public.gigi_inbox_revisions`. The Realtime publication emits an insert or update. Row-level security restricts reads to the active owner. The row contains only the member ID and revision. An authenticated iPhone subscribes alongside its existing message stream and fetches an authoritative snapshot after joining and on subsequent changes.
