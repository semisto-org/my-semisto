# ISC-148 / ISC-140 — « En publiant, prévenir… » : le choix calme partagé par
# tout composeur qui PUBLIE (message, document, lien cloud…).
#
# Vivait dans `NotifyChooser`, un concern de contrôleur qui lisait `params` :
# l'API ne pouvait donc pas le rejouer sans le recopier. Il descend ici pour que
# l'écran et le jeton prennent la MÊME décision — le concern n'est plus qu'un
# lecteur de formulaire qui délègue (parité interface ↔ API, 2026-10-05).
#
# Trois modes (Basecamp art. 1079/1078) :
#   - "none"      → personne ;
#   - "selected"  → exactement les membres du projet choisis ;
#   - le défaut   → les abonnés DU PROJET (`project_memberships.notify`).
#
# Anti-clients (ISC-144/148) : les destinataires sont tirés des membres du projet
# seulement, donc bornés au hub par construction.
class PostNotification
  def self.call(recording, actor:, kind:, mode:, user_ids: [])
    recipients =
      case mode.to_s
      when "none"     then []
      when "selected" then recording.bucket.assignable_users.where(id: Array(user_ids).map(&:to_i)).to_a
      # ISC-148 — les abonnés DU PROJET, pas ceux du recording : celui-ci vient
      # d'être composé, son seul abonné est son auteur, donc ce mode ne
      # prévenait personne.
      else recording.bucket.notified_members.to_a
      end
    # #786 — pas de double coup : qui vient d'être @cité dans le corps a déjà
    # reçu sa notification « mention », plus parlante que « a publié ».
    mentionnes = recording.mentions.map(&:mentioned_user)
    recipients = recipients - [ actor ] - mentionnes
    # #785 (Basecamp art. 1079) — être prévenu, c'est suivre le fil. L'abonnement
    # se pose même si `notify!` écarte ensuite la notification (Shhh…, kind
    # coupé) : suivre un fil et recevoir une alerte sont deux réglages distincts.
    recipients.each { |user| recording.subscribe!(user) }
    recording.notify!(kind: kind, actor: actor, recipients: recipients)
  end
end
