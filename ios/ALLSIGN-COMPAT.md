# AllSign onboarding compatibility build

This branch skips the optional external save-folder setup during first launch. The welcome page goes directly to the online-install consent page; Back returns to the welcome page. Existing save synchronization settings, local saves, game engines and the online-install consent are unchanged.

This is an onboarding workaround, not a fix for the system document picker. Optional folder synchronization may still fail on the affected installation. The unsigned IPA is built by the dedicated GitHub Actions workflow and must be signed before installation.

Device testing is still required. Back up existing saves before replacing an installed app.
