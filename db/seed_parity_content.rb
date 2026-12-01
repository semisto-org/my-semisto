# frozen_string_literal: true

#
# Gate 2 (parité visuelle) — contenu de démonstration ADDITIF et IDEMPOTENT.
#
# But : garantir que les écrans-outils capturés par le pipeline de parité
# (e2e/parity-capture.mjs → Reference/Basecamp/tools/parity-diff.ts) montrent des
# affordances EN CONTEXTE plutôt qu'un état vide (qui produit de faux « deltas »).
#
# Règles de sûreté (cf. brief) :
#   • NON DESTRUCTIF : aucune suppression, aucun truncate, aucun db:reset.
#   • ADDITIF & IDEMPOTENT : chaque insert est gardé (find_or_create-style) →
#     ré-exécuter le script est sans effet de bord.
#   • TRAÇABLE : tout enregistrement créé ici est préfixé « ★ parité » pour que
#     Michael puisse le retrouver/purger d'un coup :
#         Recording.where("title LIKE '★ parité%'")        # messages/cards
#         Contact.where("last_name LIKE '★ parité%'")       # contacts doublons
#         PingConversation.where("name LIKE '★ parité%'")   # ping
#         CampfireLine.joins(...).where(body LIKE '★ parité%')
#
# Lancer :  bin/rails runner db/seed_parity_content.rb
#
# NB : ciblé sur le hub « Semisto Wallonie » (id 1) et l'utilisateur demo, seul
# hub/persona du dev. Les IDs de recording ciblés (MB #1, Card Table #20,
# Campfire #3) sont ceux du seed dev actuel ; le script skippe proprement s'ils
# n'existent pas.

TAG = "★ parité"

def log(msg) = puts "[seed_parity] #{msg}"

hub = Hub.find_by(id: 1) || Hub.first
abort "[seed_parity] aucun hub — abandon" unless hub

demo    = User.find_by(email_address: "demo@terranova.test") || User.first
michael = User.find_by(email_address: "m.brasseur@exemple.org") || User.where.not(id: demo.id).first
Current.user = demo
Current.hub  = hub if Current.respond_to?(:hub=)

created = Hash.new(0)

# ---------------------------------------------------------------------------
# 1) MESSAGE HÔTE riche — porte les affordances transverses (Boosts, Mentions,
#    Abonnement, Références, Move/Copy, Formatage, Notes vocales, Bubble Up,
#    Impression, Lien public). Un seul écran /messages/:id où le diff voit le
#    boost-bar (avec chip), le fil de commentaires, le bouton Suivre, le menu •••.
# ---------------------------------------------------------------------------
host_title = "#{TAG} — Message hôte"
board = Recording.find_by(id: 1, recordable_type: "MessageBoard")
host  = nil
if board
  host = Recording.where(parent_id: board.id, recordable_type: "Message", title: host_title).first
  unless host
    host = Recording.compose!(bucket: board.bucket, creator: michael, parent: board,
                              recordable: Message.new(category: nil), title: host_title)
    host.recordable.update!(body: "<div>Message de démonstration pour la parité visuelle. " \
      "Il porte un <strong>boost</strong>, un <em>commentaire</em>, des abonnés et un lien public. " \
      "Sert d'hôte aux affordances transverses (Boosts, Mentions, Abonnement, Références, " \
      "Déplacer/Copier, Formatage, Notes vocales, Bubble Up, Impression).</div>")
    host.sync_references! if host.respond_to?(:sync_references!)
    created[:host_message] += 1
    log "message hôte créé rec=#{host.id} (board #{board.id}, bucket #{host.bucket_id})"
  else
    log "message hôte déjà présent rec=#{host.id}"
  end

  # commentaire (avec @mention de demo) — une seule fois
  if host.comments.none?
    host.comment!(creator: demo, body: "<div>Bien vu — je m'abonne au fil.</div>", mentioned: [ michael ])
    created[:host_comment] += 1
  end
  # boost — une seule fois
  if host.boosts.none?
    host.boost!(booster: michael, content: "👏")
    created[:host_boost] += 1
  end
  # abonnements
  [ demo, michael ].each { |u| host.subscribe!(u) }

  # lien public → alimente l'article 1098 (viewer non authentifié /public/:token)
  pl = host.public_link || host.build_public_link(creator: demo)
  pl.include_comments = true
  pl.active = true
  pl.save!
  created[:public_link] += 1 if pl.previously_new_record?
  log "lien public host: /public/#{pl.token} (active=#{pl.active})"
  File.write("/tmp/parity_host.txt", "host_message=#{host.id}\npublic_token=#{pl.token}\n")
else
  log "MessageBoard #1 absent — message hôte non créé"
end

# ---------------------------------------------------------------------------
# 2) CONTACTS DOUBLONS — alimentent l'écran « Fusionner » (art. 1182),
#    /adminland/merges/new?contact_id=<loser>. Même hub, même kind (person).
# ---------------------------------------------------------------------------
loser = Contact.find_or_create_by!(hub_id: hub.id, email: "parite-doublon-a@example.test") do |c|
  c.kind = "person"; c.first_name = "Camille"; c.last_name = "#{TAG} Doublon"
