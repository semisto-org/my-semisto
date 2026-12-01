# #822 — la trace « j'ai ouvert ça » d'un élément, pour ⌘J.
#
# Jumeau de `ProjectVisit` (article 1159), au même patron : une ligne par paire
# personne/élément, seule la récence bouge. Elle ne dit RIEN d'autre — ni un
# droit, ni un abonnement, ni une activité. Une visite ne doit jamais créer
# d'accès, exactement comme `ProjectVisit` ne crée pas d'adhésion.
class RecordingVisit < ApplicationRecord
  belongs_to :user
  belongs_to :recording

  # Ce qu'on garde par personne. Au-delà, le jump n'en propose de toute façon
  # qu'une poignée, et la table grossirait sans que personne ne la lise.
  GARDE = 60

  def self.touch_visit(user:, recording:)
    # `record_timestamps` remplit created_at/updated_at — les passer ici
    # doublonnerait le SET du ON CONFLICT (« multiple assignments »).
    upsert({ user_id: user.id, recording_id: recording.id, visited_at: Time.current },
           unique_by: %i[user_id recording_id], update_only: %i[visited_at])
  end

  # #822 — la purge, appelée par le job quotidien.
  #
  # Reprise de la PR #927 de l'agent nocturne, qui a traité la même issue en
  # parallèle. Sa version est plus juste que la mienne : je cherchais le SEUIL
  # TEMPOREL de la 61e visite puis supprimais tout ce qui lui était antérieur —
  # deux visites au même horodatage à la frontière seraient donc parties
  # ensemble, ou seraient restées ensemble. Ici on garde une LISTE D'IDS et on
  # supprime le complément : exact quelle que soit la granularité, et le tri
  # secondaire sur `id` rend l'ordre déterministe.
  #
  # Un job plutôt qu'une purge en ligne dans `touch_visit` : la visite s'écrit à
  # CHAQUE ouverture d'écran de détail, et y accrocher un DELETE ferait payer à
  # chaque page une dette qui se règle très bien une fois par nuit.
  def self.prune!(keep: GARDE)
    distinct.pluck(:user_id).sum do |user_id|
      gardees = where(user_id: user_id).order(visited_at: :desc, id: :desc).limit(keep).pluck(:id)
      where(user_id: user_id).where.not(id: gardees).delete_all
    end
  end
end
