# AllSign onboarding compatibility build

This branch skips the optional external save-folder setup during first launch. The welcome page goes directly to the online-install consent page; Back returns to the welcome page. Existing save synchronization settings, local saves, game engines and the online-install consent are unchanged.

This is an onboarding workaround, not a fix for the system document picker. Optional folder synchronization may still fail on the affected installation. The unsigned IPA is built by the dedicated GitHub Actions workflow and must be signed before installation.

Device testing is still required. Back up existing saves before replacing an installed app.

## File picker compatibility follow-up

- File/ZIP imports of games, individual saves, all saves, and MOD archives use UIKit copy mode; external folder synchronization stays in open-in-place mode.
- The Settings sync chooser uses an explicit UIKit delegate with cancellation. Existing bookmark capture and save conflict handling are preserved.
- Settings > Tools > File Picker Diagnostics shows Bundle ID, the XML application-identifier found in the app's own signed Mach-O (if present), and provisioning profile ID, without showing team IDs, uploading anything or changing signing identity.
- Three separate picker probes test folder-open, file-open and ZIP-copy. A copy succeeding does not establish that folder authorization works.
- A mismatch or install-path issue has to be fixed during legitimate signing/installation, not by bypassing iOS's sandbox. No third-party dylib or private API is included.