end
winner = Contact.find_or_create_by!(hub_id: hub.id, email: "parite-doublon-b@example.test") do |c|
  c.kind = "person"; c.first_name = "Camille"; c.last_name = "#{TAG} Doublon"
end
created[:contacts] = [ loser, winner ].count(&:previously_new_record?)
log "contacts doublons: loser=#{loser.id} winner=#{winner.id} (merge: /adminland/merges/new?contact_id=#{loser.id})"
File.write("/tmp/parity_merge.txt", "merge_loser=#{loser.id}\n")

# ---------------------------------------------------------------------------
# 3) PING (art. 1074) — conversation nommée avec messages. Écran /pings/:id.
# ---------------------------------------------------------------------------
ping_name = "#{TAG} Ping"
ping = hub.ping_conversations.find_by(name: ping_name)
unless ping
  ping = hub.ping_conversations.create!(name: ping_name)
  [ demo, michael ].each { |u| ping.ping_participants.find_or_create_by!(user: u) }
  created[:ping] += 1
end
[ demo, michael ].each { |u| ping.ping_participants.find_or_create_by!(user: u) }
if ping.ping_messages.count < 3
  ping.ping_messages.create!(creator: michael, body: "Salut ! Petit ping de démonstration.")
  ping.ping_messages.create!(creator: demo,    body: "Reçu — tout est prêt côté parité.")
  ping.ping_messages.create!(creator: michael, body: "Parfait, on capture l'écran.")
  created[:ping_messages] += 3
end
log "ping conversation id=#{ping.id} messages=#{ping.ping_messages.count} (écran /pings/#{ping.id})"
File.write("/tmp/parity_ping.txt", "ping=#{ping.id}\n")

# ---------------------------------------------------------------------------
# 4) CARTES — Card Table #20 n'avait qu'1 carte (Triage). On garnit « En cours »
#    et « Terminé » pour éviter des colonnes vides (faux delta « empty state »).
# ---------------------------------------------------------------------------
table = Recording.find_by(id: 20, recordable_type: "CardTable")
if table
  cols = Recording.where(parent_id: table.id, recordable_type: "CardColumn").index_by { |c| c.recordable.kind }
  seed_cards = {
    "triage" => "#{TAG} — À trier",
    "normal" => "#{TAG} — En cours",
    "done"   => "#{TAG} — Terminé"
  }
  seed_cards.each do |kind, title|
    col = cols[kind]
    next unless col
    next if Recording.where(parent_id: col.id, recordable_type: "Card", title: title).exists?
    Recording.compose!(bucket: col.bucket, creator: demo, parent: col,
                       recordable: Card.new(content: "Carte de démonstration pour la parité."),
                       title: title)
    created[:cards] += 1
  end
  log "card table #20 garnie (cartes ★ parité ajoutées: #{created[:cards]})"
else
  log "Card Table #20 absente — cartes non ajoutées"
end

# ---------------------------------------------------------------------------
# 5) LIGNES DE CHAT — Campfire #3 n'avait qu'1 ligne. On complète pour un écran
#    de chat représentatif (bulles + composer).
# ---------------------------------------------------------------------------
campfire = Recording.find_by(id: 3, recordable_type: "Campfire")
if campfire
  cf = campfire.recordable
  existing = cf.lines.where("body LIKE ?", "#{TAG}%").count
  if existing.zero? && cf.lines.count < 4
    cf.lines.create!(creator: michael, body: "#{TAG} Bonjour à toutes et tous 👋")
    cf.lines.create!(creator: demo,    body: "#{TAG} On teste la parité visuelle du chat.")
    cf.lines.create!(creator: michael, body: "#{TAG} Nickel, la capture va être bien plus lisible.")
    created[:campfire_lines] += 3
  end
  log "campfire #3 lignes=#{cf.lines.count} (ajoutées: #{created[:campfire_lines]})"
else
  log "Campfire #3 absente — lignes non ajoutées"
end

# ---------------------------------------------------------------------------
# 6) GROUPE — le menu @mention (art. 1086) doit montrer le mélange personnes +
#    groupes (Basecamp : « Accounting (4) »…). Le hub dev n'avait AUCUN groupe →
#    le diff remontait un faux « groupes absents ».
#    NB : tag « ★ parité » en SUFFIXE (exception à la règle du préfixe, documentée
#    ici) — le menu trie alphabétiquement et un « ★ » initial classerait le groupe
#    en dernier, sous le pli du menu. Purge : Group.where("name LIKE '%★ parité%'").
# ---------------------------------------------------------------------------
hub.groups.find_by(name: "#{TAG} Équipe Academy")&.update!(name: "Academy (#{TAG})")
group = hub.groups.find_or_create_by!(name: "Academy (#{TAG})")
%w[demo michael].zip([ demo, michael ]).each do |_, u|
  next unless u
  GroupMembership.find_or_create_by!(group: group, user: u)
end
created[:groups] += 1 if group.previously_new_record?
log "groupe « #{group.name} » (membres: #{group.group_memberships.count})"

# ---------------------------------------------------------------------------
log "TERMINÉ. Récapitulatif des créations : #{created.select { |_, v| v.positive? }.inspect}"
