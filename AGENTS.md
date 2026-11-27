# Gigi iPhone application

Read docs/product-design.md and the current user request before changing product behavior. Build a native SwiftUI iPhone app using four tabs, the supplied dance artwork, and recorded short videos. Use email and password with confirmation on signup and explicit agreement consent. Present user-facing errors through the shared native modal presenter. Keep all owned content in English.

Use a dedicated Gigi Supabase project and StoreKit 1. Support confirmed email and password accounts created in Supabase Authentication → Users. Record the member's own agreement acceptance at first sign-in before opening the community. Keep all nine purchase amounts, quantities, and identifiers unset until supplied. Never infer success for authentication, submission, moderation, messaging, rewards, or purchases. Preserve account isolation and use authoritative writes for social and wallet changes.

The Xcode project uses synchronized sources in Gigi. Use iPhone destinations only. Building, typechecking, launching, previews, and runtime tests require explicit authorization. Static syntax and metadata checks are allowed. The project simulator is Gigi QA, an iPhone 17 Pro. Resolve it by name before each run.
