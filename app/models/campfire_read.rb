# #1262 (ISC-1320) — « J'AI LU CE SALON, JUSQU'ICI ».
#
# Une ligne par personne et par salon, et elle ne dit QUE ça : ni un droit, ni
# un abonnement, ni une présence. Le jumeau le plus proche est
# `RecordingVisit.touch_visit` — même upsert idempotent, même absence d'effet de
# bord — à une différence près, et elle est délibérée : la visite avale ses
# erreurs (`rescue`), parce qu'une trace de confort perdue ne coûte rien. ICI,
# une écriture ratée fait réapparaître en « nouveau » une conversation déjà lue.
# C'est un bug, il doit lever.
class CampfireRead < ApplicationRecord
  belongs_to :user
  belongs_to :campfire

  # Le marqueur AVANCE toujours, il ne recule jamais : deux onglets ouverts sur
  # le même salon peuvent poser leur `PATCH` dans le désordre (débouncés, donc
  # décalés), et le plus lent écraserait le plus récent. `GREATEST` tranche en
  # base, sans lecture préalable ni verrou.
  def self.touch_read(user:, campfire:, at: Time.current)
    upsert({ user_id: user.id, campfire_id: campfire.id, read_at: at },
           unique_by: %i[user_id campfire_id],
           on_duplicate: Arel.sql("read_at = GREATEST(campfire_reads.read_at, EXCLUDED.read_at), updated_at = EXCLUDED.updated_at"))
  end

  # Le seuil de lecture d'une personne sur un salon, tel qu'il est AVANT toute
  # nouvelle pose. Même raison d'être que `PingConversation#last_read_at_for`
  # (#871) : `touch_read` écrase, donc qui veut savoir « jusqu'où j'avais lu »
  # doit le demander avant d'ouvrir.
  def self.read_at_for(user:, campfire:)
    find_by(user_id: user.id, campfire_id: campfire.id)&.read_at
  end
end
