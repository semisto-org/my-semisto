# T6 Réunions (ISC-810/817, #997) — LA PROVENANCE d'une action reprise.
#
# « La dernière fois » ne sert à rien si la reprise perd le fil : une action
# restée ouverte au Semisto Day de juin, reprise en septembre, doit continuer à
# dire d'où elle vient — sinon la mémoire de la réunion récurrente se réduit à
# un copier-coller. `carried_from_id` pointe l'action SOURCE, dans l'édition
# précédente du même type.
#
# `on_delete: :nullify` : effacer l'édition source (donc ses actions, en
# cascade) ne doit pas emporter la ligne d'aujourd'hui — le travail à faire
# survit à la trace de son origine.
#
# L'index sert LA question de l'écran (« cette action ouverte est-elle déjà
# reprise ici ? »), posée une fois par ligne du bilan.
class AddCarriedFromToMeetingActions < ActiveRecord::Migration[8.1]
  def change
    add_reference :meeting_actions, :carried_from,
                  foreign_key: { to_table: :meeting_actions, on_delete: :nullify }
  end
end
