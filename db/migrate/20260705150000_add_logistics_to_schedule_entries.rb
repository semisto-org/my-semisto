# Phase 6b (parité Academy, inc. 4) — logistique d'événement, reprise du legacy
# `academy_training_sessions` (meeting_point, accommodation_info, meals_info,
# packing_list, trainer/assistant). Les sessions academy SONT des ScheduleEntry
# (intégrées au calendrier + planning + présences) → on enrichit ScheduleEntry
# plutôt que d'ajouter un modèle parallèle. Ces champs servent aussi à tout
# événement (RDV d'une visite, sortie de chantier…), d'où leur généralité.
class AddLogisticsToScheduleEntries < ActiveRecord::Migration[8.1]
  def change
    change_table :schedule_entries, bulk: true do |t|
      t.string :meeting_point                                  # point (et heure) de rendez-vous
      t.text   :accommodation_info                             # hébergement
      t.text   :meals_info                                     # repas
      t.jsonb  :packing_list, default: [], null: false         # à emporter (une entrée par ligne)
      t.jsonb  :facilitator_ids, default: [], null: false      # animateurs/formateurs de la session (ids User)
    end
  end
end
