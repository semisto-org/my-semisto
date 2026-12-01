# ISC-148 / ISC-140 — "When I post this, notify…" : the calm notify-chooser shared by
# every "post" composer (Docs & Files documents and cloud links, Hill Chart updates…).
#
# Three modes, mirroring Basecamp art. 1079/1078:
#   - "none"      → notify no one.
#   - "selected"  → notify exactly the project members I picked ("Everyone I select").
#   - default     → notify the people who asked to be notified (the recording's subscribers).
#
# Anti-clients (ISC-144/148): recipients are drawn from the project's members only and are
# scoped to the hub by construction — there is NO "Who should see this?" / client block.
#
# Parité interface ↔ API (2026-10-05) — la DÉCISION vit dans `PostNotification`,
# que l'API appelle aussi. Ce concern ne fait plus que lire le formulaire.
module NotifyChooser
  extend ActiveSupport::Concern

  # Fan out a calm notification for `recording` according to the chosen notify mode.
  # `kind` is the notification kind ("document", "cloud_link", …).
  def notify_post(recording, kind:)
    PostNotification.call(recording, actor: Current.user, kind: kind,
                                     mode: params[:notify], user_ids: params[:notify_user_ids])
  end
end
